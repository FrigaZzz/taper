import Foundation
import CoreAudio
import TaperDomain

public enum TaperAudioError: LocalizedError, Sendable {
    case osStatus(OSStatus, context: String)
    case deviceNotFound(String)
    case unsupportedOS

    public var errorDescription: String? {
        switch self {
        case .osStatus(let status, let context):
            return "\(context) failed with OSStatus \(status)"
        case .deviceNotFound(let uid):
            return "Audio output device not found: \(uid)"
        case .unsupportedOS:
            return "Core Audio Process Taps require macOS 14.2 or later."
        }
    }
}

public enum CoreAudioQuery {
    public static func getPropertyData<T>(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) throws -> T {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
        var size = UInt32(MemoryLayout<T>.size)
        let ptr = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { ptr.deallocate() }

        let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, ptr)
        guard status == noErr else {
            throw TaperAudioError.osStatus(status, context: "AudioObjectGetPropertyData(\(selector))")
        }
        return ptr.pointee
    }

    public static func getPropertyArray<T>(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) throws -> [T] {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
        var size: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(objectID, &address, 0, nil, &size)
        guard status == noErr else {
            throw TaperAudioError.osStatus(status, context: "AudioObjectGetPropertyDataSize(\(selector))")
        }
        let count = Int(size) / MemoryLayout<T>.stride
        guard count > 0 else { return [] }

        let buffer = UnsafeMutableBufferPointer<T>.allocate(capacity: count)
        defer { buffer.deallocate() }
        status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, buffer.baseAddress!)
        guard status == noErr else {
            throw TaperAudioError.osStatus(status, context: "AudioObjectGetPropertyData[Array](\(selector))")
        }
        return Array(buffer)
    }

    public static func getStringProperty(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
        var cfStr: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &cfStr)
        guard status == noErr, let value = cfStr?.takeRetainedValue() else {
            return nil
        }
        return value as String
    }

    public static func defaultOutputDeviceID() throws -> AudioObjectID {
        try getPropertyData(
            objectID: AudioObjectID(kAudioObjectSystemObject),
            selector: kAudioHardwarePropertyDefaultOutputDevice
        )
    }

    public static func deviceUID(for deviceID: AudioObjectID) -> String? {
        getStringProperty(objectID: deviceID, selector: kAudioDevicePropertyDeviceUID)
    }

    public static func nominalSampleRate(for deviceID: AudioObjectID) -> Double {
        let rate: Float64? = try? getPropertyData(
            objectID: deviceID,
            selector: kAudioDevicePropertyNominalSampleRate
        )
        return rate ?? 48000.0
    }

    public static func hasOutputStreams(deviceID: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size)
        return status == noErr && size > 0
    }
}

/// Core Audio HAL adapter implementing `AudioHALPort` with event-driven property listeners.
@available(macOS 14.2, *)
public final class CoreAudioHALAdapter: AudioHALPort, @unchecked Sendable {
    private let listenerQueue = DispatchQueue(label: "io.taper.hal-listeners", qos: .utility)
    private let lock = NSLock()
    private var processListBlock: AudioObjectPropertyListenerBlock?
    private var devicesBlock: AudioObjectPropertyListenerBlock?
    private var defaultDeviceBlock: AudioObjectPropertyListenerBlock?
    // Per-process IsRunningOutput/IsRunningInput listeners: an app resuming playback does
    // not change the process LIST, so without these we only notice it on the fallback poll.
    // Only touched on `listenerQueue` (serial).
    private var processRunBlock: AudioObjectPropertyListenerBlock?
    private var watchedProcesses: Set<AudioObjectID> = []
    private static let runSelectors = [kAudioProcessPropertyIsRunningOutput, kAudioProcessPropertyIsRunningInput]

    private let queueKey = DispatchSpecificKey<Void>()

    public init() {
        listenerQueue.setSpecific(key: queueKey, value: ())
    }

    deinit {
        stopObservingHardwareChanges()
    }

