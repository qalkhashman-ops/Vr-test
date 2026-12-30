import Foundation
import simd
// Replays a recording made with the Android code and checks that the iPhone code gives the same answers.
let lines = try! String(contentsOfFile: CommandLine.arguments[1]).split(separator: "\n")
var k = HandTrack(); var worst: Float = 0, worstGap: Float = 0, wrong = 0, n = 0, seen = [0, 0, 0, 0]
for l in lines {
    let p = l.split(separator: " "); if p[0] == "R" { k = HandTrack(); HandTrack.names = 0.4; continue }
    let f = p.dropFirst().map { Float($0)! }
    if p[0] == "I" {
        let w = (0..<21).map { V3(f[42 + $0], f[63 + $0], f[84 + $0]) }
        k.add(Array(f[0..<21]), Array(f[21..<42]), w, .id, V3(-0.065, 0.024, -0.062), Double(p[106])!, 1, Int(f[106]))
    } else {
        let at = Double(p[1])!, q = k.pose(at)!, a = k.aim(at)!
        for i in 0..<21 { worst = max(worst, simd_length(q[i] - V3(f[1 + i * 3], f[2 + i * 3], f[3 + i * 3]))) }
        worst = max(worst, simd_length(a - V3(f[64], f[65], f[66]))); worstGap = max(worstGap, abs(k.pinch.gap - f[67]))
        if (k.pinch.on ? 1 : 0) != f[68] || (k.palmShown ? 1 : 0) != f[69] || (k.twoUp ? 1 : 0) != f[70] || (k.pointing ? 1 : 0) != f[71] || (k.fist ? 1 : 0) != f[75] || Float(k.finger) != f[76] || abs(k.push.far - f[77]) > 0.002 { wrong += 1 }
        if k.fist { seen[0] += 1 }; if k.finger == 1 { seen[1] += 1 }; if k.finger == -1 { seen[2] += 1 }; if k.push.far > 0 { seen[3] += 1 }
        worst = max(worst, simd_length(k.tip(at)! - V3(f[72], f[73], f[74])))
        n += 1
    }
}
print("moments with a fist \(seen[0]), finger up \(seen[1]), down \(seen[2]), a distance \(seen[3])"); if seen.contains(0) { exit(1) }
// typing by looking: one second a letter, the same letter again takes longer
let look = LookTyper(); let keysAt = [CGRect(x: 0, y: 0, width: 90, height: 90), CGRect(x: 100, y: 0, width: 90, height: 90)]; var typed = [Int](), time: Float = 0; while time < 2.4 { time += 0.016; if look.step(0.016, 40, 40, keysAt, 1) >= 0 { typed.append(Int(time * 1000)) } }
print("typed after \(typed) ms"); if typed.count != 1 || abs(typed[0] - 1000) > 40 { exit(1) }
// aiming never presses, however long. Reaching out presses once, where the finger was before it. Pulling back and reaching out again presses again
let jab = Poke(); var jabs = [0, 0, 0]; for i in 0..<360 { let far: Float = i < 200 ? 0.02 * Float(sin(Double(i) * 0.05)) : i < 240 ? 0.13 * Float(i - 200) / 40 : i < 280 ? 0.13 - 0.13 * Float(i - 240) / 40 : i < 320 ? 0.13 * Float(i - 280) / 40 : 0.13; _ = jab.steady(Geo.norm(V3(0, i < 200 ? 0 : 0.02, -1))); if jab.step(0.016, "a", 0, 0, 0, 0, far, 0.1) { jabs[i < 200 ? 0 : i < 280 ? 1 : 2] += 1 } }; print("finger press \(jabs) (should be 0 1 1)"); if jabs != [0, 1, 1] { exit(1) }
// a walk through a real room: the tracker looks 30 times a second, 55 ms late, in its own room that is turned by some angle. A window must stay where it was put.
func strode(_ x: Double) -> Double { let r = 0.45; if x <= 0 { return 0 }; return x < r ? x * x / 2 / r : x - r / 2 }
func placeAt(_ t: Double) -> V3 { let s = Float((strode(t - 2) - strode(t - 5)) * 0.9 - (strode(t - 7) - strode(t - 9))); return V3(s * 0.6, 0, -s * 0.8) }
for angle in [Float(0), 1.1, -2.6, 3.0] {
    let st = Steps(); var win: (Float, Float, Float) = (0.2, -0.05, 2), look: Shot?, lookAt = -1.0, off: Float = 0, rest: Float = 0, t = 0.0; let put = Geo.dirOf(0.2, -0.05) * 2
    func way(_ t: Double) -> M3 { Geo.ry(0.5 * sin(Float(t) * 0.9)) }
    while t < 14 {
        if t - 0.055 - lookAt > 1 / 30.0 { lookAt = t - 0.055; let q = max(0, lookAt), r = Geo.ry(angle); look = Shot(ok: true, turn: r * way(q), at: r.rot(placeAt(q)) + V3(5, 1, 0), taken: lookAt) }
        if let m = st.step(look, way(max(0, t - 0.055)), t, 0.03) { win = Geo.moved(win.0, win.1, win.2, m) }
        let e = simd_length(Geo.dirOf(win.0, win.1) * win.2 - (put - placeAt(t + 0.03))); if t > 0.3 { off = max(off, e) }; if t > 11 { rest = max(rest, e) }; t += 1 / 60.0
    }
    print("walking, tracker turned by \(angle): window off by \(off * 100) cm on the way, \(rest * 100) cm at the end"); if off > 0.075 || rest > 0.02 { exit(1) }
}
let turn = Sweep(); var turned: Float = 0; for _ in 0..<3 { for i in 0..<40 { if let d = turn.step(0.016, true, i < 30 ? 0 : Float(i - 30) * 0.05, 0) { turned += d.0 } }; for _ in 0..<30 { _ = turn.step(0.016, false, 0, 0) } }; print("three turns add up to \(turned)"); if abs(turned - 1.35) > 0.06 { exit(1) }
let wheel = Glider(); var rolled: Float = 0; for _ in 0..<120 { rolled += wheel.step(0.016, 1, 340) }; let going = rolled; for _ in 0..<60 { rolled += wheel.step(0.016, 0, 340) }; print("scrolled \(going), then \(rolled - going) more"); if going < 400 || going > 620 || rolled - going > 190 { exit(1) }
// a small hand on the lap never acts, a real one at once, also when it reaches out afterwards
func hand(_ secs: Double, _ size: (Double) -> Float, _ yaw: (Double) -> Float) -> Float { let e = Earned(); var t = 0.0, on = 0, n = 0; while t < secs { let y = yaw(t); if e.step(size(t), Geo.dirOf(y, -0.2), -tan(y), -0.2, 50 + t, true) { on += 1 }; n += 1; t += 1 / 16.0 }; return Float(on) / Float(n) }
let lap = hand(10, { _ in 0.118 }, { 0.3 + 0.015 * Float(sin($0 * 40)) }), arm = hand(10, { $0 < 0.6 ? 0.24 : max(0.105, 0.24 - 0.4 * Float($0 - 0.6)) }, { 0.2 * Float(sin($0)) }), sweepOnly = hand(4, { _ in 0.115 }, { -0.3 + 0.6 * Float(($0 - 0.5) / 0.8).clamped(0, 1) })
print("hand on the lap \(lap), reaching out \(arm), one sweep from far away \(sweepOnly)"); if lap > 0 || arm < 0.97 || sweepOnly < 0.5 { exit(1) }
// pressing with a finger, and pushing windows away
let poke = Poke(); var hits = 0; for _ in 0..<20 { if poke.step(0.016, "a", 0, 0, 0, 0.48, 0, 0) { hits += 1 } }; let early = hits; for _ in 0..<200 { if poke.step(0.016, "a", 0, 0, 0, 0.48, 0, 0) { hits += 1 } }; let once = hits; for i in 0..<400 { if poke.step(0.016, "k\(i / 12)", 0, 0, 0, 0.48, 0, 0) { hits += 1 } }
let pull = Pull(); pull.start(0.45, 1.9); var far: Float = 0, back: Float = 0; for _ in 0..<80 { far = pull.step(0.60, 0.016) }; for _ in 0..<120 { back = pull.step(0.28, 0.016) }
// the cursor follows a moving hand also while the fingers are closed, and settles exactly on it
let a1 = Aimer(); var dir = V3(0, 0, -1); for i in 0..<180 { let t = Double(i) / 60; dir = a1.step(Geo.dirOf(0.4 * Float((t - 1) / 0.6).clamped(0, 1), 0), false, t, 1 / 60, 0.08) }
let a2 = Aimer(); var held = V3(0, 0, -1); for i in 0..<180 { let t = Double(i) / 60; held = a2.step(Geo.dirOf(0.4 * Float((t - 1.5) / 0.6).clamped(0, 1), 0), t > 1, t, 1 / 60, 0.08) }
print("cursor ends at \(Geo.rayYaw(dir)) and \(Geo.rayYaw(held)) of 0.4"); if abs(Geo.rayYaw(dir) - 0.4) > 0.004 || abs(Geo.rayYaw(held) - 0.4) > 0.01 { exit(1) }
// looking for a lost hand in enlarged parts of the picture, and opening up again without leaving it behind
var most: Float = 0, steps = 0; for cx in 1...9 { for cy in 1...9 { var l = Lookout(); let hx = Float(cx) / 10, hy = Float(cy) / 10; l.found(hx, hy); l.nothing(); if l.whole || hx < l.x || hx > l.x + l.s || hy < l.y || hy > l.y + l.s { most = 9 }
    var n = 0; while !l.whole && n < 40 { let u = (hx - l.x) / l.s, v = (hy - l.y) / l.s; l.found(hx, hy); n += 1; most = max(most, hypotf((hx - l.x) / l.s - u, (hy - l.y) / l.s - v) * l.s / 0.16) }; steps = max(steps, n) } }
