import Foundation
import AppKit
import SwiftUI
import TaperDomain
import TaperHAL
import TaperLab
import TaperComposition
import TaperPersistence

@MainActor
@available(macOS 14.2, *)
final class TaperMCPController {
    private let hal = CoreAudioHALAdapter()
    private var toneProcesses: [Int32: Process] = [:]
    // Created on the first enabled tool call, never at launch: .mcp.json starts taper-mcp with every
    // agent session, and a started store taps apps on its own, on top of a running Taper.app.
    private var liveStore: MixerStore?
    private var store: MixerStore {
        if let liveStore { return liveStore }
        // Dev sessions must never mutate the user's real ~/.config/taper/config.json (tests set
        // volumes and force-enable Lab). Work on a per-session copy unless TAPER_CONFIG_PATH is set.
        let s = MixerStore(hal: hal, discovery: CoreAudioProcessDiscovery(), configStore: FileConfigStore(configURL: Self.sessionConfigURL()))
        s.start()
        liveStore = s
        return s
    }

    init() {}

    static let disabledMessage = """
        taper-mcp is disabled. Enable it in Taper ▸ Settings ▸ Developer ▸ "Dev MCP server" \
        (reveal that section with `defaults write io.taper.dev developerMode -bool true`), \
        or headless with `defaults write io.taper.dev devMCPEnabled -bool true`. Then retry the call.
        """

    private static func sessionConfigURL() -> URL {
        if let custom = ProcessInfo.processInfo.environment["TAPER_CONFIG_PATH"], !custom.isEmpty {
            return URL(fileURLWithPath: custom)
        }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("taper-mcp-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("config.json")
        let real = FileConfigStore().configURL
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.copyItem(at: real, to: url) // start from the user's settings if any
        }
        return url
    }

    func shutdown() {
        stopAllTones()
        liveStore?.stop()
        liveStore = nil
    }

