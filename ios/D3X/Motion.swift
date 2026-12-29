import Foundation
import CoreGraphics
import simd

/// One Euro filter: heavy smoothing when nearly still, almost none when moving fast.
final class OneEuro {
    private let minCut: Float, beta: Float, dCut: Float
    private var x: Float = 0, dx: Float = 0, t = -1.0
    init(_ minCut: Float, _ beta: Float, _ dCut: Float = 1) { self.minCut = minCut; self.beta = beta; self.dCut = dCut }
    private func a(_ cut: Float, _ dt: Float) -> Float { let r = 2 * Float.pi * cut * dt; return r / (r + 1) }
    func reset() { t = -1 }
    func step(_ v: Float, _ now: Double) -> Float {
        if t < 0 { x = v; dx = 0; t = now; return v }
        let dt = Float(now - t).clamped(0.001, 0.2); t = now
        dx += a(dCut, dt) * ((v - x) / dt - dx)
        x += a(minCut + beta * abs(dx), dt) * (v - x)
        return x
    }
}

/// The same filter for a pointing direction.
final class DirEuro {
    private let fy: OneEuro, fp: OneEuro
    private var last: Float = 0
    init(_ minCut: Float, _ beta: Float) { fy = OneEuro(minCut, beta); fp = OneEuro(minCut, beta) }
    func reset() { fy.reset(); fp.reset(); last = 0 }
    func step(_ d: V3, _ now: Double) -> V3 { last += Geo.wrap(Geo.rayYaw(d) - last); return Geo.dirOf(fy.step(last, now), fp.step(Geo.rayPitch(d), now)) }
}

/// Damped spring for open, close and hover movement.
struct Spring {
    var x: Float; private var v: Float = 0
    init(_ x: Float) { self.x = x }
    mutating func step(_ goal: Float, _ dt: Float, _ stiff: Float = 210, _ damp: Float = 20) {
        var left = dt
        while left > 0 { let h = min(left, 0.008); v += ((goal - x) * stiff - v * damp) * h; x += v * h; left -= h }
        if abs(goal - x) < 0.0005 && abs(v) < 0.005 { x = goal; v = 0 }
    }
}

/// Learns one person's pinch: an open hand, then three pinches.
final class Trainer {
    enum Step { case show, open, pinch, done, failed }
    private(set) var step = Step.show
    private(set) var start: Float = 0
    var pinches: Int { lows.count }
    private var opens: [Float] = [], lows: [Float] = []
    private var t0 = 0.0, open: Float = 0, low: Float = 9, closed = false, retries = 0
    func feed(_ r: Float, _ now: Double) {
        switch step {
        case .show: step = .open; t0 = now
        case .open:
            opens.append(r)
            if now - t0 > 2 && opens.count >= 15 {
                open = opens.sorted()[opens.count / 4]
                if open < 0.5 { opens = []; t0 = now; retries += 1; if retries > 2 { step = .failed } } else { step = .pinch; t0 = now }
            }
        case .pinch:
            if !closed && r < open * 0.55 { closed = true; low = r }
            else if closed {
                low = min(low, r)
                if r > open * 0.7 {
                    closed = false; lows.append(low)
                    if lows.count == 3 { let c = max(lows.sorted()[1], lows.max()! * 0.8); start = (c + 0.05).clamped(0.13, 0.27); step = .done }
                }
            }
        default: break
        }
    }
    func tick(_ now: Double) { if step == .pinch && now - t0 > 12 { step = .failed } }
}

/// Typing by looking: rest the dot on a key until it fills up.
final class LookTyper {
    private(set) var key = -1
    private(set) var fill: Float = 0
    func leave() { key = -1; fill = 0 }
    func again() { fill = 0 }
    /// The key to press now, or -1. A key is only left once the look is clearly outside it.
    func step(_ dt: Float, _ x: CGFloat, _ y: CGFloat, _ keys: [CGRect], _ wait: Float) -> Int {
        let p = CGPoint(x: x, y: y)
        var next = -1
        if key >= 0 && key < keys.count { let r = keys[key]; let m = min(r.width, r.height) * 0.24; if r.insetBy(dx: -m, dy: -m).contains(p) { next = key } }
        if next < 0 { next = keys.firstIndex { $0.insetBy(dx: -5, dy: -5).contains(p) } ?? -1 }
        if next != key { key = next; fill = 0 }
        if key < 0 { return -1 }
        fill += dt / wait; if fill < 1 { return -1 }
        fill = 0; return key
    }
}

