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
    mutating func set(_ to: Float) { x = to; v = 0 }
    mutating func step(_ goal: Float, _ dt: Float, _ stiff: Float = 210, _ damp: Float = 20) {
        var left = dt
        while left > 0 { let h = min(left, 0.008); v += ((goal - x) * stiff - v * damp) * h; x += v * h; left -= h }
        if abs(goal - x) < 0.0005 && abs(v) < 0.005 { x = goal; v = 0 }
    }
}

/// Typing by looking: rest the dot on a key until it fills up.
final class LookTyper {
    private(set) var key = -1
    private(set) var fill: Float = 0
    /// How long this key has been looked at, in seconds.
    private(set) var looked: Float = 0
    private var twice = false
    func leave() { key = -1; fill = 0; looked = 0; twice = false }
    func again() { fill = 0; looked = 0; twice = true }
    /// The key to press now, or -1. A key is only left once the look is clearly outside it.
    func step(_ dt: Float, _ x: CGFloat, _ y: CGFloat, _ keys: [CGRect], _ wait: Float) -> Int {
        let p = CGPoint(x: x, y: y)
        var next = -1
        if key >= 0 && key < keys.count { let r = keys[key]; let m = min(r.width, r.height) * 0.24; if r.insetBy(dx: -m, dy: -m).contains(p) { next = key } }
        if next < 0 { next = keys.firstIndex { $0.insetBy(dx: -5, dy: -5).contains(p) } ?? -1 }
        if next != key { key = next; fill = 0; looked = 0; twice = false }
        if key < 0 { return -1 }
        looked += dt; fill += dt / (twice ? wait * 1.6 : wait); if fill < 1 { return -1 }          // the same letter again takes longer, so staying on it while thinking does not double it
        fill = 0; looked = 0; twice = true; return key
    }
}

/// Two fingers held up carry every window at once. They turn exactly as far as the hand does, from wherever they are: a second turn goes on where the first one ended.
final class Sweep {
    private(set) var on = false
    static let hold: Float = 0.45
    var progress: Float { (held / Sweep.hold).clamped(0, 1) }
    private var held: Float = 0, gone: Float = 0, lastYaw: Float = 0, lastPitch: Float = 0
    func step(_ dt: Float, _ shown: Bool, _ yaw: Float, _ pitch: Float) -> (Float, Float)? {
        if !on {
            held = shown ? held + dt : max(0, held - dt * 3)
            if held < Sweep.hold || !shown { return nil }
            on = true; gone = 0; lastYaw = yaw; lastPitch = pitch; return (0, 0)
        }
        if !shown { gone += dt; if gone > 0.25 { on = false; held = 0 }; return nil }
        if gone > 0.10 { lastYaw = yaw; lastPitch = pitch }                      // out of sight for a moment: go on from where the hand is now, without a leap
        gone = 0; let d = (Geo.wrap(yaw - lastYaw), pitch - lastPitch); lastYaw = yaw; lastPitch = pitch; return d
    }
    func stop() { on = false; held = 0 }
}

