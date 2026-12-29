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

/// Smooths the cursor. It always stays with the point between thumb and finger: a soft spring takes out the shaking, more of it when the hand is nearly still.
/// Nothing pulls it, holds it or guesses where it is going.
final class Aimer {
    private var sy: Float = 0, sp: Float = 0, vy: Float = 0, vp: Float = 0, has = false, speed: Float = 0, was = false, offY: Float = 0, offP: Float = 0, trail: [(Double, V3)] = []
    private(set) var shown = V3(0, 0, -1)
    func reset() { has = false; was = false; speed = 0; offY = 0; offP = 0; trail = [] }
    private func soft(_ a: Float, _ b: Float, _ x: Float) -> Float { let u = ((x - a) / (b - a)).clamped(0, 1); return u * u * (3 - 2 * u) }
    /// late: age of the camera picture in seconds. brisk: above 1 follows the hand faster, below 1 more gently.
    func step(_ aim: V3, _ pinch: Bool, _ now: Double, _ dt: Float, _ late: Double, _ brisk: Float = 1) -> V3 {
        let ty = Geo.rayYaw(aim), tp = Geo.rayPitch(aim); if !has { has = true; sy = ty; sp = tp; vy = 0; vp = 0 }
        let pull = (25 + 37 * soft(0.04, 0.55, speed)) * brisk; var left = dt
        while left > 1e-5 { let h = min(left, 0.005), ay = Geo.wrap(ty - sy) * pull * pull - vy * 2 * pull, ap = (tp - sp) * pull * pull - vp * 2 * pull; vy += ay * h; vp += ap * h; sy = Geo.wrap(sy + vy * h); sp += vp * h; left -= h }
        speed += (hypotf(vy, vp) - speed) * (1 - exp(-dt * 14))
        // Closing the fingers quickly nudges the point between them. So a click counts where the cursor was a moment earlier, if that is close by.
        if pinch && !was, let a = trail.last(where: { $0.0 <= now - 0.04 - late })?.1 { let y = Geo.wrap(Geo.rayYaw(a) - sy), p = Geo.rayPitch(a) - sp; if hypotf(y, p) < 0.055 { offY = y; offP = p } }
        if !pinch { let k = exp(-dt * 7); offY *= k; offP *= k }
        was = pinch; let out = Geo.dirOf(sy + offY, (sp + offP).clamped(-1.5, 1.5)); if !pinch { trail.append((now, out)); if trail.count > 40 { trail.removeFirst() } }
        shown = out; return out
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