    func toolDefinitions() -> [JSONValue] {
        [
            MCPToolSchema.tool(
                name: "os_audio_diagnostics",
                description: "Inspect macOS version, default output device, sample rate, Taper PID exclusion, and System Audio Recording status."
            ),
            MCPToolSchema.tool(
                name: "list_audio_apps",
                description: "Discover active audio apps grouped by parent bundle ID with PIDs and Core Audio object IDs."
            ),
            MCPToolSchema.tool(
                name: "list_output_devices",
                description: "List all non-private macOS audio output devices with UIDs, sample rates, and default flag."
            ),
            MCPToolSchema.tool(
                name: "spawn_test_tone",
                description: "Spawn standalone separate-PID sine tone emitter (taper-tone-gen) for autonomous Core Audio Process Tap testing.",
                properties: [
                    "freqHz": MCPToolSchema.prop("number", "Tone frequency in Hz (default 440)"),
                    "amplitude": MCPToolSchema.prop("number", "Amplitude 0.01..0.9 (default 0.25)"),
                    "durationSec": MCPToolSchema.prop("number", "Duration in seconds (default 20)")
                ]
            ),
            MCPToolSchema.tool(
                name: "stop_test_tone",
                description: "Terminate a spawned taper-tone-gen PID, or all spawned tones if pid is omitted.",
                properties: [
                    "pid": MCPToolSchema.prop("integer", "Optional PID to terminate")
                ]
            ),
            MCPToolSchema.tool(
                name: "mix_app",
                description: "Adjust per-app volume (0.0..1.5), mute, solo, output device, ducking, or simulated voice call.",
                properties: [
                    "target": MCPToolSchema.prop("string", "Bundle ID, display name substring, or 'pid.<n>'"),
                    "volume": MCPToolSchema.prop("number", "Target slider volume 0.0..1.5"),
                    "muted": MCPToolSchema.prop("boolean", "Mute flag"),
                    "solo": MCPToolSchema.prop("boolean", "Solo flag"),
                    "deviceUID": MCPToolSchema.prop("string", "Output device UID or 'default'"),
                    "simulateVoiceCall": MCPToolSchema.prop("boolean", "Simulate active voice call to trigger Auto-Ducking"),
                    "reset": MCPToolSchema.prop("boolean", "Reset app to unity defaults")
                ],
                required: ["target"]
            ),
            MCPToolSchema.tool(
                name: "sample_audio_telemetry",
                description: "Sample live CTaperDSP pre/post RMS, peak, attenuation dB, soft-limit clip count, and Silent-Tap guard over windowMs.",
                properties: [
                    "target": MCPToolSchema.prop("string", "Bundle ID, display name substring, or 'pid.<n>'"),
                    "windowMs": MCPToolSchema.prop("integer", "Sampling window in ms (default 350)")
                ],
                required: ["target"]
            ),
            MCPToolSchema.tool(
                name: "probe_hardware_sensors",
                description: "Non-destructively probe Apple Silicon accelerometer (AppleSPUHIDDevice) and MacBook lid-angle HID sensor."
            ),
            MCPToolSchema.tool(
                name: "inject_sensor_event",
                description: "Inject synthetic slapImpulse (gForce) or lidAngle (degrees) event into TaperLab to test automation.",
                properties: [
                    "type": MCPToolSchema.prop("string", "'slapImpulse' or 'lidAngle'"),
                    "value": MCPToolSchema.prop("number", "gForce (e.g. 2.2) or lid angle in degrees (e.g. 55)"),
                    "forceEnableLab": MCPToolSchema.prop("boolean", "Temporarily enable Lab for this test session (default true)")
                ],
                required: ["type", "value"]
            ),
            MCPToolSchema.tool(
                name: "get_state_and_config",
                description: "Return full live MixerState and ~/.config/taper/config.json."
            ),
            MCPToolSchema.tool(
                name: "run_verify_gate",
                description: "Run app/scripts/verify.sh (import boundaries, entitlement guard, strict build & tests) and return stdout/exitCode."
            ),
            MCPToolSchema.tool(
                name: "render_ui_snapshot",
                description: "Render headless SwiftUI preview snapshots (Liquid Glass & Studio Matte) to /tmp/taper-snapshots/*.png.",
                properties: [
                    "surface": MCPToolSchema.prop("string", "'glass', 'matte', or 'oled' (default 'matte')")
                ]
            )
        ]
    }

