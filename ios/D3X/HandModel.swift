import Foundation
import simd

/// Follows a point in metres and says where it is NOW, although every camera picture is old by the time it has been read.
struct Follow {
    let calm: Float, quick: Float, gain: Float
    private var x = V3(0, 0, 0), v = V3(0, 0, 0), a = V3(0, 0, 0), t = -1.0
    private var fix = V3(0, 0, 0), fixAt = -1.0, seenAt = -1.0       // what is still left of the last correction, and when the place was last asked for
    private(set) var speed: Float = 0
    init(_ calm: Float, _ quick: Float, _ gain: Float) { self.calm = calm; self.quick = quick; self.gain = gain }
    mutating func reset() { t = -1; seenAt = -1; fixAt = -1; fix = .zero }
    private func mix(_ cut: Float, _ dt: Float) -> Float { 1 / (1 + 1 / (6.2832 * cut * dt)) }
    /// trust: 0..1, how believable this picture is. A smeared one only nudges, a sharp one leads.
    mutating func add(_ z: V3, _ now: Double, _ trust: Float = 1) {
        if t < 0 { x = z; v = .zero; a = .zero; fix = .zero; t = now; speed = 0; return }
        let shown = seenAt > 0 ? at(seenAt) : nil
        let dt = Float(now - t).clamped(0.004, 0.2); t = now
        let e = z - (x + v * dt)
        let miss = simd_length(e) / dt
        let k = mix((calm + quick * max(speed, 0.5 * miss)) * trust, dt)
        let b = mix((0.4 + 8 * min(miss, 1)) * trust, dt) * 0.9
        let c = mix(10, dt)
        let dv = e * (b / dt)
        x += v * dt + e * k
        v += dv
        a += (dv / dt - a) * c
        speed = simd_length(v)
        // A new picture never moves the hand in one step: whatever it changes is blended in over the next few frames.
        if let s = shown { fix = s - ahead(seenAt); fixAt = seenAt }
    }
    mutating func at(_ now: Double) -> V3 { if now > seenAt { seenAt = now }; let q = ahead(now); return fixAt > 0 ? q + fix * exp(-Float(max(now - fixAt, 0)) * 32) : q }
    /// The place without blending, for judging a new picture.
    func ahead(_ now: Double) -> V3 {
        let h = Float(now - t).clamped(0, 0.15)
        let w = speed * speed / (speed * speed + 0.0144)
        let go = v * (h * gain)
        let y = (go + a * (h * h * 0.5 * gain * 1.65)) * w
        return simd_dot(y, go) < 0 ? x : x + y
    }
}