/// Pressing with the pointer finger, like a real button. First aim: raising the arm and finding the button never press anything. Once the finger rests on a button for a moment, the button waits a few centimetres
/// in front of the hand. Reach out to it, slowly or quickly, and it is pressed when you get there. Pull back a little to press again.
final class Poke {
    /// 0..1: how far the hand has come towards the button, 1 touches it.
    private(set) var reach: Float = 0
    /// Only when resting presses as well: 0..1, how much of the wait is over.
    private(set) var fill: Float = 0
    /// Where the finger aimed before it reached out. Reaching out always moves it a little.
    private(set) var at: V3?
    static let aim: Float = 0.28, full: Float = 0.080
    private var base: Float = 0, has = false, on: String?, here: Float = 0, lock: V3?, held: Float = 0, done = false, time: Float = 0, raw: V3?, gone: Float = 0
    private var x: Float = 0, y: Float = 0, rested = false, away: Float = 0, rest: Float = 0, trail: [(t: Float, key: String, dir: V3)] = []
    func reset() { reach = 0; fill = 0; at = nil; has = false; on = nil; here = 0; lock = nil; done = false; raw = nil; rested = false; away = 0; rest = 0; trail = [] }
    /// While the hand reaches out the cursor stays with the button. Call with every new direction of the finger.
    func steady(_ d: V3) -> V3 { raw = d; guard let l = lock else { return d }; return Geo.norm(l + (d - l) * 0.22) }
    /// The finger is not pointing. After a moment everything starts again.
    func idle(_ dt: Float) { gone += dt; if gone > 0.15 { reset() } }
    private func follow(_ far: Float, _ dt: Float, _ tau: Float) { base = has ? base + (far - base) * (1 - exp(-dt / tau)) : far; has = true }
    /// key: what the finger is on, nil for nothing. far: from Push. pace: how fast the cursor moves, radians a second. True when it presses.
    /// wait: seconds of resting that press as well, 0 for never. still: how far it may wander meanwhile, for places without a button.
    func step(_ dt: Float, _ key: String?, _ px: Float, _ py: Float, _ still: Float, _ wait: Float, _ far: Float, _ pace: Float) -> Bool {
        gone = 0; time += dt; rest -= dt
        if let l = lock, let d = raw, simd_dot(d, l) > 0.9855 {
            held += dt; if held > 1.3 { follow(far, dt, 1.4) }                  // half a reach that goes nowhere is forgotten. Further than 10 degrees away it was no reach
            reach = ((far - base - 0.010) / Poke.full).clamped(0, 1.4)
            if !done && reach >= 1 { done = true; at = l; fill = 0; rested = true; return true }
            if done && reach < 0.55 { done = false }; if reach < 0.10 { lock = nil }; return false
        }
        if lock != nil { lock = nil; here = 0; done = false }
        if let k = key, let d = raw { trail.append((time, k, d)); if trail.count > 40 { trail.removeFirst() } }
        guard let key = key else { fill = 0; reach = 0; here = 0; away += dt; follow(far, dt, 0.09); if away > 0.35 { on = nil; rested = false }; return false }
        away = 0; let moved = hypotf(px - x, py - y)
        if key != on { on = key; here = 0; x = px; y = py; fill = 0; rested = false } else if still > 0 && moved > still { x = px; y = py; fill = 0; if moved > still * 1.5 { rested = false } }
        here = pace < 0.55 ? here + dt : max(0, here - dt * 2)
        if here < Poke.aim { follow(far, dt, 0.09); reach = 0 }                  // still finding it: wherever the hand is now, it has not reached out yet
        else { follow(far, dt, far < base ? 0.15 : 5); reach = ((far - base - 0.010) / Poke.full).clamped(0, 1); if reach > 0.16 { held = 0; done = false; lock = trail.last { $0.t <= time - 0.16 && $0.key == key }?.dir ?? raw } }
        if rested || wait <= 0 || rest > 0 || reach > 0.10 { fill = 0; return false }
        fill += dt / wait; if fill < 1 { return false }
        fill = 0; rested = true; rest = wait; at = raw; return true
    }
}

/// Scrolling with an upright or hanging pointer finger. Starts softly, keeps an even pace, and carries on through moments in which the camera loses the finger.
final class Glider {
    private var pace: Float = 0, held: Float = 0, lost: Float = 0
    /// 1 up, -1 down, 0 not scrolling.
    private(set) var way = 0
    var going: Bool { held > 0.16 }
    func stop() { held = 0; pace = 0; way = 0; lost = 0 }
    func step(_ dt: Float, _ finger: Int, _ speed: Float) -> Float {
        if finger != 0 && finger == way { held += dt; lost = 0 } else if finger != 0 && way != 0 && !going { way = finger; held = 0; lost = 0 }
        else if way != 0 { lost += dt; if lost > (finger != 0 ? 0.12 : going ? 0.32 : 0.15) { way = finger; held = 0; lost = 0 } } else { way = finger; held = 0; lost = 0 }
        let go: Float = going ? Float(way) * speed : 0
        pace += (go - pace) * (1 - exp(-dt * (go == 0 ? 12 : 6))); if go == 0 && abs(pace) < speed * 0.04 { pace = 0 }; return pace * dt
    }
}

/// Moving a held window nearer or further: reach out to push it away, pull your hand back to bring it closer. Gentle on purpose: the measured distance is never quite steady.
final class Pull {
    private var r0: Float = 1, d0: Float = 1, r: Float = 1, out: Float = 0, calm: Float = 1
    /// calm: 1 as before, smaller needs a longer reach and moves more slowly, 0 keeps the distance. A fist looks smaller or larger to the camera with every little turn, so it gets a small number.
    func start(_ hand: Float, _ dist: Float, _ calm: Float = 1) { r0 = max(hand, 0.12); r = r0; d0 = dist; out = 0; self.calm = calm }
    func step(_ hand: Float, _ dt: Float) -> Float {
        if calm <= 0 { return d0 }
        r += (max(hand, 0.12) - r) * (1 - exp(-dt * 5 * calm)); let l = log(r / r0), x = max(abs(l) - 0.12 * (2 - calm), 0), k = 0.4 + 0.6 * calm, g = (1.1 * x + 1.6 * x * x) * k, most = 0.55 * dt * calm * k
        out += (((l < 0 ? -g : g) - out) * (1 - exp(-dt * 8 * calm))).clamped(-most, most); return d0 * exp(out)
    }
}

