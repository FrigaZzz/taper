import Foundation
import IOKit
import IOKit.hid
import TaperDomain

/// Typing peaks ≤ 0.03 g on an M4 MacBook Pro; gentle palm slaps start ~0.06 g. Real slaps are
/// further gated by gyro rotation (see SlapGyroGate), which typing barely produces.
let minSlapSensitivityG = 0.05

/// A real slap rotates the chassis; typing and desk knocks barely do. Measured at 800 Hz on an
/// M4 MacBook Pro 14": palm slaps cross 3 deg/s within 20 ms of impact, typing stays well below.
/// (Left/right from the roll sign was tried and dropped: unreliable across slaps.)
public enum SlapGyroGate {
    public struct Sample: Sendable { public let t: Double, x: Double, y: Double
        public init(t: Double, x: Double, y: Double) { self.t = t; self.x = x; self.y = y } }

    public static func isSlap(gyro: [Sample], impactTime: Double) -> Bool {
        gyro.contains { $0.t >= impactTime - 0.02 && $0.t <= impactTime + 0.03 && hypot($0.x, $0.y) > 3 }
    }
}

/// Impulse in g above resting gravity. |g| is 1.0 at rest in any orientation, so no baseline is needed.
@inline(__always) func impulseG(_ gMagnitude: Double) -> Double { abs(gMagnitude - 1.0) }

/// Threshold + cooldown filter for Slap-to-Shush accelerometer impulses.
public final class SlapImpulseFilter: @unchecked Sendable {
    private let lock = NSLock()
    private var lastTriggerTime: TimeInterval = 0

    public init() {}

    /// Evaluates a raw 3-axis accelerometer magnitude in g (resting gravity ~= 1.0g).
    /// Returns true if the impulse exceeds `sensitivityG` outside `cooldownMs`.
    public func evaluate(gMagnitude: Double, sensitivityG: Double, cooldownMs: Int, now: TimeInterval = Date().timeIntervalSince1970) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        let cooldownSec = Double(max(200, cooldownMs)) / 1000.0
        guard impulseG(gMagnitude) >= sensitivityG else {
            return false
        }
        guard (now - lastTriggerTime) >= cooldownSec else {
            return false
        }
        lastTriggerTime = now
        return true
    }
}

/// Opt-in Apple Silicon hardware sensor reader (off by default).
/// - Accelerometer: `AppleSPUHIDDevice` (vendor usage page 0xFF00, usage 3; Q16.16 fixed-point / 65536.0)
/// - Lid Angle: Apple HID sensor (`VID=0x05AC`, `PID=0x8104`, usage page 0x0020, usage 0x008A)
/// Gracefully degrades to a safe no-op with clear diagnostics when unavailable or unprivileged.
public final class MacHardwareSensorAdapter: SensorPort, @unchecked Sendable {
    private let lock = NSLock()
    private let slapFilter = SlapImpulseFilter()
    private var pollTimer: DispatchSourceTimer?
    private var lidManager: IOHIDManager?
    private var lidDevice: IOHIDDevice?
    private var activeConfig = TaperConfig.LabConfig()
    private var onEvent: (@Sendable (SensorEvent) -> Void)?
    private var spuDevices: [IOHIDDevice] = []
    private var gyroHistory: [SlapGyroGate.Sample] = []   // accelQueue only
    private var lastImpactTime: TimeInterval = 0                 // accelQueue only
    private var latestAccelG: Double?
    private var peakImpulse: Double = 0
    private let accelQueue = DispatchQueue(label: "io.taper.lab.accel", qos: .utility)

    public init() {}

    /// Largest impulse (g above gravity) seen since the last call; for calibration (`taper-probe sensors --watch`).
    public func consumePeakImpulse() -> Double {
        lock.lock(); defer { lock.unlock() }
        let peak = peakImpulse
        peakImpulse = 0
        return peak
    }

    deinit {
        stopMonitoring()
    }

    public func probeHardwareSensors() -> HardwareSensorProbeResult {
        let accelFound = hasIOKitService(matchingClass: "AppleSPUHIDDevice")
        let lidAngle = readSingleLidAngle()
        let lidFound = lidAngle != nil || hasLidHIDDevice()

        var notes: [String] = []
        if accelFound {
            notes.append("AppleSPUHIDDevice detected (Apple Silicon IMU present; direct HID stream may require elevated privileges on some macOS builds).")
        } else {
            notes.append("AppleSPUHIDDevice not present on this Mac.")
        }
        if let deg = lidAngle {
            notes.append(String(format: "Lid angle sensor active (%.1f deg).", deg))
        } else if lidFound {
            notes.append("Lid angle HID device present but returned no live report.")
        } else {
            notes.append("Lid angle HID sensor not detected (desktop Mac or unsupported model).")
        }

        lock.lock()
        let latestG = latestAccelG
        lock.unlock()
        return HardwareSensorProbeResult(
            accelerometerSupported: accelFound,
            lidAngleSupported: lidFound,
            latestAccelG: latestG,
            latestLidAngleDeg: lidAngle,
            diagnostics: notes.joined(separator: " ")
        )
    }

