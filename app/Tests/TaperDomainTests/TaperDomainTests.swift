import Testing
import Foundation
@testable import TaperDomain
@testable import TaperPersistence
@testable import TaperLab

private func approx(_ a: Float, _ b: Float, _ tol: Float = 0.001) -> Bool { abs(a - b) <= tol }
private func approx(_ a: Double, _ b: Double, _ tol: Double = 0.001) -> Bool { abs(a - b) <= tol }

private let spotify = AudioAppProcessGroup(id: "com.spotify.client", displayName: "Spotify", processObjectIDs: [10], pids: [100], isRunningOutput: true, isRunningInput: false)
private let discord = AudioAppProcessGroup(id: "com.hnc.Discord", displayName: "Discord", processObjectIDs: [20], pids: [200], isRunningOutput: true, isRunningInput: false)
private let chrome = AudioAppProcessGroup(id: "com.google.Chrome", displayName: "Chrome", processObjectIDs: [11], pids: [101], isRunningOutput: true, isRunningInput: false)

@Suite struct TaperDomainTests {
    @Test func magneticUnitySnapAndBounds() {
        #expect(PerceptualGainCurve.snapVolume(0.98) == 1.0)
        #expect(PerceptualGainCurve.snapVolume(1.02) == 1.0)
        #expect(PerceptualGainCurve.snapVolume(1.80) == 1.5)
        #expect(PerceptualGainCurve.snapVolume(-0.2) == 0.0)
    }

    @Test(arguments: [
        ("com.google.Chrome.helper.renderer", "com.google.Chrome"),
        ("com.hnc.Discord.Helper", "com.hnc.Discord"),
        ("com.spotify.client", "com.spotify.client"),
    ])
    func helperBundleNormalization(raw: String, expected: String) {
        #expect(HelperBundleNormalizer.normalize(raw) == expected)
    }

    @Test func foregroundVolumeMatchesGroupedAudioAndNeverFallsBackToAnotherApp() {
        var state = MixerState()
        MixerReducer.reduce(state: &state, action: .updateActiveApps([spotify, chrome]))

        #expect(ForegroundVolumePolicy.channel(in: state, bundleID: nil, pid: 100)?.id == spotify.id)
        let frontmost = ForegroundVolumePolicy.channel(in: state, bundleID: "com.google.Chrome", pid: 900)
        #expect(frontmost?.id == chrome.id, "the Chrome parent PID can be absent from Core Audio")
        #expect(ForegroundVolumePolicy.channel(in: state, bundleID: "com.apple.finder", pid: 901) == nil)

        if let frontmost {
            MixerReducer.reduce(state: &state, action: .adjustVolume(bundleID: frontmost.id, delta: -0.05))
        }
        #expect(approx(state.channels.first { $0.id == chrome.id }?.volume ?? 0, 0.95))
        #expect(state.channels.first { $0.id == spotify.id }?.volume == 1)
    }

    @Test func steppedVolumeEscapesUnityDetentAndSaturatesAtBoostCap() {
        var config = TaperConfig()
        config.audio.unitySnapTolerance = 0.08
        config.audio.maxGain = 1.15
        var state = MixerState(config: config)
        MixerReducer.reduce(state: &state, action: .updateActiveApps([spotify]))

        func step(_ delta: Float) -> MixerReducer.Effect {
            MixerReducer.reduce(state: &state, action: .adjustVolume(bundleID: spotify.id, delta: delta))
        }

        #expect(step(0.05).shouldSyncTaps)
        #expect(approx(state.channels.first?.volume ?? 0, 1.05))
        _ = step(-0.05)
        #expect(state.channels.first?.isBypassed == true)
        _ = step(-0.05)
        #expect(approx(state.channels.first?.volume ?? 0, 0.95))

        _ = step(0.5)
        #expect(state.channels.first?.volume == config.audio.maxGain)
        #expect(step(0.05) == MixerReducer.Effect())
        _ = step(-2)
        #expect(state.channels.first?.volume == 0)
    }

