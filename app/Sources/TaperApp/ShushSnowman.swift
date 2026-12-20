import SwiftUI

// MARK: - 2. Snowman, "Peek-a-Shh" (direction §3.2)

struct SnowmanScene: View {
    let t: Double
    let appName: String
    var still = false

    var body: some View {
        Canvas { ctx, size in
            SnowmanFrame(t: t, size: size, appName: appName, still: still).draw(&ctx)
        }
    }
}

private struct SnowmanFrame {
    let t: Double
    let size: CGSize
    let appName: String
    let still: Bool
    let w: Double, h: Double, k: Double
    let hs: Double
    let rig: SnowmanRig
    let anchorX: Double, baseY: Double
    let heroC: CGPoint

    init(t: Double, size: CGSize, appName: String, still: Bool) {
        self.t = t; self.size = size; self.appName = appName; self.still = still
        w = Double(size.width); h = Double(size.height)
        k = h / 982
        hs = 0.62 * h
        rig = SnowmanRig(height: hs, k: k)
        anchorX = 0.70 * w
        baseY = h - 34 * k
        heroC = CGPoint(x: 0.36 * w, y: 0.40 * h)
    }

    // MARK: Timeline (pure functions of time)

    func driftH(_ x: Double) -> Double {
        if still { return 90 * k }
        return 90 * k * Ease.outExpo(Ease.seg(x, 0.10, 0.35)) * (1 - Ease.inOutCubic(Ease.seg(x, 3.35, 3.65)))
    }

    /// Vertical offset of the whole snowman (+ = down) from its rest pose.
    func bodyY(_ x: Double) -> Double {
        if still { return 0 }
        let hidden = hs + 80 * k
        let peek = (h - driftH(min(x, 0.30)) - 40 * k) - (baseY + rig.pompomTop)
        let duck = (hs + 40 * k) * pow(Ease.seg(x, 3.25, 3.55), 2)
        if x < 0.30 { return Ease.lerp(hidden, peek, Ease.outBack(Ease.seg(x, 0.11, 0.22))) + duck }
        return peek * (1 - Ease.spring(x - 0.30, response: 0.55, damping: 0.68)) + duck
    }

    func velocity(_ x: Double) -> Double { (bodyY(x) - bodyY(x - 0.012)) / 0.012 }