/// Follows the palm. Every picture is about a tenth of a second old when it has been read, so this draws a line through the last few places and looks ahead along it.
/// But only while the hand is clearly moving and not slowing down: on a recording of a real hand anything more made the cursor fly past the place where the hand stopped.
struct Glide {
    private var list: [(t: Double, x: V3)] = [], x = V3(0, 0, 0), v = V3(0, 0, 0)
    private var fix = V3(0, 0, 0), fixAt = -1.0, seenAt = -1.0, last = -1.0, sure: Float = 0
    private(set) var speed: Float = 0
    private static let far: Float = 0.030                    // metres it may look ahead at most
    mutating func reset() { list = []; last = -1; seenAt = -1; fixAt = -1; fix = .zero; v = .zero; speed = 0; sure = 0 }
    /// A straight line through the places of the last .4 seconds. The newest count most, span says how much.
    private func line(_ span: Double) -> (V3, V3)? {
        let now = list.last!.t; var s = 0.0, m = 0.0, mean = SIMD3<Double>(0, 0, 0), used = 0
        for p in list { let d = p.t - now; if d < -0.4 { continue }; let w = Foundation.exp(d / span); s += w; m += w * d; mean += SIMD3<Double>(p.x) * w; used += 1 }
        m /= s; mean /= s; var q = 0.0, c = SIMD3<Double>(0, 0, 0)
        for p in list { let d = p.t - now; if d < -0.4 { continue }; let w = Foundation.exp(d / span), e = d - m; q += w * e * e; c += (SIMD3<Double>(p.x) - mean) * (w * e) }
        if used < 3 || q < 1e-7 { return nil }
        let pace = c / q; return (V3(mean - pace * m), V3(pace))
    }
    mutating func add(_ z: V3, _ now: Double) {
        let shown = seenAt > 0 && last > 0 ? at(seenAt) : nil
        if list.count == 10 { list.removeFirst() }; list.append((now, z)); last = now
        if let a = line(0.08), let b = line(0.04) {
            x = a.0; v = a.1; let q = simd_dot(v, v); speed = sqrt(q); let keeps = simd_dot(b.1, v) / max(q, 1e-6)
            sure = q / (q + 0.0081) * ((keeps - 0.92) / 0.08).clamped(0, 1)
        } else { x = z; v = .zero; speed = 0; sure = 0 }
        // A new picture never moves the hand in one step: whatever it changes is blended in over the next few frames.
        if let s = shown { fix = s - ahead(seenAt); fixAt = seenAt }
    }
    /// The place without blending, for judging a new picture.
    func ahead(_ now: Double) -> V3 { x + v * min(Float(now - last).clamped(0, 0.28) * 0.8 * sure, Glide.far / max(speed, 0.01)) }
    mutating func at(_ now: Double) -> V3 { let q = ahead(now); if now > seenAt { seenAt = now }; return fixAt > 0 ? q + fix * exp(-Float(max(now - fixAt, 0)) * 30) : q }
}

/// Which part of the camera picture is read next. The palm finder works on a tiny copy of the picture, so a hand that is far away, half closed or seen from the side is only a few dots to it.
/// So while no hand is known, parts of the picture are read enlarged, first of all the place where the hand was last seen. Once it is found the view opens up to the whole picture in small steps,
/// small enough that the reader, which looks where the hand was a picture ago, does not lose it.
struct Lookout {
    /// Left, top and size of the part, all as shares of the picture.
    private(set) var x: Float = 0, y: Float = 0, s: Float = 1
    private var hx: Float = 0.5, hy: Float = 0.6, turn = 0, missed = 0
    private static let part: Float = 0.58, step: Float = 1.07
    var whole: Bool { s >= 1 }
    private mutating func around(_ cx: Float, _ cy: Float) { s = Lookout.part; x = (cx - s / 2).clamped(0, 1 - s); y = (cy - s / 2).clamped(0, 1 - s) }
    private mutating func all() { x = 0; y = 0; s = 1 }
    /// After a reading without a hand.
    mutating func nothing() {
        missed += 1
        switch turn % 12 {
        case 0, 6: if missed < 60 { around(hx, hy) } else { around(0.5, 0.5) }
        case 2: around(0.5, 0.64)
        case 3: around(0.28, 0.5)
        case 5: around(0.72, 0.5)
        case 8: around(0.5, 0.3)
        case 9: around(0.28, 0.72)
        case 11: around(0.72, 0.72)
        default: all()
        }
        turn += 1
    }
    /// After a reading with a hand: where its middle is in the whole picture.
    mutating func found(_ cx: Float, _ cy: Float) {
        missed = 0; turn = 0; hx = cx.clamped(0, 1); hy = cy.clamped(0, 1); if s >= 1 { return }
        let to = s * Lookout.step; if to >= 0.99 { all(); return }
        let u = (cx - x) / s, v = (cy - y) / s; s = to; x = (cx - u * s).clamped(0, 1 - s); y = (cy - v * s).clamped(0, 1 - s)
    }
}

