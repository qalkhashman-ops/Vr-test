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
        if (k.pinch.on ? 1 : 0) != f[68] || (k.palmShown ? 1 : 0) != f[69] || (k.twoUp ? 1 : 0) != f[70] { wrong += 1 }
        n += 1
    }
}
let q = Quad(0.4, -0.2, 1.9, 0.8, 0.5, true); let h = q.hit(Geo.norm(q.point(0.3, -0.6)))!
let spin = Geo.spin(Geo.ry(0.3), Geo.ry(0.32), 0.01), ahead = Geo.turn(Geo.ry(0.3), spin, 0.05)
print("\(n) moments: points and cursor within \(worst * 1000) mm, gap within \(worstGap), wrong decisions \(wrong), plane \(h), look-ahead \(Geo.yawOf(ahead)) should be 0.4")
exit(worst < 0.002 && worstGap < 0.01 && wrong < n / 100 && abs(h.x - 0.3) < 1e-3 && abs(h.y + 0.6) < 1e-3 && abs(Geo.yawOf(ahead) - 0.4) < 1e-3 ? 0 : 1)