    var pose: SnowmanPose {
        var p = SnowmanPose()
        if still {
            let (s, e, wr) = rig.shushAngles(tilt: -6)
            p.shoulder = s; p.elbow = e; p.wrist = wr
            p.headTilt = -6; p.lean = -4; p.purse = 1; p.lid = 0.45; p.browKnow = 1
            return p
        }
        // Squash & stretch: stretch while rising, landing squash ~0.62, crouch then stretch on the duck.
        let rise = t < 1 ? Ease.clamp(-velocity(t) / 1200) : 0
        let land = 0.10 * Ease.wobble(t - 0.60, response: 0.32, damping: 0.5)
        let crouch = Ease.backIn(Ease.seg(t, 3.15, 3.25)) * (1 - Ease.seg(t, 3.25, 3.32))
        let fall = Ease.seg(t, 3.25, 3.40)
        let breathe: Double = 0.012 * sin(2 * Double.pi * 0.6 * (t - 2.1)) * Ease.seg(t, 2.0, 2.2) * (1 - Ease.seg(t, 3.0, 3.15))
        p.sy = (1 + 0.12 * rise) * (1 - land) * (1 - 0.08 * crouch) * (1 + 0.08 * fall) * (1 + breathe)
        p.sx = (1 - 0.08 * rise) * (1 + 0.8 * land) * (1 + 0.05 * crouch) * (1 - 0.05 * fall)
        // Overlap: head lags 50 ms, pompom 100 ms.
        p.headDy = max(-40 * k, min(40 * k, bodyY(t - 0.05) - bodyY(t)))
        p.pomDy = max(-14 * k, min(14 * k, 0.35 * (bodyY(t - 0.10) - bodyY(t)))) + 4 * k * Ease.wobble(t - 0.62, response: 0.5, damping: 0.35)
        p.pomDx = -3 * k * Ease.wobble(t - 1.08, response: 0.5, damping: 0.35)
        p.tail = 10 * Ease.wobble(t - 0.60, response: 0.5, damping: 0.35) - 8 * Ease.wobble(t - 1.10, response: 0.5, damping: 0.35)
            + 6 * sin(2 * Double.pi * 2.4 * (t - 2.75)) * Ease.seg(t, 2.59, 2.67) * (1 - Ease.seg(t, 3.0, 3.15))
        // Notice: eyes dart, blink, brows up.
        p.eyeShift = Ease.outQuint(Ease.seg(t, 0.75, 0.83)) * (1 - Ease.seg(t, 1.05, 1.25))
        p.browUp = Ease.outQuint(Ease.seg(t, 0.75, 0.85)) * (1 - Ease.seg(t, 1.05, 1.25))
        let blink1 = Ease.seg(t, 0.84, 0.86) * (1 - Ease.seg(t, 0.905, 0.93))
        let blink2 = Ease.seg(t, 2.38, 2.40) * (1 - Ease.seg(t, 2.44, 2.47))
        p.eyeOpen = 1 - max(blink1, blink2)
        // Wind-up and shush (arcs from forward kinematics).
        let wind = Ease.backIn(Ease.seg(t, 0.95, 1.05))
        let sh = Ease.spring(t - 1.05, response: 0.38, damping: 0.72)
        let el = Ease.spring(t - 1.09, response: 0.38, damping: 0.72)
        let drop = Ease.inQuint(Ease.seg(t, 2.47, 2.59))
        let rest = Ease.inOutCubic(Ease.seg(t, 2.98, 3.12))
        let release = Ease.outQuint(Ease.seg(t, 2.47, 2.62))
        p.lean = 2 * wind * (1 - sh) - 4 * sh * (1 - release)
        p.headTilt = -6 * sh * (1 - release) + 4 * Ease.outQuint(Ease.seg(t, 2.52, 2.68)) * (1 - rest)
        p.purse = Ease.outQuint(Ease.seg(t, 1.10, 1.22)) * (1 - release)
        p.lid = 0.45 * Ease.seg(t, 1.15, 1.30) * (1 - release)
        p.browKnow = Ease.seg(t, 1.15, 1.30) * (1 - release)
        p.wink = Ease.seg(t, 2.54, 2.58) * (1 - Ease.seg(t, 2.76, 2.80))
        let (ss, se, sw) = rig.shushAngles(tilt: -6)
        var s = Ease.lerp(160 + 10 * wind, ss, sh)
        var e = Ease.lerp(-30, se, el)
        var wr = Ease.lerp(0, sw, el)
        // Wave: shoulder sine with the elbow phase-lagged 0.07 s at 1.4× amplitude.
        let tau = t - 2.59
        let ws: Double = 212 + 24 * sin(2 * Double.pi * 2.4 * tau)
        let we: Double = 38 + 1.4 * 24 * sin(2 * Double.pi * 2.4 * (tau - 0.07))
        s = Ease.lerp(Ease.lerp(s, ws, drop), 160, rest)
        e = Ease.lerp(Ease.lerp(e, we, drop), -30, rest)
        wr = Ease.lerp(Ease.lerp(wr, -10, drop), 0, rest)
        p.shoulder = s; p.elbow = e; p.wrist = wr
        p.rShoulder = -28 + 4 * sin(2 * Double.pi * 0.7 * t)
        return p
    }

