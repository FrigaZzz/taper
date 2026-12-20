import SwiftUI

// MARK: - 3. Avalanche, "Buried in Snow" (direction §3.3)

struct AvalancheScene: View {
    let t: Double
    let appName: String
    var still = false

    var body: some View {
        Canvas { ctx, size in
            AvalancheFrame(t: t, size: size, appName: appName, still: still).draw(&ctx)
        }
    }
}

struct AvalancheFrame {
    let t: Double
    let size: CGSize
    let appName: String
    let still: Bool
    let w: Double, h: Double, k: Double
    let heroC: CGPoint
    static let ledge: Double = 88

    init(t: Double, size: CGSize, appName: String, still: Bool) {
        self.t = t; self.size = size; self.appName = appName; self.still = still
        w = Double(size.width); h = Double(size.height)
        k = h / 982
        heroC = CGPoint(x: w / 2, y: 0.44 * h)
    }

    // MARK: Timeline

    func ledgeDrop(_ x: Double) -> Double { 14 * Ease.outQuint(Ease.seg(x, 0.30, 0.37)) }
    /// Lower edge of the snow mass (screen y). Gravity-like ease-in (x^1.6) so it reaches mid-screen near 0.9 s.
    func front(_ x: Double) -> Double {
        let start = Self.ledge + ledgeDrop(x)
        return start + (h + 200 - start) * pow(Ease.seg(x, 0.45, 1.25), 1.6)
    }
    var frontSpeed: Double { (front(t) - front(t - 0.01)) / 0.01 }

    /// Whole-mass offset: impact jolt, shakes, settle bounce, creak lurch.
    var massOffset: CGSize {
        if still { return .zero }
        var y: Double = 10 * Ease.wobble(t, response: 0.25, damping: 0.4)
        y += 16 * Ease.wobble(t - 1.25, response: 0.3, damping: 0.5)
        y -= 6 * Ease.backIn(Ease.seg(t, 2.70, 2.85))
        let micro = Ease.shake(t, from: 0.30, amp: 3, tau: 0.08, seed: 31)
        let vNorm = t > 0.45 && t < 1.25 ? Ease.clamp(frontSpeed / 2600) : 0
        let cascade = Ease.shake(t, from: -10, amp: 9 * vNorm, tau: 1e9, seed: 32)
        let settle = Ease.shake(t, from: 1.25, amp: 9, tau: 0.18, seed: 33)
        let creak = Ease.shake(t, from: 2.72, amp: 2, tau: 0.08, seed: 34)
        return CGSize(width: micro.width + cascade.width + settle.width + creak.width,
                      height: y + micro.height + cascade.height + settle.height + creak.height)
    }

    /// Slab drop for slab j (0 top, 1 mid, 2 bottom): delays 50 / 25 / 0 ms, quadratic (true gravity) over 0.72 s.
    /// Gaps are capped at 14 pt for the first 0.25 s (the slabs hold together, then let go).
    func slabDrop(_ j: Int, at x: Double) -> Double {
        func raw(_ j: Int) -> Double {
            let delay: Double = [0.05, 0.025, 0][j]
            return (h + 220) * pow(Ease.seg(x, 2.85 + delay, 3.57 + delay), 2)
        }
        let cap: Double = 14 + max(0, x - 3.10) * 600
        let bottom = raw(2), mid = max(raw(1), bottom - cap)
        return j == 2 ? bottom : (j == 1 ? mid : max(raw(0), mid - cap))
    }

    // MARK: Draw

    func draw(_ ctx: inout GraphicsContext) {
        if still {
            var m = ctx
            drawMass(&m, top: 0.30 * h, bottom: h + 40)
            return
        }
        let off = massOffset
        if t < 2.85 {
            var m = ctx
            m.translateBy(x: off.width, y: off.height)
            drawMass(&m, top: -80, bottom: front(t))
            if t < 0.9 { AvalancheFX.crack(&m, self, points: AvalancheFX.mainCrack(w: w, k: k), y: ledgeDrop(t), progress: Ease.clamp(t / 0.25), fade: 1 - Ease.seg(t, 0.45, 0.6)) }
            if t > 2.70 { // creak: the slab lines open as dark hairlines first
                for (y, seed) in [(0.18, 1), (0.62, 2)] {
                    AvalancheFX.hairline(&m, self, AvalancheFX.slabLine(w: w, y: y * h, seed: seed), progress: Ease.seg(t, 2.70, 2.82))
                }
            }
        } else {
            drawSlabs(&ctx, off)
        }
        AvalancheFX.particles(&ctx, self, offset: off)
    }

