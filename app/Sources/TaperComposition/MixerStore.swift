import Foundation
import Combine
import TaperDomain
import TaperHAL
import TaperPersistence
import TaperLab

/// Composition-root store binding `MixerReducer` to `AudioHALPort`, `ProcessDiscoveryPort`,
/// `ConfigStorePort`, `SensorPort`, and `ClockPort`.
@MainActor
@available(macOS 14.2, *)
public final class MixerStore: ObservableObject {
    @Published public private(set) var state: MixerState

    private let hal: any AudioHALPort
    private let discovery: any ProcessDiscoveryPort
    private let configStore: any ConfigStorePort
    private let sensorAdapter: MacHardwareSensorAdapter
    private let clock: any ClockPort

    private var tapChannels: [String: any ProcessTapPort] = [:]
    private var meterTimer: Timer?
    private var fallbackPollTimer: Timer?
    private var debounceRebuildTask: Task<Void, Never>?
    private var pendingSave: Task<Void, Never>?
    private var isStarted = false
    private var silentGuard = SilentTapGuard()
    // While suspended, re-check on our own: when the set of playing apps changes (music started),
    // or on a backoff timer (permission granted with the same app still playing).
    // ponytail: each re-check with the permission still missing mutes the app ~1.5 s, hence the
    // 10 s → 5 min backoff; replace with a TCC preflight if Apple ever ships a public one.
    private var suspendedAppIDs: Set<String> = []
    private var nextAutoRetry = Date.distantFuture
    private var autoRetryCount = 0

    /// `"granted"` | `"silent_tap_suspected"` | `"unverified"` (see `SilentTapGuard`).
    public var audioCapturePermissionStatus: String { silentGuard.permissionStatus }

    public var configPath: String { configStore.configPath }

    public init(
        hal: any AudioHALPort = CoreAudioHALAdapter(),
        discovery: any ProcessDiscoveryPort = CoreAudioProcessDiscovery(),
        configStore: any ConfigStorePort = FileConfigStore(),
        sensorAdapter: MacHardwareSensorAdapter = MacHardwareSensorAdapter(),
        clock: any ClockPort = SystemClock()
    ) {
        self.hal = hal
        self.discovery = discovery
        self.configStore = configStore
        self.sensorAdapter = sensorAdapter
        self.clock = clock
        let loaded = configStore.loadOrCreateDefault()
        self.state = MixerState(config: loaded)
    }

