import SwiftUI
import AppKit

enum TaperTokens {
    static let popoverWidth: CGFloat = 340
    static let pinnedMiniWidth: CGFloat = 264
    static let hudWidth: CGFloat = 236

    static func shellRadius(matte: Bool) -> CGFloat { matte ? 14 : 16 }
    static func rowRadius(matte: Bool) -> CGFloat { matte ? 8 : 10 }
    static let pillRadius: CGFloat = 6

    static let boostLight = Color(hex: 0xD97706)
    static let boostDark = Color(hex: 0xF59E0B)
    static let duckIndigo = Color(hex: 0x5E5CE6)
    static let soloGold = Color(hex: 0xFFCC00)

    static func boostColor(for scheme: ColorScheme) -> Color {
        scheme == .dark ? boostDark : boostLight
    }

    static func rowFill(surface: String, scheme: ColorScheme, reduceTransparency: Bool) -> Color {
        if surface == "oled" { return Color(hex: 0x121214) }
        if surface == "matte" || reduceTransparency {
            return scheme == .dark ? Color(hex: 0x262629) : Color(hex: 0xEBEBED)
        }
        return scheme == .dark ? Color.white.opacity(0.075) : Color.black.opacity(0.055)
    }

    /// Tallest the popover body may get before it scrolls: rows are ~100pt, so a MacBook's
    /// ~950pt visible frame otherwise overflows off-screen at 7–8 audio apps.
    /// ponytail: uses the main screen, not the screen hosting the status item; fine for single displays.
    @MainActor static var maxScrollHeight: CGFloat {
        max(240, (NSScreen.main?.visibleFrame.height ?? 800) - 180)
    }

    /// Rows re-render up to 25×/s while meters run; icon lookup hits disk, so cache it.
    @MainActor private static var iconCache: [String: NSImage] = [:]

    @MainActor static func appIcon(forBundleID bundleID: String) -> NSImage {
        if let cached = iconCache[bundleID] { return cached }
        let icon: NSImage
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.icon {
            icon = running
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            icon = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            icon = NSImage(systemSymbolName: "waveform", accessibilityDescription: nil) ?? NSImage()
        }
        iconCache[bundleID] = icon
        return icon
    }
}

/// Sizes to its content until `maxHeight`, then scrolls. Measured in a single layout pass
/// (no preference round-trip), so the popover never opens at a stale height.
struct CappedScroll<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: Content
    @Environment(\.taperSnapshotMode) private var snapshotMode

    var body: some View {
        if snapshotMode {
            content // ImageRenderer cannot draw an (AppKit-backed) ScrollView
        } else {
            scrolling
        }
    }

    private var scrolling: some View {
        CappedHeightLayout(maxHeight: maxHeight) {
            content.fixedSize(horizontal: false, vertical: true).hidden() // measurer only
            ScrollView(.vertical) { content }
                .scrollBounceBehavior(.basedOnSize)
        }
    }
}

private struct CappedHeightLayout: Layout {
    let maxHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, maxHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: CGPoint(x: bounds.minX, y: -100_000), proposal: .zero)
        subviews[1].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// Adaptive shell surface:
/// - macOS 26+ (Swift 6.2 SDK): Native Liquid Glass (`.glassEffect`) inside `GlassEffectContainer`
/// - macOS 14.2–15: `NSVisualEffectView(.popover)` with hairline specular border
/// - Studio Matte (or macOS Reduce Transparency): Opaque `#F5F5F7` / `#1C1C1E`
/// - OLED True Black: `#000000`
struct TaperShellContainer<Content: View>: View {
    let surfacePreference: String
    /// Inside an NSPopover the window already provides shape + material (Liquid Glass on macOS 26):
    /// draw no second card (no glass-on-glass), only a full-bleed fill for Matte/OLED.
    var inPopover: Bool = false
    let content: Content

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(surfacePreference: String, inPopover: Bool = false, @ViewBuilder content: () -> Content) {
        self.surfacePreference = surfacePreference
        self.inPopover = inPopover
        self.content = content()
    }

    private var isOled: Bool { surfacePreference == "oled" }
    private var useMatte: Bool { surfacePreference == "matte" || reduceTransparency }
    private var matteFill: Color { colorScheme == .dark ? Color(hex: 0x1C1C1E) : Color(hex: 0xF5F5F7) }

    var body: some View {
        let radius = TaperTokens.shellRadius(matte: useMatte || isOled)
        if inPopover {
            if isOled {
                content.background(Color.black)
            } else if useMatte {
                content.background(matteFill)
            } else {
                content
            }
        } else if isOled {
            content
                .background(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Color.black)
                        .overlay(
                            RoundedRectangle(cornerRadius: radius, style: .continuous)
                                .strokeBorder(Color(hex: 0x262629), lineWidth: 1)
                        )
                )
        } else if useMatte {
            content
                .background(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(colorScheme == .dark ? Color(hex: 0x1C1C1E) : Color(hex: 0xF5F5F7))
                        .overlay(
                            RoundedRectangle(cornerRadius: radius, style: .continuous)
                                .strokeBorder(
                                    colorScheme == .dark ? Color(hex: 0x38383A) : Color(hex: 0xD8D8DC),
                                    lineWidth: 1
                                )
                        )
                )
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                GlassEffectContainer {
                    content
                        .glassEffect(.regular, in: .rect(cornerRadius: radius))
                }
            } else {
                fallbackGlass(radius: radius)
            }
            #else
            fallbackGlass(radius: radius)
            #endif
        }
    }

    private func fallbackGlass(radius: CGFloat) -> some View {
        content
            .background(
                VisualEffectSurface(material: .popover, blendingMode: .behindWindow)
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(
                                colorScheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.10),
                                lineWidth: 0.75
                            )
                    )
            )
    }
}

struct VisualEffectSurface: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

extension Color {
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

private struct TaperSnapshotModeKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var taperSnapshotMode: Bool {
        get { self[TaperSnapshotModeKey.self] }
        set { self[TaperSnapshotModeKey.self] = newValue }
    }
}