    var crystalTrim: Double {
        if still { return 0.8 }
        let grow = t < 0.35 ? 0.55 * Ease.outExpo(t / 0.35) : Ease.lerp(0.55, 1, Ease.seg(t, 0.35, 2.6))
        return grow * (1 - Ease.inOutCubic(Ease.seg(t, 3.30, 3.80)))
    }
    var ambient: Double { still ? 1 : Ease.outExpo(t / 0.35) * (1 - Ease.inOutCubic(Ease.seg(t, 3.30, 3.80))) }

    // MARK: Draw

    func draw(_ ctx: inout GraphicsContext) {
        Stage.scrim(&ctx, size, center: heroC, alpha: ambient)
        SnowmanFX.cornerTints(&ctx, size, alpha: ambient)
        SnowmanFX.snowfall(&ctx, size, t: t, alpha: ambient, still: still, far: true)

        let p = pose
        let origin = CGPoint(x: anchorX, y: baseY + bodyY(t))
        var body = ctx
        body.clip(to: Path(CGRect(x: 0, y: 0, width: w, height: h)))
        body.translateBy(x: origin.x, y: origin.y)
        body.rotate(by: .degrees(p.lean))
        body.scaleBy(x: p.sx, y: p.sy)
        rig.draw(&body, p)

        drawDrift(&ctx)
        drawPuffs(&ctx)
        let mouth = mouthPoint(p, origin: origin)
        if !still { SnowmanFX.breath(&ctx, t: t, mouth: mouth) }
        drawWord(&ctx, mouth: mouth)
        SnowmanFX.snowfall(&ctx, size, t: t, alpha: ambient, still: still, far: false)
        SnowmanFX.crystals(&ctx, size, trim: crystalTrim, k: k)
    }

    private func mouthPoint(_ p: SnowmanPose, origin: CGPoint) -> CGPoint {
        let local = rig.headToBody(CGPoint(x: -0.40 * rig.rh, y: 0.47 * rig.rh), dy: p.headDy, tilt: p.headTilt)
        let x = Double(local.x) * p.sx, y = Double(local.y) * p.sy
        let a = p.lean * Double.pi / 180
        return CGPoint(x: Double(origin.x) + x * cos(a) - y * sin(a), y: Double(origin.y) + x * sin(a) + y * cos(a))
    }

    private func driftTop(_ x: Double, _ dh: Double) -> Double {
        h - dh + 14 * k * sin(x * 0.0062 + 1.1) * min(1, dh / (40 * k)) + 6 * k * sin(x * 0.021 + 2.3)
    }

    private func drawDrift(_ ctx: inout GraphicsContext) {
        let dh = driftH(t)
        guard dh > 0.5 else { return }
        var top = Path(), shadow = Path()
        top.move(to: CGPoint(x: -10, y: driftTop(-10, dh)))
        for x in stride(from: 0.0, through: w + 20, by: 12) { top.addLine(to: CGPoint(x: x, y: driftTop(x, dh))) }
        shadow = top
        var fill = top
        fill.addLine(to: CGPoint(x: w + 20, y: h + 10)); fill.addLine(to: CGPoint(x: -10, y: h + 10)); fill.closeSubpath()
        shadow.addLine(to: CGPoint(x: w + 20, y: h - dh - 50 * k)); shadow.addLine(to: CGPoint(x: -10, y: h - dh - 50 * k)); shadow.closeSubpath()
        ctx.fill(shadow, with: .linearGradient(Gradient(colors: [Pal.night.opacity(0), Pal.night.opacity(0.18)]),
                                               startPoint: CGPoint(x: 0, y: h - dh - 36 * k), endPoint: CGPoint(x: 0, y: h - dh + 6 * k)))
        ctx.fill(fill, with: .linearGradient(Gradient(colors: [Pal.snowLit, Color(hex: 0xD3E0F2)]),
                                             startPoint: CGPoint(x: 0, y: h - dh - 14 * k), endPoint: CGPoint(x: 0, y: h)))
        ctx.stroke(top, with: .color(Pal.night.opacity(0.22)), lineWidth: 1.5)
        var lit = top
        lit = lit.offsetBy(dx: 0, dy: 3)
        ctx.stroke(lit, with: .color(Pal.ice.opacity(0.9)), lineWidth: 2)
    }