    private func drawSlabs(_ ctx: inout GraphicsContext, _ off: CGSize) {
        let a = AvalancheFX.slabLine(w: w, y: 0.18 * h, seed: 1), b = AvalancheFX.slabLine(w: w, y: 0.62 * h, seed: 2)
        let bands: [([CGPoint]?, [CGPoint]?)] = [(nil, a), (a, b), (b, nil)]
        for j in [2, 1, 0] {
            let drop = slabDrop(j, at: t)
            let p = drop / (h + 220)
            let sign: Double = j == 1 ? -1 : 1
            let top = bands[j].0, bottom = bands[j].1
            var clip = Path()
            if let top {
                clip.move(to: CGPoint(x: -60, y: top[0].y))
                for pt in top { clip.addLine(to: pt) }
                clip.addLine(to: CGPoint(x: w + 60, y: Double(top[top.count - 1].y)))
            } else {
                clip.move(to: CGPoint(x: -60, y: -200)); clip.addLine(to: CGPoint(x: w + 60, y: -200))
            }
            if let bottom {
                clip.addLine(to: CGPoint(x: w + 60, y: Double(bottom[bottom.count - 1].y)))
                for pt in bottom.reversed() { clip.addLine(to: pt) }
                clip.addLine(to: CGPoint(x: -60, y: bottom[0].y))
            } else {
                clip.addLine(to: CGPoint(x: w + 60, y: h + 300)); clip.addLine(to: CGPoint(x: -60, y: h + 300))
            }
            clip.closeSubpath()
            var s = ctx
            let mid = Double(j == 0 ? 0.09 : (j == 1 ? 0.40 : 0.81)) * h
            s.translateBy(x: w / 2 + off.width, y: mid + drop + off.height)
            s.rotate(by: .degrees(1.2 * sign * p))
            s.translateBy(x: -w / 2, y: -mid)
            if let bottom { // slab thickness: 18 pt underside, shadowSnow → steel
                var sh = Path()
                sh.move(to: bottom[0])
                for pt in bottom { sh.addLine(to: pt) }
                for pt in bottom.reversed() { sh.addLine(to: CGPoint(x: pt.x, y: Double(pt.y) + 18)) }
                sh.closeSubpath()
                let y0 = Double(bottom[0].y)
                s.fill(sh, with: .linearGradient(Gradient(colors: [Pal.shadowSnow, Pal.steel.opacity(0.8)]),
                                                 startPoint: CGPoint(x: 0, y: y0 - 6), endPoint: CGPoint(x: 0, y: y0 + 18)))
            }
            var body = s
            body.clip(to: clip)
            drawMass(&body, top: -4, bottom: h + 300)
            if let top { // top lip: 6 pt lit band + 1.5 pt ice highlight
                var lip = Path()
                lip.move(to: top[0])
                for pt in top { lip.addLine(to: pt) }
                body.stroke(lip.offsetBy(dx: 0, dy: 3), with: .color(Pal.snowLit), lineWidth: 6)
                body.stroke(lip.offsetBy(dx: 0, dy: 0.75), with: .color(Pal.ice), lineWidth: 1.5)
            }
        }
        AvalancheFX.gapPowder(&ctx, self, lines: [a, b], offset: off)
    }

