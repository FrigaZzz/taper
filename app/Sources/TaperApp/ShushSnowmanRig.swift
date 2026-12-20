import SwiftUI

/// Snowman character pose: every field is a pure function of t (computed by `SnowmanFrame`).
struct SnowmanPose {
    var sx = 1.0, sy = 1.0, lean = 0.0
    var headDy = 0.0, headTilt = 0.0
    var shoulder = 160.0, elbow = -30.0, wrist = 0.0
    var rShoulder = -28.0, rElbow = -24.0
    var eyeOpen = 1.0, lid = 0.0, wink = 0.0, eyeShift = 0.0, browUp = 0.0, browKnow = 0.0, purse = 0.0
    var pomDx = 0.0, pomDy = 0.0, tail = 0.0
}

/// Shaded snowman drawn in body-local coordinates: origin at the base centre, +y down, facing left.
struct SnowmanRig {
    let k: Double, rb: Double, rm: Double, rh: Double
    let cb: CGPoint, cm: CGPoint, ch: CGPoint
    let lShoulder: CGPoint, rShoulderPt: CGPoint
    let upper: Double, fore: Double
    static let bark = Color(hex: 0x5A3A22), barkLit = Color(hex: 0x8A6142)

    init(height hs: Double, k: Double) {
        self.k = k
        rb = 0.19 * hs; rm = 0.14 * hs; rh = 0.105 * hs
        cb = CGPoint(x: 0, y: -rb)
        cm = CGPoint(x: 0, y: -rb - rb - 0.82 * rm)
        ch = CGPoint(x: 0, y: Double(cm.y) - rm - 0.82 * rh)
        lShoulder = CGPoint(x: -0.74 * rm, y: Double(cm.y) - 0.48 * rm)
        rShoulderPt = CGPoint(x: 0.70 * rm, y: Double(cm.y) - 0.40 * rm)
        upper = 70 * k; fore = 62 * k
    }

    /// Head-local lips (for the shush finger) and mouth (breath source).
    var lips: CGPoint { CGPoint(x: -0.40 * rh, y: 0.47 * rh) }
    var pompomTop: Double { Double(ch.y) - 1.33 * rh - 18 * k }

    /// Body-local point of a head-local point for a given head pose.
    func headToBody(_ p: CGPoint, dy: Double, tilt: Double) -> CGPoint {
        let a = tilt * Double.pi / 180
        let x = Double(p.x) * cos(a) - Double(p.y) * sin(a), y = Double(p.x) * sin(a) + Double(p.y) * cos(a)
        return CGPoint(x: Double(ch.x) + x, y: Double(ch.y) + dy + y)
    }

    /// Two-bone IK (elbow raised to the outside) → (shoulder, elbow, wrist) degrees with the finger pointing up.
    func shushAngles(tilt: Double) -> (Double, Double, Double) {
        let l = headToBody(lips, dy: 0, tilt: tilt)
        let hand = CGPoint(x: Double(l.x) - 2 * k, y: Double(l.y) + 13 * k)
        let dx = Double(hand.x - lShoulder.x), dy = Double(hand.y - lShoulder.y)
        let d = min((dx * dx + dy * dy).squareRoot(), upper + fore - 1)
        let a = acos(max(-1, min(1, (upper * upper + d * d - fore * fore) / (2 * upper * d))))
        var s = atan2(dy, dx) - a
        let e = CGPoint(x: Double(lShoulder.x) + cos(s) * upper, y: Double(lShoulder.y) + sin(s) * upper)
        let f = atan2(Double(hand.y - e.y), Double(hand.x - e.x))
        var el = f - s
        while s < Double.pi / 2 { s += 2 * Double.pi }
        while el > Double.pi { el -= 2 * Double.pi }
        while el < -Double.pi { el += 2 * Double.pi }
        let deg = 180 / Double.pi
        return (s * deg, el * deg, -90 - f * deg)
    }

