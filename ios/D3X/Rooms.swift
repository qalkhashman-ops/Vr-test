import AVFoundation
import ImageIO
import OpenGLES
import UIKit

/// Rooms that were painted in advance in 3D software, all the way round, one picture for each eye. Showing them costs the graphics chip very little,
/// which leaves it free for hand tracking. pano.frag adds what moves: fire, rain, clouds and lightning.
final class PaintedRooms {
    private static let files = [6: "bedroom", 7: "storm", 8: "cabin"]
    static func painted(_ env: Int) -> Bool { (5...8).contains(env) }
    private struct Sheet { let w: Int, h: Int, px: CGContext }
    private let queue = DispatchQueue(label: "rooms", qos: .userInitiated)
    private var noise: GLuint = 0
    /// Random dots, blurred by the graphics chip itself: far cheaper than working out clouds and waves number by number.
    private func dots() {
        glGenTextures(1, &noise); glBindTexture(GLenum(GL_TEXTURE_2D), noise); var b = [UInt8](); b.reserveCapacity(262144); for _ in 0..<65536 { let q = UInt8.random(in: 0...255); b += [q, q, q, 255] }
        for (k, v) in [(GL_TEXTURE_MIN_FILTER, GL_LINEAR), (GL_TEXTURE_MAG_FILTER, GL_LINEAR), (GL_TEXTURE_WRAP_S, GL_REPEAT), (GL_TEXTURE_WRAP_T, GL_REPEAT)] { glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(k), v) }
        glTexImage2D(GLenum(GL_TEXTURE_2D), 0, GL_RGBA8, 256, 256, 0, GLenum(GL_RGBA), GLenum(GL_UNSIGNED_BYTE), b)
    }
    private var prog: Prog?, tex: [GLuint] = [0, 0, 0, 0], fresh: [GLuint] = [0, 0, 0, 0], haveKey = "", asked = "", ready: (String, [Sheet])?, up: (String, [Sheet])?, sheet = 0, row = 0

    private static func read(_ name: String, _ shrink: Int) -> Sheet? {
        guard let u = Bundle.main.url(forResource: name, withExtension: "jpg"), let s = CGImageSourceCreateWithURL(u as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let w = i.width / shrink, h = i.height / shrink
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .medium; c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)); return Sheet(w: w, h: h, px: c)
    }
    /// Loads what this room needs, a little every frame so nothing stutters. True once it can be drawn.
    func prepare(_ env: Int, _ day: Bool, _ shrink: Int, _ eyes: Int) -> Bool {
        if prog == nil { prog = Prog(GLSL.FULL_VS, Bundle.main.path(forResource: "pano", ofType: "frag").flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? "") }
        guard let name = PaintedRooms.files[env] else { return true }
        let time = day && env != 7 ? "day" : "night", key = "\(env) \(time) \(shrink) \(eyes)"
        if haveKey == key { return true }
        if asked != key { asked = key; ready = nil
            queue.async { [weak self] in
                var l: [Sheet] = []
                for e in ["left", "right"].prefix(eyes) { for (n, k) in [("\(name)_\(time)_\(e)", shrink), ("\(name)_\(time)_\(e)_map", 1)] { if let s = PaintedRooms.read(n, k) { l.append(s) } } }
                DispatchQueue.main.async { if let me = self, me.asked == key, l.count == eyes * 2 { me.ready = (key, l) } else if l.count != eyes * 2 { Demo.say("room pictures missing: \(name) \(time)") } }
            } }
        if let r = ready { up = r; ready = nil; sheet = 0; row = 0 }
        if let u = up {
            if u.0 != asked { up = nil } else {
                let s = u.1[sheet], T = GLenum(GL_TEXTURE_2D); glActiveTexture(GLenum(GL_TEXTURE0))
                if row == 0 {
                    if fresh[sheet] != 0 { glDeleteTextures(1, &fresh[sheet]) }; glGenTextures(1, &fresh[sheet]); glBindTexture(T, fresh[sheet])
                    for (k, v) in [(GL_TEXTURE_MIN_FILTER, GL_LINEAR), (GL_TEXTURE_MAG_FILTER, GL_LINEAR), (GL_TEXTURE_WRAP_S, GL_REPEAT), (GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE)] { glTexParameteri(T, GLenum(k), v) }
                    glTexImage2D(T, 0, GL_RGBA8, GLsizei(s.w), GLsizei(s.h), 0, GLenum(GL_RGBA), GLenum(GL_UNSIGNED_BYTE), nil)
                }
                glBindTexture(T, fresh[sheet]); let rows = min(Demo.on ? s.h : max(64, 700_000 / s.w), s.h - row)
                glTexSubImage2D(T, 0, 0, GLint(row), GLsizei(s.w), GLsizei(rows), GLenum(GL_RGBA), GLenum(GL_UNSIGNED_BYTE), s.px.data! + row * s.w * 4); row += rows
                if row >= s.h { row = 0; sheet += 1; if sheet >= u.1.count { up = nil; glDeleteTextures(4, &tex); tex = fresh; fresh = [0, 0, 0, 0]; haveKey = u.0; Demo.say("room pictures ready") } }
            } }
        return haveKey.hasPrefix("\(env) ")
    }
    func draw(_ env: Int, _ eye: Int, _ head: M3, _ e: V3, _ v: [Float], _ time: Float, _ dim: Float, _ day: Float, _ fade: Float, _ bolt: [Float]) {
        guard let p = prog else { return }; let k = tex[eye * 2] != 0 ? eye * 2 : 0
        glActiveTexture(GLenum(GL_TEXTURE3)); if noise == 0 { dots() }; glBindTexture(GLenum(GL_TEXTURE_2D), noise)
        p.use(); p.i("uNoise", 3); glUniformMatrix3fv(p.u("uRot"), 1, GLboolean(GL_TRUE), head.list); p.f3("uEye", e); p.f4("uView", v); p.i("uRoom", env); p.f("uTime", time.truncatingRemainder(dividingBy: 3600)); p.f("uDim", dim); p.f("uDay", day); p.f("uFade", fade); p.f4("uBolt", bolt); p.i("uPano", 0); p.i("uMap", 2)
        glActiveTexture(GLenum(GL_TEXTURE2)); glBindTexture(GLenum(GL_TEXTURE_2D), tex[k + 1]); glActiveTexture(GLenum(GL_TEXTURE0)); glBindTexture(GLenum(GL_TEXTURE_2D), tex[k]); glDrawArrays(GLenum(GL_TRIANGLES), 0, 3)
    }
}