    public func startMonitoring(config: TaperConfig.LabConfig, onEvent: @escaping @Sendable (SensorEvent) -> Void) {
        stopMonitoring()
        guard config.enabled else { return }

        lock.lock()
        self.activeConfig = config
        self.onEvent = onEvent
        lock.unlock()

        if config.hingeToWhisperEnabled {
            startLidPolling()
        }
        if config.slapToShushEnabled {
            startSlapSensors()
        }
    }

    public func stopMonitoring() {
        lock.lock()
        let timer = pollTimer
        pollTimer = nil
        let mgr = lidManager
        lidManager = nil
        lidDevice = nil
        onEvent = nil
        let devices = spuDevices
        spuDevices = []
        lock.unlock()

        for device in devices {
            IOHIDDeviceCancel(device) // cancel handler closes it and drops the callback's retain
        }
        timer?.cancel()
        if let mgr {
            IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        }
    }

    /// Evaluates a synthetic or hardware sensor event through the Lab filter and returns the resulting MixerAction.
    public func translateToDomainAction(event: SensorEvent, config: TaperConfig.LabConfig) -> MixerAction? {
        guard config.enabled else { return nil }
        switch event {
        case .slapImpulse(let gForce):
            guard config.slapToShushEnabled,
                  slapFilter.evaluate(
                      gMagnitude: gForce,
                      sensitivityG: max(config.slapSensitivityG, minSlapSensitivityG),
                      cooldownMs: config.slapCooldownMs
                  ) else { return nil }
            return .shushLoudestApp(reason: String(format: "Slap-to-Shush impulse (%.2fg)", gForce))

        case .lidAngle(let degrees):
            guard config.hingeToWhisperEnabled else { return nil }
            return .setHingeAngle(degrees: degrees)
        }
    }

    // MARK: - Accelerometer + gyroscope (AppleSPUHIDDevice, 800 Hz, no root needed)

