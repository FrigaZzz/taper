import SwiftUI
import AppKit
import ServiceManagement
import TaperDomain
import TaperComposition

/// Settings page shown inside the popover (drill-in, like Control Center modules): no second
/// window, focus stays where it was. One grouped Form, mini switches, changes apply immediately.
@available(macOS 14.2, *)
struct SettingsPage: View {
    @ObservedObject var store: MixerStore
    let volumeKeys: ForegroundVolumeKeys?
    let previewShush: () -> Void

    var body: some View {
        Form {
            GeneralPane(store: store, volumeKeys: volumeKeys)
            AudioPane(store: store)
            LabPane(store: store, previewShush: previewShush)
            if DevFlags.developerMode { DeveloperPane() }
            AboutPane(store: store)
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .toggleStyle(.switch)
        .controlSize(.small)
    }
}

/// Section group of the settings page.
private struct Pane<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { content }
}

@available(macOS 14.2, *)
private extension MixerStore {
    func binding<T>(_ get: @escaping (TaperConfig) -> T, _ set: @escaping (T) -> MixerAction) -> Binding<T> {
        Binding(get: { get(self.state.config) }, set: { self.send(set($0)) })
    }
}

// MARK: - General

@available(macOS 14.2, *)
private struct GeneralPane: View {
    @ObservedObject var store: MixerStore
    let volumeKeys: ForegroundVolumeKeys?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Pane {
            Section("General") {
                Toggle("Open at login", isOn: $openAtLogin)
                    .onChange(of: openAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                            openAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                Toggle("Open the mixer with ⌥⌘V", isOn: store.binding(\.ui.openMixerHotkey, MixerAction.setOpenMixerHotkey))
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.secondary)
                }
            }
            if let volumeKeys { ForegroundVolumeKeysSection(store: store, volumeKeys: volumeKeys) }
            Section {
                Picker("Appearance", selection: store.binding(\.ui.appearance, MixerAction.setAppearance)) {
                    Text("System").tag("auto")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                Picker("Background", selection: store.binding(\.ui.surface, MixerAction.setSurface)) {
                    Text("Translucent").tag("auto")
                    Text("Solid").tag("matte")
                    Text("Black").tag("oled")
                }
            } footer: {
                if reduceTransparency && store.state.config.ui.surface == "auto" {
                    Text("Reduce transparency is on in System Settings, so the background is solid.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

@available(macOS 14.2, *)
private struct ForegroundVolumeKeysSection: View {
    let store: MixerStore
    @ObservedObject var volumeKeys: ForegroundVolumeKeys

    var body: some View {
        Section {
            Toggle("Control + Volume for front app",
                   isOn: store.binding(\.ui.foregroundVolumeKeys, MixerAction.setForegroundVolumeKeys))
            if volumeKeys.status == .needsAccessibility {
                Button("Grant Accessibility Access…", action: volumeKeys.requestAccessibility)
            }
        } footer: {
            Group {
                switch volumeKeys.status {
                case .needsAccessibility:
                    Text("Allow Taper in Privacy & Security → Accessibility to enable the shortcut.")
                case .unavailable:
                    Text("The shortcut is unavailable. If you just granted access, try reopening Taper.")
                case .off, .active:
                    Text("Hold Control and press Volume Up or Down to adjust the app you’re using. Volume keys alone still change system volume.")
                }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Audio

@available(macOS 14.2, *)
private struct AudioPane: View {
    @ObservedObject var store: MixerStore

    var body: some View {
        Pane {
            Section {
                Toggle("Lower other apps during calls", isOn: store.binding(\.ducking.enabled, MixerAction.setDuckingEnabled))
                Picker("Lower when a call app", selection: store.binding(\.ducking.triggerOn, MixerAction.setDuckingTriggerOn)) {
                    Text("Uses the microphone").tag(DuckingTriggerMode.mic)
                    Text("Plays any sound").tag(DuckingTriggerMode.micOrOutput)
                }
                .disabled(!store.state.config.ducking.enabled)
            } header: { Text("Audio") } footer: {
                Text("Call apps are Discord, Zoom, Teams and FaceTime. Others play at \(Int(store.state.config.ducking.targetLevel * 100))%.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Stop processing apps at 100%", isOn: store.binding(\.audio.bypassAtUnity, MixerAction.setBypassAtUnity))
            } footer: {
                Text("Apps at 100%, unmuted and on the default output play untouched, using no CPU.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Permission") {
                LabeledContent("System audio recording") {
                    Button("Open Privacy & Security…") { PrivacySettings.open() }
                }
                if store.state.silentTapAlertBundleID != nil {
                    LabeledContent("Taper is receiving only silence") {
                        Button("Retry") { store.retryTaps() }
                    }
                }
            }
        }
    }
}

// MARK: - Lab

@available(macOS 14.2, *)
private struct LabPane: View {
    @ObservedObject var store: MixerStore
    let previewShush: () -> Void

    var body: some View {
        let lab = store.state.config.lab
        Pane {
            Section {
                Toggle("Enable experimental features", isOn: store.binding(\.lab.enabled, MixerAction.setLabEnabled))
                    .controlSize(.regular)
            } header: { Text("Lab") } footer: {
                Text("Uses the Mac's motion and lid sensors. Off by default.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Slap to shush") {
                Toggle("Mute the loudest app when you slap the palm rest", isOn: store.binding(\.lab.slapToShushEnabled, MixerAction.setSlapToShushEnabled))
                Slider(value: store.binding(\.lab.slapSensitivityG) { .setSlapSensitivity(g: $0) }, in: 0.05...1.0) {
                    Text("Sensitivity")
                } minimumValueLabel: {
                    Text("Tap").font(.caption)
                } maximumValueLabel: {
                    Text("Slap").font(.caption)
                }
                .disabled(!lab.slapToShushEnabled)
                .help(String(format: "Triggers at %.2f g", lab.slapSensitivityG))
            }
            .disabled(!lab.enabled)
            Section {
                Picker("Shush animation", selection: store.binding({ lab in
                    ShushOverlay.styles.contains { $0.id == lab.lab.holidayTheme } || lab.lab.holidayTheme == "none" ? lab.lab.holidayTheme : "snow-globe"
                }, MixerAction.setHolidayTheme)) {
                    ForEach(ShushOverlay.styles, id: \.id) { Text($0.name).tag($0.id) }
                    Divider()
                    Text("None").tag("none")
                }
                LabeledContent("") {
                    Button("Preview") { previewShush() }
                        .disabled(lab.holidayTheme == "none")
                }
            }
            .disabled(!lab.enabled || !lab.slapToShushEnabled)
            Section("Lid angle") {
                Toggle("Fade audio as the lid closes", isOn: store.binding(\.lab.hingeToWhisperEnabled, MixerAction.setHingeToWhisperEnabled))
            }
            .disabled(!lab.enabled)
        }
    }
}

// MARK: - Developer (hidden unless `defaults write io.taper.dev developerMode -bool true`)

@available(macOS 14.2, *)
private struct DeveloperPane: View {
    @AppStorage(DevFlags.mcpEnabledKey, store: DevFlags.defaults) private var mcpEnabled = false

    var body: some View {
        Pane {
            Section {
                Toggle("Dev MCP server", isOn: $mcpEnabled)
            } header: { Text("Developer") } footer: {
                Text("Lets coding agents use taper-mcp: test tones, mixing, telemetry and sensor injection. It taps apps on its own, alongside Taper. Turn it off when you're done.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - About

@available(macOS 14.2, *)
private struct AboutPane: View {
    @ObservedObject var store: MixerStore

    var body: some View {
        Pane {
            Section {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
                LabeledContent("Configuration file") {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: store.configPath)])
                    }
                }
            } header: { Text("About") } footer: {
                Text(store.configPath.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Section {
                LabeledContent("Support development") {
                    HStack {
                        Button("GitHub Sponsors") { open("https://github.com/sponsors/FrigaZzz") }
                        Button("PayPal") { open("https://paypal.me/lucafrigato1999") }
                    }
                }
            } footer: {
                Text("Taper is free and MIT licensed. It collects no data and never connects to the network.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Button("Quit Taper") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            }
        }
    }

    private func open(_ s: String) { if let url = URL(string: s) { NSWorkspace.shared.open(url) } }
}

enum PrivacySettings {
    static func open() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
