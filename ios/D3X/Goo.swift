import Foundation
import simd

/// What makes the glass behave like a liquid. A window starts as a drop where you tapped, pulls away with a neck, spreads out, swings a little and rests. Carried, its far side trails behind.
/// All of it is small and dies away within a second: enough to feel soft, too little to make anyone dizzy.
final class Goo {
    private var go = Spring(1), wide = Spring(0), tall = Spring(0), lx = Spring(0), ly = Spring(0), on = false, t: Float = 9, free: Float = 0, gulped = false
    /// Where the drop comes from or flows back to, as a point in the room, and the bar it hangs on to while it leaves.
    private(set) var from: V3?; private(set) weak var source: Goo?
    /// While true the bar draws this drop as a part of itself, so the two are one liquid. It spreads out once it is free.
    var stuck = false
    let drop: Float = 0.076                                       // radius of the drop in metres
    private(set) var travel: Float = 1                             // 0 at the source, 1 at its place
    private(set) var w: Float = 0, h: Float = 0                    // 0 a drop, 1 the whole window, a bit more while it swings
    private(set) var show: Float = 0, alpha: Float = 0             // how much of the content can be seen, and of the glass
    private(set) var lagX: Float = 0, lagY: Float = 0              // how far the far side trails, metres
    var grabX: Float = 0, grabY: Float = 0                         // where it is held, -1..1
    private(set) var ripple: Float = 0, phase: Float = 0
    private(set) var alive = false                                 // still something to draw
    var ready = true                                               // is the content drawn yet? Until then only the glass is shown
    var travelling: Bool { alive && from != nil && travel < 0.97 }

    /// Sets where it comes from or goes to, unless it is already on its way.
    func via(_ at: V3?, _ by: Goo?) { if !alive || travel > 0.98 { from = at; source = by } }
    /// A little shock that runs round the edge, size in metres.
    func shake(_ size: Float) { ripple = max(ripple, size) }
    /// v: speed in metres a second. most: the farthest it may trail. much: 0 stiff .. 1 fully liquid.
    func step(_ dt: Float, _ visible: Bool, _ vx: Float = 0, _ vy: Float = 0, most: Float = 0.09, much: Float = 1) {
        if visible && !on { on = true; stuck = source != nil; free = 0; gulped = false; t = 0; if !alive { go.set(from == nil ? 1 : 0); wide.set(0); tall.set(0); show = 0; alpha = 0 }; alive = true; shake(0.005 * much) }
        if !visible && on { on = false; t = 0 }
        t += dt; phase += dt * 11; ripple *= exp(-dt * 3.4); if ripple < 1e-4 { ripple = 0 }
        if !alive { return }
        if on {
            let swing = 24 - 8 * much; if !stuck || t > 0.30 || from == nil { free += dt }
            if stuck && t < 0.30 { go.step(1, dt, 62, 13) } else { go.step(1, dt, 118, 18) }
            wide.step(free > 0.02 ? 1 : 0, dt, 175, swing); tall.step(free > 0.065 ? 1 : 0, dt, 175, swing + 1)
            alpha = min(1, alpha + dt / 0.05); let s = ready ? Goo.smooth(0.66, 0.98, min(wide.x, tall.x)) : 0; show += (s - show) * (1 - exp(-dt * 20))
            if go.x == 1 && t > 0.6 { from = nil; source = nil }
        } else {
            show *= exp(-dt * 24); wide.step(t > 0.03 ? 0 : 1, dt, 330, 34); tall.step(0, dt, 330, 34)
            if from != nil {
                if wide.x < 0.20 && tall.x < 0.20 || t > 0.3 { go.step(0, dt, 230, 27) }
                if go.x < 0.16 && !gulped { gulped = true; source?.shake(0.006 * much) }; if go.x < 0.05 { alpha -= dt / 0.06 }
            } else if t > 0.16 { alpha -= dt / 0.10 }
            if alpha <= 0 || t > 1.2 { alpha = 0; alive = false; show = 0; go.set(1); wide.set(0); tall.set(0); from = nil; source = nil }
        }
        travel = go.x; w = wide.x.clamped(0, 1.2); h = tall.x.clamped(0, 1.2)
        // the far side follows late, and swings once or twice when the hand stops
        func soft(_ v: Float) -> Float { let m = max(most, 1e-3); return v / (1 + (v / m) * (v / m)).squareRoot() }
        lx.step(soft(vx * 0.050) * much, dt, 150, 11); ly.step(soft(vy * 0.050) * much, dt, 150, 11); lagX = lx.x; lagY = ly.x
    }
    /// The glass as it is right now: where, how large, how round.
    func look(_ q: Quad, _ full: Float, _ dist: Float) -> Look {
        let hw = drop + (q.hw - drop) * w, hh = drop + (q.hh - drop) * h, m = min(hw, hh), k = Goo.smooth(0.45, 1, min(w, h))
        return Look(c: from.map { $0 + (q.c - $0) * travel } ?? q.c, q: q, hw: hw, hh: hh, rad: min(m, m + (full - m) * k), far: dist / 1.9)
    }
    static func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float { let k = ((x - a) / (b - a)).clamped(0, 1); return k * k * (3 - 2 * k) }
    /// Distance from the edge of a rounded rectangle, below 0 inside.
    static func box(_ x: Float, _ y: Float, _ hw: Float, _ hh: Float, _ r: Float) -> Float { let a = abs(x) - hw + r, b = abs(y) - hh + r; return hypotf(max(a, 0), max(b, 0)) + min(max(a, b), 0) - r }
}