    public func listOutputDevices() -> [AudioDevice] {
        guard let allIDs: [AudioObjectID] = try? CoreAudioQuery.getPropertyArray(
            objectID: AudioObjectID(kAudioObjectSystemObject),
            selector: kAudioHardwarePropertyDevices
        ) else { return [] }

        let defaultID = (try? CoreAudioQuery.defaultOutputDeviceID()) ?? kAudioObjectUnknown

        return allIDs.compactMap { devID in
            guard CoreAudioQuery.hasOutputStreams(deviceID: devID),
                  let uid = CoreAudioQuery.deviceUID(for: devID),
                  let name = CoreAudioQuery.getStringProperty(objectID: devID, selector: kAudioObjectPropertyName)
            else { return nil }

            // Never expose Taper's private aggregate devices
            if uid.hasPrefix("io.taper.aggregate.") { return nil }

            return AudioDevice(
                id: uid,
                objectID: devID,
                name: name,
                isDefault: devID == defaultID,
                sampleRate: CoreAudioQuery.nominalSampleRate(for: devID)
            )
        }
    }

    public func defaultOutputDevice() -> AudioDevice? {
        listOutputDevices().first(where: \.isDefault)
    }

    public func makeTapChannel(bundleID: String) -> any ProcessTapPort {
        ProcessTapChannel(bundleID: bundleID)
    }

    public func startObservingHardwareChanges(
        onProcessListChanged: @escaping @Sendable () -> Void,
        onDevicesChanged: @escaping @Sendable () -> Void
    ) {
        stopObservingHardwareChanges()

        let sysObj = AudioObjectID(kAudioObjectSystemObject)

        let pBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.syncProcessRunListeners() // already on listenerQueue
            onProcessListChanged()
        }
        let dBlock: AudioObjectPropertyListenerBlock = { _, _ in
            onDevicesChanged()
        }
        let defBlock: AudioObjectPropertyListenerBlock = { _, _ in
            onDevicesChanged()
        }

        var procAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var devAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var defAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        AudioObjectAddPropertyListenerBlock(sysObj, &procAddr, listenerQueue, pBlock)
        AudioObjectAddPropertyListenerBlock(sysObj, &devAddr, listenerQueue, dBlock)
        AudioObjectAddPropertyListenerBlock(sysObj, &defAddr, listenerQueue, defBlock)

        lock.lock()
        processListBlock = pBlock
        devicesBlock = dBlock
        defaultDeviceBlock = defBlock
        lock.unlock()

        listenerQueue.async { [weak self] in
            self?.processRunBlock = { _, _ in onProcessListChanged() }
            self?.syncProcessRunListeners()
        }
    }

    private func syncProcessRunListeners() {
        dispatchPrecondition(condition: .onQueue(listenerQueue))
        guard let runBlock = processRunBlock else { return }
        let current = Set((try? CoreAudioQuery.getPropertyArray(
            objectID: AudioObjectID(kAudioObjectSystemObject),
            selector: kAudioHardwarePropertyProcessObjectList
        ) as [AudioObjectID]) ?? [])
        for obj in current.subtracting(watchedProcesses) {
            for sel in Self.runSelectors {
                var addr = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
                AudioObjectAddPropertyListenerBlock(obj, &addr, listenerQueue, runBlock)
            }
        }
        for obj in watchedProcesses.subtracting(current) {
            removeRunListeners(obj, runBlock) // object may already be gone; errors are harmless
        }
        watchedProcesses = current
    }

    private func removeRunListeners(_ obj: AudioObjectID, _ block: @escaping AudioObjectPropertyListenerBlock) {
        for sel in Self.runSelectors {
            var addr = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            AudioObjectRemovePropertyListenerBlock(obj, &addr, listenerQueue, block)
        }
    }

    public func stopObservingHardwareChanges() {
        // Synchronous so no listener outlives the adapter (deinit calls this).
        let removeRunListenersNow = {
            if let runBlock = self.processRunBlock {
                for obj in self.watchedProcesses { self.removeRunListeners(obj, runBlock) }
            }
            self.watchedProcesses = []
            self.processRunBlock = nil
        }
        // deinit can run on listenerQueue (last ref dropped inside a listener): don't self-sync.
        if DispatchQueue.getSpecific(key: queueKey) != nil { removeRunListenersNow() } else { listenerQueue.sync(execute: removeRunListenersNow) }
        lock.lock()
        let pBlock = processListBlock
        let dBlock = devicesBlock
        let defBlock = defaultDeviceBlock
        processListBlock = nil
        devicesBlock = nil
        defaultDeviceBlock = nil
        lock.unlock()

        let sysObj = AudioObjectID(kAudioObjectSystemObject)
        if let pBlock {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyProcessObjectList,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(sysObj, &addr, listenerQueue, pBlock)
        }
        if let dBlock {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDevices,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(sysObj, &addr, listenerQueue, dBlock)
        }
        if let defBlock {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(sysObj, &addr, listenerQueue, defBlock)
        }
    }
}
