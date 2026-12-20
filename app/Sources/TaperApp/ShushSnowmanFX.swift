import SwiftUI

/// Snowman scene effects: frost corners, snowfall planes, breath plume.
enum SnowmanFX {
    static func cornerTints(_ ctx: inout GraphicsContext, _ size: CGSize, alpha: Double) {
        guard alpha > 0.01 else { return }
        let w = Double(size.width), h = Double(size.height)
        let r = 0.28 * (w * w + h * h).squareRoot()
        for c in [CGPoint(x: 0, y: 0), CGPoint(x: w, y: 0), CGPoint(x: 0, y: h), CGPoint(x: w, y: h)] {
            ctx.fill(Path(CGRect(x: Double(c.x) - r, y: Double(c.y) - r, width: 2 * r, height: 2 * r)),
                     with: .radialGradient(Gradient(colors: [Color(hex: 0xDCEFFF).opacity(0.32 * alpha), Color(hex: 0xDCEFFF).opacity(0)]),
                                           center: c, startRadius: 0, endRadius: r))
        }
    }

    /// Branching frost crystals, one batched path per corner (4 levels, 34 segments), grown with trim.
    static func crystals(_ ctx: inout GraphicsContext, _ size: CGSize, trim: Double, k: Double) {
        guard trim > 0.005 else { return }
        let w = Double(size.width), h = Double(size.height)
        var all = Path()
        for (n, (cx, cy, sx, sy)) in [(0.0, 0.0, 1.0, 1.0), (w, 0, -1, 1), (0, h, 1, -1), (w, h, -1, -1)].enumerated() {
            let tree = crystalTree(seed: n, k: k).trimmedPath(from: 0, to: trim)
            all.addPath(tree, transform: CGAffineTransform(a: sx, b: 0, c: 0, d: sy, tx: cx, ty: cy))
        }
        ctx.stroke(all, with: .color(Pal.frost.opacity(0.5)), style: StrokeStyle(lineWidth: 4, lineCap: .round))
        ctx.stroke(all, with: .color(Pal.ice.opacity(0.75)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
    }

    /// Corner-local tree (corner at origin, growing into +x/+y), segments ordered by level so trim grows outward.
    static func crystalTree(seed: Int, k: Double) -> Path {
        let lengths: [Double] = [74, 52, 36, 22].map { $0 * k }
        var level: [(CGPoint, Double)] = []
        var path = Path()
        var count = 0
        for (j, a) in [10.0, 45.0, 80.0].enumerated() {
            let ang = (a + (Ease.rnd(seed * 7 + j, 901) - 0.5) * 10) * Double.pi / 180
            let start = CGPoint(x: j == 2 ? 0 : 6, y: j == 0 ? 0 : 6)
            let end = CGPoint(x: Double(start.x) + cos(ang) * lengths[0] * 1.4, y: Double(start.y) + sin(ang) * lengths[0] * 1.4)
            path.move(to: start); path.addLine(to: end)
            level.append((end, ang)); count += 1
        }
        for l in 1..<4 {
            var next: [(CGPoint, Double)] = []
            for (i, (p, ang)) in level.enumerated() {
                for side in [-1.0, 1.0] {
                    if l == 3 && Ease.rnd(seed * 97 + i * 2 + (side > 0 ? 1 : 0), 907) > 0.54 { continue }
                    if count >= 34 { break }
                    let spread = (28 + 14 * Ease.rnd(seed * 31 + i * 2 + l * 101 + (side > 0 ? 1 : 0), 911)) * Double.pi / 180
                    let a2 = ang + side * spread
                    let len = lengths[l] * (0.8 + 0.4 * Ease.rnd(seed + i * 13 + l * 7, 913))
                    let e = CGPoint(x: Double(p.x) + cos(a2) * len, y: Double(p.y) + sin(a2) * len)
                    path.move(to: p); path.addLine(to: e)
                    next.append((e, a2)); count += 1
                }
            }
            level = next
        }
        return path
    }

    /// Far (300) + mid (220, twinkle, sway, 15% snowflakes) + foreground bokeh (12).
    static func snowfall(_ ctx: inout GraphicsContext, _ size: CGSize, t: Double, alpha: Double, still: Bool, far: Bool) {
        guard alpha > 0.01 else { return }
        let w = Double(size.width), h = Double(size.height)
        let tt = still ? 1.2 : t
        func wrapY(_ y: Double) -> Double { (y.truncatingRemainder(dividingBy: h + 60) + h + 60).truncatingRemainder(dividingBy: h + 60) - 30 }
        if far {
            var dots = DotBatch(peak: 0.45)
            for i in 0..<300 {
                let x = Ease.rnd(i, 501) * w + 6 * sin(tt * 0.9 + Double(i))
                let y = wrapY(Ease.rnd(i, 502) * h + tt * (25 + 20 * Ease.rnd(i, 503)))
                dots.disc(x, y, 0.5 + 0.6 * Ease.rnd(i, 504), 0.4 * alpha)
            }
            dots.fill(&ctx, Pal.ice)
            return
        }
        var dots = DotBatch(), halos = DotBatch(peak: 0.25), flakes = Path()
        for i in 0..<220 {
            let r1 = Ease.rnd(i, 511), r2 = Ease.rnd(i, 512), r3 = Ease.rnd(i, 513)
            let x: Double = r1 * w + 14 * sin(2 * Double.pi * (0.4 + 0.4 * r2) * tt + r3 * 6.28)
            let y: Double = wrapY(Ease.rnd(i, 514) * h + tt * (60 + 50 * r2))
            let a: Double = alpha * (0.85 + 0.15 * r3) * (0.78 + 0.22 * sin(2 * Double.pi * (1.2 + 1.6 * r3) * tt + r1 * 6.28))
            if r3 < 0.15 {
                Shapes.snowflake(&flakes, CGPoint(x: x, y: y), 3.5 + 2.5 * r2, r1 * 6.28 + (0.35 + 0.7 * r2) * tt)
            } else {
                let s: Double = 1.25 + 1.5 * r2
                if s >= 2 { halos.disc(x, y, s + 0.5, 0.25 * alpha) }
                dots.soft(x, y, s, a)
            }
        }
        halos.fill(&ctx, Pal.night)
        dots.fill(&ctx, Pal.ice)
        var fl = ctx
        fl.opacity = alpha
        fl.stroke(flakes, with: .color(Pal.night.opacity(0.25)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        fl.stroke(flakes, with: .color(Pal.ice), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        for i in 0..<12 {
            let r: Double = 9 + 12 * Ease.rnd(i, 521)
            let x: Double = Ease.rnd(i, 522) * w + 20 * sin(tt * 0.8 + Double(i))
            let y: Double = wrapY(Ease.rnd(i, 523) * h + tt * (150 + 70 * Ease.rnd(i, 524)))
            ctx.fill(Shapes.circle(CGPoint(x: x, y: y), r), with: .radialGradient(
                Gradient(colors: [Pal.ice.opacity(0.18 * alpha), Pal.ice.opacity(0.11 * alpha), Pal.ice.opacity(0)]),
                center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
        }
    }

    /// Breath plume: 90 frost puffs from the mouth, up-left, drag + curl, grow 3 → 14 pt.
    static func breath(_ ctx: inout GraphicsContext, t: Double, mouth: CGPoint) {
        var puffs = DotBatch(peak: 0.7)
        for i in 0..<90 {
            let spawn = 1.20 + 0.35 * Ease.rnd(i, 601)
            let life = min(0.7 + 0.3 * Ease.rnd(i, 602), 1.90 - spawn) // last puff dead by 1.90
            let q = (t - spawn) / life
            guard q > 0, q < 1 else { continue }
            let tau = t - spawn
            let a: Double = (-160 + (Ease.rnd(i, 603) * 2 - 1) * 18) * Double.pi / 180
            let v0: Double = 280 + 240 * Ease.rnd(i, 604)
            let d: Double = v0 / 2.6 * (1 - exp(-2.6 * tau))
            var x: Double = Double(mouth.x) + cos(a) * d
            var y: Double = Double(mouth.y) + sin(a) * d
            x += 12 * sin(y * 0.012 + t * 1.1) * q
            y += 12 * cos(x * 0.012 - t * 1.1) * q
            let s: Double = 1.5 + 5.5 * Ease.outQuint(q)
            let al: Double = q < 0.15 ? 0.7 * q / 0.15 : 0.7 * max(0, 1 - (q - 0.15) / 0.70)
            puffs.soft(x, y, s, al)
        }
        puffs.fill(&ctx, Pal.frost)
    }
}