    // MARK: Drawing

    func draw(_ ctx: inout GraphicsContext, _ p: SnowmanPose) {
        arm(&ctx, from: rShoulderPt, shoulder: p.rShoulder, elbow: p.rElbow, wrist: 10, finger: 16)
        ball(&ctx, cb, rb)
        occlusion(&ctx, CGPoint(x: cb.x, y: Double(cb.y) - 0.92 * rb), rm)
        ball(&ctx, cm, rm)
        for dy in [-0.42, 0.0, 0.42] {
            let b = CGPoint(x: -0.42 * rm, y: Double(cm.y) + dy * rm)
            ctx.fill(Shapes.circle(b, 6.5 * k), with: .color(Pal.coal))
            ctx.fill(Shapes.circle(CGPoint(x: Double(b.x) - 2 * k, y: Double(b.y) - 2 * k), 1.6 * k), with: .color(Pal.ice.opacity(0.7)))
        }
        occlusion(&ctx, CGPoint(x: cm.x, y: Double(cm.y) - 0.92 * rm), rh)
        var head = ctx
        head.translateBy(x: Double(ch.x), y: Double(ch.y) + p.headDy)
        head.rotate(by: .degrees(p.headTilt))
        ball(&head, .zero, rh)
        face(&head, p)
        hat(&head, p)
        scarf(&ctx, p)
        arm(&ctx, from: lShoulder, shoulder: p.shoulder, elbow: p.elbow, wrist: p.wrist, finger: 26)
    }

