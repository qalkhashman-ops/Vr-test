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

/// Pinch on and off. On means the fingertips really touch; off comes as soon as they open a little from their closest point.
final class PinchSense {
    private(set) var on = false
    private(set) var gap: Float = 1
    private(set) var limit: Float = 0.185
    /// How shaky the readings of this camera are. A shaky one has to show more, for longer.
    private(set) var noise: Float = 0.01
    private let soft = OneEuro(6, 5, 5)
    private var rate: Float = 0, t = -1.0, low: Float = 1, high: Float = 0, n = 0, still: Float = 0, highAt = -9.0, learned: Float = 0, trough: Float = 1
    private var apart: Float = 0, wide: Float = 0.6, held: Float = 0, last: Float = 1, older: Float = 1
    func lost(_ forget: Bool) { on = false; n = 0; t = -1; soft.reset(); rate = 0; still = 0; trough = 1; held = 0; apart = 0; if forget { high = 0 } }
    @discardableResult
    func step(_ reading: Float, _ now: Double, _ speed: Float, _ start: Float, _ loose: Float) -> Bool {
        let dt: Float = t < 0 ? 0.03 : Float(now - t).clamped(0.004, 0.2)
        if t < 0 { last = reading; older = reading }
        // The middle one of three readings: a fingertip put in the wrong place once changes nothing. How far single readings stick out tells how shaky the camera is.
        let raw = max(min(reading, last), min(max(reading, last), older)); noise += (min(abs(last - raw), 0.2) - noise) * (1 - exp(-dt * 0.8)); older = last; last = reading
        let before = gap, s = ((noise - 0.004) / 0.010).clamped(0, 1); gap = soft.step(raw * s + reading * (1 - s), now)
        if t < 0 { t = now; rate = 0 } else { t = now; rate += (1 - exp(-dt * 40)) * ((gap - before) / dt - rate) }
        trough = min(trough, gap)
        if gap > trough + 0.22 {
            if trough < 0.25 { let to = (trough + 0.050 - start).clamped(-0.012, 0.012); learned += (to - learned) * (to < learned ? 0.4 : 0.10) }
            trough = gap
        }
        limit = start + learned
        let rush = (speed / 0.8).clamped(0, 1), shaky = ((noise - 0.006) / 0.024).clamped(0, 1)
        if on {
            low = gap < low ? low + (gap - low) * 0.6 : low + (gap - low) * (1 - exp(-dt * 1.1))
            // A clear opening lets go at once. A small one has to last, and longer when the camera is shaky or the hand is moving fast.
            let open = (0.085 + 0.125 * rush + 0.13 * shaky) / loose, clear = gap > low + open * 1.7 && (rate > 0.8 || shaky < 0.3)
            apart = gap > low + open ? apart + dt * (clear ? 2 : 1) : max(0, apart - dt * 2)
            if apart > 0.055 + 0.11 * shaky { on = false; n = 0; high = gap; highAt = now; still = 0; held = 0; apart = 0 }
        } else {
            if gap >= high || gap > limit + 0.25 { high = max(high, gap); highAt = now }
            let ready = high > limit * 1.3 || (high > 0 && gap < high - 0.07 && high > low + 0.05)
            n = !ready ? 0 : gap < limit ? n + 1 : max(0, n - 1)
            let calm = gap < limit + 0.020 && abs(rate) < 0.45 && high > gap + 0.22 && now - highAt < 0.7
            still = calm ? still + dt : 0
            // Many cameras never show fingers quite touching. So closing to about half of the usual distance and staying there is a pinch too.
            wide = (wide + (gap - wide) * (1 - exp(-dt * (gap > wide ? 6 : 0.25)))).clamped(0.42, 0.8)
            let near = gap < min(0.30, wide * 0.56) && abs(rate) < 0.7 && high > gap + 0.16 && now - highAt < 1.2
            held = near ? held + dt : max(0, held - dt * 2)
            if n >= 2 || (n == 1 && gap < limit * 0.8) || still > 0.07 || held > 0.10 + 0.05 * shaky { on = true; n = 0; low = gap; still = 0; held = 0; apart = 0 }
        }
        return on
    }
}

/// Everything known about one hand. What is drawn are the points the camera really saw; the model's own 3D shape only judges pinch, palm and gestures.
final class HandTrack {
    /// Above 0: the model names real hands. Below 0: it names them as in a mirror. Learned from pinches.
    static var names: Float = 0.4
    static let deepPart: Float = 0.4, ahead: Float = 0.035
    private var palm = Follow(1.5, 45, 0.25)
    private var parts = [Follow](repeating: Follow(3, 40, 0.20), count: 21)
    private let near = OneEuro(1, 2.5)
    private var odd = 0
    let pinch = PinchSense()
    private var far: [Float] = [], t = -1.0
    private var size: Float = 0, measured = 0, tag: Float = 0, proof: Float = 0, up: Float = 0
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
    var palmShown: Bool { sure && facing > 0.74 && straight > 1.45 && up > 0.55 && !pinch.on && pinch.gap > 0.35 && palm.speed < 0.22 }