    public func start() {
        guard !isStarted else { return }
        isStarted = true

        refreshDevices()
        refreshApps()

        hal.startObservingHardwareChanges(
            onProcessListChanged: { [weak self] in
                Task { @MainActor in self?.refreshApps() }
            },
            onDevicesChanged: { [weak self] in
                Task { @MainActor in self?.refreshDevices() }
            }
        )

        configStore.startWatching { [weak self] updated in
            Task { @MainActor in
                self?.send(.applyExternalConfig(updated))
            }
        }

        syncSensorMonitoring()

        // Safety-net poll only: per-process IsRunning listeners in TaperHAL drive discovery.
        fallbackPollTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshApps() }
        }

        // 25 Hz lock-free VU meter polling
        meterTimer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollMeters() }
        }
    }

    public func stop() {
        guard isStarted else { return }
        isStarted = false
        fallbackPollTimer?.invalidate()
        meterTimer?.invalidate()
        debounceRebuildTask?.cancel()
        flushPendingSave()
        hal.stopObservingHardwareChanges()
        configStore.stopWatching()
        sensorAdapter.stopMonitoring()
        for (_, tap) in tapChannels {
            tap.stopSync()
        }
        tapChannels.removeAll()
    }

    public func refreshDevices() {
        send(.updateOutputDevices(hal.listOutputDevices()))
    }

    public func refreshApps() {
        let groups = discovery.snapshotActiveApps(includeIdle: false)
        send(.updateActiveApps(groups))
    }

    public func send(_ action: MixerAction) {
        let prevLab = state.config.lab
        let effect = MixerReducer.reduce(state: &state, action: action)

        if effect.shouldPersistConfig {
            schedulePersist()
        }
        if effect.shouldSyncTaps {
            syncTaps()
        }
        if effect.shouldScheduleBluetoothRebuild {
            scheduleDebouncedRebuild()
        }
        if state.config.lab != prevLab {
            syncSensorMonitoring()
        }
    }

    public func probeHardwareSensors() -> HardwareSensorProbeResult {
        sensorAdapter.probeHardwareSensors()
    }

    /// Used by `taper-mcp` for deterministic autonomous sensor verification.
    @discardableResult
    public func injectSensorEvent(_ event: SensorEvent, forceEnableLab: Bool = false) -> MixerAction? {
        var effectiveLab = state.config.lab
        if forceEnableLab {
            effectiveLab.enabled = true
            effectiveLab.slapToShushEnabled = true
            effectiveLab.hingeToWhisperEnabled = true
        }
        guard let action = sensorAdapter.translateToDomainAction(event: event, config: effectiveLab) else {
            return nil
        }
        if forceEnableLab && !state.config.lab.enabled {
            state.config.lab.enabled = true
            state.config.lab.hingeToWhisperEnabled = true
            state.config.lab.slapToShushEnabled = true
        }
        send(action)
        return action
    }

    /// Samples real-time CTaperDSP telemetry over `windowMs` for autonomous `taper-mcp` verification.
    public func sampleTelemetry(forBundleID bundleID: String, windowMs: Int = 350) async -> AudioTelemetrySnapshot {
        guard let tap = tapChannels[bundleID] else {
            let isKnownBypass = state.channels.first(where: { $0.id == bundleID })?.isBypassed ?? true
            return AudioTelemetrySnapshot(
                bundleID: bundleID,
                tapLifecycleState: isKnownBypass ? .bypassed : .idle,
                isBypassed: isKnownBypass
            )
        }
        // Clear previous window peaks/clips, wait for fresh audio blocks, then consume
        _ = tap.consumeTelemetry()
        try? await clock.sleep(milliseconds: max(50, windowMs))
        return tap.consumeTelemetry()
    }

    /// User pressed Retry after granting the permission: try tapping again.
    public func retryTaps() {
        silentGuard.retry()
        syncTaps()
        send(.updatePeakLevels([:], silentSuspected: nil))
    }

    // MARK: - Private

    /// Coalesce disk writes: a slider drag emits ~60 actions/s; write once it settles.
    private func schedulePersist() {
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await self?.clock.sleep(milliseconds: 300)
            guard !Task.isCancelled, let self else { return }
            self.pendingSave = nil
            self.configStore.save(self.state.config)
        }
    }

    private func flushPendingSave() {
        guard pendingSave != nil else { return }
        pendingSave?.cancel()
        pendingSave = nil
        configStore.save(state.config)
    }

    private func syncTaps() {
        // Permission looks missing: keep every app on its native path (audible) until Retry.
        if silentGuard.isSuspended {
            for (_, tap) in tapChannels { tap.stopSync() }
            tapChannels.removeAll()
            return
        }

        let activeIDs = Set(state.channels.map(\.id))

        // Teardown taps for stopped apps
        for (bid, tap) in tapChannels where !activeIDs.contains(bid) {
            tap.stopSync()
            tapChannels.removeValue(forKey: bid)
        }

        for ch in state.channels {
            let tap = tapChannels[ch.id] ?? {
                let created = hal.makeTapChannel(bundleID: ch.id)
                tapChannels[ch.id] = created
                return created
            }()

            let spec = TapUpdateSpec(
                bundleID: ch.id,
                processObjectIDs: ch.processObjectIDs,
                linearGain: ch.linearGain,
                effectiveMuted: ch.effectiveMuted,
                duckMultiplier: ch.duckMultiplier,
                deviceUID: ch.effectiveDeviceUID,
                bypassAtUnity: state.config.audio.bypassAtUnity,
                softLimitAboveUnity: state.config.audio.softLimitAboveUnity,
                duckAttackMs: state.config.ducking.attackMs,
                duckReleaseMs: state.config.ducking.releaseMs
            )
            tap.apply(spec)
        }
    }

    func pollMeters() { // internal for tests
        var peaks: [String: Float] = [:]
        var statuses: [String: TapSignalStatus] = [:]

        for ch in state.channels {
            if let tap = tapChannels[ch.id] {
                peaks[ch.id] = tap.consumePeakLevel()
                statuses[ch.id] = tap.signalStatus()
            }
        }
        let activeIDs = Set(state.channels.map(\.id))
        if silentGuard.evaluate(statuses) {
            suspendedAppIDs = activeIDs
            nextAutoRetry = Date().addingTimeInterval(min(300, 10 * pow(2, Double(autoRetryCount))))
            autoRetryCount += 1
            syncTaps() // fail open: tear everything down so the apps are audible again
        } else if silentGuard.isSuspended, activeIDs != suspendedAppIDs || Date() >= nextAutoRetry {
            retryTaps()
            return
        }
        if peaks.isEmpty && state.silentTapAlertBundleID == silentGuard.suspendedBecauseOf
            && state.channels.allSatisfy({ $0.peakLevel == 0 }) {
            return // nothing changed: don't republish state 25×/s while idle
        }
        send(.updatePeakLevels(peaks, silentSuspected: silentGuard.suspendedBecauseOf))
    }

    private func scheduleDebouncedRebuild() {
        debounceRebuildTask?.cancel()
        let delayMs = max(200, state.config.audio.bluetoothDebounceMs)
        debounceRebuildTask = Task { [weak self] in
            guard let self else { return }
            try? await self.clock.sleep(milliseconds: delayMs)
            guard !Task.isCancelled else { return }
            for ch in self.state.channels {
                self.tapChannels[ch.id]?.rebuild(processObjectIDs: ch.processObjectIDs)
            }
        }
    }

    private func syncSensorMonitoring() {
        guard isStarted else { return }
        if state.config.lab.enabled {
            let labCfg = state.config.lab
            sensorAdapter.startMonitoring(config: labCfg) { [weak self] event in
                Task { @MainActor in
                    guard let self else { return }
                    if let action = self.sensorAdapter.translateToDomainAction(event: event, config: self.state.config.lab) {
                        self.send(action)
                    }
                }
            }
        } else {
            sensorAdapter.stopMonitoring()
        }
    }
}
