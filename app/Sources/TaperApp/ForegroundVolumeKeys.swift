import AppKit
@preconcurrency import ApplicationServices
import CoreGraphics
import IOKit

/// An active session tap is needed to consume the modified media keys before macOS acts on them.
/// It listens only for system-defined events, and passes unrelated events through unchanged.
@MainActor
final class ForegroundVolumeKeys: ObservableObject {
    enum Status { case off, needsAccessibility, unavailable, active }

    @Published private(set) var status: Status = .off

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var permissionTimer: Timer?
    private var filter = VolumeKeyFilter()
    private let adjust: (Int32?, String?, Float) -> Void

    init(adjust: @escaping (Int32?, String?, Float) -> Void) {
        self.adjust = adjust
    }

    func setEnabled(_ enabled: Bool) {
        if enabled {
            guard permissionTimer == nil else { return }
            let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshTap() }
            }
            permissionTimer = timer
            RunLoop.main.add(timer, forMode: .common)
            refreshTap()
        } else {
            permissionTimer?.invalidate()
            permissionTimer = nil
            stopTap()
            updateStatus(.off)
        }
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refreshTap()
    }

    private func refreshTap() {
        guard permissionTimer != nil else { return }
        guard AXIsProcessTrusted() else {
            stopTap()
            updateStatus(.needsAccessibility)
            return
        }

        if let tap, CFMachPortIsValid(tap) {
            if !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
            updateStatus(CGEvent.tapIsEnabled(tap: tap) ? .active : .unavailable)
            return
        }

        stopTap()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(1) << NX_SYSDEFINED,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let monitor = Unmanaged<ForegroundVolumeKeys>.fromOpaque(context).takeUnretainedValue()
                let key = type.rawValue == NX_SYSDEFINED ? NSEvent(cgEvent: event).flatMap(VolumeKeyFilter.Key.init) : nil
                // The port is installed only on the main run loop.
                let consumed = MainActor.assumeIsolated { monitor.handle(type, key: key) }
                return consumed ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            updateStatus(.unavailable)
            return
        }
        self.tap = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        updateStatus(.active)
    }

    private func stopTap() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        source = nil
        filter = VolumeKeyFilter()
    }

    private func updateStatus(_ newStatus: Status) {
        if status != newStatus { status = newStatus }
    }

    private func handle(_ type: CGEventType, key: VolumeKeyFilter.Key?) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            filter = VolumeKeyFilter()
            // Retry off the event-tap callback; it must return before doing any UI or mixer work.
            DispatchQueue.main.async { [weak self] in self?.refreshTap() }
            return false
        }
        guard let key else { return false }

        switch filter.handle(key) {
        case .passThrough:
            return false
        case .consume:
            return true
        case .adjust(let delta):
            let app = NSWorkspace.shared.frontmostApplication
            let pid = app?.processIdentifier
            let bundleID = app?.bundleIdentifier
            DispatchQueue.main.async { [weak self] in
                guard let self, self.status == .active else { return }
                self.adjust(pid, bundleID, delta)
            }
            return true
        }
    }
}

struct VolumeKeyFilter {
    enum Result: Equatable { case passThrough, consume, adjust(Float) }

    struct Key: Sendable {
        let code: Int
        let isDown: Bool
        let isRepeat: Bool
        let controlOnly: Bool

        init?(_ event: NSEvent) {
            guard event.type == .systemDefined, event.subtype.rawValue == NX_SUBTYPE_AUX_CONTROL_BUTTONS else { return nil }
            // Auxiliary key events pack the key in the upper word and key state/repeat below it.
            code = (event.data1 >> 16) & 0xffff
            guard code == NX_KEYTYPE_SOUND_UP || code == NX_KEYTYPE_SOUND_DOWN else { return nil }
            let state = (event.data1 >> 8) & 0xff
            guard state == NX_KEYDOWN || state == NX_KEYUP else { return nil }
            isDown = state == NX_KEYDOWN
            isRepeat = event.data1 & 1 != 0
            controlOnly = event.modifierFlags.intersection([.control, .option, .command, .shift]) == .control
        }
    }

    private var claimedKeys: Set<Int> = []

    mutating func handle(_ key: Key) -> Result {
        guard key.isDown else { return claimedKeys.remove(key.code) != nil ? .consume : .passThrough }
        if !key.isRepeat {
            if key.controlOnly { claimedKeys.insert(key.code) } else { claimedKeys.remove(key.code) }
        }
        guard claimedKeys.contains(key.code) else { return .passThrough }
        // Keep a claimed press out of system volume until its key-up, even if Ctrl is released first.
        guard key.controlOnly else { return .consume }
        return .adjust(key.code == NX_KEYTYPE_SOUND_UP ? 0.05 : -0.05)
    }
}