/// Two fingers held up carry every window at once.
final class Sweep {
    private(set) var on = false
    static let hold: Float = 0.45, near: Float = 0.6
    var progress: Float { (held / Sweep.hold).clamped(0, 1) }
    private var held: Float = 0, gone: Float = 0, lastYaw: Float = 0, lastPitch: Float = 0
    func step(_ dt: Float, _ shown: Bool, _ yaw: Float, _ pitch: Float, _ anchor: Float) -> (Float, Float)? {
        if !on {
            held = shown ? held + dt : max(0, held - dt * 3)
            if held < Sweep.hold || !shown { return nil }
            on = true; gone = 0; lastYaw = yaw; lastPitch = pitch
            let away = Geo.wrap(yaw - anchor)
            return (abs(away) > Sweep.near ? away : 0, 0)
        }
        if !shown { gone += dt; if gone > 0.25 { on = false; held = 0 }; return nil }
        gone = 0
        let d = (Geo.wrap(yaw - lastYaw), pitch - lastPitch); lastYaw = yaw; lastPitch = pitch; return d
    }
    func stop() { on = false; held = 0 }
}

/// Pressing with one outstretched finger: rest the fingertip on a button until the dot fills. It presses once, and again only after the finger has been elsewhere.
final class Poke {
    private(set) var fill: Float = 0
    private var on: String?, x: Float = 0, y: Float = 0, done = false, away: Float = 0, rest: Float = 0
    func reset() { fill = 0; on = nil; done = false; away = 0; rest = 0 }
    /// key: what the fingertip is on, nil for nothing. still: how far it may wander, for places without a button. True when it presses.
    func step(_ dt: Float, _ key: String?, _ px: Float, _ py: Float, _ still: Float, _ wait: Float) -> Bool {
        rest -= dt; guard let key = key else { fill = 0; away += dt; if away > 0.35 { on = nil; done = false }; return false }
        away = 0; let far = hypotf(px - x, py - y)
        if key != on { on = key; x = px; y = py; fill = 0; done = false }
        else if still > 0 && far > still { x = px; y = py; fill = 0; if far > still * 1.5 { done = false } }
        if done || rest > 0 { return false }
        fill += dt / wait; if fill < 1 { return false }
        fill = 0; done = true; rest = wait; x = px; y = py; return true
    }
}

/// Moving a held window nearer or further: reach out to push it away, pull your hand back to bring it closer. Gentle on purpose: the measured distance is never quite steady.
final class Pull {
    private var r0: Float = 1, d0: Float = 1, r: Float = 1, out: Float = 0
    func start(_ hand: Float, _ dist: Float) { r0 = max(hand, 0.12); r = r0; d0 = dist; out = 0 }
    func step(_ hand: Float, _ dt: Float) -> Float {
        r += (max(hand, 0.12) - r) * (1 - exp(-dt * 5)); let l = log(r / r0), x = max(abs(l) - 0.12, 0), g = 1.1 * x + 1.6 * x * x, most = 0.55 * dt
        out += (((l < 0 ? -g : g) - out) * (1 - exp(-dt * 8))).clamped(-most, most); return d0 * exp(out)
    }
}

