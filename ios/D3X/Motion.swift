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