/// Rain and thunder, made on the phone. Nothing is made or played until the sounds are switched on.
final class RoomSounds {
    private var rain: AVAudioPlayer?, claps: [AVAudioPlayer] = [], asked = false, on = false, k = 0
    private static let rate = 22050
    /// env: the room being shown, or -1 for silence.
    func update(_ env: Int) {
        let want = env == 4 || env == 7 || env == 8
        if want && !asked { asked = true
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let r = try? AVAudioPlayer(data: RoomSounds.wav(RoomSounds.makeRain(), 2)); r?.numberOfLoops = -1; r?.volume = 0; r?.prepareToPlay()
                let c = (1...3).compactMap { _ in try? AVAudioPlayer(data: RoomSounds.wav(RoomSounds.makeThunder(), 1)) }
                DispatchQueue.main.async { self?.rain = r; self?.claps = c }
            } }
        guard let r = rain, want != on else { return }; on = want
        if want { try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers); r.play(); r.setVolume(0.45, fadeDuration: 1.5) }
        else { r.setVolume(0, fadeDuration: 0.8); DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in if self?.on == false { self?.rain?.pause() } } }
    }
    func thunder(_ v: Float) { if claps.isEmpty { return }; let c = claps[k % claps.count]; k += 1; c.volume = v; c.currentTime = 0; c.play() }
    func pause() { rain?.pause(); rain?.volume = 0; claps.forEach { $0.stop() }; on = false }

    private static func wav(_ s: [Int16], _ channels: Int) -> Data {
        var d = Data(); func n<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); n(UInt32(36 + s.count * 2)); d.append(contentsOf: Array("WAVEfmt ".utf8)); n(UInt32(16)); n(UInt16(1)); n(UInt16(channels)); n(UInt32(rate)); n(UInt32(rate * channels * 2)); n(UInt16(channels * 2)); n(UInt16(16)); d.append(contentsOf: Array("data".utf8)); n(UInt32(s.count * 2))
        s.withUnsafeBytes { d.append(contentsOf: $0) }; return d
    }
    private static func level(_ x: [Float]) -> [Int16] { let p = max(x.reduce(0) { max($0, abs($1)) }, 1e-6); return x.map { Int16($0 / p * 26000) } }
    private struct Noise { var s: UInt32; mutating func next() -> Float { s ^= s << 13; s ^= s >> 17; s ^= s << 5; return Float(s) / Float(UInt32.max) } }
    /// Ten seconds of soft rain on glass that loop without a seam.
    private static func makeRain() -> [Int16] {
        let n = rate * 10, fade = rate / 2; var r = Noise(s: 777), out = [Float](repeating: 0, count: n * 2)
        for ch in 0..<2 {
            var low: Float = 0, mid: Float = 0, slow: Float = 0, b = [Float](repeating: 0, count: n + fade)
            for i in 0..<(n + fade) { let w = r.next() * 2 - 1; low += 0.012 * (w - low); mid += 0.22 * (w - mid); slow += 0.0004 * ((r.next() * 2 - 1) - slow); let hush = (mid - low) * 0.30 * (1 + slow * 12); b[i] = low * 1.5 + hush + w * 0.02 }
            for i in 0..<n { if i < fade { let k = Float(i) / Float(fade); out[i * 2 + ch] = b[i] * sqrt(k) + b[n + i] * sqrt(1 - k) } else { out[i * 2 + ch] = b[i] } }
        }
        for _ in 0..<340 {
            let at = Int(r.next() * Float(n - 1)), f = 900 + r.next() * r.next() * 4200, len = Int(Float(rate) * (0.012 + r.next() * 0.03)), a = 0.03 + 0.20 * r.next() * r.next() * r.next(), pan = r.next()
            for i in 0..<len { let u = Float(i) / Float(len), wave = sin(2 * Float.pi * f * Float(i) / Float(rate) * (1 - 0.15 * u)), s = a * exp(-6 * u) * min(1, Float(i) / 12) * wave, j = (at + i) % n; out[j * 2] += s * (1 - pan); out[j * 2 + 1] += s * pan }
        }
        return level(out)
    }
    private static func makeThunder() -> [Int16] {
        let n = rate * 6; var r = Noise(s: UInt32.random(in: 1...9999)), out = [Float](repeating: 0, count: n), a: Float = 0, b: Float = 0, c: Float = 0
        let rolls = (0..<6).map { _ in V3(0.15 + r.next() * 3.2, 0.18 + r.next() * 0.6, 0.35 + r.next() * 0.65) }
        for i in 0..<n {
            let t = Float(i) / Float(rate), w = r.next() * 2 - 1; a += 0.020 * (w - a); b += 0.030 * (a - b); c += 0.25 * (w - c)
            var e = 0.55 * min(1, t / 0.06) * exp(-t * 0.9); for q in rolls { let d = (t - q.x) / q.y; e += q.z * exp(-d * d) * exp(-t * 0.35) }
            let crack = (c - a) * 0.10 * exp(-t * 5) * min(1, t / 0.01); out[i] = ((b * 5 + a * 0.8) * e + crack) * min(1, Float(n - i) / 8000)
        }
        return level(out)
    }
}
