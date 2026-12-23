import Foundation

/// Pure, deterministic, hardware-free unidirectional reducer for Taper.
public enum MixerReducer {
    public struct Effect: Equatable, Sendable {
        public let shouldPersistConfig: Bool
        public let shouldSyncTaps: Bool
        public let shouldScheduleBluetoothRebuild: Bool

        public init(
            shouldPersistConfig: Bool = false,
            shouldSyncTaps: Bool = false,
            shouldScheduleBluetoothRebuild: Bool = false
        ) {
            self.shouldPersistConfig = shouldPersistConfig
            self.shouldSyncTaps = shouldSyncTaps
            self.shouldScheduleBluetoothRebuild = shouldScheduleBluetoothRebuild
        }
    }

    @discardableResult
    public static func reduce(state: inout MixerState, action: MixerAction) -> Effect {
        switch action {
        case .updateActiveApps(let groups):
            state.activeGroups = groups
            recomputeChannels(state: &state)
            return Effect(shouldSyncTaps: true)

        case .updateOutputDevices(let devices):
            let prevDefault = state.outputDevices.first(where: { $0.isDefault })?.id
            let nextDefault = devices.first(where: { $0.isDefault })?.id
            state.outputDevices = devices
            recomputeChannels(state: &state)
            let defaultChanged = (prevDefault != nil && prevDefault != nextDefault)
            return Effect(shouldSyncTaps: true, shouldScheduleBluetoothRebuild: defaultChanged)

        case .applyExternalConfig(let config):
            state.config = config
            recomputeChannels(state: &state)
            return Effect(shouldSyncTaps: true)

        case .setVolume(let bundleID, let rawVolume):
            let snapped = PerceptualGainCurve.snapVolume(
                rawVolume,
                maxGain: state.config.audio.maxGain,
                tolerance: state.config.audio.unitySnapTolerance
            )
            return applyVolume(snapped, to: bundleID, state: &state)

        case .adjustVolume(let bundleID, let delta):
            guard delta != 0 else { return Effect() }
            let rule = state.config.apps[bundleID] ?? TaperConfig.AppMixRule()
            let audio = state.config.audio
            let next = min(max(rule.volume + delta, 0), audio.maxGain)
            // Keep the detent, but never let it eat a key step out of 100% or past a bound.
            let snapped = PerceptualGainCurve.snapVolume(next, maxGain: audio.maxGain, tolerance: audio.unitySnapTolerance)
            let advances = delta > 0 ? snapped > rule.volume : snapped < rule.volume
            let volume = advances && snapped <= audio.maxGain ? snapped : next
            guard volume != rule.volume || (rule.muted && volume > 0) else { return Effect() }
            return applyVolume(volume, to: bundleID, state: &state)

        case .setMuted(let bundleID, let muted):
            var rule = state.config.apps[bundleID] ?? TaperConfig.AppMixRule()
            rule.muted = muted
            state.config.apps[bundleID] = rule
            recomputeChannels(state: &state)
            return Effect(shouldPersistConfig: true, shouldSyncTaps: true)

        case .toggleMute(let bundleID):
            let current = state.config.apps[bundleID]?.muted ?? false
            return reduce(state: &state, action: .setMuted(bundleID: bundleID, muted: !current))

        case .setSolo(let bundleID):
            state.soloBundleID = bundleID
            recomputeChannels(state: &state)
            return Effect(shouldSyncTaps: true)

        case .toggleSolo(let bundleID):
            state.soloBundleID = (state.soloBundleID == bundleID) ? nil : bundleID
            recomputeChannels(state: &state)
            return Effect(shouldSyncTaps: true)

        case .setOutputDevice(let bundleID, let deviceUID):
            var rule = state.config.apps[bundleID] ?? TaperConfig.AppMixRule()
            rule.deviceUID = deviceUID
            state.config.apps[bundleID] = rule
            recomputeChannels(state: &state)
            return Effect(shouldPersistConfig: true, shouldSyncTaps: true)

        case .setDuckingEnabled(let enabled):
            state.config.ducking.enabled = enabled
            recomputeChannels(state: &state)
            return Effect(shouldPersistConfig: true, shouldSyncTaps: true)

        case .setDuckingTriggerOn(let mode):
            state.config.ducking.triggerOn = mode
            recomputeChannels(state: &state)
            return Effect(shouldPersistConfig: true, shouldSyncTaps: true)

        case .setBypassAtUnity(let enabled):
            state.config.audio.bypassAtUnity = enabled
            recomputeChannels(state: &state)
            return Effect(shouldPersistConfig: true, shouldSyncTaps: true)

        case .setSurface(let surface):
            state.config.ui.surface = surface
            return Effect(shouldPersistConfig: true)

        case .setAppearance(let appearance):
            state.config.ui.appearance = appearance
            return Effect(shouldPersistConfig: true)

        case .setLabEnabled(let enabled):
            state.config.lab.enabled = enabled
            if !enabled {
                state.hingeMultiplier = 1.0
                recomputeChannels(state: &state)
                return Effect(shouldPersistConfig: true, shouldSyncTaps: true)
            }
            return Effect(shouldPersistConfig: true)

        case .setSlapToShushEnabled(let enabled):
            state.config.lab.slapToShushEnabled = enabled
            return Effect(shouldPersistConfig: true)

        case .setSlapSensitivity(let g):
            state.config.lab.slapSensitivityG = min(max(g, 0.05), 3.0)
            return Effect(shouldPersistConfig: true)

        case .setOpenMixerHotkey(let enabled):
            state.config.ui.openMixerHotkey = enabled
            return Effect(shouldPersistConfig: true)

        case .setForegroundVolumeKeys(let enabled):
            state.config.ui.foregroundVolumeKeys = enabled
            return Effect(shouldPersistConfig: true)

        case .setHolidayTheme(let theme):
            state.config.lab.holidayTheme = theme
            return Effect(shouldPersistConfig: true)

        case .setHingeToWhisperEnabled(let enabled):
            state.config.lab.hingeToWhisperEnabled = enabled
            if !enabled {
                state.hingeMultiplier = 1.0
                recomputeChannels(state: &state)
                return Effect(shouldPersistConfig: true, shouldSyncTaps: true)
            }
            return Effect(shouldPersistConfig: true)

        case .setSimulatedVoiceCall(let active):
            state.simulatedVoiceCallActive = active
            recomputeChannels(state: &state)
            return Effect(shouldSyncTaps: true)

        case .shushLoudestApp(let reason):
            guard let loudest = loudestChannel(state, includeMuted: false) else { return Effect() }
            var rule = state.config.apps[loudest.id] ?? TaperConfig.AppMixRule()
            rule.muted = true
            state.config.apps[loudest.id] = rule
            state.eardrumsSavedCount += 1
            state.lastShushNotice = ShushNotice(
                bundleID: loudest.id,
                displayName: loudest.displayName,
                reason: reason,
                holidayMode: state.config.lab.holidayTheme != "none",
                sequence: (state.lastShushNotice?.sequence ?? 0) + 1
            )
            recomputeChannels(state: &state)
            return Effect(shouldPersistConfig: true, shouldSyncTaps: true)

        case .setHingeAngle(let degrees):
            guard state.config.lab.enabled && state.config.lab.hingeToWhisperEnabled else {
                return Effect()
            }
            state.hingeMultiplier = HingeAttenuationPolicy.multiplier(
                angleDegrees: degrees,
                startAngleDeg: state.config.lab.hingeStartAngleDeg,
                minAngleDeg: state.config.lab.hingeMinAngleDeg,
                targetLevel: state.config.lab.hingeTargetLevel
            )
            recomputeChannels(state: &state)
            return Effect(shouldSyncTaps: true)

        case .updatePeakLevels(let peaks, let silentSuspected):
            for idx in state.channels.indices {
                let id = state.channels[idx].id
                state.channels[idx].peakLevel = peaks[id] ?? 0.0
                if silentSuspected == id {
                    state.channels[idx].tapState = .silentTapSuspected
                }
            }
            state.silentTapAlertBundleID = silentSuspected
            return Effect()

        case .resetApp(let bundleID):
            state.config.apps[bundleID] = TaperConfig.AppMixRule()
            if state.soloBundleID == bundleID {
                state.soloBundleID = nil
            }
            recomputeChannels(state: &state)
            return Effect(shouldPersistConfig: true, shouldSyncTaps: true)
        }
    }