/// Smooths the cursor. It always stays with the point between thumb and finger: a soft spring takes out the shaking, more of it when the hand is nearly still.
/// Nothing pulls it, holds it or guesses where it is going.
final class Aimer {
    /// How fast the cursor moves, radians per second.
    var pace: Float { speed }
    private var sy: Float = 0, sp: Float = 0, vy: Float = 0, vp: Float = 0, has = false, speed: Float = 0, was = false, offY: Float = 0, offP: Float = 0, trail: [(Double, V3)] = []
    private(set) var shown = V3(0, 0, -1)
    func reset() { has = false; was = false; speed = 0; offY = 0; offP = 0; trail = [] }
    /// late: age of the camera picture in seconds. brisk: above 1 follows the hand faster, below 1 more gently.
    func step(_ aim: V3, _ pinch: Bool, _ now: Double, _ dt: Float, _ late: Double, _ brisk: Float = 1) -> V3 {
        let ty = Geo.rayYaw(aim), tp = Geo.rayPitch(aim); if !has { has = true; sy = ty; sp = tp; vy = 0; vp = 0 }
        let pull = (32 + 38 * (speed / 0.21).clamped(0, 1)) * brisk; var left = dt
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
    private let pause: Float, more: Float
    init(_ pause: Float = 4, _ more: Float = 8) { self.pause = pause; self.more = more }
    private var next: Float = 3, from: Float = -9, yaw: Float = 0, shape: Float = 0
    /// Flash 0..1, direction, shape, and how bright the bolt itself is.
    private(set) var bolt: [Float] = [0, 0, 0, 0]
    /// True on the frame a new strike begins.
    func step(_ t: Float) -> Bool {
        func r() -> Float { Float.random(in: 0..<1) }
        let hit = t >= next; if hit { from = t; next = t + pause + r() * more; yaw = r() < 0.7 ? (r() - 0.5) * 2.2 : r() * 6.283 - 3.1416; shape = r() }
        let d = t - from, a = exp(-d * 7), b: Float = d > 0.22 ? 0.8 * exp(-(d - 0.22) * 5) : 0
        bolt = [d < 2 ? max(a, b) * (0.55 + 0.45 * shape) : 0, yaw, shape, d < 0.10 || (d >= 0.22 && d <= 0.36) ? 1 : d < 0.22 ? 0.25 : 0]; return hit
    }
}

/// One look of the room tracker. ok: it is sure. turn: which way the head looked, in the tracker's own room. at: where it was, in metres. taken: when, in seconds.
struct Shot { let ok: Bool, turn: M3, at: V3, taken: Double }

/// Turns what the room tracker measures into steps of the head in the virtual room. The phone's own motion sensor stays in charge of turning, because it is quicker. It only drifts sideways, and that is put right here.
final class Steps {
    private var last: Shot?, align: Float = 0, has = false, from = V3(0, 0, 0), v = V3(0, 0, 0), p = V3(0, 0, 0), out: V3?
    private let filters = [OneEuro(1, 20), OneEuro(1, 20), OneEuro(1, 20)]
    /// Radians to add to where the front is, because the motion sensor has drifted.
    private(set) var drift: Float = 0
    func reset() { has = false; last = nil; out = nil; drift = 0; v = V3(0, 0, 0) }
    /// mine: where the motion sensor says the head looked when the picture was taken. Returns how far the head has moved since the last call, or nil when that is not known.
    func step(_ now: Shot?, _ mine: M3, _ t: Double, _ ahead: Float) -> V3? {
        drift = 0
        // Lost for a moment, for example by a quick turn or a hand over the lens: nothing moves. When it knows again where it is, the windows go back to where they belong.
        guard let s = now, s.ok else { v = V3(0, 0, 0); if let l = last, t - l.taken > 12 { reset() }; return nil }
        if last?.taken != s.taken {
            let e = mine * s.turn.t, was = last; last = s
            if e.y.y < 0.94 { reset(); return nil }          // the two do not agree on which way is up: better not to move anything than to move it wrongly
            let yaw = Geo.yawOf(e)
            if !has { has = true; align = yaw; from = s.at; p = V3(0, 0, 0); v = V3(0, 0, 0); out = nil; filters.forEach { $0.reset() } }
            else {
                let off = Geo.wrap(yaw - align); if abs(off) > 0.35 { reset(); return nil }
                let real = Float(s.taken - (was?.taken ?? s.taken)), gap = real.clamped(0.01, 0.2); drift = off * (1 - exp(-gap * 0.8))
                let d = Geo.ry(align).rot(s.at - from); from = s.at
                if simd_length(d) > 0.4 + 1.6 * real.clamped(0, 4) { v = V3(0, 0, 0) }              // it found itself again somewhere else: that was no step
                else { p += d; if real > 0.3 { v = V3(0, 0, 0) } else { v += (d / gap - v) * (1 - exp(-gap * 9)) } }
            }
        }
        let go = ((simd_length(v) - 0.04) / 0.16).clamped(0, 1), late = (Float(t - s.taken) + ahead).clamped(0, 0.13) * go, a = p + v * late
        let q = V3(filters[0].step(a.x, t), filters[1].step(a.y, t), filters[2].step(a.z, t)), was = out; out = q
        return was.map { q - $0 }
    }
}
