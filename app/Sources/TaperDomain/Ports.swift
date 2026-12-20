import Foundation

public struct TapUpdateSpec: Equatable, Sendable {
    public let bundleID: String
    public let processObjectIDs: [UInt32]
    public let linearGain: Float
    public let effectiveMuted: Bool
    public let duckMultiplier: Float
    public let deviceUID: String
    public let bypassAtUnity: Bool
    public let softLimitAboveUnity: Bool
    public let duckAttackMs: Int
    public let duckReleaseMs: Int

    public init(
        bundleID: String,
        processObjectIDs: [UInt32],
        linearGain: Float,
        effectiveMuted: Bool,
        duckMultiplier: Float,
        deviceUID: String,
        bypassAtUnity: Bool,
        softLimitAboveUnity: Bool,
        duckAttackMs: Int,
        duckReleaseMs: Int
    ) {
        self.bundleID = bundleID
        self.processObjectIDs = processObjectIDs
        self.linearGain = linearGain
        self.effectiveMuted = effectiveMuted
        self.duckMultiplier = duckMultiplier
        self.deviceUID = deviceUID
        self.bypassAtUnity = bypassAtUnity
        self.softLimitAboveUnity = softLimitAboveUnity
        self.duckAttackMs = duckAttackMs
        self.duckReleaseMs = duckReleaseMs
    }
}

public protocol ProcessDiscoveryPort: AnyObject, Sendable {
    func snapshotActiveApps(includeIdle: Bool) -> [AudioAppProcessGroup]
}

public protocol ProcessTapPort: AnyObject, Sendable {
    var bundleID: String { get }
    var lifecycleState: TapLifecycleState { get }
    func apply(_ spec: TapUpdateSpec)
    func rebuild(processObjectIDs: [UInt32])
    func consumePeakLevel() -> Float
    func consumeTelemetry() -> AudioTelemetrySnapshot
    /// Lock-cheap; safe to call from the main thread at meter rate.
    func signalStatus() -> TapSignalStatus
    func stopSync()
}

public protocol AudioHALPort: AnyObject, Sendable {
    func listOutputDevices() -> [AudioDevice]
    func defaultOutputDevice() -> AudioDevice?
    func makeTapChannel(bundleID: String) -> any ProcessTapPort
    func startObservingHardwareChanges(
        onProcessListChanged: @escaping @Sendable () -> Void,
        onDevicesChanged: @escaping @Sendable () -> Void
    )
    func stopObservingHardwareChanges()
}

public protocol ConfigStorePort: AnyObject, Sendable {
    var configPath: String { get }
    func loadOrCreateDefault() -> TaperConfig
    func save(_ config: TaperConfig)
    func startWatching(onChange: @escaping @Sendable (TaperConfig) -> Void)
    func stopWatching()
}

public protocol SensorPort: AnyObject, Sendable {
    func probeHardwareSensors() -> HardwareSensorProbeResult
    func startMonitoring(config: TaperConfig.LabConfig, onEvent: @escaping @Sendable (SensorEvent) -> Void)
    func stopMonitoring()
}

public protocol ClockPort: Sendable {
    func sleep(milliseconds: Int) async throws
}

public struct SystemClock: ClockPort {
    public init() {}
    public func sleep(milliseconds: Int) async throws {
        try await Task.sleep(nanoseconds: UInt64(max(0, milliseconds)) * 1_000_000)
    }
}