    private static func applyVolume(_ volume: Float, to bundleID: String, state: inout MixerState) -> Effect {
        var rule = state.config.apps[bundleID] ?? TaperConfig.AppMixRule()
        rule.volume = volume
        if volume > 0 { rule.muted = false }
        state.config.apps[bundleID] = rule
        recomputeChannels(state: &state)
        return Effect(shouldPersistConfig: true, shouldSyncTaps: true)
    }

    public static func recomputeChannels(state: inout MixerState) {
        let duckingActive = AutoDuckingPolicy.isVoiceTriggerActive(
            config: state.config.ducking,
            groups: state.activeGroups,
            simulatedVoiceCall: state.simulatedVoiceCallActive
        )
        state.isDuckingActive = duckingActive

        let availableDeviceUIDs = Set(state.outputDevices.map(\.id))
        let existingPeaks = Dictionary(uniqueKeysWithValues: state.channels.map { ($0.id, $0.peakLevel) })

        // Rows only for apps producing sound: input-only processes have nothing to mix
        // (they still count for ducking via activeGroups above).
        let sortedGroups = state.activeGroups.filter(\.isRunningOutput).sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }

        // Solo only bites while the soloed app is actually present: if it pauses and drops off
        // the list, everyone else must not stay muted with no row left to un-solo.
        let soloActive = state.soloBundleID.map { id in state.activeGroups.contains { $0.id == id } } ?? false

