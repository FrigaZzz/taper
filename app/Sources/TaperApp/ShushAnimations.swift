import SwiftUI
import AppKit

/// Full-screen Slap-to-Shush animations (Lab → Shush animation). Pure SwiftUI Canvas, no assets.
/// `lab.holidayTheme`: "snow-globe" (default) · "snowman" · "avalanche" · "none" (plain HUD).
/// Direction: docs/SHUSH_ANIMATIONS.md. Every frame is a pure function of `t`.
struct ShushOverlay: View {
    static let duration: TimeInterval = 3.8
    static let styles: [(id: String, name: String)] = [("snow-globe", "Snow globe"), ("snowman", "Snowman"), ("avalanche", "Avalanche")]

    let style: String
    let appName: String
    let start: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSince(start)
            if reduceMotion {
                Self.stillFrame(style: style, t: t, appName: appName)
            } else {
                Self.frame(style: style, t: t, appName: appName)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

extension ShushOverlay {
    /// One frame at time `t` (also used for dev snapshots). Styles stage their own exits; this only
    /// adds the 0.1 s safety fade (3.7–3.8 s).
    static func frame(style: String, t: Double, appName: String) -> some View {
        scene(style: style, t: t, appName: appName, still: false)
            .opacity(Ease.clamp((duration - t) / 0.1))
    }

    /// Reduce Motion: a single cross-dissolve of the settled key pose (in 0–0.35 s, hold, out 2.6–3.2 s).
    static func stillFrame(style: String, t: Double, appName: String) -> some View {
        let alpha = Ease.outExpo(t / 0.35) * (1 - Ease.inOutCubic((t - 2.6) / 0.6))
        let key: Double = style == "snowman" ? 2.0 : (style == "avalanche" ? 2.3 : 2.4)
        return scene(style: style, t: key, appName: appName, still: true).opacity(alpha)
    }

    @ViewBuilder private static func scene(style: String, t: Double, appName: String, still: Bool) -> some View {
        switch style {
        case "snowman": SnowmanScene(t: t, appName: appName, still: still)
        case "avalanche": AvalancheScene(t: t, appName: appName, still: still)
        default: SnowGlobeScene(t: t, appName: appName, still: still)
        }
    }
}

// MARK: - Palette (§2.1)

enum Pal {
    static let night = Color(hex: 0x0B1730)
    static let nightMid = Color(hex: 0x1A2F57)
    static let steel = Color(hex: 0x2B3D5C)
    static let shadowSnow = Color(hex: 0x6F86B3)
    static let midSnow = Color(hex: 0x9DB4D6)
    static let frost = Color(hex: 0xBFE3FF)
    static let snowLit = Color(hex: 0xEEF4FC)
    static let ice = Color.white
    static let ember = Color(hex: 0xFFC56B)
    static let emberHot = Color(hex: 0xFFE3A3)
    static let holly = Color(hex: 0xD7263D)
    static let cranberry = Color(hex: 0x7A0F1D)
    static let coal = Color(hex: 0x1B1F2A)
}

// MARK: - Easing, springs, hashing (§2.4)

enum Ease {
    static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    /// Normalised progress of `t` through [a, b].
    static func seg(_ t: Double, _ a: Double, _ b: Double) -> Double { clamp((t - a) / (b - a)) }
    static func lerp(_ a: Double, _ b: Double, _ p: Double) -> Double { a + (b - a) * p }

    /// CSS-style cubic-bezier(x1, y1, x2, y2) evaluated at progress x (bisection on x(s)).
    static func bezier(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ x: Double) -> Double {
        let x = clamp(x)
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        var lo = 0.0, hi = 1.0, s = x
        for _ in 0..<18 {
            let u = 1 - s
            let v: Double = 3 * u * u * s * x1 + 3 * u * s * s * x2 + s * s * s
            if v < x { lo = s } else { hi = s }
            s = (lo + hi) / 2
        }
        let u = 1 - s
        return 3 * u * u * s * y1 + 3 * u * s * s * y2 + s * s * s
    }
    static func outExpo(_ x: Double) -> Double { bezier(0.16, 1, 0.3, 1, x) }
    static func outQuint(_ x: Double) -> Double { bezier(0.22, 1, 0.36, 1, x) }
    static func inOutCubic(_ x: Double) -> Double { bezier(0.65, 0, 0.35, 1, x) }
    static func inQuint(_ x: Double) -> Double { bezier(0.64, 0, 0.78, 0, x) }
    static func gravity(_ x: Double) -> Double { bezier(0.55, 0, 1, 0.45, x) }
    static func backIn(_ x: Double) -> Double { bezier(0.36, 0, 0.66, -0.56, x) }
    static func outBack(_ x: Double) -> Double { bezier(0.34, 1.56, 0.64, 1, x) }

    /// Underdamped spring step response 0 → 1 (closed form, τ clamped at 0).
    static func spring(_ tau: Double, response: Double, damping z: Double) -> Double {
        guard tau > 0 else { return 0 }
        let w = 2 * Double.pi / response
        let wd = w * (1 - z * z).squareRoot()
        return 1 - exp(-z * w * tau) * (cos(wd * tau) + (z * w / wd) * sin(wd * tau))
    }

    /// Damped impulse (the spring's velocity, normalised so the first peak is 1): 0 → 1 → decaying ring.
    static func wobble(_ tau: Double, response: Double, damping z: Double) -> Double {
        guard tau > 0 else { return 0 }
        let w = 2 * Double.pi / response
        let wd = w * (1 - z * z).squareRoot()
        let tp = atan(wd / (z * w)) / wd
        let peak = exp(-z * w * tp) * sin(wd * tp)
        return exp(-z * w * tau) * sin(wd * tau) / peak
    }

    /// Deterministic 0…1 hash (splitmix64) so every particle keeps its own personality without RNG state.
    static func rnd(_ i: Int, _ k: Int) -> Double {
        var x = UInt64(bitPattern: Int64(i &* 0x9E37_79B9) ^ Int64(k &* 0x85EB_CA77 &+ 0x1234_5679))
        x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
        x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
        x ^= x >> 31
        return Double(x >> 11) / Double(UInt64(1) << 53)
    }

    /// Camera shake: A·env·(0.6 sin(2π·23t + φ1) + 0.4 sin(2π·31t + φ2)), env = e^(−(t−t0)/τ).
    static func shake(_ t: Double, from t0: Double, amp: Double, tau: Double, seed: Int = 0) -> CGSize {
        let dt = t - t0
        guard dt >= 0, amp > 0 else { return .zero }
        let env: Double = amp * exp(-dt / tau)
        let p = 2 * Double.pi
        let x: Double = 0.6 * sin(p * 23 * t + rnd(seed, 1) * p) + 0.4 * sin(p * 31 * t + rnd(seed, 2) * p)
        let y: Double = 0.6 * sin(p * 23 * t + rnd(seed, 3) * p) + 0.4 * sin(p * 31 * t + rnd(seed, 4) * p)
        return CGSize(width: env * x, height: env * y)
    }
}

// MARK: - Batched particles (§2.6: one Path per alpha bucket, one fill each)

struct DotBatch {
    private(set) var paths = [Path](repeating: Path(), count: 4)
    let peak: Double

    init(peak: Double = 1) { self.peak = peak }

    mutating func disc(_ x: Double, _ y: Double, _ r: Double, _ a: Double) {
        guard a > 0.02, r > 0.15 else { return }
        let i = min(3, max(0, Int((a / peak * 4).rounded(.up)) - 1))
        paths[i].addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }

    /// Soft disc: a faint full-size halo plus a 55% core (fake radial falloff, still batched).
    mutating func soft(_ x: Double, _ y: Double, _ r: Double, _ a: Double) {
        disc(x, y, r, a * 0.38)
        disc(x, y, r * 0.55, a)
    }

    func fill(_ ctx: inout GraphicsContext, _ color: Color) {
        for i in 0..<4 where !paths[i].isEmpty {
            ctx.fill(paths[i], with: .color(color.opacity(peak * Double(i + 1) / 4)))
        }
    }
}

enum Shapes {
    /// 4-point sparkle star.
    static func sparkle(_ p: inout Path, _ c: CGPoint, _ r: Double, _ rot: Double) {
        guard r > 0.3 else { return }
        let q = r * 0.2
        var pts: [CGPoint] = []
        for k in 0..<8 {
            let a = rot + Double(k) * Double.pi / 4
            let d = k % 2 == 0 ? r : q
            pts.append(CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d))
        }
        p.addLines(pts)
        p.closeSubpath()
    }

    /// Six-spoke snowflake with V-branches (stroked; batchable unlike SF Symbols).
    static func snowflake(_ p: inout Path, _ c: CGPoint, _ r: Double, _ rot: Double) {
        for k in 0..<6 {
            let a = rot + Double(k) * Double.pi / 3
            let tip = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
            p.move(to: c)
            p.addLine(to: tip)
            let m = CGPoint(x: c.x + cos(a) * r * 0.55, y: c.y + sin(a) * r * 0.55)
            for s in [-1.0, 1.0] {
                p.move(to: m)
                p.addLine(to: CGPoint(x: m.x + cos(a + s * 0.8) * r * 0.32, y: m.y + sin(a + s * 0.8) * r * 0.32))
            }
        }
    }

    static func circle(_ c: CGPoint, _ r: Double) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    }
}

