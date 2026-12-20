import SwiftUI
import TaperDomain

/// Control Center–style 0%–150% volume capsule: knobless fill, speaker glyph inside (tap to mute),
/// a subtle 100% unity detent, amber fill above unity, and a faint live level behind the fill.
struct MagneticFader: View {
    let value: Float          // 0.0 ... maxGain
    let maxGain: Float
    let muted: Bool
    var level: Float = 0      // live peak 0...1, drawn faintly behind the fill
    let onChange: (Float) -> Void
    var onToggleMute: () -> Void = {}

    @Environment(\.colorScheme) private var colorScheme
    private let height: CGFloat = 24

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let unityX = w * CGFloat(1.0 / maxGain)
            let fillX = max(height, CGFloat(min(max(value / maxGain, 0), 1)) * w)
            let fillColor: Color = muted ? .secondary.opacity(0.45) : (colorScheme == .dark ? .white.opacity(0.92) : .white)
            let boost = TaperTokens.boostColor(for: colorScheme)

            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(colorScheme == .dark ? 0.18 : 0.22)) // white fill needs a darker track in light mode

                if !muted && level > 0.001 {
                    Capsule()
                        .fill(Color.primary.opacity(0.10))
                        .frame(width: max(height, w * CGFloat(min(level, 1))))
                }

                Capsule()
                    .fill(fillColor)
                    .frame(width: min(fillX, max(height, unityX)))
                    .shadow(color: .black.opacity(0.10), radius: 1, y: 0.5)

                if !muted && fillX > unityX {
                    Capsule()
                        .fill(boost)
                        .frame(width: fillX - unityX + height / 2)
                        .offset(x: unityX - height / 2)
                }

                // 100% unity detent
                Capsule()
                    .fill(Color.primary.opacity(0.28))
                    .frame(width: 1.5, height: height * 0.45)
                    .offset(x: unityX - 0.75)

                Button(action: onToggleMute) {
                    Image(systemName: muted ? "speaker.slash.fill" : speakerGlyph)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(muted ? Color.secondary : Color.black.opacity(0.55))
                        .frame(width: height, height: height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(muted ? "Unmute" : "Mute")
            }
            .frame(height: height)
            .clipShape(Capsule())
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let ratio = Float(min(max(drag.location.x / w, 0), 1))
                        onChange(PerceptualGainCurve.snapVolume(ratio * maxGain, maxGain: maxGain))
                    }
            )
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Volume")
        .accessibilityValue(muted ? "Muted" : "\(Int(round(value * 100))) percent")
        .accessibilityAdjustableAction { direction in
            let step: Float = 0.05
            switch direction {
            case .increment: onChange(min(maxGain, value + step))
            case .decrement: onChange(max(0, value - step))
            @unknown default: break
            }
        }
    }

    private var speakerGlyph: String {
        switch value {
        case ..<0.01: return "speaker.fill"
        case ..<0.34: return "speaker.wave.1.fill"
        case ..<0.67: return "speaker.wave.2.fill"
        default: return "speaker.wave.3.fill"
        }
    }
}
