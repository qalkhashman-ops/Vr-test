import Foundation
import simd

typealias V3 = SIMD3<Float>

/// Rows of a 3x3 matrix that turns head space into world space.
struct M3 {
    var x: V3, y: V3, z: V3
    static let id = M3(x: V3(1, 0, 0), y: V3(0, 1, 0), z: V3(0, 0, 1))
    @inline(__always) func rot(_ v: V3) -> V3 { V3(simd_dot(x, v), simd_dot(y, v), simd_dot(z, v)) }
    var c0: V3 { V3(x.x, y.x, z.x) }
    var c1: V3 { V3(x.y, y.y, z.y) }
    var c2: V3 { V3(x.z, y.z, z.z) }
    var t: M3 { M3(x: c0, y: c1, z: c2) }
    static func * (a: M3, b: M3) -> M3 {
        let c0 = a.rot(b.c0), c1 = a.rot(b.c1), c2 = a.rot(b.c2)
        return M3(x: V3(c0.x, c1.x, c2.x), y: V3(c0.y, c1.y, c2.y), z: V3(c0.z, c1.z, c2.z))
    }
    var list: [Float] { [x.x, x.y, x.z, y.x, y.y, y.z, z.x, z.y, z.z] }
}

/// Plain maths, in metres. Head sits at 0,0,0, looks along -z, y is up.
enum Geo {
    static func ry(_ t: Float) -> M3 { let c = cos(t), s = sin(t); return M3(x: V3(c, 0, s), y: V3(0, 1, 0), z: V3(-s, 0, c)) }
    static func yawOf(_ m: M3) -> Float { atan2(m.x.z, m.z.z) }
    static func norm(_ v: V3) -> V3 { v / simd_length(v) }
    /// The smallest turn that brings straight ahead (0, 0, -1) onto d.
    static func towards(_ d: V3) -> M3 {
        let ax = d.y, ay = -d.x, c = -d.z
        let k = 1 / max(1 + c, 1e-3)
        return M3(x: V3(c + ax * ax * k, ax * ay * k, ay), y: V3(ax * ay * k, c + ay * ay * k, -ax), z: V3(-ay, ax, c))
    }
    static func rayYaw(_ d: V3) -> Float { atan2(-d.x, -d.z) }
    static func rayPitch(_ d: V3) -> Float { asin(min(max(d.y, -1), 1)) }
    static func dirOf(_ yaw: Float, _ pitch: Float) -> V3 { V3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch)) }
    /// How fast b has turned from a, in radians a second about the viewer's own axes.
    static func spin(_ a: M3, _ b: M3, _ dt: Float) -> V3 {
        let q = a.t * b
        return V3(q.z.y - q.y.z, q.x.z - q.z.x, q.y.x - q.x.y) / (2 * dt)
    }
    static func turn(_ m: M3, _ w: V3, _ dt: Float) -> M3 {
        let a = simd_length(w); if a < 1e-4 { return m }
        let h = a * dt, s = sin(h), c = 1 - cos(h), n = w / a
        let x = n.x, y = n.y, z = n.z
        let r = M3(x: V3(1 - c * (y * y + z * z), c * x * y - s * z, c * x * z + s * y),
                   y: V3(c * x * y + s * z, 1 - c * (x * x + z * z), c * y * z - s * x),
                   z: V3(c * x * z - s * y, c * y * z + s * x, 1 - c * (x * x + y * y)))
        return m * r
    }
    /// A place given as turn, height and distance, seen after the head has moved by m.
    static func moved(_ yaw: Float, _ pitch: Float, _ dist: Float, _ m: V3) -> (Float, Float, Float) {
        let c = dirOf(yaw, pitch) * dist - m, l = simd_length(c); if l < 0.01 { return (yaw, pitch, 0.35) }
        return (rayYaw(c / l), rayPitch(c / l), max(l, 0.35))
    }
    static func wrap(_ a: Float) -> Float { var x = a; while x > .pi { x -= 2 * .pi }; while x < -.pi { x += 2 * .pi }; return x }
}

extension Comparable { func clamped(_ lo: Self, _ hi: Self) -> Self { min(max(self, lo), hi) } }

/// One flat rectangle hanging in space, facing the viewer. Always a plane, never bent.
struct Quad {
    var c: V3; let r: V3, n: V3, u: V3, hw: Float, hh: Float
    init(_ yaw: Float, _ pitch: Float, _ dist: Float, _ hw: Float, _ hh: Float, _ tilt: Bool, _ turn: Float = 0) {
        let a = yaw + turn          // turn: a window that kept its angle while you walked round it
        self.hw = hw; self.hh = hh
        c = Geo.dirOf(yaw, pitch) * dist
        r = V3(cos(a), 0, -sin(a))
        n = tilt ? V3(sin(a) * cos(pitch), -sin(pitch), cos(a) * cos(pitch)) : V3(sin(a), 0, cos(a))
        u = simd_cross(n, r)
    }
    /// Moved sideways in its own plane, in metres.
    func aside(_ x: Float) -> Quad { var q = self; q.c += r * x; return q }
    func point(_ ax: Float, _ ay: Float) -> V3 { c + r * (ax * hw) + u * (ay * hh) }
    /// Where a ray from the head crosses this plane: across -1..1, up -1..1, distance.
    func hit(_ d: V3) -> V3? {
        let k = simd_dot(d, n); if k > -1e-4 { return nil }
        let t = simd_dot(c, n) / k; if t <= 0 { return nil }
        let p = d * t - c
        return V3(simd_dot(p, r) / hw, simd_dot(p, u) / hh, t)
    }
}