// MARK: - Shared staging (§2.2, §2.3)

enum Stage {
    /// Spotlight scrim: `night` radial 0.52 → 0.34 (0.45·M) → 0.14 (0.85·M).
    static func scrim(_ ctx: inout GraphicsContext, _ size: CGSize, center: CGPoint, alpha: Double, core: Double = 0.52) {
        guard alpha > 0.005 else { return }
        let m = Double(max(size.width, size.height))
        let g = Gradient(stops: [
            .init(color: Pal.night.opacity(core * alpha), location: 0),
            .init(color: Pal.night.opacity(0.34 * alpha), location: 0.45 / 0.85),
            .init(color: Pal.night.opacity(0.14 * alpha), location: 1),
        ])
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(g, center: center, startRadius: 0, endRadius: 0.85 * m))
    }

    static func heroSize(_ w: Double) -> Double { min(0.135 * w, 230) }
}

enum Caption {
    static var greeting: String { Locale.current.language.languageCode == .italian ? "Buon Natale" : "Merry Christmas" }
    static func subtitle(_ appName: String) -> String { "\(greeting) · \(appName) muted" }
}

/// Toast plate: the legibility guarantee on any background (§2.3).
enum ToastPlate {
    static func draw(_ ctx: inout GraphicsContext, center: CGPoint, screenWidth: Double, appName: String,
                     alpha: Double, tracking: Double = 0.01) {
        guard alpha > 0.01 else { return }
        let fs: Double = min(34, max(24, 0.019 * screenWidth))
        let font = Font.system(size: fs, weight: .semibold, design: .rounded)
        let icon = Text(Image(systemName: "speaker.slash.fill")).font(.system(size: fs * 0.76, weight: .semibold)).foregroundStyle(Pal.frost)
        let greet = Text(Caption.greeting).font(font).tracking(fs * tracking).foregroundStyle(Pal.ember)
        let rest = Text(" · \(appName) muted").font(font).tracking(fs * tracking).foregroundStyle(Pal.ice.opacity(0.92))
        let text = ctx.resolve(icon + Text("  ").font(font) + greet + rest)
        let sz = text.measure(in: CGSize(width: 4000, height: 400))
        let rect = CGRect(x: center.x - sz.width / 2 - 18, y: center.y - sz.height / 2 - 10, width: sz.width + 36, height: sz.height + 20)
        var c = ctx
        c.opacity *= alpha
        for k in 1...4 { // soft outer shadow without a blur layer
            let d = Double(k) * 4
            let r = rect.insetBy(dx: -d, dy: -d).offsetBy(dx: 0, dy: 5)
            c.fill(Path(roundedRect: r, cornerRadius: r.height / 2), with: .color(Pal.night.opacity(0.09)))
        }
        let cap = Path(roundedRect: rect, cornerRadius: rect.height / 2)
        c.fill(cap, with: .color(Pal.night.opacity(0.78)))
        c.stroke(cap, with: .color(Pal.frost.opacity(0.35)), lineWidth: 1)
        c.draw(text, at: center, anchor: .center)
    }

