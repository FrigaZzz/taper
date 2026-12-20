import SwiftUI

/// Avalanche pieces: crack renderer, lobes, grain, sheen/glints, and the particle emitters.
enum AvalancheFX {
    // MARK: Cracks

    /// Main fracture: jagged polyline across the top (left → right) plus 8 branches.
    static func mainCrack(w: Double, k: Double) -> (line: [CGPoint], branches: [[CGPoint]]) {
        let y0 = 64 * k, cx = w / 2
        var right: [CGPoint] = [], left: [CGPoint] = []
        for (dir, salt) in [(1.0, 700), (-1.0, 720)] {
            var p = CGPoint(x: cx, y: y0)
            var n = 0
            while abs(Double(p.x) - cx) < w / 2 + 60 {
                let len: Double = 18 + 16 * Ease.rnd(n, salt)
                let ang: Double = (Ease.rnd(n, salt + 1) - 0.5) * 1.22 - (Double(p.y) - y0) * 0.035
                p = CGPoint(x: Double(p.x) + dir * cos(ang) * len, y: Double(p.y) + sin(ang) * len)
                if dir > 0 { right.append(p) } else { left.append(p) }
                n += 1
            }
        }
        let line = left.reversed() + [CGPoint(x: cx, y: y0)] + right
        var branches: [[CGPoint]] = []
        for b in 0..<8 {
            var p = line[Int(Ease.rnd(b, 740) * Double(line.count - 2)) + 1]
            var pts = [p]
            var ang: Double = Double.pi / 2 + (Ease.rnd(b, 741) - 0.5) * 2.0
            let total: Double = 20 + 60 * Ease.rnd(b, 742)
            for s in 0..<3 {
                ang += (Ease.rnd(b * 3 + s, 743) - 0.5) * 0.8
                p = CGPoint(x: Double(p.x) + cos(ang) * total / 3, y: Double(p.y) + sin(ang) * total / 3 * 0.7)
                pts.append(p)
            }
            branches.append(pts)
        }
        return (line, branches)
    }

    static func slabLine(w: Double, y: Double, seed: Int) -> [CGPoint] {
        var pts: [CGPoint] = []
        var x = -60.0
        var n = 0
        while x < w + 60 {
            pts.append(CGPoint(x: x, y: y + (Ease.rnd(n, 760 + seed) - 0.5) * 20))
            x += 24 + 16 * Ease.rnd(n, 770 + seed)
            n += 1
        }
        pts.append(CGPoint(x: w + 60, y: y))
        return pts
    }

