import Foundation

public struct TaperConfig: Codable, Equatable, Sendable {
    public var version: Int = 1
    public var ui: UIConfig = UIConfig()
    public var audio: AudioConfig = AudioConfig()
    public var ducking: DuckingConfig = DuckingConfig()
    public var lab: LabConfig = LabConfig()
    public var apps: [String: AppMixRule] = [:]

    public struct UIConfig: Codable, Equatable, Sendable {
        public var surface: String = "auto"            // "auto" | "glass" | "matte" | "oled"
        public var appearance: String = "auto"         // "auto" | "light" | "dark"
        public var accent: String = "system"
        public var showMeters: Bool = true
        public var compactMode: Bool = false
        public var pinnablePanel: Bool = true
        public var panelOpacity: Double = 1.0
        /// ⌥⌘V opens the mixer from anywhere (Carbon hot key: no permission needed).
        public var openMixerHotkey: Bool = true
        /// Control + Volume Up/Down adjusts the frontmost app (requires Accessibility).
        public var foregroundVolumeKeys: Bool = false

        public init() {}
    }

    public struct AudioConfig: Codable, Equatable, Sendable {
        public var maxGain: Float = 1.5
        public var unitySnapTolerance: Float = 0.03
        public var curve: String = "logarithmic"       // "logarithmic" | "linear"
        public var softLimitAboveUnity: Bool = true
        public var bypassAtUnity: Bool = true
        public var bluetoothDebounceMs: Int = 2500

        public init() {}
    }

    public struct DuckingConfig: Codable, Equatable, Sendable {
        public var enabled: Bool = true
        public var targetLevel: Float = 0.25
        public var attackMs: Int = 150
        public var releaseMs: Int = 600
        public var detectActiveMicInput: Bool = true
        /// When an app in `triggers` ducks media: `"mic"` (only while it uses the microphone,
        /// i.e. you are actually in a call) or `"micOrOutput"` (also whenever it plays any
        /// sound: notifications, streams). Unknown values behave like `"mic"`.
        public var triggerOn: String = DuckingTriggerMode.mic
        public var triggers: [String] = [
            "com.hnc.Discord",
            "us.zoom.xos",
            "com.microsoft.teams2",
            "com.apple.FaceTime"
        ]
        public var affected: [String] = [
            "com.spotify.client",
            "com.apple.Music",
            "com.google.Chrome",
            "company.thebrowser.Browser"
        ]

        public init() {}
    }

    public struct LabConfig: Codable, Equatable, Sendable {
        public var enabled: Bool = false
        public var slapToShushEnabled: Bool = false
        public var slapSensitivityG: Double = 0.06 // gentle palm slaps measured 0.06–0.23 g; typing ≤ 0.03 g
        public var slapCooldownMs: Int = 1200
        public var holidayTheme: String = "snow-globe" // "snow-globe" | "snowman" | "avalanche" | "none"
        public var hingeToWhisperEnabled: Bool = false
        public var hingeStartAngleDeg: Double = 85.0
        public var hingeMinAngleDeg: Double = 45.0
        public var hingeTargetLevel: Float = 0.15

        public init() {}
    }

    public struct AppMixRule: Codable, Equatable, Sendable {
        public var volume: Float = 1.0
        public var muted: Bool = false
        public var deviceUID: String = "default"

        public init(volume: Float = 1.0, muted: Bool = false, deviceUID: String = "default") {
            self.volume = volume
            self.muted = muted
            self.deviceUID = deviceUID
        }

        // Per-app entries have no default entry to merge onto (see TaperConfig.decode),
        // so they fill their own missing keys.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                volume: try c.decodeIfPresent(Float.self, forKey: .volume) ?? 1.0,
                muted: try c.decodeIfPresent(Bool.self, forKey: .muted) ?? false,
                deviceUID: try c.decodeIfPresent(String.self, forKey: .deviceUID) ?? "default"
            )
        }
    }

    public init() {}
}

public struct AudioDevice: Identifiable, Hashable, Codable, Sendable {
    public let id: String          // Device UID
    public let objectID: UInt32
    public let name: String
    public let isDefault: Bool
    public let sampleRate: Double

    public init(id: String, objectID: UInt32, name: String, isDefault: Bool, sampleRate: Double = 48000.0) {
        self.id = id
        self.objectID = objectID
        self.name = name
        self.isDefault = isDefault
        self.sampleRate = sampleRate
    }
}