/// Pinch on and off, judged only by how far apart the fingertips are in the camera picture. Worked out from a recording of a real hand on a real phone:
/// the distance in the picture is very clean, the model's idea of depth is off by centimetres even when the fingers touch, and a tap is often over after one to three pictures.
/// So one clear picture of touching fingers is enough, and everything is measured against how far this hand opens its fingers.
final class PinchSense {
    private(set) var on = false
    /// Distance of the fingertips in the picture over the size of the palm in the picture.
    private(set) var gap: Float = 1
    /// The gap that counts as touching right now.
    private(set) var limit: Float = 0.15
    /// How far apart these fingers are when they are open.
    private(set) var open: Float = 0.32
    /// True while a window is being moved: then the fingers have to open clearly before it lets go.
    var firm = false
    /// How fast the fingers close, palms per second. Above 0: closing.
    private(set) var closing: Float = 0
    private var t = -1.0, before: Float = 1, low: Float = 1, armed = false, apart: Float = 0, near = 0
    /// forget also makes a hand that shows up already pinched open once before it can click.
    func lost(_ forget: Bool) { on = false; t = -1; apart = 0; near = 0; closing = 0; if forget { armed = false } }
    /// The other fingers are folded: a fist or a pointing hand, whose thumb lies near the pointer finger without meaning a click.
    func pause(_ raw: Float, _ now: Double) { gap = raw; before = raw; t = now; near = 0; closing = 0; armed = false }
    @discardableResult
    func step(_ raw: Float, _ now: Double, _ ease: Float, _ whole: Bool = true) -> Bool {
        let dt: Float = t < 0 ? 0.05 : Float(now - t).clamped(0.004, 0.3); if t < 0 { before = raw }; t = now
        closing += ((before - raw) / dt - closing) * (1 - exp(-dt * 25)); gap = raw
        if !on { open = (open + (raw - open) * (1 - exp(-dt * (raw > open ? 6 : 0.4)))).clamped(0.20, 0.50) }
        limit = (open * 0.47).clamped(0.115, 0.17) * ease
        if !on {
            if raw > limit + 0.05 { armed = true }
            near = raw < limit || near > 0 && raw < limit + 0.04 ? near + 1 : 0
            // one picture is enough when the fingers are clearly together. Just below the limit, or after a jump from wide open, it has to be seen twice.
            if armed && (near >= 2 || near == 1 && raw < limit * 0.85 && before < 0.42 && whole) { on = true; armed = false; low = raw; apart = 0 }
        } else {
            low = min(low, raw); let free = max(limit + 0.045, low + (open - low) * 0.34) + (firm ? 0.06 : 0)
            apart = raw > free + 0.07 ? apart + 0.08 : raw > free ? apart + dt : 0
            if apart > 0.06 { on = false; near = 0; apart = 0; if raw > limit + 0.05 { armed = true } }
        }
        before = raw; return on
    }
}

/// A poke: the hand moves away from the face by a few centimetres within a moment. Read from how large the palm looks in the picture, which is the steadiest number the camera gives,
/// and measured against where the hand was just before, so it does not matter how far the arm is stretched, and slow drifting never counts.
final class Push {
    private var past: [(at: Double, far: Float)] = []
    /// 0 no push, 1 a full one.
    private(set) var amount: Float = 0
    static let full: Float = 0.046       // about 2.5 cm at 40 cm from the eyes
    func reset() { past = []; amount = 0 }
    func step(_ size: Float, _ now: Double) {
        let q = -log(max(size, 1e-3)); if let l = past.last, now - l.at > 0.3 { past = [] }
        past.append((now, q)); if past.count > 40 { past.removeFirst() }
        // where it rested between .65 and .2 seconds ago: lower than most of those readings, but not the lowest, which may be a mistake
        let old = past.filter { now - $0.at >= 0.19 && now - $0.at <= 0.65 }.map { $0.far }.sorted(); if old.count < 3 { amount = 0; return }
        let rest = old[Int(Float(old.count) * 0.35)], here = min(q, past[past.count - 2].far)             // two readings in a row, so a single wrong one never presses
        amount = ((here - rest - 0.012) / Push.full).clamped(0, 1.5)
    }
}