print("lost hand: at most \(most) of its size per step, \(steps) steps"); if most > 0.3 || steps > 9 { exit(1) }
let storm = Storm(); var strikes = 0; for i in 0..<37500 { if storm.step(Float(i) * 0.016) { strikes += 1 } }
print("finger press \(early) \(once) \(hits) (should be 0 1 1), push \(far) m, pull \(back) m, \(strikes) strikes in 10 minutes")
if early != 0 || once != 1 || hits != 1 || far < 2.2 || far > 2.8 || back > 1.3 || strikes < 50 || strikes > 150 { exit(1) }
let q = Quad(0.4, -0.2, 1.9, 0.8, 0.5, true); let h = q.hit(Geo.norm(q.point(0.3, -0.6)))!
let spin = Geo.spin(Geo.ry(0.3), Geo.ry(0.32), 0.01), ahead = Geo.turn(Geo.ry(0.3), spin, 0.05)
print("\(n) moments: points and cursor within \(worst * 1000) mm, gap within \(worstGap), wrong decisions \(wrong), plane \(h), look-ahead \(Geo.yawOf(ahead)) should be 0.4")
exit(worst < 0.002 && worstGap < 0.01 && wrong < n / 100 && abs(h.x - 0.3) < 1e-3 && abs(h.y + 0.6) < 1e-3 && abs(Geo.yawOf(ahead) - 0.4) < 1e-3 ? 0 : 1)