    /// Standard entrance (§2.3): y +14 → 0, α 0 → 1, tracking +12% → +1% over 0.45 s, outExpo.
    static func entrance(_ t: Double, start: Double) -> (alpha: Double, dy: Double, tracking: Double) {
        let p = Ease.outExpo((t - start) / 0.45)
        return (p, 14 * (1 - p), Ease.lerp(0.12, 0.01, p))
    }
}

// MARK: - Hero word "Shhh…" (§2.3): per-glyph resolved text, four passes

struct GlyphPose {
    var dx = 0.0, dy = 0.0, scale = 1.0, alpha = 1.0, blur = 0.0, rot = 0.0
}

struct HeroWord {
    static let chars = ["S", "h", "h", "h", "…"]
    let glyphs: [GraphicsContext.ResolvedText]
    let offsets: [Double]
    let widths: [Double]
    let width: Double
    let height: Double
    let size: Double

    init(_ ctx: GraphicsContext, size: Double) {
        self.size = size
        let font = Font.system(size: size, weight: .heavy, design: .rounded)
        glyphs = Self.chars.map { ctx.resolve(Text($0).font(font).foregroundStyle(.white)) }
        let sizes = glyphs.map { $0.measure(in: CGSize(width: 2000, height: 2000)) }
        let track = -0.015 * size
        widths = sizes.map { Double($0.width) }
        let hs: [Double] = sizes.map { Double($0.height) }
        height = hs.max() ?? size
        let total: Double = widths.reduce(0, +) + track * Double(widths.count - 1)
        var x = -total / 2
        var o: [Double] = []
        for wd in widths { o.append(x + wd / 2); x += wd + track }
        offsets = o
        width = total
    }

    func bbox(at c: CGPoint, pad: Double) -> CGRect {
        CGRect(x: c.x - width / 2 - pad, y: c.y - height / 2 - pad, width: width + 2 * pad, height: height + 2 * pad)
    }