    /// Two-edge crack: frost glow (bounded blur band), `night` core, `ice` line 2 pt below. Grows from the centre.
    static func crack(_ ctx: inout GraphicsContext, _ f: AvalancheFrame, points: (line: [CGPoint], branches: [[CGPoint]]), y: Double,
                      progress: Double, fade: Double) {
        guard progress > 0, fade > 0.01 else { return }
        let cx = f.w / 2, ext = progress * (f.w / 2 + 60)
        var path = reveal(points.line, cx: cx, ext: ext)
        for b in points.branches where abs(Double(b[0].x) - cx) < ext {
            var bp = Path()
            bp.move(to: b[0])
            for p in b.dropFirst() { bp.addLine(to: p) }
            path.addPath(bp.trimmedPath(from: 0, to: Ease.clamp((ext - abs(Double(b[0].x) - cx)) / 120)))
        }
        path = path.offsetBy(dx: 0, dy: y)
        let ys = points.line.map { Double($0.y) }
        let band = CGRect(x: -20, y: (ys.min() ?? 0) + y - 40, width: f.w + 40, height: 120)
        var c = ctx
        c.opacity *= fade
        var g = c
        g.clip(to: Path(band))
        g.addFilter(.blur(radius: 6))
        g.blendMode = .plusLighter
        g.drawLayer { l in l.stroke(path, with: .color(Pal.frost.opacity(0.85)), lineWidth: 6) }
        c.stroke(path.offsetBy(dx: 0, dy: 2), with: .color(Pal.ice), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        c.stroke(path, with: .color(Pal.night.opacity(0.75)), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
    }

    private static func reveal(_ pts: [CGPoint], cx: Double, ext: Double) -> Path {
        var path = Path()
        var started = false
        for (i, p) in pts.enumerated() {
            let inside = abs(Double(p.x) - cx) <= ext
            if inside && !started {
                if i > 0 { path.move(to: cut(pts[i - 1], p, x: cx - ext)); path.addLine(to: p) } else { path.move(to: p) }
                started = true
            } else if inside {
                path.addLine(to: p)
            } else if started {
                path.addLine(to: cut(pts[i - 1], p, x: cx + ext))
                break
            }
        }
        return path
    }

    private static func cut(_ a: CGPoint, _ b: CGPoint, x: Double) -> CGPoint {
        let dx = Double(b.x - a.x)
        let q = abs(dx) < 0.001 ? 0 : Ease.clamp((x - Double(a.x)) / dx)
        return CGPoint(x: Double(a.x) + dx * q, y: Double(a.y) + Double(b.y - a.y) * q)
    }

    // MARK: Body

    static func grain(_ ctx: inout GraphicsContext, _ f: AvalancheFrame, scroll: Double) {
        var lit = DotBatch(peak: 0.7), dim = DotBatch(peak: 0.35)
        let span = f.h + 300
        for i in 0..<420 {
            let x = Ease.rnd(i, 801) * f.w
            let y = Ease.rnd(i, 802) * span - span + scroll + 100
            let r = 0.5 + 0.5 * Ease.rnd(i, 803)
            if i % 2 == 0 { lit.disc(x, y, r, 0.7) } else { dim.disc(x, y, r, 0.35) }
        }
        lit.fill(&ctx, Pal.ice)
        dim.fill(&ctx, Pal.midSnow)
    }

    private static func lobe(_ i: Int, _ f: AvalancheFrame, count: Int, salt: Int) -> (x: Double, r0: Double, dx: Double, dy: Double, r: Double) {
        let r0: Double = (70 + 60 * Ease.rnd(i, salt)) * f.k
        let x: Double = (Double(i) + 0.5) / Double(count) * f.w + (Ease.rnd(i, salt + 1) - 0.5) * 40
        let fr: Double = 1.8 + 0.8 * Ease.rnd(i, salt + 2), ph = Ease.rnd(i, salt + 3) * 6.28
        let tt = f.still ? 0.4 : f.t
        let r: Double = r0 * (1 + 0.10 * sin(2 * Double.pi * 1.3 * tt + ph))
        return (x, r0, 16 * cos(2 * Double.pi * fr * tt + ph), 16 * sin(2 * Double.pi * fr * tt + ph), r)
    }

    static func frontLobes(_ ctx: inout GraphicsContext, _ f: AvalancheFrame, front: Double) {
        for i in 0..<18 {
            let l = lobe(i, f, count: 18, salt: 820)
            let g = 0.3 + 0.7 * Ease.seg(front, AvalancheFrame.ledge, 0.45 * f.h)
            let c = CGPoint(x: l.x + l.dx * g, y: front - 0.35 * l.r0 * g + l.dy * g)
            guard Double(c.y) - l.r < f.h + 30 else { continue }
            shadedLobe(&ctx, c, l.r * g, rimLower: true)
        }
    }

    static func bankLobes(_ ctx: inout GraphicsContext, _ f: AvalancheFrame, top: Double) {
        for i in 0..<18 {
            let l = lobe(i, f, count: 18, salt: 820)
            shadedLobe(&ctx, CGPoint(x: l.x, y: top + 0.45 * l.r0), l.r * 0.8, rimLower: false)
        }
    }

    static func backLobes(_ ctx: inout GraphicsContext, _ f: AvalancheFrame, front: Double) {
        for i in 0..<16 {
            let l = lobe(i, f, count: 16, salt: 860)
            let g = 0.3 + 0.7 * Ease.seg(front, AvalancheFrame.ledge, 0.45 * f.h)
            let c = CGPoint(x: l.x + 0.6 * l.dx * g + f.w / 32, y: front - 0.75 * l.r0 * g + 0.6 * l.dy * g)
            guard Double(c.y) - l.r < f.h + 30 else { continue }
            let p = Shapes.circle(c, l.r * g)
            ctx.fill(p, with: .color(Pal.midSnow))
            var m = ctx
            m.blendMode = .multiply
            m.fill(p, with: .radialGradient(Gradient(colors: [Pal.steel.opacity(0.3), Pal.steel.opacity(0)]),
                                            center: CGPoint(x: c.x, y: Double(c.y) + 0.55 * l.r * g), startRadius: 0, endRadius: l.r * g))
        }
    }

    private static func shadedLobe(_ ctx: inout GraphicsContext, _ c: CGPoint, _ r: Double, rimLower: Bool) {
        let p = Shapes.circle(c, r)
        ctx.fill(p, with: .color(Pal.snowLit))
        var m = ctx
        m.blendMode = .multiply
        m.fill(p, with: .radialGradient(Gradient(colors: [Pal.shadowSnow.opacity(0.45), Pal.shadowSnow.opacity(0)]),
                                        center: CGPoint(x: c.x, y: Double(c.y) + 0.55 * r), startRadius: 0, endRadius: 0.95 * r))
        let hc = CGPoint(x: Double(c.x) - 0.3 * r, y: Double(c.y) - 0.35 * r)
        ctx.fill(p, with: .radialGradient(Gradient(colors: [Pal.ice.opacity(0.8), Pal.ice.opacity(0)]), center: hc, startRadius: 0, endRadius: 0.6 * r))
        var rim = Path()
        rim.addArc(center: c, radius: r, startAngle: .degrees(rimLower ? 10 : 190), endAngle: .degrees(rimLower ? 170 : 350), clockwise: false)
        ctx.stroke(rim, with: .color(Pal.night.opacity(0.2)), lineWidth: 1.5)
    }

    static func sheenAndGlints(_ ctx: inout GraphicsContext, _ f: AvalancheFrame) {
        let t = f.t
        let q = Ease.inOutCubic(Ease.seg(t, 2.0, 2.8))
        if !f.still, q > 0, q < 1 {
            var s = ctx
            s.blendMode = .plusLighter
            s.translateBy(x: Ease.lerp(-200, f.w + 200, q), y: f.h / 2)
            s.rotate(by: .degrees(20))
            s.fill(Path(CGRect(x: -130, y: -f.h, width: 260, height: 2 * f.h)), with: .linearGradient(
                Gradient(colors: [Pal.ice.opacity(0), Pal.ice.opacity(0.18), Pal.ice.opacity(0)]), startPoint: CGPoint(x: -130, y: 0), endPoint: CGPoint(x: 130, y: 0)))
        }
        var cold = Path(), warm = Path()
        for i in 0..<40 {
            let ft = 1.5 + 1.3 * Ease.rnd(i, 881)
            let q = f.still ? (i % 4 == 0 ? 0.5 : 0) : (t - ft) / 0.15
            guard q > 0, q < 1 else { continue }
            let s: Double = sin(Double.pi * q) * (4 + 3 * Ease.rnd(i, 882))
            let c = CGPoint(x: Ease.rnd(i, 883) * f.w, y: 0.08 * f.h + Ease.rnd(i, 884) * 0.88 * f.h)
            if Ease.rnd(i, 885) < 0.3 { Shapes.sparkle(&warm, c, s * 1.4, 0) } else { Shapes.sparkle(&cold, c, s * 1.4, 0) }
        }
        ctx.stroke(cold, with: .color(Pal.steel.opacity(0.3)), lineWidth: 1)
        ctx.fill(cold, with: .color(Pal.ice))
        ctx.stroke(warm, with: .color(Color(hex: 0xC98A2B).opacity(0.5)), lineWidth: 1)
        ctx.fill(warm, with: .color(Pal.ember))
    }
}
