import SwiftUI
import AppKit
import TaperDomain
import TaperComposition

@MainActor
@available(macOS 14.2, *)
final class FloatingWindowController: ObservableObject {
    @Published var isPinnedVisible: Bool = false

    private var pinnedPanel: NSPanel?
    private var hudPanel: NSPanel?
    private var hudDismissWorkItem: DispatchWorkItem?
    private var avalanchePanel: NSPanel?

    func togglePinnedPanel(store: MixerStore) {
        if let panel = pinnedPanel, panel.isVisible {
            panel.orderOut(nil)
            isPinnedVisible = false
            return
        }

        let content = PinnedMiniMixerView(store: store) { [weak self] opacity in
            self?.pinnedPanel?.alphaValue = opacity
        } onClose: { [weak self] in
            self?.pinnedPanel?.orderOut(nil)
            self?.isPinnedVisible = false
        }

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: TaperTokens.pinnedMiniWidth, height: 240),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.isMovableByWindowBackground = true
        panel.contentView = NSHostingView(rootView: content)
        panel.center()
        panel.orderFront(nil)

        pinnedPanel = panel
        isPinnedVisible = true
    }

    func showHUD(title: String, subtitle: String, volumeRatio: Float?, surface: String = "auto") {
        hudDismissWorkItem?.cancel()

        let hudView = EphemeralHUDView(
            title: title,
            subtitle: subtitle,
            volumeRatio: volumeRatio,
            surface: surface
        )

        if hudPanel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: TaperTokens.hudWidth, height: 140),
                styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered,
                defer: false
            )
            panel.level = .statusBar
            panel.ignoresMouseEvents = true
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            hudPanel = panel
        }

        hudPanel?.contentView = NSHostingView(rootView: hudView)
        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            let x = frame.midX - TaperTokens.hudWidth / 2
            let y = frame.minY + 96
            hudPanel?.setFrameOrigin(NSPoint(x: x, y: y))
        }
        hudPanel?.orderFrontRegardless()

        let work = DispatchWorkItem { [weak self] in
            self?.hudPanel?.orderOut(nil)
        }
        hudDismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    /// Slap-to-Shush holiday animation (Lab): click-through, full screen (also over full-screen
    /// video), self-dismisses after `ShushOverlay.duration`.
    func showShush(style: String, appName: String) {
        avalanchePanel?.orderOut(nil)
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let panel = NSPanel(contentRect: screen.frame, styleMask: [.nonactivatingPanel, .borderless],
                            backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = NSHostingView(rootView: ShushOverlay(style: style, appName: appName, start: Date()))
        panel.setFrame(screen.frame, display: false)
        panel.orderFrontRegardless()
        avalanchePanel = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + ShushOverlay.duration) { [weak self, weak panel] in
            panel?.orderOut(nil)
            if self?.avalanchePanel === panel { self?.avalanchePanel = nil }
        }
    }
}

@available(macOS 14.2, *)
struct PinnedMiniMixerView: View {
    @ObservedObject var store: MixerStore
    let onOpacityChange: (Double) -> Void
    let onClose: () -> Void

    @State private var opacity: Double = 1.0
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        TaperShellContainer(surfacePreference: store.state.config.ui.surface) {
            VStack(spacing: 7) {
                HStack {
                    Label("Taper Mini", systemImage: "pin.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                if store.state.channels.isEmpty {
                    Text("No active audio apps")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                } else {
                    CappedScroll(maxHeight: TaperTokens.maxScrollHeight * 0.6) {
                    VStack(spacing: 7) {
                    ForEach(store.state.channels) { ch in
                        HStack(spacing: 7) {
                            Button {
                                store.send(.toggleMute(bundleID: ch.id))
                            } label: {
                                Circle()
                                    .fill(ch.effectiveMuted ? Color.red : Color.green)
                                    .frame(width: 9, height: 9)
                            }
                            .buttonStyle(.plain)

                            Text(ch.displayName)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                            Spacer()
                            Text(ch.muted ? "Mute" : "\(Int(round(ch.volume * 100)))%")
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundStyle(ch.volume > 1.0 && !ch.muted ? TaperTokens.boostColor(for: colorScheme) : .primary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
                    }
                    }
                    }
                }

                HStack(spacing: 6) {
                    Image(systemName: "circle.lefthalf.filled")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Slider(value: $opacity, in: 0.45...1.0)
                        .controlSize(.mini)
                        .onChange(of: opacity) { _, newVal in
                            onOpacityChange(newVal)
                        }
                }
                .padding(.top, 2)
            }
            .padding(10)
            .frame(width: TaperTokens.pinnedMiniWidth)
        }
    }
}

struct EphemeralHUDView: View {
    let title: String
    let subtitle: String
    let volumeRatio: Float?
    let surface: String

    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        TaperShellContainer(surfacePreference: surface) {
            content
        }
    }

    private var content: some View {
        VStack(spacing: 7) {
                Image(systemName: volumeRatio == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                if let ratio = volumeRatio {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.primary.opacity(0.14))
                            Capsule()
                                .fill(ratio > (1.0 / 1.5) ? TaperTokens.boostColor(for: colorScheme) : Color.accentColor)
                                .frame(width: max(0, min(geo.size.width, geo.size.width * CGFloat(ratio))))
                        }
                    }
                    .frame(height: 6)
                    .padding(.top, 2)
                }
            }
            .padding(14)
            .frame(width: TaperTokens.hudWidth)
    }
}
