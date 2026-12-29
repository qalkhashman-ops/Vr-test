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
    mutating func add(_ z: V3, _ now: Double) {
        if t < 0 { x = z; v = .zero; a = .zero; fix = .zero; t = now; speed = 0; return }
        let shown = seenAt > 0 ? at(seenAt) : nil
        let dt = Float(now - t).clamped(0.004, 0.2); t = now
        let e = z - (x + v * dt)
        let miss = simd_length(e) / dt
        let k = mix(calm + quick * max(speed, 0.5 * miss), dt)
        let b = mix(0.4 + 8 * min(miss, 1), dt) * 0.9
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
    private let soft = OneEuro(6, 5, 5)
    private var rate: Float = 0, t = -1.0, low: Float = 1, high: Float = 0, n = 0, still: Float = 0, highAt = -9.0, learned: Float = 0, trough: Float = 1
    func lost(_ forget: Bool) { on = false; n = 0; t = -1; soft.reset(); rate = 0; still = 0; trough = 1; if forget { high = 0 } }
    @discardableResult
    func step(_ raw: Float, _ now: Double, _ speed: Float, _ start: Float, _ loose: Float) -> Bool {
        let before = gap; gap = soft.step(raw, now)
        let dt: Float = t < 0 ? 0.03 : Float(now - t).clamped(0.004, 0.2)
        if t < 0 { t = now; rate = 0 } else { t = now; rate += (1 - exp(-dt * 40)) * ((gap - before) / dt - rate) }
        trough = min(trough, gap)
        if gap > trough + 0.22 {
            if trough < 0.25 { let to = (trough + 0.050 - start).clamped(-0.03, 0.010); learned += (to - learned) * (to < learned ? 0.4 : 0.10) }
            trough = gap
        }
        limit = start + learned
        let rush = (speed / 0.8).clamped(0, 1)
        if on {
            low = gap < low ? gap : low + (gap - low) * (1 - exp(-dt * 1.1))
            let open = (0.085 + 0.125 * rush) / loose, soon = gap + rate * 0.03
            let a = gap > low + open * 1.7
            let b = rate > 1.2 && gap > low + open * 0.8 && soon > low + open * 1.5
            let sure = a || b || gap > limit + 0.22 / loose
            n = gap > low + open ? n + 1 : 0
            if n >= 2 || (sure && gap > low + open * 0.8) { on = false; n = 0; high = gap; highAt = now; still = 0 }
        } else {
            if gap >= high || gap > limit + 0.25 { high = max(high, gap); highAt = now }
            let ready = high > limit * 1.3 || (high > 0 && gap < high - 0.07 && high > low + 0.05)
            n = !ready ? 0 : gap < limit ? n + 1 : max(0, n - 1)
            let calm = gap < limit + 0.006 && abs(rate) < 0.45 && high > gap + 0.22 && now - highAt < 0.7
            still = calm ? still + dt : 0
            if n >= 2 || (n == 1 && gap < limit * 0.8) || still > 0.07 { on = true; n = 0; low = gap; still = 0 }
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
    /// 0: fingers as open as they were, 1: touching. Tells early that a click is coming.
    private(set) var closing: Float = 0
    private var held = V3(0, 0, 0), peak: Float = 0, far: [Float] = []
    private var local = V3(0, 0, 0), hasLocal = false, t = -1.0
    private var size: Float = 0, measured = 0, tag: Float = 0, proof: Float = 0, up: Float = 0
    private(set) var depth: Float = 0.45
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
        near.reset(); hasLocal = false; t = -1; odd = 0; facing = 0; straight = 0; tag = 0; twoUp = false; pointing = false; peak = 0; closing = 0; far = []; reach = [1.4, 1.4, 1.4, 1.4]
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
        let p = (0..<21).map { i -> V3 in let z = max(depth - m[i].z * HandTrack.deepPart, 0.1); return head.rot(cam + V3(x[i] * z, y[i] * z, -z)) }
        let c = HandTrack.centre(p)
        if t >= 0 {
            let jump = simd_length(palm.ahead(now) - c)
            if jump > 0.17 + palm.speed * 0.08 { odd += 1; if odd < 3 { return } }
            if odd >= 3 { palm.reset(); for i in 0..<21 { parts[i].reset() } }
        }
        odd = 0; palm.add(c, now)
        for i in 0..<21 { parts[i].add(p[i] - c, now) }
        let dt: Float = t < 0 ? 0.03 : Float(now - t).clamped(0.004, 0.2); t = now
        let was = pinch.gap
        judge(x, y, m, ray, now, dt, start, loose, label, tips)
        // How far the fingers have closed since they were last open. An open hand that is merely relaxed is forgotten again after a while.
        if pinch.on { closing = 1; peak = pinch.gap } else { let fall = pinch.gap - was < -0.1 * dt; peak = max(pinch.gap, peak - dt * (fall ? 0.04 : 0.25)); let room = peak - pinch.limit; closing = room < 0.12 ? 0 : ((peak - pinch.gap) / room).clamped(0, 1) }
        // The cursor floats just in front of the open fingertips. It hangs from the palm, and stays as it was from the moment the fingers begin to close, however slowly.
        let calm = !pinch.on && closing < 0.12 && pinch.gap > pinch.limit * 1.7 && abs(pinch.gap - was) / dt < 0.9
        let f = HandTrack.basis(p), mid = (p[4] + p[8]) / 2 - c, d = mid * (1 + HandTrack.ahead / max(simd_length(mid), 0.04)), first = !hasLocal
        if first || calm { let g: Float = first ? 1 : 1 - exp(-dt * 3); hasLocal = true; local += (V3(simd_dot(d, f.c0), simd_dot(d, f.c1), simd_dot(d, f.c2)) - local) * g }
        held += (f.rot(local) - held) * (first ? 1 : (1 - exp(-dt * 14)) * (1 - (closing / 0.35).clamped(0, 1)))
    }
    private func judge(_ x: [Float], _ y: [Float], _ m: [V3], _ ray: V3, _ now: Double, _ dt: Float, _ start: Float, _ loose: Float, _ label: Int, _ tips: Bool) {
        measured = min(measured + 1, 60); size += (simd_length(m[9] - m[0]) - size) / Float(measured)
        let palmLength = max(size, 0.05)
        let zt = depth - (m[4].z + m[8].z) * 0.425
        let v = V3((x[4] - x[8]) * zt, (y[4] - y[8]) * zt, 0), along = simd_dot(v, ray)
        let flat = sqrt(max(simd_dot(v, v) - along * along, 0)) / palmLength
        let deep = max(abs(simd_dot(m[4], ray) - simd_dot(m[8], ray)) / palmLength - 0.055, 0)
        if tips { pinch.step(sqrt(flat * flat + deep * deep), now, palm.speed, start, loose) }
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
    /// Direction from between the eyes to the cursor point.
    func aim(_ now: Double) -> V3? { if t < 0 { return nil }; return Geo.norm(palm.at(now) + held) }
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