public struct AudioAppProcessGroup: Identifiable, Hashable, Codable, Sendable {
    public let id: String          // Normalized parent bundleID or "pid.<n>"
    public let displayName: String
    public let processObjectIDs: [UInt32]
    public let pids: [Int32]
    public let isRunningOutput: Bool
    public let isRunningInput: Bool
    /// A regular (Dock) app. False for daemons like CoreSpeech ("Hey Siri" keeps the mic
    /// open permanently) and CLI tools, which must not count as a voice call.
    public let isUserFacingApp: Bool

    public init(
        id: String,
        displayName: String,
        processObjectIDs: [UInt32],
        pids: [Int32],
        isRunningOutput: Bool,
        isRunningInput: Bool,
        isUserFacingApp: Bool = true
    ) {
        self.id = id
        self.displayName = displayName
        self.processObjectIDs = processObjectIDs
        self.pids = pids
        self.isRunningOutput = isRunningOutput
        self.isRunningInput = isRunningInput
        self.isUserFacingApp = isUserFacingApp
    }
}

public enum TapLifecycleState: String, Codable, Equatable, Sendable {
    case idle
    case bypassed
    case active
    case silentTapSuspected
    case failed
}

public struct AudioTelemetrySnapshot: Codable, Equatable, Sendable {
    public let bundleID: String
    public let preGainPeak: Float
    public let postGainPeak: Float
    public let preGainRMS: Float
    public let postGainRMS: Float
    public let measuredAttenuationDB: Float?
    public let effectiveGain: Float
    public let softLimitClipCount: UInt64
    public let exactZeroFrames: UInt64
    public let totalFrames: UInt64
    public let silentTapSuspected: Bool
    public let tapLifecycleState: TapLifecycleState
    public let isBypassed: Bool

    public init(
        bundleID: String,
        preGainPeak: Float = 0,
        postGainPeak: Float = 0,
        preGainRMS: Float = 0,
        postGainRMS: Float = 0,
        effectiveGain: Float = 1,
        softLimitClipCount: UInt64 = 0,
        exactZeroFrames: UInt64 = 0,
        totalFrames: UInt64 = 0,
        silentTapSuspected: Bool = false,
        tapLifecycleState: TapLifecycleState = .idle,
        isBypassed: Bool = true
    ) {
        self.bundleID = bundleID
        self.preGainPeak = preGainPeak
        self.postGainPeak = postGainPeak
        self.preGainRMS = preGainRMS
        self.postGainRMS = postGainRMS
        if preGainRMS > 1e-6 && postGainRMS > 1e-6 {
            self.measuredAttenuationDB = 20.0 * log10(postGainRMS / preGainRMS)
        } else if preGainRMS > 1e-6 && postGainRMS <= 1e-6 {
            self.measuredAttenuationDB = -120.0
        } else {
            self.measuredAttenuationDB = nil
        }
        self.effectiveGain = effectiveGain
        self.softLimitClipCount = softLimitClipCount
        self.exactZeroFrames = exactZeroFrames
        self.totalFrames = totalFrames
        self.silentTapSuspected = silentTapSuspected
        self.tapLifecycleState = tapLifecycleState
        self.isBypassed = isBypassed
    }
}

public struct AppChannelState: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let displayName: String
    public let pids: [Int32]
    public let processObjectIDs: [UInt32]
    public var volume: Float              // UI slider 0.0 ... 1.5
    public var linearGain: Float          // Computed DSP linear gain
    public var muted: Bool
    public var effectiveMuted: Bool       // Includes solo exclusion
    public var isSoloed: Bool
    public var isDucked: Bool
    public var duckMultiplier: Float
    public var isBypassed: Bool
    public var deviceUID: String
    public var effectiveDeviceUID: String // Falls back to "default" if saved device disconnected
    public var peakLevel: Float
    public var isVoiceActive: Bool
    public var tapState: TapLifecycleState

    public init(
        id: String,
        displayName: String,
        pids: [Int32],
        processObjectIDs: [UInt32],
        volume: Float,
        linearGain: Float,
        muted: Bool,
        effectiveMuted: Bool,
        isSoloed: Bool,
        isDucked: Bool,
        duckMultiplier: Float,
        isBypassed: Bool,
        deviceUID: String,
        effectiveDeviceUID: String,
        peakLevel: Float = 0,
        isVoiceActive: Bool = false,
        tapState: TapLifecycleState = .bypassed
    ) {
        self.id = id
        self.displayName = displayName
        self.pids = pids
        self.processObjectIDs = processObjectIDs
        self.volume = volume
        self.linearGain = linearGain
        self.muted = muted
        self.effectiveMuted = effectiveMuted
        self.isSoloed = isSoloed
        self.isDucked = isDucked
        self.duckMultiplier = duckMultiplier
        self.isBypassed = isBypassed
        self.deviceUID = deviceUID
        self.effectiveDeviceUID = effectiveDeviceUID
        self.peakLevel = peakLevel
        self.isVoiceActive = isVoiceActive
        self.tapState = tapState
    }
}