    @Test func unityBypassAutoDuckingAndSoloMatrix() throws {
        var state = MixerState()
        func ch(_ id: String) throws -> AppChannelState { try #require(state.channels.first { $0.id == id }) }

        MixerReducer.reduce(state: &state, action: .updateActiveApps([spotify, chrome]))
        #expect(try ch("com.spotify.client").isBypassed) // 100%, default output, no call → 0% CPU

        // Default "mic": Discord merely playing a notification/stream does NOT duck media.
        MixerReducer.reduce(state: &state, action: .updateActiveApps([spotify, discord]))
        #expect(try !ch("com.spotify.client").isDucked)

        // Discord in a call (mic in use) ducks media.
        let discordCall = AudioAppProcessGroup(id: "com.hnc.Discord", displayName: "Discord", processObjectIDs: [20], pids: [200], isRunningOutput: true, isRunningInput: true)
        MixerReducer.reduce(state: &state, action: .updateActiveApps([spotify, discordCall]))
        #expect(try ch("com.spotify.client").isDucked)

        // Opt-in "micOrOutput": any Discord sound ducks media.
        MixerReducer.reduce(state: &state, action: .setDuckingTriggerOn(DuckingTriggerMode.micOrOutput))
        MixerReducer.reduce(state: &state, action: .updateActiveApps([spotify, discord]))
        #expect(try ch("com.spotify.client").isDucked)
        MixerReducer.reduce(state: &state, action: .updateActiveApps([spotify]))
        #expect(try ch("com.spotify.client").isBypassed)
        MixerReducer.reduce(state: &state, action: .updateActiveApps([spotify, discord]))

        MixerReducer.reduce(state: &state, action: .setSimulatedVoiceCall(true))
        #expect(try ch("com.spotify.client").isDucked)
        #expect(approx(try ch("com.spotify.client").duckMultiplier, 0.25))
        #expect(try !ch("com.spotify.client").isBypassed)

        MixerReducer.reduce(state: &state, action: .toggleSolo(bundleID: "com.hnc.Discord"))
        #expect(try ch("com.spotify.client").effectiveMuted)
        #expect(try !ch("com.hnc.Discord").effectiveMuted)
    }

    @Test func backgroundDaemonMicDoesNotDuckAndGetsNoRow() {
        var state = MixerState()
        let siri = AudioAppProcessGroup(id: "com.apple.CoreSpeech", displayName: "CoreSpeech", processObjectIDs: [91], pids: [725], isRunningOutput: false, isRunningInput: true, isUserFacingApp: false)
        MixerReducer.reduce(state: &state, action: .updateActiveApps([siri, chrome]))
        #expect(!state.isDuckingActive, "Hey Siri's always-open mic must not duck media forever")
        #expect(state.channels.map(\.id) == ["com.google.Chrome"], "input-only processes get no mixer row")

        let meet = AudioAppProcessGroup(id: "com.google.Chrome", displayName: "Chrome", processObjectIDs: [11], pids: [101], isRunningOutput: true, isRunningInput: true)
        let spotifyOut = spotify
        MixerReducer.reduce(state: &state, action: .updateActiveApps([meet, spotifyOut]))
        #expect(state.isDuckingActive, "a real app using the mic (a call) still ducks")
        #expect(state.channels.first { $0.id == "com.google.Chrome" }?.isDucked == false, "the call app never ducks itself")
        #expect(state.channels.first { $0.id == "com.spotify.client" }?.isDucked == true)
    }

    @Test func soloOnlyAppliesWhileSoloedAppIsActive() {
        var state = MixerState()
        MixerReducer.reduce(state: &state, action: .updateActiveApps([spotify, chrome]))
        MixerReducer.reduce(state: &state, action: .toggleSolo(bundleID: "com.spotify.client"))
        #expect(state.channels.first { $0.id == "com.google.Chrome" }?.effectiveMuted == true)

        MixerReducer.reduce(state: &state, action: .updateActiveApps([chrome])) // Spotify paused
        #expect(state.channels.first { $0.id == "com.google.Chrome" }?.effectiveMuted == false)

        MixerReducer.reduce(state: &state, action: .updateActiveApps([spotify, chrome])) // resumes
        #expect(state.channels.first { $0.id == "com.google.Chrome" }?.effectiveMuted == true)
    }

    @Test func disconnectedOutputDeviceFallsBackToDefault() {
        var state = MixerState()
        let speakers = AudioDevice(id: "MacSpeakers", objectID: 1, name: "MacBook Pro Speakers", isDefault: true)
        let airpods = AudioDevice(id: "AirPodsPro", objectID: 2, name: "AirPods Pro", isDefault: false)
        MixerReducer.reduce(state: &state, action: .updateOutputDevices([speakers, airpods]))
        MixerReducer.reduce(state: &state, action: .updateActiveApps([spotify]))
        MixerReducer.reduce(state: &state, action: .setOutputDevice(bundleID: "com.spotify.client", deviceUID: "AirPodsPro"))
        #expect(state.channels.first?.effectiveDeviceUID == "AirPodsPro")

        // AirPods disconnect → falls back to "default" but keeps the saved preference
        MixerReducer.reduce(state: &state, action: .updateOutputDevices([speakers]))
        #expect(state.channels.first?.deviceUID == "AirPodsPro")
        #expect(state.channels.first?.effectiveDeviceUID == "default")
    }

    @Test func slapToShushMutesLoudestAndIncrementsCounter() {
        var state = MixerState()
        MixerReducer.reduce(state: &state, action: .updateActiveApps([chrome, spotify]))
        MixerReducer.reduce(state: &state, action: .setVolume(bundleID: "com.google.Chrome", volume: 1.3))
        MixerReducer.reduce(state: &state, action: .setVolume(bundleID: "com.spotify.client", volume: 0.4))
        MixerReducer.reduce(state: &state, action: .shushLoudestApp(reason: "Slap-to-Shush (2.2g)"))
        #expect(state.channels.first { $0.id == "com.google.Chrome" }?.muted == true)
        #expect(state.channels.first { $0.id == "com.spotify.client" }?.muted == false)
        #expect(state.eardrumsSavedCount == 1)
    }

    @Test func hingeAttenuationMapping() {
        #expect(approx(HingeAttenuationPolicy.multiplier(angleDegrees: 100, startAngleDeg: 85, minAngleDeg: 45, targetLevel: 0.15), 1.0))
        #expect(approx(HingeAttenuationPolicy.multiplier(angleDegrees: 45, startAngleDeg: 85, minAngleDeg: 45, targetLevel: 0.15), 0.15))
        #expect(approx(HingeAttenuationPolicy.multiplier(angleDegrees: 65, startAngleDeg: 85, minAngleDeg: 45, targetLevel: 0.15), 0.575))
    }
}

@Suite struct ConfigTests {
    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("taper-test-\(UUID().uuidString).json")
    }

