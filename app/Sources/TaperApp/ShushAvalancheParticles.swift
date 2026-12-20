import SwiftUI

extension AvalancheFX {
    /// Every avalanche emitter, analytic (drag / ballistics) and batched per colour + alpha bucket.
    static func particles(_ ctx: inout GraphicsContext, _ f: AvalancheFrame, offset off: CGSize) {
        let t = f.t, w = f.w, h = f.h, k = f.k
        var m = ctx
        m.translateBy(x: off.width, y: off.height)
        var ice = DotBatch(), mid = DotBatch(), halo = DotBatch(peak: 0.3)

        // Crack dust: falls from the crack line 0.30–0.55 s.
        for i in 0..<40 {
            let tau = t - 0.30 - 0.25 * Ease.rnd(i, 901)
            guard tau > 0, tau < 0.7 else { continue }
            let x: Double = w / 2 + (Ease.rnd(i, 902) - 0.5) * w
            let y: Double = 66 * k + f.ledgeDrop(t) + (30 + 60 * Ease.rnd(i, 903)) * tau + 300 * tau * tau
            let r: Double = 0.5 + 0.75 * Ease.rnd(i, 904), a = 1 - Ease.seg(tau, 0.4, 0.7)
            halo.disc(x, y, r + 0.7, 0.3 * a)
            if i % 2 == 0 { ice.disc(x, y, r, a) } else { mid.disc(x, y, r, a) }
        }

        // Powder veils the lip: puffs centred on front − 20 … front + 140, α 0.55, one blur(14) band layer.
        let fr = f.front(t)
        if t > 0.45, fr < h + 260 {
            var pb = m
            pb.clip(to: Path(CGRect(x: -40, y: fr - 240, width: w + 80, height: 680)))
            pb.addFilter(.blur(radius: 14))
            pb.drawLayer { l in
                for i in 0..<36 {
                    let s = 0.40 + 0.8 * Double(i) / 36 + 0.05 * Ease.rnd(i, 911)
                    let q = (t - s) / 0.6
                    guard q > 0, q < 1 else { continue }
                    let r: Double = (60 + 100 * Ease.rnd(i, 912)) * k * (1 + 0.3 * q)
                    let c = CGPoint(x: Ease.rnd(i, 913) * w, y: fr - 20 * k + 160 * k * Ease.rnd(i, 914))
                    let a: Double = 0.55 * sin(Double.pi * q)
                    l.fill(Shapes.circle(c, r), with: .radialGradient(Gradient(stops: [.init(color: Pal.ice.opacity(a), location: 0), .init(color: Pal.ice.opacity(a * 0.8), location: 0.45), .init(color: Pal.frost.opacity(a * 0.25), location: 0.8), .init(color: Pal.frost.opacity(0), location: 1)]),
                                                                       center: c, startRadius: 0, endRadius: r))
                }
            }
        }

        // Chunks: irregular two-tone blobs (4–6 points, radii 0.7–1.0), streaked along velocity (|v|·0.018 s, ≤ 3× size).
        var chunk = Path(), chunkLit = Path()
        for i in 0..<240 {
            let s = 0.45 + 0.8 * Double(i) / 240
            let tau = t - s
            guard tau > 0, tau < 0.55 else { continue }
            let a: Double = (90 + (Ease.rnd(i, 921) - 0.5) * 70) * Double.pi / 180
            let v0: Double = 220 + 300 * Ease.rnd(i, 922)
            let x: Double = Ease.rnd(i, 923) * w + cos(a) * v0 * tau
            let y: Double = f.front(s) + 1.05 * (f.front(t) - f.front(s)) + 20 * k + sin(a) * v0 * tau + 700 * tau * tau
            let r: Double = (2 + 6 * Ease.rnd(i, 924)) * (1 - 0.4 * tau / 0.55)
            let vx: Double = cos(a) * v0, vy: Double = sin(a) * v0 + 1400 * tau // own velocity relative to the riding front
            let speed = max(1, (vx * vx + vy * vy).squareRoot())
            let ux = vx / speed, uy = vy / speed
            let stretch: Double = 1 + min(speed * 0.018, 6 * r) / (2 * r)
            let n = 4 + Int(Ease.rnd(i, 925) * 2.99)
            var pts: [CGPoint] = [], lit: [CGPoint] = []
            for v in 0..<n {
                let va = Ease.rnd(i, 926) * 6.28 + Double(v) * 2 * Double.pi / Double(n)
                let vr = r * (0.7 + 0.3 * Ease.rnd(i * 6 + v, 927))
                var ox = cos(va) * vr, oy = sin(va) * vr
                let along = ox * ux + oy * uy
                ox += ux * along * (stretch - 1); oy += uy * along * (stretch - 1)
                pts.append(CGPoint(x: x + ox, y: y + oy))
                lit.append(CGPoint(x: x + ox * 0.55 - r * 0.2, y: y + oy * 0.55 - r * 0.25))
            }
            blob(&chunk, pts)
            blob(&chunkLit, lit)
        }
        m.fill(chunk, with: .color(Color(hex: 0xC9D6EA)))
        m.fill(chunkLit, with: .color(Pal.ice))

        // Settle haze rising 1.25–2.2 s with curl noise.
        for i in 0..<120 {
            let s = 1.25 + 0.4 * Ease.rnd(i, 931)
            let tau = t - s
            guard tau > 0, t < 2.2 else { continue }
            var x: Double = Ease.rnd(i, 932) * w, y: Double = Ease.rnd(i, 933) * h - (10 + 25 * Ease.rnd(i, 934)) * tau
            x += 16 * sin(y * 0.012 + t * 1.1); y += 16 * cos(x * 0.012 - t * 1.1)
            let a: Double = 0.5 * (1 - Ease.seg(t, s, 2.2)) * Ease.seg(tau, 0, 0.15)
            let r: Double = 1 + 1.5 * Ease.rnd(i, 935)
            halo.disc(x, y, r + 0.8, 0.5 * a)
            ice.soft(x, y, r, a)
        }

        // Carve chips: 12 per glyph from the carve head, up-right under gravity.
        let hero = HeroWord(ctx, size: Stage.heroSize(w))
        for i in 0..<60 {
            let g = i / 12, j = i % 12
            let st = 1.35 + 0.07 * Double(g) + 0.2 * Double(j) / 12
            let tau = t - st
            guard tau > 0, tau < 0.45 else { continue }
            let head: Double = Double(f.heroC.x) + hero.offsets[g] - hero.widths[g] / 2 + hero.widths[g] * Ease.outQuint(Double(j) / 12)
            let a: Double = (-60 + (Ease.rnd(i, 941) - 0.5) * 50) * Double.pi / 180
            let v0: Double = 240 + 180 * Ease.rnd(i, 942)
            let x = head + cos(a) * v0 * tau
            let y = Double(f.heroC.y) + (Ease.rnd(i, 943) - 0.5) * 0.5 * hero.height + sin(a) * v0 * tau + 750 * tau * tau
            let r: Double = 1 + 1.5 * Ease.rnd(i, 944), al = 1 - Ease.seg(tau, 0.3, 0.45)
            halo.disc(x, y, r + 0.8, 0.3 * al)
            mid.disc(x, y, r, al)
        }

        // Tag settle dust (12) when the plate lands.
        for i in 0..<12 {
            let tau = t - 1.86
            guard tau > 0, tau < 0.4 else { continue }
            let side: Double = i % 2 == 0 ? -1 : 1
            let x: Double = Double(f.heroC.x) + side * (120 + 160 * Ease.rnd(i, 951)) + side * 120 * tau
            let y: Double = Double(f.heroC.y) + 0.12 * h + 20 - 60 * tau + 300 * tau * tau
            halo.disc(x, y, 2, 0.3 * (1 - tau / 0.4))
            ice.disc(x, y, 1.3, 1 - tau / 0.4)
        }

        halo.fill(&m, Pal.night)
        mid.fill(&m, Pal.midSnow)
        ice.fill(&m, Pal.ice)

        // Screen-space: surface snowfall from 1.4 s, then the slide curtain.
        let clear = 1 - Ease.inOutCubic(Ease.seg(t, 3.40, 3.80))
        var fall = DotBatch(), fallHalo = DotBatch(peak: 0.25)
        for i in 0..<150 where t > 1.4 {
            let age = t - 1.4
            let x: Double = Ease.rnd(i, 961) * w + 10 * sin(2 * Double.pi * 0.5 * t + Double(i))
            let y: Double = (Ease.rnd(i, 962) * h * 1.2 - h * 0.2 + age * (50 + 30 * Ease.rnd(i, 963))).truncatingRemainder(dividingBy: h + 20)
            let r: Double = 1.25 + 1.5 * Ease.rnd(i, 964)
            let a = Ease.clamp(age / 0.3) * clear
            fallHalo.disc(x, y, r + 0.6, 0.25 * a)
            fall.soft(x, y, r, a)
        }
        for i in 0..<160 where t > 2.85 {
            let rel = 2.85 + 0.6 * Ease.rnd(i, 971)
            let tau = t - rel
            guard tau > 0, tau < 0.6 else { continue }
            let y0 = f.slabDrop(0, at: rel) + off.height
            let x: Double = Ease.rnd(i, 972) * w + 10 * sin(2 * Double.pi * 0.6 * t + Double(i))
            let y: Double = y0 - 10 + (120 + 180 * Ease.rnd(i, 973)) * tau
            let r: Double = 1 + 2 * Ease.rnd(i, 974)
            let a = 0.8 * (1 - tau / 0.6) * clear
            fallHalo.disc(x, y, r + 0.6, 0.25 * a)
            fall.soft(x, y, r, a)
        }
        fallHalo.fill(&ctx, Pal.night)
        fall.fill(&ctx, Pal.ice)
    }

    /// Smooth closed blob through the midpoints of a polygon (quad curves, no facets).
    private static func blob(_ p: inout Path, _ pts: [CGPoint]) {
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (Double(a.x) + Double(b.x)) / 2, y: (Double(a.y) + Double(b.y)) / 2) }
        let n = pts.count
        p.move(to: mid(pts[n - 1], pts[0]))
        for i in 0..<n { p.addQuadCurve(to: mid(pts[i], pts[(i + 1) % n]), control: pts[i]) }
        p.closeSubpath()
    }
}
