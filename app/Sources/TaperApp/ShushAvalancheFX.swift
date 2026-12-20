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

    static func reveal(_ pts: [CGPoint], cx: Double, ext: Double) -> Path {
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
            if i % 2 == 0 { lit.disc(x, y, 0.5 + 0.5 * Ease.rnd(i, 803), 0.7) } else { dim.disc(x, y, 0.75 + 0.5 * Ease.rnd(i, 803), 0.5) }
        }
        lit.fill(&ctx, Pal.ice)
        dim.fill(&ctx, Pal.midSnow)
    }

    /// Snowfield form: 6 broad drift undulations + a 24 pt ambient-occlusion band along the screen top.
    static func surface(_ ctx: inout GraphicsContext, _ f: AvalancheFrame, scroll: Double) {
        for i in 0..<6 {
            let lambda: Double = 600 + 300 * Ease.rnd(i, 991), th: Double = 80 + 60 * Ease.rnd(i, 992)
            let yc: Double = (Double(i) + 0.5) / 6 * f.h + scroll - f.h - 200, ph = Ease.rnd(i, 993) * 6.28
            var band = Path()
            band.move(to: CGPoint(x: -60, y: yc))
            for x in stride(from: -60.0, through: f.w + 60, by: 24) { band.addLine(to: CGPoint(x: x, y: yc + 30 * sin(x / lambda * 2 * Double.pi + ph))) }
            for x in stride(from: f.w + 60, through: -60.0, by: -24) { band.addLine(to: CGPoint(x: x, y: yc + th + 30 * sin(x / lambda * 2 * Double.pi + ph + 0.8))) }
            band.closeSubpath()
            ctx.fill(band, with: .linearGradient(Gradient(colors: [Pal.shadowSnow.opacity(0), Pal.shadowSnow.opacity(0.06), Pal.shadowSnow.opacity(0)]),
                                                 startPoint: CGPoint(x: 0, y: yc - 30), endPoint: CGPoint(x: 0, y: yc + th + 30)))
        }
        ctx.fill(Path(CGRect(x: -60, y: 0, width: f.w + 120, height: 24)), with: .linearGradient(
            Gradient(colors: [Pal.shadowSnow.opacity(0.25), Pal.shadowSnow.opacity(0)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: 24)))
    }

    private static func lobe(_ i: Int, _ f: AvalancheFrame, count: Int, salt: Int) -> (x: Double, r0: Double, dx: Double, dy: Double, r: Double) {
        let r0: Double = (70 + 60 * Ease.rnd(i, salt)) * f.k
        let x: Double = (Double(i) + 0.5) / Double(count) * f.w + (Ease.rnd(i, salt + 1) - 0.5) * 40
        let fr: Double = 1.8 + 0.8 * Ease.rnd(i, salt + 2), ph = Ease.rnd(i, salt + 3) * 6.28
        let tt = f.still ? 0.4 : f.t
        let r: Double = r0 * (1 + 0.10 * sin(2 * Double.pi * 1.3 * tt + ph))
        return (x, r0, 16 * cos(2 * Double.pi * fr * tt + ph), 16 * sin(2 * Double.pi * fr * tt + ph), r)
    }

    /// Churning cauliflower front: 18 main lobes (ragged ±40 pt), 14 lead lobes protruding ahead and 26 sub-lobes
    /// on the upper contour, merged into ONE silhouette shaded by a single vertical gradient. Highlights are soft
    /// radials only (no strokes); a 3 pt `steel` underside lip gives the contact edge. Ledge = the same at ×0.4.
    static func frontLobes(_ ctx: inout GraphicsContext, _ f: AvalancheFrame, front: Double) {
        let g = 0.4 + 0.6 * Ease.seg(front, AvalancheFrame.ledge, 0.45 * f.h)
        let tt = f.still ? 0.4 : f.t
        var lobes: [(c: CGPoint, r: Double)] = []
        func churn(_ i: Int, _ salt: Int) -> (dx: Double, dy: Double, breathe: Double) {
            let ph = Ease.rnd(i, salt) * 6.28, fr = 1.8 + 0.8 * Ease.rnd(i, salt + 1)
            let slip: Double = 22 * ((tt + Ease.rnd(i, salt + 2)).truncatingRemainder(dividingBy: 1)) // forward-and-down slip, reset by hash
            return (16 * cos(2 * Double.pi * fr * tt + ph), 16 * sin(2 * Double.pi * fr * tt + ph) + slip, 1 + 0.10 * sin(2 * Double.pi * 1.3 * tt + ph))
        }
        var mains: [(c: CGPoint, r: Double)] = []
        for i in 0..<18 {
            let r0: Double = (70 + 60 * Ease.rnd(i, 820)) * f.k * g
            let ch = churn(i, 821)
            let x: Double = (Double(i) + 0.5) / 18 * f.w + (Ease.rnd(i, 824) - 0.5) * 40
            let y: Double = front - 0.45 * r0 + (Ease.rnd(i, 825) - 0.5) * 80 * g + (ch.dy - 11) * g
            mains.append((CGPoint(x: x + ch.dx * g, y: y), r0 * ch.breathe))
        }
        lobes += mains
        for i in 0..<14 {
            let r: Double = (50 + 40 * Ease.rnd(i, 830)) * f.k * g
            let ch = churn(i, 831)
            let x: Double = (Double(i) + Ease.rnd(i, 834)) / 14 * f.w
            let y: Double = front + (30 + 50 * Ease.rnd(i, 835)) * g - r + (ch.dy - 11) * g
            lobes.append((CGPoint(x: x + ch.dx * g, y: y), r * ch.breathe))
        }
        for i in 0..<26 {
            let m = mains[i % 18]
            let a: Double = (200 + 140 * Ease.rnd(i, 840)) * Double.pi / 180
            let r: Double = (22 + 26 * Ease.rnd(i, 841)) * f.k * g * churn(i, 842).breathe
            lobes.append((CGPoint(x: Double(m.c.x) + cos(a) * m.r * 0.85, y: Double(m.c.y) + sin(a) * m.r * 0.85), r))
        }
        lobes = lobes.filter { Double($0.c.y) - $0.r < f.h + 30 }
        guard !lobes.isEmpty else { return }
        var shape = Path()
        for l in lobes { shape.addPath(Shapes.circle(l.c, l.r)) }
        var lip = ctx
        lip.clip(to: Path(CGRect(x: -100, y: front - 60 * g, width: f.w + 200, height: f.h + 400)))
        lip.fill(shape.offsetBy(dx: 0, dy: 3), with: .color(Pal.steel.opacity(0.5)))
        ctx.fill(shape, with: .linearGradient(Gradient(stops: [
            .init(color: Pal.snowLit, location: 0), .init(color: Color(hex: 0xC9D8EE), location: 0.62), .init(color: Pal.shadowSnow.opacity(0.9), location: 1),
        ]), startPoint: CGPoint(x: 0, y: front - 220 * g), endPoint: CGPoint(x: 0, y: front + 60 * g)))
        var soft = ctx
        soft.clip(to: shape)
        for l in lobes {
            let hc = CGPoint(x: Double(l.c.x) - 0.3 * l.r, y: Double(l.c.y) - 0.35 * l.r)
            soft.fill(Shapes.circle(hc, 0.55 * l.r), with: .radialGradient(Gradient(colors: [Pal.ice.opacity(0.30), Pal.ice.opacity(0)]),
                                                                          center: hc, startRadius: 0, endRadius: 0.55 * l.r))
        }
        grain(&soft, f, scroll: front + 37)
    }

    /// Dark 2 pt `steel` hairline: the creak crack before the slabs part.
    static func hairline(_ ctx: inout GraphicsContext, _ f: AvalancheFrame, _ line: [CGPoint], progress: Double) {
        guard progress > 0 else { return }
        ctx.stroke(reveal(line, cx: f.w / 2, ext: progress * (f.w / 2 + 60)), with: .color(Pal.steel), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
    }

    /// Crumbling powder in the slab gaps: 40 falling particles + a 10 pt blurred `ice` strip per gap.
    static func gapPowder(_ ctx: inout GraphicsContext, _ f: AvalancheFrame, lines: [[CGPoint]], offset off: CGSize) {
        var dots = DotBatch(), halo = DotBatch(peak: 0.3)
        for (n, line) in lines.enumerated() {
            let y0 = Double(line[0].y) + off.height
            let upper = f.slabDrop(n, at: f.t), lower = f.slabDrop(n + 1, at: f.t)
            let gap = lower - upper
            guard gap > 1, y0 + upper < f.h + 40 else { continue }
            var strip = ctx
            strip.clip(to: Path(CGRect(x: -20, y: y0 + upper - 30, width: f.w + 40, height: gap + 60)))
            strip.addFilter(.blur(radius: 10))
            strip.drawLayer { l in
                l.fill(Path(CGRect(x: -20, y: y0 + upper + 8, width: f.w + 40, height: max(4, gap - 4))), with: .color(Pal.ice.opacity(0.35)))
            }
            for i in 0..<40 {
                let age = (f.t - 2.85 - 0.3 * Ease.rnd(i + 40 * n, 981))
                guard age > 0 else { continue }
                let x: Double = Ease.rnd(i + 40 * n, 982) * f.w
                let y: Double = y0 + upper + 14 + (40 + 80 * Ease.rnd(i + 40 * n, 983)) * age
                let r: Double = 1 + 1.5 * Ease.rnd(i + 40 * n, 984)
                halo.disc(x, y, r + 0.6, 0.25)
                dots.disc(x, y, r, 0.7)
            }
        }
        halo.fill(&ctx, Pal.night)
        dots.fill(&ctx, Pal.ice)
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

    static func sheenAndGlints(_ ctx: inout GraphicsContext, _ f: AvalancheFrame) {
        let t = f.t
        // Soft 420 pt sheen, peak α 0.12, on-screen from 2.05 s; the caller clips it to the snow body.
        let q = Ease.inOutCubic(Ease.seg(t, 2.0, 2.8))
        let fade = Ease.seg(t, 2.0, 2.1) * (1 - Ease.seg(t, 2.7, 2.8))
        if !f.still, fade > 0 {
            var s = ctx
            s.blendMode = .plusLighter
            s.opacity = fade
            s.translateBy(x: Ease.lerp(120, f.w + 40, q), y: f.h / 2)
            s.rotate(by: .degrees(20))
            s.fill(Path(CGRect(x: -210, y: -f.h, width: 420, height: 2 * f.h)), with: .linearGradient(
                Gradient(stops: [.init(color: Pal.ice.opacity(0), location: 0), .init(color: Pal.ice.opacity(0.12), location: 0.5), .init(color: Pal.ice.opacity(0), location: 1)]),
                startPoint: CGPoint(x: -210, y: 0), endPoint: CGPoint(x: 210, y: 0)))
        }
        var cold = Path(), warm = Path()
        for i in 0..<40 {
            let ft = 1.5 + 1.3 * Ease.rnd(i, 881)
            let life = 0.15
            let q = f.still ? (i % 4 == 0 ? 0.5 : 0) : (t - ft) / life
            guard q > 0, q < 1 else { continue }
            let s: Double = sin(Double.pi * q) * (6 + 4 * Ease.rnd(i, 882))
            let c = CGPoint(x: Ease.rnd(i, 883) * f.w, y: (f.still ? 0.4 : 0.08) * f.h + Ease.rnd(i, 884) * (f.still ? 0.56 : 0.88) * f.h)
            if Ease.rnd(i, 885) < 0.3 { Shapes.sparkle(&warm, c, s * 1.4, 0) } else { Shapes.sparkle(&cold, c, s * 1.4, 0) }
        }
        ctx.stroke(cold, with: .color(Pal.steel.opacity(0.3)), lineWidth: 1)
        ctx.fill(cold, with: .color(Pal.ice))
        ctx.stroke(warm, with: .color(Color(hex: 0xC98A2B).opacity(0.5)), lineWidth: 1)
        ctx.fill(warm, with: .color(Pal.ember))
    }
}