    @Test func fileConfigStoreRoundTrip() {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = FileConfigStore(configURL: url)
        var state = MixerState(config: store.loadOrCreateDefault())
        let effect = MixerReducer.reduce(state: &state, action: .setForegroundVolumeKeys(true))
        #expect(effect.shouldPersistConfig && !effect.shouldSyncTaps)
        state.config.apps["com.spotify.client"] = .init(volume: 0.65, muted: false, deviceUID: "default")
        store.save(state.config)
        #expect(store.loadOrCreateDefault() == state.config)
    }

    @Test func shippedExampleConfigDecodes() throws {
        let example = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("config/config.example.json")
        let cfg = try TaperConfig.decode(from: Data(contentsOf: example))
        #expect(cfg.apps["com.hnc.Discord"]?.volume == 1.15)
        #expect(cfg.ducking.attackMs == 150 && cfg.ducking.releaseMs == 600)
        #expect(cfg.ducking.triggerOn == DuckingTriggerMode.mic)
        #expect(cfg.lab.slapSensitivityG == 0.3)
        #expect(!cfg.lab.enabled, "Lab must ship OFF")
    }

    @Test func partialConfigKeepsDefaultsForMissingKeys() throws {
        let cfg = try TaperConfig.decode(from: Data(#"{"apps":{"com.spotify.client":{"volume":0.3}},"unknownKey":1}"#.utf8))
        #expect(cfg.apps["com.spotify.client"] == .init(volume: 0.3, muted: false, deviceUID: "default"))
        #expect(cfg.audio.bluetoothDebounceMs == 2500)
        #expect(cfg.ui.surface == "auto")
        #expect(!cfg.ui.foregroundVolumeKeys, "older configs must not opt into the shortcut")
    }

    @Test func savingAfterFailedLoadBacksUpTheBrokenFile() throws {
        let url = tempURL()
        let backup = url.appendingPathExtension("invalid.bak")
        defer { try? FileManager.default.removeItem(at: url); try? FileManager.default.removeItem(at: backup) }
        let halfEdited = Data(#"{"apps": { oops"#.utf8)
        try halfEdited.write(to: url)
        let store = FileConfigStore(configURL: url)
        var cfg = store.loadOrCreateDefault()
        cfg.apps["x"] = .init(volume: 0.2)
        store.save(cfg)
        #expect(try Data(contentsOf: backup) == halfEdited)
        #expect(store.loadOrCreateDefault().apps["x"]?.volume == 0.2)
    }

    @Test func invalidConfigFileIsNeverOverwritten() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let halfEdited = Data(#"{"apps": { "com.spotify.client": { "volume": 0.4,"#.utf8)
        try halfEdited.write(to: url)
        #expect(FileConfigStore(configURL: url).loadOrCreateDefault() == TaperConfig())
        #expect(try Data(contentsOf: url) == halfEdited, "a user's half-edited file must survive")
    }
}