    /// The snow body: graded fill, grain, front lobes, then the carved word, plate, sheen and glints.
    func drawMass(_ ctx: inout GraphicsContext, top: Double, bottom: Double) {
        let lobes = !still && bottom < h + 150
        if lobes { AvalancheFX.backLobes(&ctx, self, front: front(t - 0.12)) }
        if lobes && !still {
            ctx.fill(Path(CGRect(x: -60, y: bottom + 40 * k, width: w + 120, height: 46)), with: .linearGradient(
                Gradient(colors: [Pal.night.opacity(0.30), Pal.night.opacity(0)]), startPoint: CGPoint(x: 0, y: bottom + 40 * k), endPoint: CGPoint(x: 0, y: bottom + 40 * k + 46)))
        }
        var body = Path(CGRect(x: -60, y: top, width: w + 120, height: bottom - top))
        var crest = Path()
        if still { // Reduce Motion bank: a soft wavy crest instead of a hard edge.
            crest.move(to: CGPoint(x: -60, y: top))
            for x in stride(from: -60.0, through: w + 60, by: 10) {
                crest.addLine(to: CGPoint(x: x, y: top + 16 * k * sin(x * 0.009 + 0.7) + 7 * k * sin(x * 0.027 + 2)))
            }
            body = crest
            body.addLine(to: CGPoint(x: w + 60, y: bottom)); body.addLine(to: CGPoint(x: -60, y: bottom)); body.closeSubpath()
            ctx.fill(body.offsetBy(dx: 0, dy: -3), with: .color(Pal.night.opacity(0.18)))
        }
        ctx.fill(body, with: .linearGradient(Gradient(stops: [
            .init(color: Pal.snowLit, location: 0), .init(color: Color(hex: 0xD6E2F3), location: 0.7), .init(color: Color(hex: 0xC3D3EB), location: 1),
        ]), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: h)))
        var grain = ctx
        grain.clip(to: body)
        AvalancheFX.grain(&grain, self, scroll: still ? 0 : front(t))
        AvalancheFX.surface(&grain, self, scroll: still ? h + 200 : front(t))
        if lobes { AvalancheFX.frontLobes(&ctx, self, front: bottom) }
        if still {
            ctx.stroke(crest.offsetBy(dx: 0, dy: 2), with: .color(Pal.ice), lineWidth: 2.5)
            ctx.stroke(crest, with: .color(Pal.night.opacity(0.25)), lineWidth: 1.5)
        }
        guard still || t > 1.3 else { return }
        var lit = ctx
        lit.clip(to: body)
        drawCarved(&lit)
        AvalancheFX.sheenAndGlints(&lit, self)
        drawTag(&ctx)
    }

    private func drawCarved(_ ctx: inout GraphicsContext) {
        let hero = HeroWord(ctx, size: Stage.heroSize(w))
        var clip = Path()
        var head: (Int, Double)? = nil
        for i in hero.glyphs.indices {
            let f = still ? 1 : Ease.outQuint(Ease.seg(t, 1.35 + 0.07 * Double(i), 1.57 + 0.07 * Double(i)))
            guard f > 0 else { continue }
            let left = Double(heroC.x) + hero.offsets[i] - hero.widths[i] / 2 - 6
            clip.addRect(CGRect(x: left, y: Double(heroC.y) - hero.height, width: (hero.widths[i] + 12) * f, height: hero.height * 2))
            if f < 1 { head = (i, left + (hero.widths[i] + 12) * f) }
        }
        guard !clip.isEmpty else { return }
        var c = ctx
        c.clip(to: clip)
        let all = hero.glyphs.indices
        for i in all { hero.place(&c, i, heroC, GlyphPose(dy: -2), .color(Pal.steel.opacity(0.55))) }
        for i in all { hero.place(&c, i, heroC, GlyphPose(dy: 3), .color(Pal.ice)) }
        hero.fillGradient(&c, at: heroC, colors: [Color(hex: 0x4E6696), Pal.shadowSnow], bounds: hero.bbox(at: heroC, pad: 10)) { _ in GlyphPose() }
        var inner = c
        inner.clipToLayer { l in for i in all { hero.place(&l, i, heroC, GlyphPose(), .color(.black)) } }
        inner.clip(to: Path(hero.bbox(at: heroC, pad: 30)))
        inner.addFilter(.blur(radius: 6))
        inner.drawLayer { l in
            l.fill(Path(hero.bbox(at: heroC, pad: 30)), with: .color(Pal.steel.opacity(0.6)))
            l.blendMode = .destinationOut
            for i in all { hero.place(&l, i, heroC, GlyphPose(dy: 6), .color(.black)) }
        }
        if let (i, x) = head { // carve-head highlight sweeping the active glyph
            var hl = ctx
            hl.clipToLayer { l in hero.place(&l, i, heroC, GlyphPose(), .color(.black)) }
            hl.fill(Path(CGRect(x: x - 1.5, y: Double(heroC.y) - hero.height / 2, width: 3, height: hero.height)), with: .color(Pal.ice))
        }
    }

    private func drawTag(_ ctx: inout GraphicsContext) {
        let q = still ? 1 : Ease.spring(t - 1.80, response: 0.4, damping: 0.55)
        let a = still ? 1 : Ease.seg(t, 1.80, 1.88)
        ToastPlate.draw(&ctx, center: CGPoint(x: Double(heroC.x), y: Double(heroC.y) + 0.12 * h - 24 * (1 - q)),
                        screenWidth: w, appName: appName, alpha: a)
    }
}