    private func drawPuffs(_ ctx: inout GraphicsContext) {
        guard !still else { return }
        var dots = DotBatch(), halo = DotBatch(peak: 0.3)
        for (start, n, salt) in [(0.35, 50, 300), (3.30, 60, 400)] {
            for i in 0..<n {
                let tau = t - start - 0.05 * Ease.rnd(i, salt)
                guard tau > 0, tau < 0.5 else { continue }
                let a: Double = -Double.pi / 2 + (Ease.rnd(i, salt + 1) - 0.5) * 1.1
                let v: Double = 200 + 220 * Ease.rnd(i, salt + 2)
                let x0: Double = anchorX + (Ease.rnd(i, salt + 3) * 2 - 1) * 90 * k
                let y0: Double = h - 90 * k + 8 * k
                let x = x0 + cos(a) * v * tau, y = y0 + sin(a) * v * tau + 600 * tau * tau
                let r: Double = (1 + 2 * Ease.rnd(i, salt + 4)) * k
                let al = 1 - tau / 0.5
                if r > 2 * k { halo.disc(x, y, r + 0.8, 0.3 * al) }
                dots.soft(x, y, r * 1.3, al)
            }
        }
        halo.fill(&ctx, Pal.night)
        dots.fill(&ctx, Pal.ice)
    }

    // MARK: Word: breathed out of the mouth, blown back toward him at the end.

    private func drawWord(_ ctx: inout GraphicsContext, mouth: CGPoint) {
        let hero = HeroWord(ctx, size: Stage.heroSize(w))
        let float: Double = still ? 0 : 3 * sin(2 * Double.pi * 0.5 * (t - 1.85)) * Ease.seg(t, 1.85, 2.1)
        let c = CGPoint(x: heroC.x, y: Double(heroC.y) + float)
        let pulse: Double = still ? 0 : max(0, Ease.wobble(t - 1.82, response: 0.3, damping: 0.5))
        hero.draw(&ctx, at: c, glow: 0.55 + 0.35 * pulse) { i in
            if still { return GlyphPose() }
            let st = 1.25 + 0.055 * Double(i)
            let q = Ease.spring(t - st, response: 0.5, damping: 0.68)
            let fx = Double(c.x) + hero.offsets[i], fy = Double(c.y)
            let ctl = CGPoint(x: (Double(mouth.x) + fx) / 2, y: (Double(mouth.y) + fy) / 2 - 120 * k)
            let u = 1 - q
            let px: Double = u * u * Double(mouth.x) + 2 * u * q * Double(ctl.x) + q * q * fx
            let py: Double = u * u * Double(mouth.y) + 2 * u * q * Double(ctl.y) + q * q * fy
            let out = Ease.inOutCubic(Ease.seg(t, 2.85 + 0.03 * Double(i), 3.11 + 0.03 * Double(i)))
            return GlyphPose(dx: px - fx + 90 * k * out, dy: py - fy - 20 * k * out, scale: 0.15 + 0.85 * q,
                             alpha: Ease.seg(t, st, st + 0.06) * (1 - out), blur: 10 * (1 - Ease.clamp(q)) + 8 * out)
        }
        let enter = ToastPlate.entrance(t, start: 1.65)
        let out = Ease.inQuint(Ease.seg(t, 2.85, 3.15))
        ToastPlate.draw(&ctx, center: CGPoint(x: Double(heroC.x), y: Double(heroC.y) + 0.13 * h + (still ? 0 : enter.dy + 10 * out)),
                        screenWidth: w, appName: appName, alpha: still ? 1 : enter.alpha * (1 - out), tracking: still ? 0.01 : enter.tracking)
    }
}
