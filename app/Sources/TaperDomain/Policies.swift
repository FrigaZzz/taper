import Foundation

public enum PerceptualGainCurve {
    /// Applies magnetic unity snapping near 100% and clamps within [0, maxGain].
    public static func snapVolume(_ raw: Float, maxGain: Float = 1.5, tolerance: Float = 0.03) -> Float {
        let clamped = min(max(raw, 0.0), maxGain)
        if abs(clamped - 1.0) <= tolerance {
            return 1.0
        }
        return clamped
    }

    /// Converts UI slider value (0.0 ... 1.5) into linear amplitude gain.
    /// Uses a smooth audio taper below 1.0 and linear boost above 1.0 (guarded by tanh soft-limiter in CTaperDSP).
    public static func linearGain(from sliderValue: Float, curve: String) -> Float {
        if sliderValue <= 0.001 { return 0.0 }
        if sliderValue > 1.0 { return sliderValue }
        if curve == "linear" { return sliderValue }
        return pow(sliderValue, 1.8)
    }
}

public enum UnityBypassPolicy {
    /// Zero-overhead invariant: tear down Core Audio process tap completely when the app
    /// needs no gain change, is not muted/ducked, and targets the system default output.
    public static func shouldBypass(
        bypassEnabled: Bool,
        volume: Float,
        effectiveMuted: Bool,
        duckMultiplier: Float,
        effectiveDeviceUID: String
    ) -> Bool {
        guard bypassEnabled else { return false }
        guard !effectiveMuted else { return false }
        guard abs(volume - 1.0) < 0.005 else { return false }
        guard abs(duckMultiplier - 1.0) < 0.005 else { return false }
        return effectiveDeviceUID == "default"
    }
}

public enum ForegroundVolumePolicy {
    /// Match a currently mixable app. A browser's audio may only list its helper PIDs,
    /// so use the parent bundle identity when the frontmost PID is not in a channel.
    public static func channel(in state: MixerState, bundleID: String?, pid: Int32) -> AppChannelState? {
        if let exact = state.channels.first(where: { $0.pids.contains(pid) }) { return exact }
        guard let bundleID, !bundleID.isEmpty else { return nil }
        let id = HelperBundleNormalizer.normalize(bundleID)
        return state.channels.first { $0.id == id }
    }
}

public enum AutoDuckingPolicy {
    public static func isVoiceTriggerActive(
        config: TaperConfig.DuckingConfig,
        groups: [AudioAppProcessGroup],
        simulatedVoiceCall: Bool
    ) -> Bool {
        guard config.enabled else { return false }
        if simulatedVoiceCall { return true }
        return groups.contains { g in
            let isConfiguredTrigger = config.triggers.contains(g.id)
            let triggerOnOutput = config.triggerOn == DuckingTriggerMode.micOrOutput
            return (config.detectActiveMicInput && g.isRunningInput && g.isUserFacingApp)
                || (isConfiguredTrigger && (g.isRunningInput || (triggerOnOutput && g.isRunningOutput)))
        }
    }

    public static func isAffected(bundleID: String, config: TaperConfig.DuckingConfig) -> Bool {
        config.affected.contains(bundleID)
    }
}

public enum HingeAttenuationPolicy {
    /// Maps MacBook lid angle into a smooth multiplier between [targetLevel, 1.0].
    public static func multiplier(
        angleDegrees: Double,
        startAngleDeg: Double,
        minAngleDeg: Double,
        targetLevel: Float
    ) -> Float {
        if angleDegrees >= startAngleDeg { return 1.0 }
        if angleDegrees <= minAngleDeg { return min(max(targetLevel, 0.0), 1.0) }
        let span = max(1.0, startAngleDeg - minAngleDeg)
        let t = Float((angleDegrees - minAngleDeg) / span)
        let floor = min(max(targetLevel, 0.0), 1.0)
        return floor + (1.0 - floor) * t
    }
}

public enum HelperBundleNormalizer {
    private static let helperSuffixes: [String] = [
        ".helper.renderer",
        ".helper.gpu",
        ".helper.plugin",
        ".helper.alerts",
        ".helper",
        ".Helper.Renderer",
        ".Helper.GPU",
        ".Helper.Plugin",
        ".Helper"
    ]

    public static func normalize(_ bundleID: String) -> String {
        for suffix in helperSuffixes where bundleID.hasSuffix(suffix) {
            return String(bundleID.dropLast(suffix.count))
        }
        return bundleID
    }
}

/// What a running tap has seen since it started.
public enum TapSignalStatus: String, Sendable, Equatable {
    case notRunning        // bypassed, idle, failed
    case warmingUp         // running, too little audio to judge yet
    case hasSignal         // at least one non-zero input sample since start
    case silentSinceStart  // only exact zeros for ≥ 1.5 s since start
}

/// Fail-open guard for the "System Audio Recording" permission.
///
/// With the permission missing, `AudioHardwareCreateProcessTap` still succeeds but streams
/// exact zeros, and `.mutedWhenTapped` silences the real app: the user loses its audio.
/// The permission is per-process, so ONE tap that ever carried signal proves it is granted;
/// after that, silence is just silence (a paused player). Until then, a tap that has been
/// silent since it started means: tear every tap down (audio returns natively), stop
/// re-tapping, and ask the user — until they press Retry.
public struct SilentTapGuard: Equatable, Sendable {
    public private(set) var permissionConfirmed = false
    public private(set) var suspendedBecauseOf: String?

    public init() {}

    public var isSuspended: Bool { suspendedBecauseOf != nil }

    /// `"granted"` | `"silent_tap_suspected"` | `"unverified"`
    public var permissionStatus: String {
        permissionConfirmed ? "granted" : (isSuspended ? "silent_tap_suspected" : "unverified")
    }

    /// Returns `true` exactly when taps must be torn down now.
    public mutating func evaluate(_ statuses: [String: TapSignalStatus]) -> Bool {
        if statuses.values.contains(.hasSignal) {
            permissionConfirmed = true
            suspendedBecauseOf = nil
        }
        guard !permissionConfirmed, !isSuspended,
              let culprit = statuses.filter({ $0.value == .silentSinceStart }).keys.sorted().first
        else { return false }
        suspendedBecauseOf = culprit
        return true
    }

    public mutating func retry() {
        suspendedBecauseOf = nil
    }
}

/// Values for `TaperConfig.DuckingConfig.triggerOn`.
public enum DuckingTriggerMode {
    public static let mic = "mic"
    public static let micOrOutput = "micOrOutput"
}
