import SwiftUI

// MARK: - 1. Snow globe, "Shake the Globe" (direction §3.1)

struct SnowGlobeScene: View {
    let t: Double
    let appName: String
    var still = false

    var body: some View {
        let letters = LetterPoints.shhh
        Canvas { ctx, size in
            let g = GlobeFrame(t: t, size: size, appName: appName, still: still, letters: letters)
            g.draw(&ctx)
        }
    }
}

private struct GlobeFrame {
    let t: Double
    let size: CGSize
    let appName: String
    let still: Bool
    let letters: [CGPoint]
    let w: Double, h: Double, D: Double, R: Double
    let c: CGPoint
    let plinthTop: Double, plinthBase: Double
    let fontSize: Double
    let minX: Double, maxX: Double, baseY: Double

    init(t: Double, size: CGSize, appName: String, still: Bool, letters: [CGPoint]) {
        self.t = t; self.size = size; self.appName = appName; self.still = still
        w = Double(size.width); h = Double(size.height)
        D = min(0.70 * h, 0.46 * w)
        R = D / 2
        c = CGPoint(x: w / 2, y: 0.44 * h)
        plinthTop = Double(c.y) + R - 0.04 * D
        plinthBase = plinthTop + 0.15 * D
        fontSize = 0.205 * D
        let k = fontSize / LetterPoints.sampleSize
        self.letters = letters.map { CGPoint(x: Double($0.x) * k, y: Double($0.y) * k) }
        minX = self.letters.map { Double($0.x) }.min() ?? -1
        maxX = self.letters.map { Double($0.x) }.max() ?? 1
        baseY = self.letters.map { Double($0.y) }.max() ?? 0
    }

    // MARK: Timeline helpers

    var shake: CGSize { shakeAt(t) }
    func shakeAt(_ x: Double) -> CGSize { still ? .zero : Ease.shake(x, from: 0, amp: 26, tau: 0.20, seed: 11) }
    /// Interior slosh relative to the glass: same shake, 60 ms late, 1.5×.
    var slosh: CGSize {
        if still { return .zero }
        let late = shakeAt(t - 0.06)
        return CGSize(width: 1.5 * late.width - shake.width, height: 1.5 * late.height - shake.height)
    }
    func solidify(_ i: Int) -> Double { still ? 1 : Ease.outExpo((t - 1.95 - 0.06 * Double(i)) / 0.28) }
    var meltP: Double { still ? 0 : Ease.seg(t, 2.95, 3.45) }

    // MARK: Draw

    func draw(_ ctx: inout GraphicsContext) {
        let scrimIn = still ? 1 : Ease.outExpo(t / 0.30)
        Stage.scrim(&ctx, size, center: c, alpha: scrimIn * (1 - Ease.inOutCubic(Ease.seg(t, 3.40, 3.80))))

        // Globe transform: arrive (spring, Y leads X), jolt wobble, exit squash then shrink + blur.
        let sx0 = still ? 1 : 0.72 + 0.28 * Ease.spring(t, response: 0.42, damping: 0.58)
        let sy0 = still ? 1 : 0.72 + 0.28 * Ease.spring(t + 0.04, response: 0.42, damping: 0.58)
        let squash = Ease.backIn(Ease.seg(t, 3.30, 3.38)) * (1 - Ease.seg(t, 3.38, 3.50))
        let shrink = Ease.inOutCubic(Ease.seg(t, 3.36, 3.70))
        // Slap impact squash about the plinth base: 1.06 / 0.94 at 0–0.05 s, spring recovery.
        let impact: Double = still ? 0 : (t < 0.05 ? Ease.seg(t, 0, 0.05) : 1 - Ease.spring(t - 0.05, response: 0.3, damping: 0.45))
        let sx: Double = sx0 * (1 + 0.03 * squash) * (1 - 0.14 * shrink) * (1 + 0.06 * impact)
        let sy: Double = sy0 * (1 - 0.04 * squash) * (1 - 0.14 * shrink) * (1 - 0.06 * impact)
        let tilt: Double = still ? 0 : 8 * Ease.wobble(t, response: 0.5, damping: 0.35)
        let alpha: Double = (still ? 1 : Ease.seg(t, 0, 0.12)) * (1 - shrink)
        guard alpha > 0.005 else { return }

        var g = ctx
        g.clip(to: Path(CGRect(x: Double(c.x) - 0.75 * D, y: Double(c.y) - R - 80, width: 1.5 * D, height: 1.4 * D + 160)))
        let blur = 10 * shrink
        if blur > 0.2 { g.addFilter(.blur(radius: blur)) }
        g.opacity = alpha
        g.translateBy(x: Double(c.x) + shake.width, y: plinthBase + shake.height)
        g.rotate(by: .degrees(tilt))
        g.scaleBy(x: sx, y: sy)
        g.translateBy(x: -Double(c.x), y: -plinthBase)
        g.drawLayer { l in drawGlobe(&l) }

        drawBokeh(&ctx, alpha: scrimIn * (1 - Ease.seg(t, 3.3, 3.7)))
    }

