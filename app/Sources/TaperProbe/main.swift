import Foundation
import TaperDomain
import TaperHAL
import TaperLab

let args = CommandLine.arguments
let command = args.count > 1 ? args[1] : "list"

func printUsage() {
    print("""
    Taper CLI Audio & Sensor Probe (Core Audio Process Taps)
    Usage:
      taper-probe list                       List active audio apps & Core Audio process objects
      taper-probe devices                    List available macOS output devices
      taper-probe mix <name|bundle|pid> <g> [--seconds N]  Tap live app gain 0.0..1.5 (Ctrl+C tears down cleanly)
      taper-probe sensors                    Probe Apple Silicon IMU & Lid Angle HID sensors
    """)
}

switch command {
case "list":
    let discovery = CoreAudioProcessDiscovery()
    let apps = discovery.snapshotActiveApps(includeIdle: false)
    if apps.isEmpty {
        print("No active audio applications detected. Start audio playback and retry.")
    } else {
        print("Active Audio Applications (\(apps.count)):")
        for app in apps {
            let flags = [app.isRunningOutput ? "OUT" : nil, app.isRunningInput ? "IN/MIC" : nil]
                .compactMap { $0 }.joined(separator: "+")
            print("  • \(app.displayName) [\(app.id)] — \(flags) — PIDs: \(app.pids) — Objects: \(app.processObjectIDs)")
        }
    }

case "devices":
    guard #available(macOS 14.2, *) else { exit(1) }
    let hal = CoreAudioHALAdapter()
    let devices = hal.listOutputDevices()
    print("Output Devices (\(devices.count)):")
    for dev in devices {
        let star = dev.isDefault ? " (Default)" : ""
        print("  • \(dev.name)\(star) — \(Int(dev.sampleRate)) Hz — UID: \(dev.id)")
    }

case "sensors":
    let adapter = MacHardwareSensorAdapter()
    let probe = adapter.probeHardwareSensors()
    print("Hardware Sensor Probe:")
    print("  • Accelerometer (AppleSPUHIDDevice): \(probe.accelerometerSupported)")
    print("  • Lid Angle Sensor (0x05AC:0x8104):  \(probe.lidAngleSupported)")
    if let deg = probe.latestLidAngleDeg {
        print("  • Current Lid Angle:                 \(String(format: "%.1f°", deg))")
    }
    print("  • Diagnostics: \(probe.diagnostics)")

    // `sensors --watch N`: stream the accelerometer for N seconds, print the peak impulse every 0.5 s
    // so slapSensitivityG can be calibrated against real slaps vs typing on this Mac.
    if let flag = CommandLine.arguments.firstIndex(of: "--watch") {
        let seconds = CommandLine.arguments.count > flag + 1 ? Double(CommandLine.arguments[flag + 1]) ?? 10 : 10
        var lab = TaperConfig.LabConfig()
        lab.enabled = true
        lab.slapToShushEnabled = true
        lab.slapSensitivityG = .infinity // stream only, never emit
        adapter.startMonitoring(config: lab) { _ in }
        print("Watching accelerometer for \(Int(seconds))s (peak g above gravity per 0.5 s)…")
        let end = Date().addingTimeInterval(seconds)
        var overall = 0.0
        while Date() < end {
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            let peak = adapter.consumePeakImpulse()
            overall = max(overall, peak)
            print(String(format: "  %5.3f g  %@", peak, String(repeating: "█", count: min(60, Int(peak * 30)))))
        }
        adapter.stopMonitoring()
        print(String(format: "Max impulse: %.3f g", overall))
    }

case "mix":
    guard #available(macOS 14.2, *) else {
        fputs("Error: Core Audio Process Taps require macOS 14.2+\n", stderr)
        exit(1)
    }
    guard args.count >= 4, let gain = Float(args[3]), (0...1.5).contains(gain) else {
        printUsage()
        exit(1)
    }
    let query = args[2]
    let queryPID = pid_t(query)
    var maxSeconds: Double?
    if let i = args.firstIndex(of: "--seconds"), i + 1 < args.count { maxSeconds = Double(args[i + 1]) }

    let discovery = CoreAudioProcessDiscovery()
    guard let match = discovery.snapshotActiveApps(includeIdle: false).first(where: { app in
        (queryPID.map { app.pids.contains($0) } ?? false)
            || app.id.localizedCaseInsensitiveContains(query)
            || app.displayName.localizedCaseInsensitiveContains(query)
    }) else {
        fputs("No active audio app matched '\(query)'. Run `taper-probe list` first.\n", stderr)
        exit(1)
    }

    let expectedDB = gain > 0 ? String(format: "%.1f", 20 * log10(gain)) : "-inf"
    print("Tapping \(match.displayName) [\(match.id)] at \(Int((gain * 100).rounded()))% (expected Δ \(expectedDB) dB before limiting). Ctrl+C to stop.")
    let channel = ProcessTapChannel(bundleID: match.id)
    channel.apply(TapUpdateSpec(
        bundleID: match.id,
        processObjectIDs: match.processObjectIDs,
        linearGain: gain,
        effectiveMuted: gain <= 0.001,
        duckMultiplier: 1.0,
        deviceUID: "default",
        bypassAtUnity: false,
        softLimitAboveUnity: true,
        duckAttackMs: 150,
        duckReleaseMs: 600
    ))

    // Deterministic teardown: signals are delivered to a dispatch source on the main queue
    // (not a raw async-signal handler), so we can safely run the HAL teardown
    // (AudioDeviceStop → DestroyIOProcID → DestroyAggregateDevice → DestroyProcessTap) before exiting.
    func shutdown(_ reason: String) -> Never {
        channel.stopSync()
        print("\n\(reason): tap torn down (state=\(channel.lifecycleState)); native audio restored.")
        exit(0)
    }
    var signalSources: [DispatchSourceSignal] = []
    for sig in [SIGINT, SIGTERM] {
        signal(sig, SIG_IGN)
        let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
        src.setEventHandler { shutdown(sig == SIGINT ? "SIGINT" : "SIGTERM") }
        src.resume()
        signalSources.append(src)
    }

    let started = Date()
    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(deadline: .now() + 0.25, repeating: 0.25)
    timer.setEventHandler {
        let t = channel.consumeTelemetry()
        let bars = Int(min(1.0, t.postGainPeak) * 24)
        let meter = String(repeating: "█", count: bars) + String(repeating: "░", count: max(0, 24 - bars))
        let delta = (t.preGainRMS > 0 && t.postGainRMS > 0) ? String(format: "%+.2f dB", 20 * log10(t.postGainRMS / t.preGainRMS)) : "  n/a  "
        let warn = t.silentTapSuspected ? " [!] SILENT TAP (check System Audio Recording permission)" : ""
        print("  [\(meter)] state=\(t.tapLifecycleState) preRMS=\(String(format: "%.4f", t.preGainRMS)) postRMS=\(String(format: "%.4f", t.postGainRMS)) Δ=\(delta) postPeak=\(String(format: "%.3f", t.postGainPeak)) clips=\(t.softLimitClipCount) frames=\(t.totalFrames) zeros=\(t.exactZeroFrames)\(warn)")
        fflush(stdout)
        if let m = maxSeconds, Date().timeIntervalSince(started) >= m { shutdown("Timeout") }
    }
    timer.resume()
    withExtendedLifetime((signalSources, timer)) { dispatchMain() }

default:
    printUsage()
}