        state.channels = sortedGroups.map { group in
            let rule = state.config.apps[group.id] ?? TaperConfig.AppMixRule()
            let isSoloed = (state.soloBundleID == group.id)
            let mutedBySolo = soloActive && !isSoloed
            let effectiveMuted = rule.muted || mutedBySolo

            // The app carrying the call (e.g. Meet in Chrome) must never duck itself.
            let affectedByDuck = duckingActive && !group.isRunningInput
                && AutoDuckingPolicy.isAffected(bundleID: group.id, config: state.config.ducking)
            let baseDuckMult: Float = affectedByDuck ? state.config.ducking.targetLevel : 1.0
            let effectiveDuckMult = min(baseDuckMult, state.hingeMultiplier)

            let effectiveDeviceUID: String
            if rule.deviceUID == "default" || availableDeviceUIDs.isEmpty || availableDeviceUIDs.contains(rule.deviceUID) {
                effectiveDeviceUID = rule.deviceUID
            } else {
                // Disconnected saved output device gracefully falls back to system default
                effectiveDeviceUID = "default"
            }

            let bypassed = UnityBypassPolicy.shouldBypass(
                bypassEnabled: state.config.audio.bypassAtUnity,
                volume: rule.volume,
                effectiveMuted: effectiveMuted,
                duckMultiplier: effectiveDuckMult,
                effectiveDeviceUID: effectiveDeviceUID
            )

            let linearGain = PerceptualGainCurve.linearGain(from: rule.volume, curve: state.config.audio.curve)
            let tapState: TapLifecycleState = bypassed ? .bypassed : .active

            return AppChannelState(
                id: group.id,
                displayName: group.displayName,
                pids: group.pids,
                processObjectIDs: group.processObjectIDs,
                volume: rule.volume,
                linearGain: linearGain,
                muted: rule.muted,
                effectiveMuted: effectiveMuted,
                isSoloed: isSoloed,
                isDucked: affectedByDuck || state.hingeMultiplier < 0.99,
                duckMultiplier: effectiveDuckMult,
                isBypassed: bypassed,
                deviceUID: rule.deviceUID,
                effectiveDeviceUID: effectiveDeviceUID,
                peakLevel: existingPeaks[group.id] ?? 0.0,
                isVoiceActive: group.isRunningInput,
                tapState: tapState
            )
        }
    }

    /// Loudest app by live peak, falling back to half its slider so silent-but-loud apps still rank.
    private static func loudestChannel(_ state: MixerState, includeMuted: Bool) -> AppChannelState? {
        state.channels
            .filter { includeMuted ? !($0.effectiveMuted && !$0.muted) : (!$0.muted && !$0.effectiveMuted) }
            .max { max($0.peakLevel, $0.volume * 0.5) < max($1.peakLevel, $1.volume * 0.5) }
    }
}