    /// Lit hero: shadow + gradient fill, top inner highlight, frost glow.
    func draw(_ ctx: inout GraphicsContext, at c: CGPoint, glow: Double = 0.55, pose: (Int) -> GlyphPose) {
        let poses = glyphs.indices.map(pose)
        guard poses.contains(where: { $0.alpha > 0.01 }) else { return }
        var bounds = bbox(at: c, pad: 70)
        for (i, p) in poses.enumerated() where p.alpha > 0.01 {
            let r = CGRect(x: c.x + offsets[i] + p.dx - widths[i], y: c.y + p.dy - height, width: widths[i] * 2, height: height * 2)
            bounds = bounds.union(r)
        }
        var base = ctx
        base.clip(to: Path(bounds))
        var s = base
        s.addFilter(.shadow(color: Pal.night.opacity(0.55), radius: 18, x: 0, y: 8))
        s.drawLayer { l in
            fillGradient(&l, at: c, colors: [Pal.ice, Color(hex: 0xD6E8FF)], bounds: bounds) { i in poses[i] }
        }
        var hl = base
        hl.blendMode = .plusLighter
        hl.opacity = 0.6
        hl.drawLayer { l in
            for i in poses.indices where poses[i].blur < 3 { place(&l, i, c, poses[i], .color(Pal.ice)) }
            l.blendMode = .destinationOut
            for i in poses.indices where poses[i].blur < 3 { place(&l, i, c, poses[i], .color(.black), dy: 2.5) }
        }
        var g = base
        g.addFilter(.blur(radius: 22))
        g.blendMode = .plusLighter
        g.opacity = glow
        g.drawLayer { l in
            for i in poses.indices { place(&l, i, c, poses[i], .color(Pal.frost)) }
        }
    }

    /// Glyphs as a mask (pose alpha/blur included) filled with a vertical gradient in word space.
    func fillGradient(_ ctx: inout GraphicsContext, at c: CGPoint, colors: [Color], bounds: CGRect, pose: (Int) -> GlyphPose) {
        ctx.drawLayer { l in
            l.clipToLayer { m in
                for i in glyphs.indices { place(&m, i, c, pose(i), .color(.black), blurred: true) }
            }
            l.fill(Path(bounds), with: .linearGradient(Gradient(colors: colors), startPoint: CGPoint(x: 0, y: Double(c.y) - height * 0.28),
                                                       endPoint: CGPoint(x: 0, y: Double(c.y) + height * 0.28)))
        }
    }

    /// Draws glyph `i` with its pose; `blurred` honours the pose's entrance/exit blur.
    func place(_ ctx: inout GraphicsContext, _ i: Int, _ c: CGPoint, _ p: GlyphPose, _ shading: GraphicsContext.Shading,
               dy: Double = 0, blurred: Bool = false) {
        guard p.alpha > 0.01 else { return }
        var g = ctx
        g.opacity *= p.alpha
        g.translateBy(x: c.x + offsets[i] + p.dx, y: c.y + p.dy + dy)
        if p.rot != 0 { g.rotate(by: .degrees(p.rot)) }
        if p.scale != 1 { g.scaleBy(x: p.scale, y: p.scale) }
        var r = glyphs[i]
        r.shading = shading
        if blurred && p.blur > 0.3 {
            g.addFilter(.blur(radius: p.blur))
            g.drawLayer { l in l.draw(r, at: .zero, anchor: .center) }
        } else {
            g.draw(r, at: .zero, anchor: .center)
        }
    }
}

/// Points sampled from the rendered word (snow-globe flake landing spots), at hero size 140 pt.
@MainActor
enum LetterPoints {
    nonisolated static let sampleSize: Double = 140
    /// ~900 points, centred on the word, plus each point's normalised x (0 = left edge).
    static let shhh: [CGPoint] = sample(size: sampleSize, step: 3, target: 900)

    static func sample(size: Double, step: Int, target: Int) -> [CGPoint] {
        let text = Text("Shhh…").font(.system(size: size, weight: .heavy, design: .rounded)).tracking(-0.015 * size).foregroundStyle(.white)
        let renderer = ImageRenderer(content: text)
        renderer.scale = 1
        guard let cg = renderer.cgImage else { return [] }
        let w = cg.width, h = cg.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        pixels.withUnsafeMutableBytes { buf in
            CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                .draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        var points: [CGPoint] = []
        for y in stride(from: 0, to: h, by: step) {
            for x in stride(from: (y / step) % 2 == 0 ? 0 : step / 2, to: w, by: step) where pixels[(y * w + x) * 4 + 3] > 150 {
                points.append(CGPoint(x: Double(x) - Double(w) / 2, y: Double(y) - Double(h) / 2))
            }
        }
        guard points.count > target else { return points }
        return (0..<target).map { points[$0 * points.count / target] }
    }
}