public enum SensorEvent: Codable, Equatable, Sendable {
    case slapImpulse(gForce: Double)
    case lidAngle(degrees: Double)
}

public struct HardwareSensorProbeResult: Codable, Equatable, Sendable {
    public let accelerometerSupported: Bool
    public let lidAngleSupported: Bool
    public let latestAccelG: Double?
    public let latestLidAngleDeg: Double?
    public let diagnostics: String

    public init(
        accelerometerSupported: Bool,
        lidAngleSupported: Bool,
        latestAccelG: Double?,
        latestLidAngleDeg: Double?,
        diagnostics: String
    ) {
        self.accelerometerSupported = accelerometerSupported
        self.lidAngleSupported = lidAngleSupported
        self.latestAccelG = latestAccelG
        self.latestLidAngleDeg = latestLidAngleDeg
        self.diagnostics = diagnostics
    }
}

public struct ShushNotice: Equatable, Codable, Sendable {
    public let bundleID: String
    public let displayName: String
    public let reason: String
    public let holidayMode: Bool
    /// Volume after the change (nil when muted).
    public let volume: Float?
    /// Bumped on every notice so two identical slaps still show the HUD twice.
    public let sequence: Int

    public init(bundleID: String, displayName: String, reason: String, holidayMode: Bool,
                volume: Float? = nil, sequence: Int = 0) {
        self.bundleID = bundleID
        self.displayName = displayName
        self.reason = reason
        self.holidayMode = holidayMode
        self.volume = volume
        self.sequence = sequence
    }
}

public struct MixerState: Equatable, Codable, Sendable {
    public var config: TaperConfig
    public var activeGroups: [AudioAppProcessGroup] = []
    public var outputDevices: [AudioDevice] = []
    public var channels: [AppChannelState] = []
    public var soloBundleID: String? = nil
    public var simulatedVoiceCallActive: Bool = false
    public var isDuckingActive: Bool = false
    public var hingeMultiplier: Float = 1.0
    public var silentTapAlertBundleID: String? = nil
    public var eardrumsSavedCount: Int = 0
    public var lastShushNotice: ShushNotice? = nil

    public init(config: TaperConfig = TaperConfig()) {
        self.config = config
    }
}

public enum MixerAction: Equatable, Sendable {
    case updateActiveApps([AudioAppProcessGroup])
    case updateOutputDevices([AudioDevice])
    case applyExternalConfig(TaperConfig)
    case setVolume(bundleID: String, volume: Float)
    case adjustVolume(bundleID: String, delta: Float)
    case setMuted(bundleID: String, muted: Bool)
    case toggleMute(bundleID: String)
    case setSolo(bundleID: String?)
    case toggleSolo(bundleID: String)
    case setOutputDevice(bundleID: String, deviceUID: String)
    case setDuckingEnabled(Bool)
    case setDuckingTriggerOn(String)
    case setBypassAtUnity(Bool)
    case setSurface(String)
    case setAppearance(String)
    case setLabEnabled(Bool)
    case setSlapToShushEnabled(Bool)
    case setSlapSensitivity(g: Double)
    case setHingeToWhisperEnabled(Bool)
    case setHolidayTheme(String)
    case setOpenMixerHotkey(Bool)
    case setForegroundVolumeKeys(Bool)
    case setSimulatedVoiceCall(Bool)
    case shushLoudestApp(reason: String)
    case setHingeAngle(degrees: Double)
    case updatePeakLevels([String: Float], silentSuspected: String?)
    case resetApp(bundleID: String)
}