    /// Streams the SPU accelerometer (usage 3) and gyroscope (usage 9) on one serial queue. Their drivers
    /// idle with ReportInterval 0, so they are woken first (verified on M4 MacBook Pro without privileges).
    /// Reports are 22 bytes: Int32 Q16.16 x/y/z at offsets 6/10/14.
    /// ponytail: 800 Hz costs a little battery, only while Slap-to-Shush is on.
    private func startSlapSensors() {
        for usage in [3, 9] {
            guard let service = spuService(usage: usage) else { continue }
            defer { IOObjectRelease(service) }
            setSPUDriver(of: service, streaming: true)
            guard let device = IOHIDDeviceCreate(kCFAllocatorDefault, service),
                  IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { continue }

            let context = Unmanaged.passRetained(self).toOpaque() // released by the cancel handler
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64) // freed by the cancel handler
            if usage == 3 {
                IOHIDDeviceRegisterInputReportCallback(device, buffer, 64, { context, _, _, _, _, report, length in
                    guard let context, length >= 18 else { return }
                    Unmanaged<MacHardwareSensorAdapter>.fromOpaque(context).takeUnretainedValue().handleAccelReport(report)
                }, context)
            } else {
                IOHIDDeviceRegisterInputReportCallback(device, buffer, 64, { context, _, _, _, _, report, length in
                    guard let context, length >= 18 else { return }
                    Unmanaged<MacHardwareSensorAdapter>.fromOpaque(context).takeUnretainedValue().handleGyroReport(report)
                }, context)
            }
            IOHIDDeviceSetDispatchQueue(device, accelQueue)
            IOHIDDeviceSetCancelHandler(device) { [weak self] in
                IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
                if let service = self?.spuService(usage: usage) {
                    self?.setSPUDriver(of: service, streaming: false) // back to idle: no battery cost when off
                    IOObjectRelease(service)
                }
                buffer.deallocate()
                Unmanaged<MacHardwareSensorAdapter>.fromOpaque(context).release()
            }
            IOHIDDeviceActivate(device)

            lock.lock()
            spuDevices.append(device)
            lock.unlock()
        }
    }

    private func axes(_ report: UnsafeMutablePointer<UInt8>) -> (Double, Double, Double) {
        let raw = UnsafeRawPointer(report)
        func axis(_ offset: Int) -> Double { Double(raw.loadUnaligned(fromByteOffset: offset, as: Int32.self)) / 65536.0 }
        return (axis(6), axis(10), axis(14))
    }

    // Both handlers run on accelQueue (serial), so gyroHistory/lastImpactTime need no lock.
    private func handleGyroReport(_ report: UnsafeMutablePointer<UInt8>) {
        let (x, y, _) = axes(report)
        gyroHistory.append(.init(t: ProcessInfo.processInfo.systemUptime, x: x, y: y))
        if gyroHistory.count > 96 { gyroHistory.removeFirst(gyroHistory.count - 80) } // ~100 ms at 800 Hz
    }

    private func handleAccelReport(_ report: UnsafeMutablePointer<UInt8>) {
        let (x, y, z) = axes(report)
        let g = (x * x + y * y + z * z).squareRoot()
        let impulse = impulseG(g)
        let now = ProcessInfo.processInfo.systemUptime

        lock.lock()
        latestAccelG = g
        peakImpulse = max(peakImpulse, impulse)
        let config = activeConfig
        lock.unlock()

        guard config.slapToShushEnabled,
              impulse >= max(config.slapSensitivityG, minSlapSensitivityG),
              now - lastImpactTime > 0.25 else { return } // one decision per slap, not per sample
        lastImpactTime = now
        // Wait for the gyro around the impact. No rotation → typing or a knock, not a slap.
        accelQueue.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            guard let self else { return }
            guard SlapGyroGate.isSlap(gyro: self.gyroHistory, impactTime: now) else { return }
            self.lock.lock()
            let callback = self.onEvent
            self.lock.unlock()
            callback?(.slapImpulse(gForce: g))
        }
    }

    private func spuService(usage: Int) -> io_service_t? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSPUHIDDevice"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            if intProperty(service, "PrimaryUsagePage") == 0xFF00, intProperty(service, "PrimaryUsage") == usage {
                return service
            }
            IOObjectRelease(service)
        }
        return nil
    }

    private func setSPUDriver(of service: io_service_t, streaming: Bool) {
        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(service, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            guard IOObjectConformsTo(entry, "AppleSPUHIDDriver") != 0 else { continue }
            let on = streaming ? 1 : 0
            IORegistryEntrySetCFProperty(entry, "SensorPropertyReportingState" as CFString, on as CFNumber)
            IORegistryEntrySetCFProperty(entry, "SensorPropertyPowerState" as CFString, on as CFNumber)
            if streaming {
                IORegistryEntrySetCFProperty(entry, "ReportInterval" as CFString, 1_250 as CFNumber) // µs → 800 Hz
            }
        }
    }

    private func intProperty(_ entry: io_registry_entry_t, _ key: String) -> Int? {
        (IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.intValue
    }

    // MARK: - Private IOKit Helpers

    private func hasIOKitService(matchingClass name: String) -> Bool {
        guard let matching = IOServiceMatching(name) else { return false }
        var iterator: io_iterator_t = 0
        let kr = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
        guard kr == KERN_SUCCESS else { return false }
        defer { IOObjectRelease(iterator) }
        let next = IOIteratorNext(iterator)
        if next != 0 {
            IOObjectRelease(next)
            return true
        }
        return false
    }

    private func hasLidHIDDevice() -> Bool {
        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let match: [String: Any] = [
            kIOHIDVendorIDKey as String: 0x05AC,
            kIOHIDProductIDKey as String: 0x8104
        ]
        IOHIDManagerSetDeviceMatching(mgr, match as CFDictionary)
        guard IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return false
        }
        defer { IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone)) }
        guard let set = IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice> else { return false }
        return !set.isEmpty
    }

    private func readSingleLidAngle() -> Double? {
        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let match: [String: Any] = [
            kIOHIDVendorIDKey as String: 0x05AC,
            kIOHIDProductIDKey as String: 0x8104,
            kIOHIDPrimaryUsagePageKey as String: 0x0020,
            kIOHIDPrimaryUsageKey as String: 0x008A
        ]
        IOHIDManagerSetDeviceMatching(mgr, match as CFDictionary)
        guard IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            return nil
        }
        defer { IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone)) }

        guard let devices = IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice>,
              let dev = devices.first else {
            return nil
        }
        var report = [UInt8](repeating: 0, count: 8)
        var length = report.count
        let res = IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, 1, &report, &length)
        guard res == kIOReturnSuccess, length >= 3 else { return nil }
        let rawAngle = UInt16(report[1]) | (UInt16(report[2]) << 8)
        return Double(rawAngle)
    }

    private func startLidPolling() {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + 0.25, repeating: 0.25)
        timer.setEventHandler { [weak self] in
            guard let self, let angle = self.readSingleLidAngle() else { return }
            self.lock.lock()
            let cb = self.onEvent
            self.lock.unlock()
            cb?(.lidAngle(degrees: angle))
        }
        lock.lock()
        pollTimer = timer
        lock.unlock()
        timer.resume()
    }
}
