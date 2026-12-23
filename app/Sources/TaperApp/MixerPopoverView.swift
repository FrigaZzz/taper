import SwiftUI
import AppKit
import TaperDomain
import TaperComposition

@available(macOS 14.2, *)
struct MixerPopoverView: View {
    @ObservedObject var store: MixerStore
    @ObservedObject var floatingController: FloatingWindowController
    private let volumeKeys: ForegroundVolumeKeys?

    @State private var showingSettings = false
    @State private var selectedID: String?
    @FocusState private var mixerFocused: Bool

    init(store: MixerStore, floatingController: FloatingWindowController, volumeKeys: ForegroundVolumeKeys? = nil) {
        self.store = store
        self.floatingController = floatingController
        self.volumeKeys = volumeKeys
    }
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let ui = store.state.config.ui
        TaperShellContainer(surfacePreference: ui.surface, inPopover: true) {
            VStack(spacing: 10) {
                headerBar

                if let silentID = store.state.silentTapAlertBundleID {
                    silentTapBanner(bundleID: silentID)
                }

                if showingSettings {
                    SettingsPage(store: store, volumeKeys: volumeKeys) {
                        floatingController.showShush(style: store.state.config.lab.holidayTheme, appName: "Music")
                    }
                    .frame(height: min(560, TaperTokens.maxScrollHeight))
                    .padding(.horizontal, -12) // grouped Form brings its own insets
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                } else {
                    CappedScroll(maxHeight: TaperTokens.maxScrollHeight) {
                        mixerPane
                    }
                    .focusable()
                    .focusEffectDisabled()
                    .focused($mixerFocused)
                    .onAppear { mixerFocused = true }
                    .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, "m", "s"], action: handleKey)
                    .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
            .padding(12)
            .frame(width: TaperTokens.popoverWidth)
            .clipped()
            .onExitCommand { if showingSettings { toggleSettings() } }
        }
    }

    /// Keyboard control: ↑/↓ pick an app, ←/→ change its volume by 5% (⌥ for 1%), M mute, S solo.
    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        let channels = store.state.channels
        guard !channels.isEmpty else { return .ignored }
        let index = channels.firstIndex { $0.id == selectedID }
        switch press.key {
        case .upArrow, .downArrow:
            let next = press.key == .upArrow ? (index ?? channels.count) - 1 : (index ?? -1) + 1
            selectedID = channels[min(max(next, 0), channels.count - 1)].id
            return .handled
        default:
            break
        }
        let channel = channels[index ?? 0]
        selectedID = channel.id
        switch press.key {
        case .leftArrow, .rightArrow:
            let step: Float = press.modifiers.contains(.option) ? 0.01 : 0.05
            let maxGain = store.state.config.audio.maxGain
            let target = min(maxGain, max(0, channel.volume + (press.key == .rightArrow ? step : -step)))
            store.send(.setVolume(bundleID: channel.id, volume: PerceptualGainCurve.snapVolume(target, maxGain: maxGain)))
        case "m":
            store.send(.setMuted(bundleID: channel.id, muted: !channel.muted))
        case "s":
            store.send(.setSolo(bundleID: channel.isSoloed ? nil : channel.id))
        default:
            return .ignored
        }
        return .handled
    }

    private func toggleSettings() {
        withAnimation(.snappy(duration: 0.28)) { showingSettings.toggle() }
    }

    private var headerBar: some View {
        HStack(spacing: 4) {
            if showingSettings {
                Button(action: toggleSettings) {
                    Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .keyboardShortcut("[", modifiers: .command)
                .help("Back")
            }
            Text(showingSettings ? "Settings" : "Sound by App")
                .font(.headline)
            if store.state.isDuckingActive && !showingSettings {
                Text("Ducking")
                    .font(.system(size: 9.5, weight: .semibold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(TaperTokens.duckIndigo.opacity(0.18), in: Capsule())
                    .foregroundStyle(TaperTokens.duckIndigo)
            }
            Spacer()
            if !showingSettings { headerButton(floatingController.isPinnedVisible ? "pin.fill" : "pin",
                         active: floatingController.isPinnedVisible, help: "Floating mini mixer") {
                floatingController.togglePinnedPanel(store: store)
            } }
            if !showingSettings {
                headerButton("gearshape", active: false, help: "Settings", action: toggleSettings)
                    .keyboardShortcut(",")
            }
        }
    }

    private func headerButton(_ symbol: String, active: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(active ? Color.accentColor : .secondary)
                .frame(width: 24, height: 24)
                .background(Color.primary.opacity(active ? 0.10 : 0.0001), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: - Primary Mixer & Idle State

    private var mixerPane: some View {
        VStack(spacing: 14) {
            if store.state.channels.isEmpty {
                idleEmptyCard
            } else {
                ForEach(store.state.channels) { ch in
                    AppChannelRow(channel: ch, store: store)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(selectedID == ch.id && mixerFocused ? 0.14 : 0),
                                    in: RoundedRectangle(cornerRadius: 8))
                        .padding(.horizontal, -6)
                        .padding(.vertical, -4)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var idleEmptyCard: some View {
        VStack(spacing: 4) {
            Image(systemName: "speaker.wave.2")
                .font(.system(size: 18))
                .foregroundStyle(.tertiary)
            Text("Nothing is playing")
                .font(.system(size: 12, weight: .medium))
            Text("Apps appear here when they play sound.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
    }

    // MARK: - Silent-Tap Guard

    private func silentTapBanner(bundleID: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Taper can't hear \(store.state.channels.first { $0.id == bundleID }?.displayName ?? bundleID) yet")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.red)
            Text("Taper received only silence, so it stepped aside and your apps play normally. Allow Taper under Privacy & Security → Screen & System Audio Recording (System Audio Recording Only). Taper checks again on its own when an app starts playing, or press Retry.")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Button("Open Privacy & Security…") { PrivacySettings.open() }
                Button("Retry") { store.retryTaps() }
            }
            .controlSize(.mini)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
    }
}

@available(macOS 14.2, *)
struct AppChannelRow: View {
    let channel: AppChannelState
    @ObservedObject var store: MixerStore

    @Environment(\.colorScheme) private var colorScheme

    private var deviceName: String? {
        guard channel.deviceUID != "default" else { return nil }
        return store.state.outputDevices.first { $0.id == channel.deviceUID }?.name ?? "Disconnected device"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(nsImage: TaperTokens.appIcon(forBundleID: channel.id))
                    .resizable()
                    .frame(width: 20, height: 20)

                VStack(alignment: .leading, spacing: 0) {
                    Text(channel.displayName)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                    if let deviceName {
                        Label(deviceName, systemImage: "hifispeaker")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if channel.isSoloed {
                    pill("Solo", color: TaperTokens.soloGold)
                } else if channel.isDucked {
                    pill("Ducked", color: TaperTokens.duckIndigo)
                }

                Spacer(minLength: 4)

                Text(channel.muted ? "Muted" : "\(Int(round(channel.volume * 100)))%")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(channel.volume > 1.0 && !channel.muted ? TaperTokens.boostColor(for: colorScheme) : .secondary)

                rowMenu
            }

            MagneticFader(
                value: channel.volume,
                maxGain: store.state.config.audio.maxGain,
                muted: channel.effectiveMuted,
                level: store.state.config.ui.showMeters ? channel.peakLevel : 0,
                onChange: { store.send(.setVolume(bundleID: channel.id, volume: $0)) },
                onToggleMute: { store.send(.toggleMute(bundleID: channel.id)) }
            )
        }
        .opacity(channel.effectiveMuted && !channel.muted ? 0.55 : 1.0) // silenced by another app's Solo
    }

    private var rowMenu: some View {
        Menu {
            Button(channel.isSoloed ? "Unsolo" : "Solo") { store.send(.toggleSolo(bundleID: channel.id)) }
            Button(channel.muted ? "Unmute" : "Mute") { store.send(.toggleMute(bundleID: channel.id)) }
            Button("Reset to 100%") { store.send(.setVolume(bundleID: channel.id, volume: 1.0)) }
            Divider()
            Picker("Output", selection: Binding(
                get: { channel.deviceUID },
                set: { store.send(.setOutputDevice(bundleID: channel.id, deviceUID: $0)) }
            )) {
                Text("System Default").tag("default")
                ForEach(store.state.outputDevices) { dev in
                    Text(dev.name).tag(dev.id)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Solo, mute and output device")
    }

    private func pill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}