    private func drawGlobe(_ ctx: inout GraphicsContext) {
        let sphere = Shapes.circle(c, R)
        // Contact shadow + plinth top face first (its back edge sits behind the glass).
        ctx.fill(Path(ellipseIn: CGRect(x: Double(c.x) - 0.55 * D, y: plinthBase - 0.035 * D, width: 1.1 * D, height: 0.08 * D)),
                 with: .radialGradient(Gradient(colors: [.black.opacity(0.35), .black.opacity(0)]),
                                       center: CGPoint(x: c.x, y: plinthBase + 0.005 * D), startRadius: 0, endRadius: 0.55 * D))
        let topFace = Path(ellipseIn: CGRect(x: Double(c.x) - 0.43 * D, y: plinthTop - 0.05 * D, width: 0.86 * D, height: 0.10 * D))
        ctx.fill(topFace, with: .linearGradient(Gradient(colors: [Color(hex: 0xE0485C), Pal.holly]),
                                                startPoint: CGPoint(x: 0, y: plinthTop - 0.05 * D), endPoint: CGPoint(x: 0, y: plinthTop + 0.05 * D)))

        // Interior: dark navy glass so white snow always has a dark ground.
        var inner = ctx
        inner.clip(to: sphere)
        var bg = inner
        bg.opacity = 0.86
        bg.fill(sphere, with: .radialGradient(
            Gradient(stops: [.init(color: Color(hex: 0x2A4C7F), location: 0), .init(color: Pal.nightMid, location: 0.56), .init(color: Pal.night, location: 0.8)]),
            center: CGPoint(x: Double(c.x) - 0.2 * R, y: Double(c.y) - 0.25 * R), startRadius: 0, endRadius: 1.25 * R))
        var caustic = Path()
        caustic.addArc(center: CGPoint(x: Double(c.x), y: Double(c.y) + 0.30 * R), radius: 0.62 * R,
                       startAngle: .degrees(62), endAngle: .degrees(118), clockwise: false)
        var warm = inner
        warm.blendMode = .plusLighter
        warm.stroke(caustic, with: .color(Pal.ember.opacity(0.07)), style: StrokeStyle(lineWidth: 18, lineCap: .round))
        warm.stroke(caustic, with: .color(Pal.ember.opacity(0.22)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        inner.translateBy(x: slosh.width, y: slosh.height)
        drawFarFlakes(&inner)
        drawBed(&inner)
        drawWord(&inner)
        drawFlakes(&inner)

        // Glass: Fresnel ring, specular crescent, rim (two-edge rule).
        ctx.fill(sphere, with: .radialGradient(Gradient(stops: [.init(color: Pal.frost.opacity(0), location: 0.8), .init(color: Pal.frost.opacity(0.38), location: 1)]),
                                               center: c, startRadius: 0, endRadius: R))
        var spec = ctx
        spec.blendMode = .plusLighter
        let lag = shakeAt(t - 0.04)
        let drift: Double = 6 * Ease.seg(t, 2.2, 2.95) - lag.width * 10 / 26
        var cres = spec
        cres.translateBy(x: Double(c.x) - 0.38 * R + drift, y: Double(c.y) - 0.52 * R - lag.height * 10 / 26)
        cres.rotate(by: .degrees(-32))
        let er = CGRect(x: -0.275 * R, y: -0.1 * R, width: 0.55 * R, height: 0.2 * R)
        cres.fill(Path(ellipseIn: er), with: .linearGradient(Gradient(colors: [Pal.ice.opacity(0.6), Pal.ice.opacity(0)]),
                                                             startPoint: CGPoint(x: 0, y: er.minY), endPoint: CGPoint(x: 0, y: er.maxY)))
        var small = spec
        small.translateBy(x: Double(c.x) + 0.56 * R, y: Double(c.y) + 0.50 * R)
        small.rotate(by: .degrees(-50))
        small.fill(Path(ellipseIn: CGRect(x: -0.06 * R, y: -0.02 * R, width: 0.12 * R, height: 0.04 * R)), with: .color(Pal.ice.opacity(0.5)))
        ctx.stroke(Shapes.circle(c, R + 1.5), with: .color(Pal.night.opacity(0.4)), lineWidth: 1.5)
        let flash: Double = still ? 0 : 0.5 * sin(Double.pi * Ease.seg(t, 0, 0.15))
        ctx.stroke(sphere, with: .color(Pal.ice.opacity(0.45 + flash)), lineWidth: 2.5)
        // Collar where the glass meets the plinth.
        let collar = CGRect(x: Double(c.x) - 0.44 * R, y: plinthTop - 0.045 * D, width: 0.88 * R, height: 0.06 * D)
        ctx.stroke(Path(ellipseIn: collar.insetBy(dx: 0.011 * D, dy: 0.011 * D)), with: .color(Pal.night.opacity(0.7)), lineWidth: 0.022 * D)
        var collarRim = Path()
        collarRim.addArc(center: .zero, radius: 1, startAngle: .degrees(190), endAngle: .degrees(350), clockwise: false)
        ctx.stroke(collarRim.applying(CGAffineTransform(a: collar.width / 2, b: 0, c: 0, d: collar.height / 2, tx: collar.midX, ty: collar.midY)),
                   with: .color(Pal.frost.opacity(0.3)), lineWidth: 1.5)

        drawPlinth(&ctx)
        let enter = ToastPlate.entrance(t, start: 1.75)
        let out = Ease.inQuint(Ease.seg(t, 3.20, 3.45))
        let pa = still ? 1 : enter.alpha * (1 - out)
        ToastPlate.draw(&ctx, center: CGPoint(x: Double(c.x), y: plinthTop + 0.105 * D + (still ? 0 : enter.dy + 10 * out)),
                        screenWidth: w, appName: appName, alpha: pa, tracking: still ? 0.01 : enter.tracking)
    }

    private func drawPlinth(_ ctx: inout GraphicsContext) {
        let top = plinthTop, bot = plinthBase, cx = Double(c.x)
        var p = Path()
        p.move(to: CGPoint(x: cx - 0.43 * D, y: top))
        p.addQuadCurve(to: CGPoint(x: cx + 0.43 * D, y: top), control: CGPoint(x: cx, y: top + 0.10 * D))
        p.addLine(to: CGPoint(x: cx + 0.49 * D, y: bot))
        p.addQuadCurve(to: CGPoint(x: cx - 0.49 * D, y: bot), control: CGPoint(x: cx, y: bot + 0.04 * D))
        p.closeSubpath()
        ctx.fill(p, with: .linearGradient(Gradient(colors: [Pal.holly, Pal.cranberry]), startPoint: CGPoint(x: cx, y: top), endPoint: CGPoint(x: cx, y: bot)))
        ctx.fill(p, with: .linearGradient(Gradient(colors: [.white.opacity(0.10), .clear, .black.opacity(0.18)]),
                                          startPoint: CGPoint(x: cx - 0.49 * D, y: 0), endPoint: CGPoint(x: cx + 0.49 * D, y: 0)))
        var dark = ctx
        dark.clip(to: p)
        dark.fill(Path(CGRect(x: cx - 0.5 * D, y: bot - 0.25 * (bot - top), width: D, height: 0.1 * D)), with: .color(Pal.cranberry.opacity(0.6)))
        var band = Path()
        band.move(to: CGPoint(x: cx - 0.43 * D, y: top))
        band.addQuadCurve(to: CGPoint(x: cx + 0.43 * D, y: top), control: CGPoint(x: cx, y: top + 0.10 * D))
        ctx.stroke(band, with: .linearGradient(Gradient(colors: [Color(hex: 0xE8B45A), Color(hex: 0xFFD98A), Color(hex: 0xE8B45A)]),
                                               startPoint: CGPoint(x: cx - 0.43 * D, y: top), endPoint: CGPoint(x: cx + 0.43 * D, y: top)),
                   style: StrokeStyle(lineWidth: 5, lineCap: .round))
        var glint = Path()
        glint.move(to: CGPoint(x: cx - 0.1 * D, y: top + 0.048 * D))
        glint.addQuadCurve(to: CGPoint(x: cx + 0.1 * D, y: top + 0.048 * D), control: CGPoint(x: cx, y: top + 0.054 * D))
        ctx.stroke(glint, with: .color(Color(hex: 0xFFF1C9)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        var bottom = Path()
        bottom.move(to: CGPoint(x: cx + 0.49 * D, y: bot))
        bottom.addQuadCurve(to: CGPoint(x: cx - 0.49 * D, y: bot), control: CGPoint(x: cx, y: bot + 0.04 * D))
        ctx.stroke(bottom, with: .color(Pal.night.opacity(0.5)), lineWidth: 1.5)
    }

    private func drawBed(_ ctx: inout GraphicsContext) {
        let erupt = still ? 1 : Ease.outExpo(Ease.seg(t, 0.02, 0.12))
        let bedH: Double = R * (0.20 - 0.15 * erupt + 0.07 * Ease.seg(t, 2.1, 3.4))
        let top = Double(c.y) + R - bedH
        var p = Path()
        p.move(to: CGPoint(x: Double(c.x) - R, y: Double(c.y) + R + 4))
        for k in 0...24 {
            let x = Double(c.x) - R + 2 * R * Double(k) / 24
            p.addLine(to: CGPoint(x: x, y: top + 4 * sin(x * 0.03 + 1.3)))
        }
        p.addLine(to: CGPoint(x: Double(c.x) + R, y: Double(c.y) + R + 4))
        p.closeSubpath()
        ctx.fill(p, with: .linearGradient(Gradient(colors: [Pal.snowLit, Pal.midSnow]), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: Double(c.y) + R)))
    }

    // MARK: Particles

    /// Ballistic launch from the bed with analytic drag.
    private func launch(_ i: Int, salt: Int, at time: Double) -> (p: CGPoint, alive: Bool) {
        let tl = 0.02 + 0.05 * Ease.rnd(i, salt + 1)
        let tau = time - tl
        let side = Ease.rnd(i, salt + 2) * 2 - 1
        let x0 = Double(c.x) + side * 0.55 * R, y0 = Double(c.y) + 0.86 * R
        let a: Double = -Double.pi / 2 + side * 0.55 + (Ease.rnd(i, salt + 3) - 0.5) * 1.0
        let v0: Double = 1500 + 800 * Ease.rnd(i, salt + 4), k = 3.4
        let d: Double = tau > 0 ? v0 / k * (1 - exp(-k * tau)) : 0
        return (CGPoint(x: x0 + cos(a) * d, y: y0 + sin(a) * d), tau > 0)
    }

    private func keepInside(_ p: CGPoint, _ limit: Double) -> CGPoint {
        let dx = Double(p.x - c.x), dy = Double(p.y - c.y)
        let r = (dx * dx + dy * dy).squareRoot()
        guard r > limit * R else { return p }
        let k = limit * R / r
        return CGPoint(x: Double(c.x) + dx * k, y: Double(c.y) + dy * k)
    }

    /// Erupt → swirl into spiral arms (polar orbit, differential spin, curl noise) → inhale.
    private func swirl(_ i: Int, at time: Double, salt: Int, spinScale: Double) -> CGPoint {
        let tb = min(time, 0.40)
        let b0 = launchAt(i, tb, salt: salt)
        let q = Ease.outQuint(Ease.seg(time, 0.40, 1.15))
        if q <= 0 { return keepInside(launchAt(i, time, salt: salt), 0.94) }
        let dx0 = Double(b0.x - c.x), dy0 = Double(b0.y - c.y)
        let rb = (dx0 * dx0 + dy0 * dy0).squareRoot(), thb = atan2(dy0, dx0)
        let rr = Ease.rnd(i, salt + 5)
        let rT: Double = (0.18 + 0.68 * rr) * R
        var thArm: Double = Double(i % 3) * 2 * Double.pi / 3 + 4.2 * rT / R + (Ease.rnd(i, salt + 6) - 0.5) * 0.35
        thArm += 2 * Double.pi * ((thb - thArm) / (2 * Double.pi)).rounded()
        let omega: Double = (6 - 2.5 * rr) * spinScale
        func spin(_ x: Double) -> Double { omega * (1 - exp(-max(0, x - 0.4) / 0.55)) }
        let s = time < 1.25 ? spin(time) : spin(1.25) + (spin(time) - spin(1.25)) * 0.4
        let inhale: Double = 1 + 0.07 * Ease.backIn(Ease.seg(time, 1.25, 1.45))
        let r: Double = Ease.lerp(rb, rT, q) * inhale
        let th: Double = Ease.lerp(thb, thArm, q) + s
        var x: Double = Double(c.x) + cos(th) * r
        var y: Double = Double(c.y) + sin(th) * r
        x += 14 * sin(y * 0.012 + time * 1.1)
        y += 14 * cos(x * 0.012 - time * 1.1)
        return keepInside(CGPoint(x: x, y: y), 0.94)
    }

    private func launchAt(_ i: Int, _ time: Double, salt: Int) -> CGPoint { launch(i, salt: salt, at: time).p }

    private func target(_ i: Int) -> CGPoint {
        guard !letters.isEmpty else { return c }
        let p = letters[i % letters.count]
        return CGPoint(x: Double(c.x) + Double(p.x), y: Double(c.y) + Double(p.y))
    }

    private func drawFlakes(_ ctx: inout GraphicsContext) {
        var dots = DotBatch()
        var halos = DotBatch(peak: 0.25)
        var flakes = Path()
        var glints = Path()
        let n = 900
        for i in 0..<n {
            let r1 = Ease.rnd(i, 21), r2 = Ease.rnd(i, 22), r3 = Ease.rnd(i, 23)
            var p: CGPoint
            var a = 1.0
            let tgt = target(i)
            let nx = (Double(tgt.x - c.x) - minX) / max(1, maxX - minX)
            let ts = 1.45 + 0.34 * nx + 0.05 * r1
            if still {
                p = tgt; a = 0.45
            } else if t < ts {
                guard launch(i, salt: 0, at: t).alive else { continue }
                p = swirl(i, at: t, salt: 0, spinScale: 1)
            } else {
                let src = swirl(i, at: ts, salt: 0, spinScale: 1)
                let q = Ease.outQuint((t - ts) / 0.42)
                let dx = Double(tgt.x - src.x), dy = Double(tgt.y - src.y)
                let sgn: Double = r2 < 0.5 ? -1 : 1
                let ctl = CGPoint(x: Double(src.x + tgt.x) / 2 - dy * 0.35 * sgn, y: Double(src.y + tgt.y) / 2 + dx * 0.35 * sgn)
                let u = 1 - q
                p = CGPoint(x: u * u * Double(src.x) + 2 * u * q * Double(ctl.x) + q * q * Double(tgt.x),
                            y: u * u * Double(src.y) + 2 * u * q * Double(ctl.y) + q * q * Double(tgt.y))
                let glyph = min(4, Int(nx * 4.999))
                a = 1 - 0.55 * solidify(glyph)
                let td = 2.95 + 0.2 * r3
                if t > td {
                    let tau = t - td
                    p.y += 0.5 * 900 * tau * tau + 24 * meltP
                    a *= 1 - Ease.seg(tau, 0.15, 0.45)
                }
            }
            let tw: Double = 0.78 + 0.22 * sin(2 * Double.pi * (1.2 + 1.6 * r2) * t + r3 * 6.28)
            a *= tw
            let landed = !still && t > ts + 0.42
            if r1 < 0.15 {
                let sz: Double = (3.5 + 2.5 * r3) * (landed || still ? 0.6 : 1)
                Shapes.snowflake(&flakes, p, sz, r2 * 6.28 + (0.35 + 0.7 * r3) * t)
            } else {
                let s: Double = (1.25 + 1.0 * r3) * (landed || still ? 0.85 : 1)
                if s >= 2 { halos.disc(Double(p.x), Double(p.y), s + 0.5, 0.25 * a) }
                dots.soft(Double(p.x), Double(p.y), s, a)
            }
        }
        // Ambient fall during the hold.
        if t > 2.05 || still {
            for i in 0..<110 {
                let r1 = Ease.rnd(i, 41), r2 = Ease.rnd(i, 42)
                let age = still ? 0.5 : t - 2.05 - 0.4 * r2
                guard age > 0 else { continue }
                let x: Double = Double(c.x) + (r1 * 2 - 1) * 0.85 * R + 10 * sin(2 * Double.pi * 0.5 * t + r2 * 6.28)
                let y: Double = Double(c.y) - 0.95 * R + Ease.rnd(i, 43) * 1.3 * R + age * (35 + 25 * r2)
                dots.soft(x, y, 1 + 0.75 * Ease.rnd(i, 44), 0.9 * Ease.clamp(age / 0.3) * (1 - meltP))
            }
        }
        halos.fill(&ctx, Pal.night)
        dots.fill(&ctx, Pal.ice)
        ctx.stroke(flakes, with: .color(Pal.ice.opacity(0.9)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        // Letter glints: gold sparkles living 0.35 s between 2.1 and 2.9 s.
        for i in 0..<14 {
            let st = 2.1 + 0.8 * Ease.rnd(i, 51)
            let q = still ? 0.5 : (t - st) / 0.35
            guard q > 0, q < 1 else { continue }
            let s: Double = q < 0.5 ? Ease.outBack(q * 2) : Ease.outBack((1 - q) * 2)
            let tg = target(Int(Ease.rnd(i, 52) * 9000))
            Shapes.sparkle(&glints, tg, (10 + 8 * Ease.rnd(i, 53)) * s, Double.pi / 4 * q)
        }
        var gl = ctx
        gl.blendMode = .plusLighter
        gl.fill(glints, with: .color(Pal.emberHot))
    }

    private func drawFarFlakes(_ ctx: inout GraphicsContext) {
        var far = DotBatch(peak: 0.55)
        for i in 0..<240 {
            guard still || launch(i, salt: 100, at: t).alive else { continue }
            var p = still ? CGPoint(x: Double(c.x) + (Ease.rnd(i, 1) * 2 - 1) * 0.8 * R, y: Double(c.y) + (Ease.rnd(i, 2) * 2 - 1) * 0.7 * R)
                          : swirl(i, at: min(t, 2.0), salt: 100, spinScale: 0.5)
            if t > 2.0, !still { p.y += 30 * (t - 2.0) }
            far.disc(Double(p.x) - 0.5 * shake.width, Double(p.y) - 0.5 * shake.height, 0.5 + 0.5 * Ease.rnd(i, 3), 0.55)
        }
        far.fill(&ctx, Pal.frost)
    }

    // MARK: Word: solidify behind the flakes, then the gooey melt.

    private func drawWord(_ ctx: inout GraphicsContext) {
        let hero = HeroWord(ctx, size: fontSize)
        let wc = CGPoint(x: c.x, y: c.y + 4)
        if meltP <= 0 {
            let pulseT = t - 2.30
            let pulse: Double = still ? 0 : max(0, Ease.wobble(pulseT, response: 0.3, damping: 0.5))
            hero.draw(&ctx, at: wc, glow: 0.55 + 0.35 * pulse) { i in
                let s = solidify(i)
                return GlyphPose(scale: 1 + 0.035 * pulse, alpha: s, blur: 14 * (1 - s))
            }
            return
        }
        defer {
            let fade = 1 - Ease.seg(t, 2.95, 3.12)
            if fade > 0 { hero.draw(&ctx, at: wc, glow: 0.55 * fade) { _ in GlyphPose(alpha: fade) } }
        }
        // Melt: text + drip capsules through blur(5) + alphaThreshold → merged goo, tint ice → frost.
        let tint = Color(red: 1 - 0.25 * meltP, green: 1 - 0.11 * meltP, blue: 1)
        let fall: Double = 24 * Ease.inQuint(meltP)
        var goo = ctx
        goo.clip(to: Path(hero.bbox(at: wc, pad: 40).union(CGRect(x: Double(wc.x) - hero.width / 2 - 40, y: Double(wc.y), width: hero.width + 80, height: hero.height / 2 + 200))))
        goo.opacity = 1 - Ease.seg(t, 3.30, 3.47)
        goo.addFilter(.alphaThreshold(min: 0.5, color: tint))
        goo.addFilter(.blur(radius: 5))
        let ellipsisX = hero.offsets[4] - hero.widths[4] / 2
        let bottoms = letters.filter { Double($0.y) > baseY - 7 && Double($0.x) < ellipsisX }
        goo.drawLayer { l in
            let erode = 1 - 0.62 * Ease.seg(t, 3.08, 3.45)
            for i in 0..<4 { hero.place(&l, i, wc, GlyphPose(dy: fall, alpha: erode), .color(.white)) }
            hero.place(&l, 4, wc, GlyphPose(dy: 10 * meltP, alpha: erode * (1 - 0.6 * meltP)), .color(.white))
            guard !bottoms.isEmpty else { return }
            for j in 0..<22 {
                let a = bottoms[Int(Ease.rnd(j, 61) * Double(bottoms.count)) % bottoms.count]
                let dl = pow(Ease.seg(t, 2.95 + 0.12 * Ease.rnd(j, 62), 3.32), 1.2)
                let len: Double = (40 + 110 * Ease.rnd(j, 63)) * dl
                let wd: Double = 2.5 + 3.5 * Ease.rnd(j, 64)
                let x = Double(wc.x) + Double(a.x), y = Double(wc.y) + Double(a.y) + fall - 4
                l.fill(Path(roundedRect: CGRect(x: x - wd / 2, y: y, width: wd, height: len + 4), cornerRadius: wd / 2), with: .color(.white))
                l.fill(Shapes.circle(CGPoint(x: x, y: y + len + 2), wd * 0.9), with: .color(.white))
            }
        }
    }

    // MARK: Foreground bokeh (parallax 1.8×)

    private func drawBokeh(_ ctx: inout GraphicsContext, alpha: Double) {
        guard alpha > 0.01 else { return }
        for i in 0..<10 {
            let ang: Double = Double(i) * 0.628 + Ease.rnd(i, 71) * 0.4
            let dist: Double = (0.62 + 0.25 * Ease.rnd(i, 72)) * D
            let r: Double = 10 + 12 * Ease.rnd(i, 73)
            let x: Double = Double(c.x) + cos(ang) * dist * 1.15 + 1.8 * shake.width + 14 * sin(t * 0.7 + Double(i))
            let y: Double = Double(c.y) + sin(ang) * dist * 0.8 + 1.8 * shake.height - 12 * t
            ctx.fill(Shapes.circle(CGPoint(x: x, y: y), r), with: .radialGradient(
                Gradient(colors: [Pal.ice.opacity(0.16 * alpha), Pal.ice.opacity(0.10 * alpha), Pal.ice.opacity(0)]),
                center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
        }
    }
}