    func handleToolCall(name: String, args: [String: JSONValue]) async -> (isError: Bool, text: String) {
        // Re-read every call so the Settings toggle applies live. ponytail: turning it off tears
        // taps down on the next call, not instantly (the stdio loop blocks the main thread).
        guard DevFlags.mcpEnabled else {
            shutdown()
            return (true, Self.disabledMessage)
        }
        switch name {
        case "os_audio_diagnostics":
            store.refreshDevices()
            store.refreshApps()
            let osVer = ProcessInfo.processInfo.operatingSystemVersionString
            let defDev = hal.defaultOutputDevice()
            let permState = store.audioCapturePermissionStatus // granted only once a tap carried real signal
            let payload: [String: Any] = [
                "macOSVersion": osVer,
                "selfPID": ProcessInfo.processInfo.processIdentifier,
                "selfPIDExcluded": true,
                "defaultOutputDevice": defDev?.name ?? "None",
                "defaultOutputUID": defDev?.id ?? "",
                "sampleRateHz": defDev?.sampleRate ?? 48000.0,
                "outputDeviceCount": store.state.outputDevices.count,
                "activeAudioAppCount": store.state.channels.count,
                "systemAudioRecordingStatus": permState,
                "configPath": store.configPath
            ]
            return (false, toJSONString(payload))

        case "list_audio_apps":
            store.refreshApps()
            return (false, encodeCodable(store.state.activeGroups))

        case "list_output_devices":
            store.refreshDevices()
            return (false, encodeCodable(store.state.outputDevices))

        case "spawn_test_tone":
            let freq = args["freqHz"]?.doubleValue ?? 440.0
            let amp = args["amplitude"]?.doubleValue ?? 0.25
            let dur = args["durationSec"]?.doubleValue ?? 20.0
            return spawnTone(freqHz: freq, amp: amp, durationSec: dur)

        case "stop_test_tone":
            if let pid = args["pid"]?.intValue {
                let target = Int32(pid)
                if let proc = toneProcesses.removeValue(forKey: target) {
                    proc.terminate()
                    return (false, toJSONString(["stoppedPID": pid]))
                }
                return (true, "No spawned tone process found for PID \(pid)")
            } else {
                let count = toneProcesses.count
                stopAllTones()
                return (false, toJSONString(["stoppedCount": count]))
            }

        case "mix_app":
            store.refreshApps()
            guard let targetQuery = args["target"]?.stringValue else {
                return (true, "Missing required argument 'target'")
            }
            let bundleID = resolveTargetBundleID(targetQuery)
            if let sim = args["simulateVoiceCall"]?.boolValue {
                store.send(.setSimulatedVoiceCall(sim))
            }
            if args["reset"]?.boolValue == true {
                store.send(.resetApp(bundleID: bundleID))
            }
            if let vol = args["volume"]?.doubleValue {
                store.send(.setVolume(bundleID: bundleID, volume: Float(vol)))
            }
            if let muted = args["muted"]?.boolValue {
                store.send(.setMuted(bundleID: bundleID, muted: muted))
            }
            if let solo = args["solo"]?.boolValue {
                store.send(.setSolo(bundleID: solo ? bundleID : nil))
            }
            if let dev = args["deviceUID"]?.stringValue {
                store.send(.setOutputDevice(bundleID: bundleID, deviceUID: dev))
            }
            let ch = store.state.channels.first(where: { $0.id == bundleID })
            return (false, encodeCodable(ch))

        case "sample_audio_telemetry":
            store.refreshApps()
            guard let targetQuery = args["target"]?.stringValue else {
                return (true, "Missing required argument 'target'")
            }
            let bundleID = resolveTargetBundleID(targetQuery)
            let windowMs = args["windowMs"]?.intValue ?? 350
            let snap = await store.sampleTelemetry(forBundleID: bundleID, windowMs: windowMs)
            return (false, encodeCodable(snap))

        case "probe_hardware_sensors":
            let result = store.probeHardwareSensors()
            return (false, encodeCodable(result))

        case "inject_sensor_event":
            store.refreshApps()
            guard let type = args["type"]?.stringValue, let val = args["value"]?.doubleValue else {
                return (true, "Required arguments: 'type' ('slapImpulse'|'lidAngle') and numeric 'value'")
            }
            let forceEnable = args["forceEnableLab"]?.boolValue ?? true
            let event: SensorEvent
            switch type {
            case "slapImpulse": event = .slapImpulse(gForce: val)
            case "lidAngle": event = .lidAngle(degrees: val)
            default: return (true, "Unsupported sensor event type: \(type)")
            }
            let action = store.injectSensorEvent(event, forceEnableLab: forceEnable)
            let resp: [String: Any] = [
                "triggeredAction": action.map { String(describing: $0) } ?? "none",
                "eardrumsSavedCount": store.state.eardrumsSavedCount,
                "hingeMultiplier": store.state.hingeMultiplier,
                "lastShushBundleID": store.state.lastShushNotice?.bundleID ?? ""
            ]
            return (false, toJSONString(resp))

        case "get_state_and_config":
            store.refreshApps()
            return (false, encodeCodable(store.state))

        case "run_verify_gate":
            return runVerifyScript()

        case "render_ui_snapshot":
            let surface = args["surface"]?.stringValue ?? "matte"
            return renderSnapshot(surface: surface)

        default:
            return (true, "Unknown tool: \(name)")
        }
    }

    // MARK: - Helpers