/// One piece of glass at one moment.
struct Look {
    let c: V3, q: Quad, hw: Float, hh: Float, rad: Float, far: Float
    /// Where the line from the eyes to a point crosses the plane of this glass: metres right and up of its middle, and how much larger things look there.
    func onto(_ p: V3) -> V3? { let k = simd_dot(p, q.n); if k > -1e-3 { return nil }; let t = simd_dot(c, q.n) / k; if t <= 0 { return nil }; let d = p * t - c; return V3(simd_dot(d, q.r), simd_dot(d, q.u), t) }
    /// A drop leaving or reaching its bar. Until the neck between them snaps it is returned as a drop of the bar: right, up, radius, and how readily it joins.
    static func drop(_ a: Look, _ g: Goo, _ bar: Look) -> (V3, Float)? {
        guard let s = bar.onto(a.c), g.w <= 0.08, g.h <= 0.08 else { g.stuck = false; return nil }
        let r = max(a.hw, a.hh) * s.z, far = Goo.box(s.x, s.y, bar.hw, bar.hh, bar.rad) - r, k = 0.21 * bar.far * Goo.smooth(-2 * r, -0.9 * r, far), held = far < max(k, 0.02) * 0.56
        g.stuck = held; return held ? (V3(s.x, s.y, r), k) : nil
    }
}

/// The palm menu: drops that bud out of the middle one after the other, pull apart and settle. Their icons appear once they stand free.
final class Ring {
    private let spots: [V3], middle: Float; private var out: [Spring], seen: [Float], grow: [Spring], core: Spring, t: Float = 0, was = false, word: Float = 0, shine = 0
    var lit = -1                                                   // which drop the cursor is on
    private(set) var blobs: [Float] = []                           // four numbers for each drop, the middle one first: right, up, radius in metres, and how much of its icon shows
    let reach: Float                                               // distance of the resting drops from the middle
    private(set) var glint = SIMD4<Float>(0, 0, 0, 0)              // the light on the drop under the cursor: right, up, radius, strength
    private(set) var melt: Float = 0.03                            // how readily the drops join: easily while they move, hardly at rest
    init(_ spots: [V3], _ middle: Float, stands: Bool = false) { self.spots = spots; self.middle = middle; out = spots.map { _ in Spring(0) }; seen = spots.map { _ in 0 }; grow = out; core = Spring(stands ? 1 : 0); reach = spots.first.map { hypotf($0.x, $0.y) } ?? 0 }
    func step(_ dt: Float, _ open: Bool, _ much: Float = 1) {
        if open != was { was = open; t = 0 }; t += dt; let n = spots.count
        core.step(open ? 1 : t > 0.15 ? 0 : 1, dt, 330, 27); word += ((open && t > 0.36 ? 1 : 0) - word) * (1 - exp(-dt * 16)); var away: Float = 0, b = [0, 0, middle * max(core.x, 0), word]
        for i in 0..<n {
            let go = open ? t > 0.05 + Float(i) * 0.032 : t < Float(n - 1 - i) * 0.012; out[i].step(go ? 1 : 0, dt, open ? 205 : 300, open ? 24 - 7 * much : 34); let x = out[i].x
            grow[i].step(i == lit && open ? 1 : 0, dt, 300, 20); seen[i] += ((open && x > 0.86 ? 1 : 0) - seen[i]) * (1 - exp(-dt * (open ? 15 : 30))); away = max(away, abs(1 - x))
            let s = spots[i], r = s.z * (0.70 + 0.30 * x.clamped(0, 1)) * (1 + 0.11 * grow[i].x) * core.x.clamped(0, 1); b += [s.x * x, s.y * x, r, seen[i]]
        }
        if lit >= 0 && lit < n { shine = lit }; if shine < n { let k = shine * 4 + 4; glint = SIMD4(b[k], b[k + 1], b[k + 2], grow[shine].x.clamped(0, 1)) }
        melt = 0.010 + 0.032 * Goo.smooth(0.03, 0.5, away); blobs = b
    }
    var gone: Bool { !was && core.x < 0.03 }
}

/// The light under the cursor flows from one button to the next: the front edge runs ahead, the back edge follows. In pixels of the window.
struct Flow {
    private var e = [Spring](repeating: Spring(0), count: 4)
    private(set) var alpha: Float = 0
    var rect: [Float] { e.map { $0.x } }                           // left, top, right, bottom
    mutating func step(_ dt: Float, _ goal: [Float]?) {
        guard let g = goal else { alpha *= exp(-dt * 11); if alpha < 0.01 { alpha = 0 }; return }
        if alpha < 0.06 { let c = [(g[0] + g[2]) / 2, (g[1] + g[3]) / 2]; for i in 0..<4 { e[i].set(g[i] + (c[i % 2] - g[i]) * 0.35) } }
        alpha += (1 - alpha) * (1 - exp(-dt * 13))
        for a in 0..<2 { let right = g[a] + g[a + 2] > e[a].x + e[a + 2].x; e[a].step(g[a], dt, right ? 230 : 620, right ? 24 : 40); e[a + 2].step(g[a + 2], dt, right ? 620 : 230, right ? 40 : 24) }
    }
}
