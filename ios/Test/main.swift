import Foundation
import simd
// Replays a recording made with the Android code and checks that the iPhone code gives the same answers.
let lines = try! String(contentsOfFile: CommandLine.arguments[1]).split(separator: "\n")
var k = HandTrack(); var worst: Float = 0, worstGap: Float = 0, wrong = 0, n = 0
for l in lines {
    let p = l.split(separator: " "); if p[0] == "R" { k = HandTrack(); HandTrack.names = 0.4; continue }
    let f = p.dropFirst().map { Float($0)! }
    if p[0] == "I" {
        let w = (0..<21).map { V3(f[42 + $0], f[63 + $0], f[84 + $0]) }
        k.add(Array(f[0..<21]), Array(f[21..<42]), w, .id, V3(-0.065, 0.024, -0.062), Double(p[106])!, 0.185, 1, Int(f[106]))
    } else {
        let at = Double(p[1])!, q = k.pose(at)!, a = k.aim(at)!
        for i in 0..<21 { worst = max(worst, simd_length(q[i] - V3(f[1 + i * 3], f[2 + i * 3], f[3 + i * 3]))) }
        worst = max(worst, simd_length(a - V3(f[64], f[65], f[66]))); worstGap = max(worstGap, abs(k.pinch.gap - f[67]))
        if (k.pinch.on ? 1 : 0) != f[68] || (k.palmShown ? 1 : 0) != f[69] || (k.twoUp ? 1 : 0) != f[70] || (k.pointing ? 1 : 0) != f[71] || abs(k.closing - f[75]) > 0.01 { wrong += 1 }
        worst = max(worst, simd_length(k.tip(at)! - V3(f[72], f[73], f[74])))
        n += 1
    }
}
// pressing with a finger, and pushing windows away
let poke = Poke(); var hits = 0; for _ in 0..<20 { if poke.step(0.016, "a", 0, 0, 0, 0.48) { hits += 1 } }; let early = hits; for _ in 0..<200 { if poke.step(0.016, "a", 0, 0, 0, 0.48) { hits += 1 } }; let once = hits; for i in 0..<400 { if poke.step(0.016, "k\(i / 12)", 0, 0, 0, 0.48) { hits += 1 } }
let pull = Pull(); pull.start(0.45, 1.9); var far: Float = 0, back: Float = 0; for _ in 0..<80 { far = pull.step(0.60, 0.016) }; for _ in 0..<120 { back = pull.step(0.28, 0.016) }
// a slow pinch while the hand drifts: the cursor stays home. A quick move gets through.
let calmHand = Aimer(); var dir = V3(0, 0, -1), home = dir; for i in 0..<240 { let t = Double(i) / 60, c = Float(max(0, t - 1) / 2).clamped(0, 1); dir = calmHand.step(Geo.dirOf(0.24 * c, -0.08 * c), t > 3, c, t, 1 / 60, 0.08) { $0 }; if i == 59 { home = dir }; if t > 3.02 { break } }
let drift = acos(min(simd_dot(home, dir), 1)) * 57.3; let quick = Aimer(); for i in 0..<100 { let t = Double(i) / 60; dir = quick.step(Geo.dirOf(0.4 * Float((t - 1) / 0.25).clamped(0, 1), 0), false, t > 0.6 ? 0.5 : 0, t, 1 / 60, 0.08) { $0 } }
print("cursor drift while pinching \(drift) degrees, quick move \(Geo.rayYaw(dir) * 57.3) of 23 degrees"); if drift > 2.5 || Geo.rayYaw(dir) < 0.25 { exit(1) }
let storm = Storm(); var strikes = 0; for i in 0..<37500 { if storm.step(Float(i) * 0.016) { strikes += 1 } }
print("finger press \(early) \(once) \(hits) (should be 0 1 1), push \(far) m, pull \(back) m, \(strikes) strikes in 10 minutes")
if early != 0 || once != 1 || hits != 1 || far < 2.2 || far > 2.8 || back > 1.3 || strikes < 50 || strikes > 150 { exit(1) }
let q = Quad(0.4, -0.2, 1.9, 0.8, 0.5, true); let h = q.hit(Geo.norm(q.point(0.3, -0.6)))!
let spin = Geo.spin(Geo.ry(0.3), Geo.ry(0.32), 0.01), ahead = Geo.turn(Geo.ry(0.3), spin, 0.05)
print("\(n) moments: points and cursor within \(worst * 1000) mm, gap within \(worstGap), wrong decisions \(wrong), plane \(h), look-ahead \(Geo.yawOf(ahead)) should be 0.4")
exit(worst < 0.002 && worstGap < 0.01 && wrong < n / 100 && abs(h.x - 0.3) < 1e-3 && abs(h.y + 0.6) < 1e-3 && abs(Geo.yawOf(ahead) - 0.4) < 1e-3 ? 0 : 1)