    func ball(_ ctx: inout GraphicsContext, _ c: CGPoint, _ r: Double) {
        let path = Shapes.circle(c, r)
        let cx = Double(c.x), cy = Double(c.y)
        ctx.fill(path, with: .radialGradient(Gradient(stops: [
            .init(color: .white, location: 0), .init(color: Pal.snowLit, location: 0.55 / 1.05), .init(color: Color(hex: 0xB9CCE6), location: 1),
        ]), center: CGPoint(x: cx - 0.35 * r, y: cy - 0.4 * r), startRadius: 0, endRadius: 1.05 * r * 1.45))
        var core = ctx
        core.blendMode = .multiply
        core.fill(path, with: .radialGradient(Gradient(colors: [Pal.shadowSnow.opacity(0.35), Pal.shadowSnow.opacity(0)]),
                                              center: CGPoint(x: cx + 0.45 * r, y: cy + 0.5 * r), startRadius: 0, endRadius: r))
        var rim = Path()
        rim.addArc(center: c, radius: r - 2.5, startAngle: .degrees(-60), endAngle: .degrees(60), clockwise: false)
        ctx.stroke(rim, with: .color(Pal.frost.opacity(0.6)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        ctx.stroke(path, with: .color(Pal.night.opacity(0.28)), lineWidth: 2)
    }

    private func occlusion(_ ctx: inout GraphicsContext, _ c: CGPoint, _ r: Double) {
        let rect = CGRect(x: Double(c.x) - 0.6 * r, y: Double(c.y) - 0.125 * r, width: 1.2 * r, height: 0.25 * r)
        var o = ctx
        o.translateBy(x: rect.midX, y: rect.midY)
        o.scaleBy(x: 1, y: 0.25 / 1.2)
        o.fill(Shapes.circle(.zero, 0.6 * r), with: .radialGradient(Gradient(colors: [Pal.steel.opacity(0.4), Pal.steel.opacity(0)]),
                                                                       center: .zero, startRadius: 0, endRadius: 0.6 * r))
    }

    private func face(_ ctx: inout GraphicsContext, _ p: SnowmanPose) {
        let r = rh
        // Blush (cheek lifts 3 pt during the wink).
        for (bx, by) in [(-0.66, 0.26), (0.10, 0.22)] {
            let c = CGPoint(x: bx * r, y: by * r - 3 * k * p.wink)
            ctx.fill(Shapes.circle(c, 13 * k), with: .radialGradient(Gradient(colors: [Color(hex: 0xFF8FA3).opacity(0.35), Color(hex: 0xFF8FA3).opacity(0)]),
                                                                       center: c, startRadius: 0, endRadius: 13 * k))
        }
        // Eyes + brows.
        let shift = CGPoint(x: 3 * k * p.eyeShift, y: 1.5 * k * p.eyeShift)
        for (n, (ex, ey)) in [(-0.50, -0.20), (-0.08, -0.22)].enumerated() {
            let c = CGPoint(x: ex * r + Double(shift.x), y: ey * r + Double(shift.y))
            let winkOn = n == 1 ? p.wink : 0
            eye(&ctx, c, open: p.eyeOpen, lid: p.lid, wink: winkOn)
            var brow = Path()
            let by0: Double = Double(c.y) - 13 * k - 5 * k * p.browUp
            let lift: Double = (n == 0 ? 1.5 : -4) * k * p.browKnow
            let tiltY: Double = (n == 0 ? 0 : -1.5) * k * p.browKnow
            let by: Double = by0 + lift
            brow.move(to: CGPoint(x: Double(c.x) - 8 * k, y: by + 2 * k + tiltY))
            brow.addQuadCurve(to: CGPoint(x: Double(c.x) + 8 * k, y: by + 2 * k - tiltY), control: CGPoint(x: Double(c.x), y: by - 4 * k))
            ctx.stroke(brow, with: .color(Pal.coal), style: StrokeStyle(lineWidth: 4 * k, lineCap: .round))
        }
        // Mouth: 5 coal dots on a smile that purse into a 3-dot "o".
        let ring = CGPoint(x: -0.40 * r, y: 0.47 * r)
        let map = [0, 0, 1, 2, 2]
        for i in 0..<5 {
            let a: Double = (35 + 27.5 * Double(i)) * Double.pi / 180
            let smile = CGPoint(x: -0.30 * r + cos(a) * 0.24 * r, y: 0.28 * r + sin(a) * 0.24 * r)
            let ra: Double = (90 + 120 * Double(map[i])) * Double.pi / 180
            let o = CGPoint(x: Double(ring.x) + cos(ra) * 0.07 * r, y: Double(ring.y) + sin(ra) * 0.07 * r)
            let q = p.purse
            let pt = CGPoint(x: Ease.lerp(Double(smile.x), Double(o.x), q), y: Ease.lerp(Double(smile.y), Double(o.y), q))
            ctx.fill(Shapes.circle(pt, (3.6 - 0.6 * q) * k), with: .color(Pal.coal))
        }
        carrot(&ctx)
    }

    private func eye(_ ctx: inout GraphicsContext, _ c: CGPoint, open: Double, lid: Double, wink: Double) {
        let ew = 11 * k, eh = 14 * k
        if wink > 0.5 || open < 0.2 {
            var arc = Path()
            arc.move(to: CGPoint(x: Double(c.x) - ew * 0.6, y: Double(c.y) + (wink > 0.5 ? 2 * k : 0)))
            arc.addQuadCurve(to: CGPoint(x: Double(c.x) + ew * 0.6, y: Double(c.y) + (wink > 0.5 ? 2 * k : 0)),
                             control: CGPoint(x: c.x, y: Double(c.y) + (wink > 0.5 ? -5 * k : 4 * k)))
            ctx.stroke(arc, with: .color(Pal.coal), style: StrokeStyle(lineWidth: 3 * k, lineCap: .round))
            return
        }
        let h = eh * open
        let rect = CGRect(x: Double(c.x) - ew / 2, y: Double(c.y) - h / 2, width: ew, height: h)
        var e = ctx
        let cut: Double = Double(rect.minY) + h * 0.5 * lid
        if lid > 0.01 { e.clip(to: Path(CGRect(x: rect.minX - 4, y: cut, width: ew + 8, height: h))) }
        e.fill(Path(ellipseIn: rect), with: .color(Pal.coal))
        e.fill(Shapes.circle(CGPoint(x: Double(c.x) - 2.2 * k, y: Double(c.y) - 3 * k * open), 1.6 * k), with: .color(Pal.ice))
        if lid > 0.01 {
            var l = Path()
            l.move(to: CGPoint(x: Double(c.x) - ew * 0.65, y: cut + 1))
            l.addLine(to: CGPoint(x: Double(c.x) + ew * 0.65, y: cut - 1))
            ctx.stroke(l, with: .color(Pal.coal), style: StrokeStyle(lineWidth: 2.6 * k, lineCap: .round))
        }
    }

    private func carrot(_ ctx: inout GraphicsContext) {
        let root = CGPoint(x: -0.40 * rh, y: 0.04 * rh)
        let tip = CGPoint(x: Double(root.x) - 58 * k, y: Double(root.y) + 7 * k)
        var p = Path()
        p.move(to: CGPoint(x: root.x, y: Double(root.y) - 7 * k))
        p.addQuadCurve(to: tip, control: CGPoint(x: Double(root.x) - 30 * k, y: Double(root.y) - 4 * k))
        p.addQuadCurve(to: CGPoint(x: root.x, y: Double(root.y) + 7 * k), control: CGPoint(x: Double(root.x) - 28 * k, y: Double(root.y) + 9 * k))
        p.closeSubpath()
        ctx.fill(p, with: .linearGradient(Gradient(colors: [Color(hex: 0xFF8A3D), Color(hex: 0xE2631B)]),
                                          startPoint: CGPoint(x: root.x, y: Double(root.y) - 7 * k), endPoint: CGPoint(x: root.x, y: Double(root.y) + 7 * k)))
        for i in 0..<3 {
            let x: Double = Double(root.x) - (12 + 13 * Double(i)) * k
            let hw: Double = (6 - 1.6 * Double(i)) * k
            var r = Path()
            r.move(to: CGPoint(x: x + 1.5 * k, y: Double(root.y) - hw + 1.5 * k))
            r.addLine(to: CGPoint(x: x - 1.5 * k, y: Double(root.y) + hw * 0.2))
            ctx.stroke(r, with: .color(Color(hex: 0xC4501A)), style: StrokeStyle(lineWidth: 1.4 * k, lineCap: .round))
        }
        ctx.stroke(p, with: .color(Pal.night.opacity(0.25)), lineWidth: 1)
    }

    private func hat(_ ctx: inout GraphicsContext, _ p: SnowmanPose) {
        let r = rh
        var hat = ctx
        hat.translateBy(x: 0.05 * r, y: -0.62 * r)
        hat.rotate(by: .degrees(9))
        let dome = Path(ellipseIn: CGRect(x: -0.9 * r, y: -0.72 * r, width: 1.8 * r, height: 1.5 * r))
            .intersection(Path(CGRect(x: -2 * r, y: -2 * r, width: 4 * r, height: 2 * r)))
        hat.fill(dome, with: .radialGradient(Gradient(colors: [Color(hex: 0xEF4A5E), Pal.holly, Pal.cranberry]),
                                             center: CGPoint(x: -0.3 * r, y: -0.5 * r), startRadius: 0, endRadius: 1.1 * r))
        hat.stroke(dome, with: .color(Pal.night.opacity(0.28)), lineWidth: 2)
        let band = CGRect(x: -0.98 * r, y: -0.12 * r, width: 1.96 * r, height: 0.32 * r)
        let bp = Path(roundedRect: band, cornerRadius: 0.16 * r)
        hat.fill(bp, with: .linearGradient(Gradient(colors: [Color(hex: 0xE23A50), Pal.cranberry]),
                                           startPoint: CGPoint(x: 0, y: band.minY), endPoint: CGPoint(x: 0, y: band.maxY)))
        var ribs = Path()
        var x = Double(band.minX) + 5 * k
        while x < Double(band.maxX) - 3 * k {
            ribs.move(to: CGPoint(x: x, y: Double(band.minY) + 3 * k))
            ribs.addLine(to: CGPoint(x: x, y: Double(band.maxY) - 3 * k))
            x += 7 * k
        }
        var rb = hat
        rb.clip(to: bp)
        rb.stroke(ribs, with: .color(Pal.cranberry.opacity(0.9)), style: StrokeStyle(lineWidth: 2 * k, lineCap: .round))
        hat.stroke(bp, with: .color(Pal.night.opacity(0.3)), lineWidth: 1.5)
        ball(&hat, CGPoint(x: 0.08 * r + p.pomDx, y: -0.72 * r - 6 * k + p.pomDy), 18 * k)
    }

    private func scarf(_ ctx: inout GraphicsContext, _ p: SnowmanPose) {
        let r = rh
        let y = Double(ch.y) + 0.80 * r
        let knot = CGPoint(x: -0.40 * r, y: y + 0.10 * r)
        // Tail: a pendulum hanging from the knot.
        var tail = ctx
        tail.translateBy(x: knot.x, y: knot.y)
        tail.rotate(by: .degrees(8 + p.tail))
        let tw = 0.36 * r, tl = 1.05 * r
        let tp = Path(roundedRect: CGRect(x: -tw / 2, y: 0, width: tw, height: tl), cornerRadius: 4 * k)
        tail.fill(tp, with: .linearGradient(Gradient(colors: [Pal.holly, Color(hex: 0xA8162B)]), startPoint: CGPoint(x: -tw / 2, y: 0), endPoint: CGPoint(x: tw / 2, y: 0)))
        for f in [0.42, 0.66] {
            tail.fill(Path(CGRect(x: -tw / 2, y: tl * f, width: tw, height: 0.08 * r)), with: .color(Pal.ice.opacity(0.8)))
        }
        var fringe = Path()
        for i in 0..<5 {
            let fx = -tw / 2 + tw * (Double(i) + 0.5) / 5
            fringe.move(to: CGPoint(x: fx, y: tl - 2)); fringe.addLine(to: CGPoint(x: fx, y: tl + 8 * k))
        }
        tail.stroke(fringe, with: .color(Pal.cranberry), style: StrokeStyle(lineWidth: 2.2 * k, lineCap: .round))
        tail.stroke(tp, with: .color(Pal.night.opacity(0.3)), lineWidth: 1.5)
        // Neck band.
        var band = Path()
        band.move(to: CGPoint(x: -0.98 * r, y: y - 0.16 * r))
        band.addQuadCurve(to: CGPoint(x: 0.98 * r, y: y - 0.16 * r), control: CGPoint(x: 0, y: y + 0.06 * r))
        band.addLine(to: CGPoint(x: 0.92 * r, y: y + 0.14 * r))
        band.addQuadCurve(to: CGPoint(x: -0.92 * r, y: y + 0.14 * r), control: CGPoint(x: 0, y: y + 0.42 * r))
        band.closeSubpath()
        ctx.fill(band, with: .linearGradient(Gradient(colors: [Color(hex: 0xE8394F), Pal.holly, Pal.cranberry]),
                                             startPoint: CGPoint(x: 0, y: y - 0.16 * r), endPoint: CGPoint(x: 0, y: y + 0.3 * r)))
        var knit = Path()
        for i in 0..<7 {
            let kx = -0.8 * r + 1.6 * r * Double(i) / 6
            knit.move(to: CGPoint(x: kx, y: y - 0.06 * r)); knit.addLine(to: CGPoint(x: kx + 3 * k, y: y + 0.14 * r))
        }
        var kc = ctx
        kc.clip(to: band)
        kc.stroke(knit, with: .color(Pal.cranberry.opacity(0.55)), lineWidth: 1.6 * k)
        ctx.stroke(band, with: .color(Pal.night.opacity(0.3)), lineWidth: 1.5)
        ctx.fill(Shapes.circle(knot, 0.16 * r), with: .radialGradient(Gradient(colors: [Color(hex: 0xEF4A5E), Pal.cranberry]),
                                                                        center: CGPoint(x: Double(knot.x) - 3 * k, y: Double(knot.y) - 3 * k), startRadius: 0, endRadius: 0.2 * r))
    }

    /// Two-bone twig arm (forward kinematics) with a 3-prong hand; the middle prong is the finger.
    private func arm(_ ctx: inout GraphicsContext, from s: CGPoint, shoulder: Double, elbow: Double, wrist: Double, finger: Double) {
        let d2r = Double.pi / 180
        let a1 = shoulder * d2r, a2 = (shoulder + elbow) * d2r, a3 = (shoulder + elbow + wrist) * d2r
        let e = CGPoint(x: Double(s.x) + cos(a1) * upper, y: Double(s.y) + sin(a1) * upper)
        let hnd = CGPoint(x: Double(e.x) + cos(a2) * fore, y: Double(e.y) + sin(a2) * fore)
        var body: [Path] = [], lit = Path()
        bone(&body, &lit, s, e, 9 * k, 6 * k)
        bone(&body, &lit, e, hnd, 6 * k, 4 * k)
        let nub = CGPoint(x: Double(s.x) + cos(a1) * upper * 0.55, y: Double(s.y) + sin(a1) * upper * 0.55)
        bone(&body, &lit, nub, CGPoint(x: Double(nub.x) + cos(a1 - 0.7) * 16 * k, y: Double(nub.y) + sin(a1 - 0.7) * 16 * k), 3.5 * k, 1.5 * k)
        for (da, len) in [(0.0, finger), (-0.62, 16.0), (0.62, 15.0)] {
            let end = CGPoint(x: Double(hnd.x) + cos(a3 + da) * len * k, y: Double(hnd.y) + sin(a3 + da) * len * k)
            bone(&body, &lit, hnd, end, 3.8 * k, 1.8 * k)
        }
        for b in body { ctx.fill(b, with: .color(Self.bark)) }
        ctx.stroke(lit, with: .color(Self.barkLit), style: StrokeStyle(lineWidth: 1.5 * k, lineCap: .round))
    }

    private func bone(_ parts: inout [Path], _ lit: inout Path, _ a: CGPoint, _ b: CGPoint, _ w0: Double, _ w1: Double) {
        let dx = Double(b.x - a.x), dy = Double(b.y - a.y)
        let len = max(0.001, (dx * dx + dy * dy).squareRoot())
        let nx = -dy / len, ny = dx / len
        var body = Path()
        body.addLines([CGPoint(x: Double(a.x) + nx * w0 / 2, y: Double(a.y) + ny * w0 / 2), CGPoint(x: Double(b.x) + nx * w1 / 2, y: Double(b.y) + ny * w1 / 2),
                       CGPoint(x: Double(b.x) - nx * w1 / 2, y: Double(b.y) - ny * w1 / 2), CGPoint(x: Double(a.x) - nx * w0 / 2, y: Double(a.y) - ny * w0 / 2)])
        body.closeSubpath()
        parts.append(Path(ellipseIn: CGRect(x: Double(a.x) - w0 / 2, y: Double(a.y) - w0 / 2, width: w0, height: w0)))
        parts.append(body)
        parts.append(Path(ellipseIn: CGRect(x: Double(b.x) - w1 / 2, y: Double(b.y) - w1 / 2, width: w1, height: w1)))
        lit.move(to: CGPoint(x: Double(a.x) - nx * w0 * 0.22, y: Double(a.y) - ny * w0 * 0.22))
        lit.addLine(to: CGPoint(x: Double(b.x) - nx * w1 * 0.22, y: Double(b.y) - ny * w1 * 0.22))
    }
}
