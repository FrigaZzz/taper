import SwiftUI
import AppKit
import TaperDomain
import TaperComposition

/// Dev aid: `TaperApp --render-snapshots <dir>` renders the real popover views with demo apps
/// (fake HAL/discovery, temp config: no taps, no audio, user config untouched) and exits.
@available(macOS 14.2, *)
@MainActor
enum SnapshotRenderer {
    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--render-snapshots") else { return false }
        let dir = URL(fileURLWithPath: args.count > flag + 1 ? args[flag + 1] : NSTemporaryDirectory() + "taper-snapshots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        for surface in ["auto", "matte", "oled"] {
            for dark in [false, true] {
                for settings in [false] {
                    let store = demoStore(surface: surface)
                    let view = MixerPopoverView(store: store, floatingController: FloatingWindowController())
                        .background(surface == "auto" ? Color(nsColor: .windowBackgroundColor) : .clear)
                        .environment(\.colorScheme, dark ? .dark : .light)
                        .environment(\.taperSnapshotMode, true)
                    let name = "\(settings ? "settings" : "mixer")-\(surface)-\(dark ? "dark" : "light").png"
                    write(view, appearance: dark ? .darkAqua : .aqua, to: dir.appendingPathComponent(name))
                }
            }
        }
        // Shush animation frames at the direction's checklist times, 1512×982 (14" MacBook Pro), over a
        // light and a dark stand-in desktop (legibility must hold on both). Plus the Reduce Motion key pose.
        let desktops: [(name: String, colors: [Color])] = [
            ("light", [Color(white: 0.97), Color(white: 0.80)]),
            ("dark", [Color(white: 0.17), Color(white: 0.04)]),
        ]
        for style in ShushOverlay.styles.map(\.id) {
            for desktop in desktops {
                for t in [0.15, 0.5, 0.9, 1.4, 2.0, 2.6, 3.1, 3.5, 3.8] {
                    let frame = ShushOverlay.frame(style: style, t: t, appName: "Google Chrome")
                        .frame(width: 1512, height: 982)
                        .background(LinearGradient(colors: desktop.colors, startPoint: .top, endPoint: .bottom))
                    let name = "shush-\(style)-\(desktop.name)-\(String(format: "%.2f", t)).png"
                    write(frame, appearance: .aqua, to: dir.appendingPathComponent(name), scale: 1)
                }
            }
            let still = ShushOverlay.stillFrame(style: style, t: 1.0, appName: "Google Chrome")
                .frame(width: 1512, height: 982)
                .background(LinearGradient(colors: desktops[0].colors, startPoint: .top, endPoint: .bottom))
            write(still, appearance: .aqua, to: dir.appendingPathComponent("shushrm-\(style)-light.png"), scale: 1)
        }
        print("Snapshots written to \(dir.path)")
        return true
    }

    private static func write(_ view: some View, appearance: NSAppearance.Name, to url: URL, scale: CGFloat = 2) {
        NSAppearance(named: appearance)?.performAsCurrentDrawingAppearance {
            let renderer = ImageRenderer(content: view)
            renderer.scale = scale
            guard let tiff = renderer.nsImage?.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
            try? png.write(to: url)
        }
    }

    private static func demoStore(surface: String) -> MixerStore {
        var config = TaperConfig()
        config.ui.surface = surface
        config.apps["com.google.Chrome"] = .init(volume: 0.74)
        config.apps["com.apple.Music"] = .init(volume: 1.25, deviceUID: "spk")
        config.apps["com.spotify.client"] = .init(volume: 0.6, muted: true)
        let configStore = DemoConfigStore(config: config)

        let discovery = DemoDiscovery()
        discovery.groups = [
            group("com.google.Chrome", "Google Chrome"),
            group("com.apple.Music", "Music"),
            group("com.spotify.client", "Spotify"),
            group("us.zoom.xos", "zoom.us"),
        ]
        let store = MixerStore(hal: DemoHAL(), discovery: discovery, configStore: configStore)
        store.refreshDevices()
        store.refreshApps()
        return store
    }

    private static func group(_ id: String, _ name: String) -> AudioAppProcessGroup {
        AudioAppProcessGroup(id: id, displayName: name, processObjectIDs: [1], pids: [1], isRunningOutput: true, isRunningInput: false)
    }
}

private final class DemoTap: ProcessTapPort, @unchecked Sendable {
    let bundleID: String
    init(bundleID: String) { self.bundleID = bundleID }
    var lifecycleState: TapLifecycleState { .active }
    func apply(_ spec: TapUpdateSpec) {}
    func rebuild(processObjectIDs: [UInt32]) {}
    func consumePeakLevel() -> Float { 0 }
    func consumeTelemetry() -> AudioTelemetrySnapshot { AudioTelemetrySnapshot(bundleID: bundleID) }
    func signalStatus() -> TapSignalStatus { .hasSignal }
    func stopSync() {}
}

private final class DemoHAL: AudioHALPort, @unchecked Sendable {
    func listOutputDevices() -> [AudioDevice] {
        [AudioDevice(id: "spk", objectID: 1, name: "MacBook Pro Speakers", isDefault: true),
         AudioDevice(id: "airpods", objectID: 2, name: "AirPods Pro", isDefault: false)]
    }
    func defaultOutputDevice() -> AudioDevice? { listOutputDevices().first }
    func makeTapChannel(bundleID: String) -> any ProcessTapPort { DemoTap(bundleID: bundleID) }
    func startObservingHardwareChanges(onProcessListChanged: @escaping @Sendable () -> Void, onDevicesChanged: @escaping @Sendable () -> Void) {}
    func stopObservingHardwareChanges() {}
}

private final class DemoDiscovery: ProcessDiscoveryPort, @unchecked Sendable {
    var groups: [AudioAppProcessGroup] = []
    func snapshotActiveApps(includeIdle: Bool) -> [AudioAppProcessGroup] { groups }
}

private final class DemoConfigStore: ConfigStorePort, @unchecked Sendable {
    private var config: TaperConfig
    init(config: TaperConfig) { self.config = config }
    var configPath: String { "~/.config/taper/config.json" }
    func loadOrCreateDefault() -> TaperConfig { config }
    func save(_ config: TaperConfig) { self.config = config }
    func startWatching(onChange: @escaping @Sendable (TaperConfig) -> Void) {}
    func stopWatching() {}
}