/// May this hand do anything? The hand reader also "sees" hands in blankets, in the other hand on your lap, or in people further away. They all look small. A fixed limit would throw the real hand away
/// at arm's length, though. So a hand has to be seen close once, or move clearly on its own, and then keeps its rights at any distance until it is gone for a while or suddenly becomes another hand.
final class Earned {
    private(set) var ok = false
    /// Close right now, not only at some time before.
    private(set) var close = false
    static let near: Float = 0.138, least: Float = 0.075
    private var big = 0, size: Float = 0, at = -9.0, last: V3?, tiny = 0, path: [(t: Double, yaw: Float, pitch: Float, x: Float, y: Float)] = []
    /// palm: size in the picture. here: direction in the room. x, y: place in the picture. alone: no other hand is in use.
    func step(_ palm: Float, _ here: V3, _ x: Float, _ y: Float, _ now: Double, _ alone: Bool) -> Bool {
        let gap = now - at
        if gap > 0.45 { path = []; big = 0; if gap > 2.5 || last == nil || simd_dot(last!, here) < 0.93 || palm < size * 0.70 { ok = false }; size = palm }          // back after a moment at the same place and just as large: the same hand
        else if palm < size * 0.60 { tiny += 1; if tiny >= 2 { ok = false; big = 0; size = palm; path = []; tiny = 0 } else { at = now; return ok } }                    // from one picture to the next half as large: another hand
        else { tiny = 0; size += (palm - size) * (1 - exp(-Float(gap).clamped(0.01, 0.2) * 14)) }
        at = now; last = here; big = palm >= Earned.near ? big + 1 : max(0, big - 1); close = size >= Earned.near * 0.95
        if !ok && big >= 2 { ok = true }
        if !ok { path.append((now, Geo.rayYaw(here), Geo.rayPitch(here), x, y)); while path.count > 2 && now - path[0].t > 1.1 { path.removeFirst() }; if alone && palm > Earned.least && path.count >= 8 && now - path[0].t > 0.45 { ok = moved } }
        if ok && size < Earned.least * 0.8 { ok = false; big = 0 }
        return ok
    }
    /// A clear sweep through the room and through the picture at the same time. Things in the room only move through the picture, when the head turns. Things on the headset only move through the room. Mistakes tremble on the spot.
    private var moved: Bool {
        let a = path[0], b = path[path.count - 1], room = hypotf(Geo.wrap(b.yaw - a.yaw), b.pitch - a.pitch), pic = hypotf(b.x - a.x, b.y - a.y); var way: Float = 0
        for i in 1..<path.count { way += hypotf(Geo.wrap(path[i].yaw - path[i - 1].yaw), path[i].pitch - path[i - 1].pitch) }
        return room > 0.22 && pic > 0.18 && way < room * 1.7
    }
}

/// Everything known about one hand. What is drawn are the points the camera really saw; the model's own 3D shape only judges pinch, palm and gestures.
final class HandTrack {
    /// Above 0: the model names real hands. Below 0: it names them as in a mirror. Learned from pinches.
    static var names: Float = 0.4
    static let deepPart: Float = 0.4, ahead: Float = 0.035
    private var palm = Glide()
    /// From the palm to the point between thumb and finger. Follows the fingers gently while they are open and rests while they close, so a pinch does not push the cursor away.
    private var offs = V3(0, 0, 0), hasOffs = false
    private var parts = [Follow](repeating: Follow(3, 40, 0.20), count: 21)
    private let near = OneEuro(1, 2.5)
    private var odd = 0
    let pinch = PinchSense()
    private var far: [Float] = [], t = -1.0
    private var tag: Float = 0, proof: Float = 0, up: Float = 0
    private(set) var depth: Float = 0.45
    /// How well the points and the hand's shape fit together, compared with what this camera usually manages. Smeared pictures fit badly.
    private(set) var trust: Float = 1
    private var usual: Float = 0.003, odds = [Int](repeating: 0, count: 21)
    var speed: Float { palm.speed }
    private(set) var facing: Float = 0
    private(set) var straight: Float = 0
    var sure: Bool { abs(tag) > 0.75 && (tag * proof > 0.25 || (abs(HandTrack.names) > 0.6 && tag * proof > -0.25)) }
    private var reach: [Float] = [1.4, 1.4, 1.4, 1.4]
    private(set) var twoUp = false
    /// Only the pointer finger straight, the others folded in.
    private(set) var pointing = false
    /// While pointing: 1 the finger stands upright, -1 it hangs down, 0 it points at something.
    private(set) var finger = 0
    /// All four fingers folded in.
    private(set) var fist = false
    let push = Push()
    private var pointedAt = -9.0, bentFor: Float = 0, lead: Float = 0, plainLead: Float = 0, foldedAt = -9.0, was4: [Float] = [1.4, 1.4, 1.4, 1.4], fistFor: Float = 0, openFor: Float = 0, rise: Float = 0, across: Float = 0
    var palmShown: Bool { sure && facing > 0.74 && straight > 1.45 && up > 0.55 && !pinch.on && pinch.gap > 0.35 && palm.speed < 0.22 }