    func lost(_ forget: Bool) {
        palm.reset(); for i in 0..<21 { parts[i].reset() }
        near.reset(); t = -1; odd = 0; facing = 0; straight = 0; tag = 0; twoUp = false; pointing = false; far = []; reach = [1.4, 1.4, 1.4, 1.4]
        if forget { proof = 0; measured = 0 }
        pinch.lost(forget)
    }
    /// tips: false when thumb or index finger is outside the picture. Then nobody knows whether they touch, so a pinch neither starts nor ends.
    /// x, y: the 21 points as tangents in the camera picture. w: the model's own 3D shape in metres, y up, z away from the camera.
    func add(_ x: [Float], _ y: [Float], _ w: [V3], _ head: M3, _ cam: V3, _ now: Double, _ start: Float, _ loose: Float, _ label: Int = 0, tips: Bool = true) {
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
        odd = 0; palm.add(c, now, trust)
        // a single point that leaps away while the hand does not is ignored once
        for i in 0..<21 { let q = p[i] - c; if t >= 0 && odds[i] == 0 && simd_length(parts[i].ahead(now) - q) > 0.020 { odds[i] = 1; continue }; odds[i] = 0; parts[i].add(q, now, trust) }
        let dt: Float = t < 0 ? 0.03 : Float(now - t).clamped(0.004, 0.2); t = now
        judge(x, y, m, ray, now, dt, start, loose, label, tips)
    }
    private func judge(_ x: [Float], _ y: [Float], _ m: [V3], _ ray: V3, _ now: Double, _ dt: Float, _ start: Float, _ loose: Float, _ label: Int, _ tips: Bool) {
        measured = min(measured + 1, 60); size += (simd_length(m[9] - m[0]) - size) / Float(measured)
        let palmLength = max(size, 0.05)
        let zt = depth - (m[4].z + m[8].z) * 0.425
        let v = V3((x[4] - x[8]) * zt, (y[4] - y[8]) * zt, 0), along = simd_dot(v, ray)
        let flat = sqrt(max(simd_dot(v, v) - along * along, 0)) / palmLength
        let deep = max(abs(simd_dot(m[4], ray) - simd_dot(m[8], ray)) / palmLength - 0.20, 0) * 0.6      // the picture decides whether fingers touch; the guessed depth only speaks up when it is far off
        let curled = reach[0] < 1.08 && reach[1] < 1.08                                 // a fist is not a pinch
        if tips { pinch.step(sqrt(flat * flat + deep * deep) + (curled && !pinch.on ? 0.3 : 0), now, palm.speed, start, loose) }
        let n = Geo.norm(simd_cross(m[5] - m[0], m[17] - m[0]))
        var bend: Float = 0; for f in [8, 12, 16, 20] { bend += simd_dot(m[f] - m[f - 3], n) / 4 }
        let bent = (bend / 0.03).clamped(-1, 1), k = max((abs(bent) - 0.25) / 0.75, 0)
        if label != 0 && k > 0.25 { HandTrack.names += (Float(label) * (bent > 0 ? 1 : -1) - HandTrack.names) * (1 - exp(-dt * 0.8 * k)) }
        proof += (bent - proof) * k * (1 - exp(-dt * 4))
        tag += (Float(label) * (HandTrack.names >= 0 ? 1 : -1) - tag) * (1 - exp(-dt * 4))
        facing += (simd_dot(n, ray) * (tag * 0.65 + proof >= 0 ? -1 : 1) - facing) * (1 - exp(-dt * 10))
        var open: Float = 9
        for i in 0..<4 {
            let f = 8 + i * 4, r = simd_length(m[f] - m[0]) / max(simd_length(m[f - 3] - m[0]), 0.02)
            open = min(open, r); reach[i] += (r - reach[i]) * (1 - exp(-dt * 12))
        }
        straight += (open - straight) * (1 - exp(-dt * 10))
        let out = min(reach[0], reach[1]), folded = max(reach[2], reach[3])
        twoUp = twoUp ? out > 1.32 && folded < 1.42 : out > 1.5 && folded < 1.22 && !pinch.on && pinch.gap > 0.4
        let rest = max(reach[1], folded); // a thumb near the pointer finger means a pinch is coming, whatever the other fingers do
        pointing = !pinch.on && (pointing ? reach[0] > 1.40 && rest < 1.36 && pinch.gap > 0.42 : reach[0] > 1.55 && rest < 1.20 && pinch.gap > 0.55)
        let s = m[9] - m[0]; up += (s.y / max(simd_length(s), 0.02) - up) * (1 - exp(-dt * 10))
    }
    func pose(_ now: Double) -> [V3]? { if t < 0 { return nil }; let c = palm.at(now); return parts.indices.map { c + parts[$0].at(now) } }
    /// The cursor point: between thumb and finger, where they meet when they close. The thumb moves less, so it counts a little more. Nothing is added and nothing is held back.
    func between(_ now: Double) -> V3? { if t < 0 { return nil }; let c = palm.at(now), a = parts[4].at(now), b = parts[8].at(now); return c + a * 0.56 + b * 0.44 }
    func aim(_ now: Double) -> V3? { between(now).map { Geo.norm($0) } }
    /// Direction to the tip of the pointer finger, a touch ahead of it.
    func tip(_ now: Double) -> V3? { if t < 0 { return nil }; let a = parts[8].at(now), b = parts[7].at(now); return Geo.norm(palm.at(now) + a + (a - b) * 0.5) }
    func place(_ now: Double) -> V3? { t < 0 ? nil : palm.at(now) }

    static func centre(_ p: [V3]) -> V3 { (p[0] + p[5] + p[9] + p[13] + p[17]) / 5 }
    static func basis(_ p: [V3]) -> M3 {
        let u = Geo.norm(p[9] - p[0] + V3(repeating: 1e-6)), w = p[5] - p[17] + V3(0, 1e-6, 2e-6)
        let v = Geo.norm(w - u * simd_dot(w, u)), n = simd_cross(u, v)
        return M3(x: V3(u.x, v.x, n.x), y: V3(u.y, v.y, n.y), z: V3(u.z, v.z, n.z))
    }
}