/// Turns where a hand points into where its cursor is. While the fingers close the cursor grows heavy and stays home, so the hand may sink or drift without
/// taking the click along. A clear, quick move still gets through.
final class Aimer {
    private var sy: Float = 0, sp: Float = 0, vy: Float = 0, vp: Float = 0, jy: Float = 0, jp: Float = 0, last: V3?
    /// Where to draw the cursor: the same place, except that jumps are always turned into a short glide.
    private(set) var shown = V3(0, 0, -1)
    private var was = false, until = 0.0, anchor = V3(0, 0, -1), ly: Float = 0, lp: Float = 0, has = false, speed: Float = 0
    private var home: V3?, trail: [(Double, V3)] = [], offYaw: Float = 0, offPitch: Float = 0
    func reset() { was = false; has = false; last = nil; jy = 0; jp = 0; speed = 0; offYaw = 0; offPitch = 0; home = nil; trail = [] }
    private func soft(_ a: Float, _ b: Float, _ x: Float) -> Float { let u = ((x - a) / (b - a)).clamped(0, 1); return u * u * (3 - 2 * u) }
    /// late: age of the camera picture in seconds. brisk: above 1 follows the hand faster, below 1 more gently.
    func step(_ aim: V3, _ pinch: Bool, _ closing: Float, _ now: Double, _ dt: Float, _ late: Double, _ brisk: Float = 1) -> V3 {
        // The cursor hangs on the hand like on a soft spring: it starts and stops smoothly, never flies past and never leaps.
        let ty = Geo.rayYaw(aim), tp = Geo.rayPitch(aim); if !has { has = true; sy = ty; sp = tp; vy = 0; vp = 0; ly = ty; lp = tp }
        let pull = (28 + 32 * soft(0.08, 0.7, speed)) * brisk; var left = dt
        while left > 1e-5 { let h = min(left, 0.005), ay = Geo.wrap(ty - sy) * pull * pull - vy * 2 * pull, ap = (tp - sp) * pull * pull - vp * 2 * pull; vy += ay * h; vp += ap * h; sy = Geo.wrap(sy + vy * h); sp += vp * h; left -= h }
        let y = sy, p = sp, s = Geo.dirOf(y, p)
        let my = Geo.wrap(y - ly), mp = p - lp; ly = y; lp = p; speed += (hypotf(my, mp) / dt - speed) * (1 - exp(-dt * 12))
        let out: V3
        if pinch && !was { anchor = trail.last { $0.0 <= now - 0.05 - late }?.1 ?? trail.first?.1 ?? s; until = now + 0.15 }     // click where the cursor was just before the fingers met
        if pinch && now < until { out = anchor; offYaw = Geo.wrap(Geo.rayYaw(anchor) - y); offPitch = Geo.rayPitch(anchor) - p }
        else {
            if !pinch {
                let heavy = soft(0.10, 0.32, closing) * (1 - soft(0.45, 1.1, speed))
                if closing < 0.08 || speed > 0.8 { home = nil } else if home == nil && closing > 0.14 { home = trail.last { $0.0 <= now - 0.10 - late }?.1 }
                offYaw = (offYaw - my * heavy * 0.92).clamped(-0.4, 0.4); offPitch = (offPitch - mp * heavy * 0.92).clamped(-0.4, 0.4); let fade = exp(-dt * 3 * (1 - heavy)); offYaw *= fade; offPitch *= fade
                if let h = home { let dy = Geo.wrap(Geo.rayYaw(h) - y - offYaw), dp = Geo.rayPitch(h) - p - offPitch, back = heavy * (1 - soft(0.10, 0.16, hypotf(dy, dp))) * (1 - exp(-dt * 5)); offYaw += dy * back; offPitch += dp * back }
            }
            let d = Geo.dirOf(y + offYaw, (p + offPitch).clamped(-1.5, 1.5)); out = d; if !pinch { trail.append((now, out)); if trail.count > 40 { trail.removeFirst() } }
        }
        // the click goes exactly where it was aimed; on screen the cursor slides there
        if let o = last, pinch != was || (pinch && simd_dot(o, out) < 0.99995 && now >= until && now - until <= 0.05) { jy = Geo.wrap(Geo.rayYaw(shown) - Geo.rayYaw(out)); jp = Geo.rayPitch(shown) - Geo.rayPitch(out) }
        let k = exp(-dt * 12); jy *= k; jp *= k; shown = Geo.dirOf(Geo.rayYaw(out) + jy, (Geo.rayPitch(out) + jp).clamped(-1.5, 1.5)); last = out
        was = pinch; return out
    }
}

/// Decides when lightning strikes, so the picture and the thunder agree. At most two soft pulses a strike and several seconds between strikes.
final class Storm {
    private var next: Float = 3, from: Float = -9, yaw: Float = 0, shape: Float = 0
    /// Flash 0..1, direction, shape, and how bright the bolt itself is.
    private(set) var bolt: [Float] = [0, 0, 0, 0]
    /// True on the frame a new strike begins.
    func step(_ t: Float) -> Bool {
        func r() -> Float { Float.random(in: 0..<1) }
        let hit = t >= next; if hit { from = t; next = t + 4 + r() * 8; yaw = r() < 0.7 ? (r() - 0.5) * 2.2 : r() * 6.283 - 3.1416; shape = r() }
        let d = t - from, a = exp(-d * 7), b: Float = d > 0.22 ? 0.8 * exp(-(d - 0.22) * 5) : 0
        bolt = [d < 2 ? max(a, b) * (0.55 + 0.45 * shape) : 0, yaw, shape, d < 0.10 || (d >= 0.22 && d <= 0.36) ? 1 : d < 0.22 ? 0.25 : 0]; return hit
    }
}