    private func resolveTargetBundleID(_ query: String) -> String {
        if let exact = store.state.channels.first(where: { $0.id == query }) {
            return exact.id
        }
        if let partial = store.state.channels.first(where: {
            $0.id.localizedCaseInsensitiveContains(query) || $0.displayName.localizedCaseInsensitiveContains(query)
        }) {
            return partial.id
        }
        return query
    }

    private func spawnTone(freqHz: Double, amp: Double, durationSec: Double) -> (Bool, String) {
        let selfExe = URL(fileURLWithPath: CommandLine.arguments[0])
        let sibling = selfExe.deletingLastPathComponent().appendingPathComponent("taper-tone-gen")
        guard FileManager.default.isExecutableFile(atPath: sibling.path) else {
            return (true, "taper-tone-gen not found at \(sibling.path). Build it with `swift build --product taper-tone-gen`.")
        }
        let proc = Process()
        proc.executableURL = sibling
        proc.arguments = ["--freq", "\(freqHz)", "--amp", "\(amp)", "--duration", "\(durationSec)"]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        do {
            try proc.run()
            toneProcesses[proc.processIdentifier] = proc
            return (false, toJSONString([
                "pid": Int(proc.processIdentifier),
                "targetKey": "pid.\(proc.processIdentifier)",
                "freqHz": freqHz,
                "amplitude": amp,
                "durationSec": durationSec
            ]))
        } catch {
            return (true, "Failed to spawn taper-tone-gen: \(error.localizedDescription)")
        }
    }

    private func stopAllTones() {
        for (_, proc) in toneProcesses where proc.isRunning {
            proc.terminate()
        }
        toneProcesses.removeAll()
    }

    private func runVerifyScript() -> (Bool, String) {
        let cwd = FileManager.default.currentDirectoryPath
        let candidates = [
            "\(cwd)/app/scripts/verify.sh",
            "\(cwd)/scripts/verify.sh"
        ]
        guard let script = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return (true, "Could not locate app/scripts/verify.sh from cwd \(cwd)")
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/bash")
        proc.arguments = [script]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
            // Drain BEFORE waiting: a child blocks once the 64 KB pipe buffer fills.
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            let output = String(data: data, encoding: .utf8) ?? ""
            return (proc.terminationStatus != 0, toJSONString([
                "passed": proc.terminationStatus == 0,
                "exitCode": Int(proc.terminationStatus),
                "output": output
            ]))
        } catch {
            return (true, "Failed to run verify.sh: \(error.localizedDescription)")
        }
    }

    private func renderSnapshot(surface: String) -> (Bool, String) {
        let outDir = URL(fileURLWithPath: "/tmp/taper-snapshots", isDirectory: true)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        let outFile = outDir.appendingPathComponent("taper-\(surface).png")

        let card = VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Taper").font(.system(size: 13, weight: .bold))
                Spacer()
                Text(surface.uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            }
            ForEach(store.state.channels.prefix(4)) { ch in
                HStack {
                    Text(ch.displayName).font(.system(size: 12, weight: .medium))
                    Spacer()
                    Text("\(Int(round(ch.volume * 100)))%").font(.system(size: 11).monospacedDigit())
                }
                .padding(8)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(14)
        .frame(width: 340)
        .background(surface == "oled" ? Color.black : Color(red: 0.11, green: 0.11, blue: 0.12))
        .foregroundStyle(.white)

        let renderer = ImageRenderer(content: card)
        renderer.scale = 2.0
        guard let nsImage = renderer.nsImage,
              let tiff = nsImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            return (true, "ImageRenderer could not rasterize snapshot in headless session.")
        }
        do {
            try png.write(to: outFile)
            return (false, toJSONString(["snapshotPath": outFile.path, "surface": surface]))
        } catch {
            return (true, "Failed to write snapshot: \(error.localizedDescription)")
        }
    }

    private func encodeCodable<T: Encodable>(_ value: T) -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(value),
              let str = String(data: data, encoding: .utf8) else { return "{}" }
        return str
    }

    private func toJSONString(_ obj: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: data, encoding: .utf8) else { return "{}" }
        return str
    }
}