    func lost(_ forget: Bool) {
        palm.reset(); for i in 0..<21 { parts[i].reset() }
        near.reset(); hasOffs = false; t = -1; odd = 0; facing = 0; straight = 0; tag = 0; twoUp = false; pointing = false; finger = 0; fist = false; fistFor = 0; openFor = 0; foldedAt = -9; pointedAt = -9; bentFor = 0; lead = 0; plainLead = 0; rise = 0; across = 0; push.reset(); far = []; reach = [1.4, 1.4, 1.4, 1.4]
        if forget { proof = 0 }
        pinch.lost(forget)
    }
    /// tips: false when thumb or index finger is outside the picture. Then nobody knows whether they touch, so a pinch neither starts nor ends.
    /// x, y: the 21 points as tangents in the camera picture. w: the model's own 3D shape in metres, y up, z away from the camera.
    func add(_ x: [Float], _ y: [Float], _ w: [V3], _ head: M3, _ cam: V3, _ now: Double, _ ease: Float, _ label: Int = 0, tips: Bool = true, whole: Bool = true) {
        let mx = x.reduce(0, +) / 21, my = y.reduce(0, +) / 21
        let mean = w.reduce(V3(0, 0, 0), +) / 21
        let ray = Geo.norm(V3(mx, my, -1)), turn = Geo.towards(ray)
        let m = w.map { p in turn.rot(V3(p.x - mean.x, p.y - mean.y, mean.z - p.z)) }
        var bx = [Float](repeating: 0, count: 21), by = bx
        for i in 0..<21 { bx[i] = -x[i] * m[i].z - m[i].x; by[i] = -y[i] * m[i].z - m[i].y }
        let cx = bx.reduce(0, +) / 21, cy = by.reduce(0, +) / 21
        var a: Float = 0, b: Float = 1e-9
        for i in 0..<21 { let u = x[i] - mx, v = y[i] - my; a -= u * (bx[i] - cx) + v * (by[i] - cy); b += u * u + v * v }
        far.append((a / b).clamped(0.13, 0.95)); if far.count > 5 { far.removeFirst() }      // the middle one of the last five: a single wrong distance never shows
        depth = near.step(far.sorted()[far.count / 2], now)
        var off: Float = 0; let dd = a / b; for i in 0..<21 { let u = (x[i] - mx) * dd + bx[i] - cx, v = (y[i] - my) * dd + by[i] - cy; off += u * u + v * v }; off = sqrt(off / 21)
        usual += (off - usual) * (off < usual ? 0.10 : 0.02); trust = (2 - off / max(usual, 0.0012)).clamped(0.25, 1)
        let p = (0..<21).map { i -> V3 in let z = max(depth - m[i].z * HandTrack.deepPart, 0.1); return head.rot(cam + V3(x[i] * z, y[i] * z, -z)) }
        let c = HandTrack.centre(p)
        if t >= 0 {
            let jump = simd_length(palm.ahead(now) - c)
            if jump > 0.17 + palm.speed * 0.08 { odd += 1; if odd < 3 { return } }
            if odd >= 3 { palm.reset(); for i in 0..<21 { parts[i].reset() } }
        }
        odd = 0; palm.add(c, now)
        // a single point that leaps away while the hand does not is ignored once
        for i in 0..<21 { let q = p[i] - c; if t >= 0 && odds[i] == 0 && simd_length(parts[i].ahead(now) - q) > 0.020 { odds[i] = 1; continue }; odds[i] = 0; parts[i].add(q, now, trust) }
        let dt: Float = t < 0 ? 0.03 : Float(now - t).clamped(0.004, 0.2); t = now
        lean(p, m, dt); judge(x, y, m, ray, now, dt, ease, label, tips, whole)
        let folded = fist || !pointing && now - foldedAt < 0.12, shut = folded || pinch.on || pinch.gap < pinch.open * 0.80 || pinch.closing > 0.7, g: Float = !hasOffs ? 1 : pinch.on || folded ? 0 : 1 - exp(-dt * (shut ? 0.4 : 5)); hasOffs = true
        offs += (p[4] * 0.56 + p[8] * 0.44 - c - offs) * g
    }
    /// Does the pointer finger stand upright, hang down, or neither? From its line in the picture, against the real up and down. Its guessed depth is no help.
    private func lean(_ p: [V3], _ m: [V3], _ dt: Float) {
        let u = Geo.norm(p[5]), a = p[8] - p[5], flat = a - u * simd_dot(a, u), l = simd_length(flat), e = Geo.norm(V3(0, 1, 0) - u * u.y), k = 1 - exp(-dt * 14)
        rise += (simd_dot(flat, e) / max(l, 1e-4) - rise) * k; across += (l / max(simd_length(m[8] - m[5]), 0.02) - across) * k
    }
    private func judge(_ x: [Float], _ y: [Float], _ m: [V3], _ ray: V3, _ now: Double, _ dt: Float, _ ease: Float, _ label: Int, _ tips: Bool, _ whole: Bool) {
        // Only the picture decides whether the fingers touch. The guessed depth is off by centimetres even when they do.
        func far(_ a: Int, _ b: Int) -> Float { hypotf(x[a] - x[b], y[a] - y[b]) }
        let palmSeen = max(far(0, 9), 1.35 * far(5, 17), 1e-3)
        push.step(palmSeen, now)
        // How far each fingertip is from the wrist, compared with its knuckle: about 1.8 straight, 1.4 loosely bent, below 1.2 folded in.
        let far4 = (0..<4).map { i -> Float in let f = 8 + i * 4; return simd_length(m[f] - m[0]) / max(simd_length(m[f - 3] - m[0]), 0.02) }
        // In a real pinch the middle finger stays out. With it and the ring finger folded in, the hand is a fist or it points, and the thumb near the pointer finger means nothing.
        // On the way to a fist the thumb passes the pointer finger. All fingers fold quickly then, which never happens in a pinch: only the pointer finger moves.
        let d0 = (far4[0] - was4[0]) / dt, d1 = (far4[1] - was4[1]) / dt, d2 = (far4[2] - was4[2]) / dt; was4 = far4
        if far4[1] < 1.27 && far4[2] < 1.30 || d0 < -2.5 && d1 < -3.2 && d2 < -3.2 && far4[1] < 1.60 && dt < 0.15 { foldedAt = now }
        if tips { let raw = far(4, 8) / palmSeen; if !pinch.on && (pointing || now - foldedAt < 0.16) { pinch.pause(raw, now) } else { pinch.step(raw, now, ease, whole) } }
        let n = Geo.norm(simd_cross(m[5] - m[0], m[17] - m[0]))
        var bend: Float = 0; for f in [8, 12, 16, 20] { bend += simd_dot(m[f] - m[f - 3], n) / 4 }
        let bent = (bend / 0.03).clamped(-1, 1), k = max((abs(bent) - 0.25) / 0.75, 0)
        if label != 0 && k > 0.25 { HandTrack.names += (Float(label) * (bent > 0 ? 1 : -1) - HandTrack.names) * (1 - exp(-dt * 0.8 * k)) }
        proof += (bent - proof) * k * (1 - exp(-dt * 4))
        tag += (Float(label) * (HandTrack.names >= 0 ? 1 : -1) - tag) * (1 - exp(-dt * 4))
        facing += (simd_dot(n, ray) * (tag * 0.65 + proof >= 0 ? -1 : 1) - facing) * (1 - exp(-dt * 10))
        var open: Float = 9
        for i in 0..<4 {
            let r = far4[i]
            open = min(open, r); reach[i] += (r - reach[i]) * (1 - exp(-dt * 12))
        }
        straight += (open - straight) * (1 - exp(-dt * 10))
        let out = min(reach[0], reach[1]), folded = max(reach[2], reach[3])
        twoUp = twoUp ? out > 1.32 && folded < 1.42 : out > 1.5 && folded < 1.22 && !pinch.on && pinch.gap > 0.4
        // Pointing: the pointer finger reaches clearly further out than the middle and ring finger. In normal use it is always the other way round.
        // How far the folded fingers are really folded is a guess, because the back of the hand hides them. How far one leads the others is not.
        func plain(_ i: Int) -> Float { let f = 8 + i * 4; return far(f, 0) / max(far(f - 3, 0), 1e-3) }
        let others = max(reach[1], reach[2]), e = 1 - exp(-dt * 16); lead += (far4[0] - max(far4[1], far4[2]) - lead) * e; plainLead += (plain(0) - max(plain(1), plain(2)) - plainLead) * e
        let out1 = !pinch.on && (lead > 0.17 && reach[0] > 1.28 && others < 1.56 || plainLead > 0.42 && lead > 0.06 && reach[0] > 1.20)
        if !pointing { bentFor = 0; if out1 { pointing = true } } else { bentFor = pinch.on || lead < 0.06 && plainLead < 0.25 || reach[0] < 1.12 ? bentFor + dt : 0; if bentFor > 0.12 { pointing = false } }
        if pointing { pointedAt = now }
        if !pointing { finger = 0 } else if finger == 1 && rise > 0.58 && across > 0.56 || finger == -1 && rise < -0.48 && across > 0.42 { } else { finger = rise > 0.80 && across > 0.80 ? 1 : rise < -0.70 && across > 0.60 ? -1 : 0 }
        // A fist: nothing sticks out, for a moment, and the hand was not just pointing. Letting go needs open fingers.
        let shutTight = max(reach[0], others) < 1.24 && reach[3] < 1.36 && lead < 0.12 && plainLead < 0.30 && now - pointedAt > 0.5, second = reach.sorted()[2]
        if !fist { openFor = 0; fistFor = shutTight && !twoUp ? fistFor + dt : 0; if fistFor > 0.12 { fist = true; pinch.lost(true) } }
        else { fistFor = 0; openFor = second > 1.42 || lead > 0.34 ? openFor + dt : 0; if openFor > 0.07 { fist = false } }
        let s = m[9] - m[0]; up += (s.y / max(simd_length(s), 0.02) - up) * (1 - exp(-dt * 10))
    }
    func pose(_ now: Double) -> [V3]? { if t < 0 { return nil }; let c = palm.at(now); return parts.indices.map { c + parts[$0].at(now) } }
    /// The cursor point: between thumb and finger as they were when open. It moves only with the hand itself.
    func between(_ now: Double) -> V3? { t < 0 ? nil : palm.at(now) + offs }
    func aim(_ now: Double) -> V3? { between(now).map { Geo.norm($0) } }
    /// The tip of the pointer finger.
    func tip(_ now: Double) -> V3? { if t < 0 { return nil }; let a = parts[8].at(now), b = parts[7].at(now); return palm.at(now) + a + (a - b) * 0.2 }
    func place(_ now: Double) -> V3? { t < 0 ? nil : palm.at(now) }

    static func centre(_ p: [V3]) -> V3 { (p[0] + p[5] + p[9] + p[13] + p[17]) / 5 }
    static func basis(_ p: [V3]) -> M3 {
        let u = Geo.norm(p[9] - p[0] + V3(repeating: 1e-6)), w = p[5] - p[17] + V3(0, 1e-6, 2e-6)
        let v = Geo.norm(w - u * simd_dot(w, u)), n = simd_cross(u, v)
        return M3(x: V3(u.x, v.x, n.x), y: V3(u.y, v.y, n.y), z: V3(u.z, v.z, n.z))
    }
}
