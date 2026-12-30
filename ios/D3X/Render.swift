import UIKit
import OpenGLES
import simd

final class GLView: UIView { override class var layerClass: AnyClass { CAEAGLLayer.self } }

final class Prog {
    let id: GLuint; private var loc: [String: GLint] = [:]
    init(_ vs: String, _ fs: String) {
        id = glCreateProgram()
        for (type, src) in [(GL_VERTEX_SHADER, vs), (GL_FRAGMENT_SHADER, fs)] {
            let s = glCreateShader(GLenum(type)); src.withCString { p in var q: UnsafePointer<GLchar>? = p; glShaderSource(s, 1, &q, nil) }; glCompileShader(s)
            var ok: GLint = 0; glGetShaderiv(s, GLenum(GL_COMPILE_STATUS), &ok)
            if ok == 0 { var log = [GLchar](repeating: 0, count: 2048); glGetShaderInfoLog(s, 2048, nil, &log); fputs("D3X shader problem: \(String(cString: log))\n", stderr) }
            glAttachShader(id, s)
        }
        glLinkProgram(id)
    }
    func u(_ n: String) -> GLint { if let l = loc[n] { return l }; let l = glGetUniformLocation(id, n); loc[n] = l; return l }
    func f(_ n: String, _ v: Float) { glUniform1f(u(n), v) }
    func i(_ n: String, _ v: Int) { glUniform1i(u(n), GLint(v)) }
    func f2(_ n: String, _ a: Float, _ b: Float) { glUniform2f(u(n), a, b) }
    func f3(_ n: String, _ v: V3) { glUniform3f(u(n), v.x, v.y, v.z) }
    func f4(_ n: String, _ v: [Float]) { glUniform4f(u(n), v[0], v[1], v[2], v[3]) }
    func use() { glUseProgram(id) }
}

/// Draws the room, windows, hands and cursors for both eyes, then bends both pictures for the headset's lenses.
final class Render {
    let ctx: EAGLContext; private let layer: CAEAGLLayer
    private var fb: GLuint = 0, rb: GLuint = 0, w = 1, h = 1
    private let SW = Demo.on ? 720 : 1600, SH = Demo.on ? 590 : 1312; private var envN = Demo.on ? 140 : 1000      // the simulator has no graphics chip
    private var see: Prog?, sightHead: M3?, sightAt = 0.0; private var env: Prog?, painted = PaintedRooms(), storm = Storm(), distant = Storm(14, 26); private let panel: Prog, dot: Prog, lens: Prog, copy: Prog, hand: Prog
    private var envTex: [GLuint] = [0, 0], envFbo: [GLuint] = [0, 0], eyeTex: [GLuint] = [0, 0], eyeFbo: [GLuint] = [0, 0], camTex: GLuint = 0
    private var view: [[Float]] = [[0, 0, 1, 1], [0, 0, 1, 1]]
    private var shown = -1, wanted = -1, fadeFrom = 0.0, day: Float = -1; private let start = CACurrentMediaTime()
    private let straight: [Float] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1], flipped: [Float] = [1, 0, 0, 0, 0, -1, 0, 0, 0, 0, 1, 0, 0, 1, 0, 1]
    private(set) var fps = 0; private var fpsT = 0.0, fpsN = 0, slow = 0, frames = 0

    init?(_ v: GLView) {
        guard let c = EAGLContext(api: .openGLES3) else { return nil }
        ctx = c; layer = v.layer as! CAEAGLLayer; layer.isOpaque = true; layer.contentsScale = UIScreen.main.nativeScale; layer.drawableProperties = [kEAGLDrawablePropertyRetainedBacking: false, kEAGLDrawablePropertyColorFormat: kEAGLColorFormatRGBA8]
        EAGLContext.setCurrent(c)
        panel = Prog(GLSL.QUAD_VS, GLSL.PANEL_FS); dot = Prog(GLSL.QUAD_VS, GLSL.DOT_FS); lens = Prog(GLSL.FULL_VS, GLSL.LENS_FS); copy = Prog(GLSL.FULL_VS, GLSL.COPY_FS); hand = Prog(GLSL.QUAD_VS, GLSL.HAND_FS)
        var vao: GLuint = 0; glGenVertexArrays(1, &vao); glBindVertexArray(vao)
        for i in 0..<2 { eyeTex[i] = texture(SW, SH); eyeFbo[i] = fbo(eyeTex[i]) }
        camTex = texture(2, 2); rooms()
    }
    private func texture(_ a: Int, _ b: Int) -> GLuint {
        var t: GLuint = 0; glGenTextures(1, &t); glBindTexture(GLenum(GL_TEXTURE_2D), t)
        for (k, v) in [(GL_TEXTURE_MIN_FILTER, GL_LINEAR), (GL_TEXTURE_MAG_FILTER, GL_LINEAR), (GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE), (GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE)] { glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(k), v) }
        glTexImage2D(GLenum(GL_TEXTURE_2D), 0, GL_RGBA8, GLsizei(a), GLsizei(b), 0, GLenum(GL_RGBA), GLenum(GL_UNSIGNED_BYTE), nil); return t
    }
    private func fbo(_ t: GLuint) -> GLuint { var f: GLuint = 0; glGenFramebuffers(1, &f); glBindFramebuffer(GLenum(GL_FRAMEBUFFER), f); glFramebufferTexture2D(GLenum(GL_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0), GLenum(GL_TEXTURE_2D), t, 0); return f }
    private func rooms() { for i in 0..<2 { if envTex[i] != 0 { glDeleteTextures(1, &envTex[i]); glDeleteFramebuffers(1, &envFbo[i]) }
        envTex[i] = texture(envN, envN * SH / SW); glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(GL_TEXTURE_MIN_FILTER), GL_LINEAR_MIPMAP_LINEAR); glGenerateMipmap(GLenum(GL_TEXTURE_2D)); envFbo[i] = fbo(envTex[i]) } }
    func resize() {
        EAGLContext.setCurrent(ctx); if fb == 0 { glGenFramebuffers(1, &fb); glGenRenderbuffers(1, &rb) }
        glBindFramebuffer(GLenum(GL_FRAMEBUFFER), fb); glBindRenderbuffer(GLenum(GL_RENDERBUFFER), rb); ctx.renderbufferStorage(Int(GL_RENDERBUFFER), from: layer)
        glFramebufferRenderbuffer(GLenum(GL_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0), GLenum(GL_RENDERBUFFER), rb)
        var a: GLint = 0, b: GLint = 0; glGetRenderbufferParameteriv(GLenum(GL_RENDERBUFFER), GLenum(GL_RENDERBUFFER_WIDTH), &a); glGetRenderbufferParameteriv(GLenum(GL_RENDERBUFFER), GLenum(GL_RENDERBUFFER_HEIGHT), &b); w = max(1, Int(a)); h = max(1, Int(b))
    }
    /// The older rooms draw themselves with one big program. It is only prepared when one of them is chosen, because that takes a moment.
    private func oldRooms() -> Prog { if let e = env { return e }; let e = Prog(GLSL.FULL_VS, Bundle.main.path(forResource: "env", ofType: "frag").flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""); env = e; return e }
    func forget(_ p: Panel) { if p.tex != 0 { EAGLContext.setCurrent(ctx); glDeleteTextures(1, &p.tex); p.tex = 0 } }
    private func common(_ p: Prog, _ head: M3, _ e: V3, _ v: [Float], _ st: [Float]) { p.use(); glUniformMatrix3fv(p.u("uRot"), 1, GLboolean(GL_TRUE), head.list); p.f3("uEye", e); p.f4("uView", v); glUniformMatrix4fv(p.u("uST"), 1, GLboolean(GL_FALSE), st); p.f2("uSlice", 0, 1) }
    private func quad() { glDrawArrays(GLenum(GL_TRIANGLE_STRIP), 0, 4) }
    /// One window, bar or menu, ready to be drawn for both eyes.
    private final class Sheet { let p: Panel, look: Look; var blobs: [Float] = [], melt: Float = 0.06, light: [Float]?, growX: Float = 1, growY: Float = 1; init(_ p: Panel, _ l: Look) { self.p = p; look = l } }
    /// Works out once per picture what every piece of glass looks like, and which drops still belong to the bar.
    private func glass(_ list: [Panel], _ head: M3) -> [Sheet] {
        var all: [Sheet] = []
        for p in list where !p.dead && p.tex != 0 && (p.ring.map { !$0.gone } ?? p.goo.alive) {
            if p.headLocked { p.yaw = Geo.yawOf(head) }; let q = p.outline
            let s = Sheet(p, p.ring != nil ? Look(c: q.c, q: q, hw: q.hw, hh: q.hh, rad: q.hh, far: p.dist / 1.9) : p.goo.look(q, p.slices > 1 ? q.hh : 30 * p.width / Float(p.pw), p.dist)); all.append(s)
            if let r = p.ring { s.blobs = r.blobs; s.melt = r.melt; if r.glint.w > 0.01 { s.light = [r.glint.x, r.glint.y, r.glint.z * 0.97, r.glint.z * 0.97] } }
            // the bar swells under the icon the cursor is on
            if p.slices > 1 && p.goo.w > 0.9 { for i in p.lift.indices { let l = p.lift[i].x; if l > 0.04 { s.blobs += [p.slotX(Float(i)), 0, q.hh * (0.80 + 0.40 * l), 1] } }; s.melt = 0.07 }
            if p.flow.alpha > 0.01 { let r = p.flow.rect
                if p.slices > 1 { let w = Float(p.pw) / Float(p.slices), a = p.slotX(r[0] / w), z = p.slotX(r[2] / w - 1); s.light = [(a + z) / 2, 0, (z - a) / 2 + 0.066, 0.066] }
                else { let w = Float(p.pw), h = Float(p.ph); s.light = [((r[0] + r[2]) / w - 1) * s.look.hw, (1 - (r[1] + r[3]) / h) * s.look.hh, (r[2] - r[0]) / w * s.look.hw, (r[3] - r[1]) / h * s.look.hh] } }
        }
        let every = all; all.removeAll { s in
            let g = s.p.goo; guard g.travelling, let from = g.source, let bar = every.first(where: { $0.p.goo === from }) else { g.stuck = false; return false }
            guard let d = Look.drop(s.look, g, bar.look) else { return false }; bar.blobs += [d.0.x, d.0.y, d.0.z, 1]; bar.melt = max(bar.melt, d.1); return true
        }
        for s in all { let l = s.look, g = s.p.goo, pad = 0.166 * l.far + g.ripple * l.far + (s.blobs.isEmpty ? 0 : s.melt * 0.3); var x: Float = 0, y: Float = 0; let b = s.blobs
            for i in 0..<(b.count / 4) { x = max(x, abs(b[i * 4]) + b[i * 4 + 2] - l.hw); y = max(y, abs(b[i * 4 + 1]) + b[i * 4 + 2] - l.hh) }
            s.growX = 1 + (pad + x + abs(g.lagX)) / l.hw; s.growY = 1 + (pad + y + abs(g.lagY)) / l.hh }
        return all
    }

    func draw(_ vr: VRController, _ now: Double) {
        EAGLContext.setCurrent(ctx); if fb == 0 { return }; let early = Demo.on && frames < 3; frames += 1; func mark(_ s: String) { if early { glFinish(); Demo.say(s) } }; mark("frame starts \(w)x\(h)")
        fpsN += 1; if now - fpsT > 1 { fps = fpsN; fpsN = 0; fpsT = now; slow = fps > 5 && fps < 50 && !Demo.on ? slow + 1 : 0; if slow >= 3 && envN > 600 { envN = max(500, envN - 200); slow = 0; rooms() } }
        let cfg = Cfg.it, head = vr.headSoon, list = vr.panels
        for p in list where !p.dead { p.upload(now) }
        if cfg.mode != 2 { sightHead = nil }
        if cfg.mode == 2, let shot = vr.hands.latest { let px = shot.px; vr.hands.latest = nil; sightHead = vr.headAt(shot.taken); sightAt = shot.taken
            CVPixelBufferLockBaseAddress(px, .readOnly); glBindTexture(GLenum(GL_TEXTURE_2D), camTex); glPixelStorei(GLenum(GL_UNPACK_ROW_LENGTH), GLint(CVPixelBufferGetBytesPerRow(px) / 4))
            glTexImage2D(GLenum(GL_TEXTURE_2D), 0, GL_RGBA, GLsizei(CVPixelBufferGetWidth(px)), GLsizei(CVPixelBufferGetHeight(px)), 0, GLenum(GL_BGRA), GLenum(GL_UNSIGNED_BYTE), CVPixelBufferGetBaseAddress(px)); glPixelStorei(GLenum(GL_UNPACK_ROW_LENGTH), 0); CVPixelBufferUnlockBaseAddress(px, .readOnly) }
        glActiveTexture(GLenum(GL_TEXTURE0))
        let want = cfg.mode == 2 ? 99 : cfg.env          // 99 is not a room: the live camera picture
        // a new room fades up from black once its pictures are ready. Until then the old one stays.
        let paint = PaintedRooms.painted(want)
        if !paint || painted.prepare(want, cfg.light, Demo.on ? 2 : 1, cfg.mode == 1 ? 1 : 2) { if want != shown { shown = want; fadeFrom = now } }
        if want != wanted && !Demo.on { wanted = want; let n = paint && want != 7 || want == 99 ? 1400 : 1000; if n != envN { envN = n; slow = 0; rooms() } }
        let ft = Float((now - fadeFrom) / 0.7).clamped(0, 1), fade: Float = Demo.on ? 1 : ft * ft * (3 - 2 * ft)
        let time = Float(now - start), sun: Float = cfg.light ? 1 : 0; day = day < 0 ? sun : day + (sun - day).clamped(-0.03, 0.03)
        let sky = shown == 7 ? storm : Cfg.stormy(shown, cfg.light) ? distant : nil; if let s = sky, s.step(time) { vr.struck(s.bolt[2]) }
        glDisable(GLenum(GL_DEPTH_TEST)); glDisable(GLenum(GL_CULL_FACE))
        let mm = Cfg.pxPerMm, k1 = 0.441 * cfg.curve, k2 = 0.156 * cfg.curve
        func tn(_ x: Float) -> Float { let r = x / cfg.lens, q = r * r; return (r * (1 + k1 * q + k2 * q * q)).clamped(0.2, 2.3) }
        for eye in 0..<2 {
            let inner = tn(cfg.ipd / 2), outer = tn(Float(w) / 2 / mm - cfg.ipd / 2), top = tn(Float(h) / 2 / mm - cfg.lift), low = tn(Float(h) / 2 / mm + cfg.lift)
            let a = eye == 0 ? -outer : -inner, b = eye == 0 ? inner : outer
            view[eye] = [(a + b) / 2, (top - low) / 2, (b - a) / 2, (top + low) / 2]
        }
        let poses = vr.pointers.map { p -> [V3]? in p.active && !p.gaze ? p.track.pose(now + lookAhead).map { js in js.map { $0 + p.shift } } ?? p.demo : nil }
        let sheets = glass(list, head)
        for eye in 0..<2 {
            let vw = view[eye], half: Float = cfg.mode == 1 ? 0 : (eye == 0 ? -1 : 1) * cfg.ipd / 2000, e = head.rot(V3(half, 0, 0))
            glBindFramebuffer(GLenum(GL_FRAMEBUFFER), envFbo[eye]); glViewport(0, 0, GLsizei(envN), GLsizei(envN * SH / SW)); glDisable(GLenum(GL_BLEND))
            glClearColor(0, 0, 0, 1); glClear(GLbitfield(GL_COLOR_BUFFER_BIT)); let light = day * day * (3 - 2 * day)
            if PaintedRooms.painted(shown) { painted.draw(shown, cfg.mode == 1 ? 0 : eye, head, e, vw, time, cfg.dim, light, fade, sky?.bolt ?? [0, 0, 0, 0]) }
            else if shown == 99 {
                if let h = sightHead { if see == nil { see = Prog(GLSL.FULL_VS, GLSL.SEE_FS) }; let s = see!, turn = h.t * head; s.use(); glUniformMatrix3fv(s.u("uTurn"), 1, GLboolean(GL_TRUE), turn.list); s.f4("uView", vw); s.f3("uEye", V3(half, 0, 0) + head.t.rot(vr.moved(sightAt)) * 0.5); s.f3("uCam", vr.hands.eyeToCamera); s.f2("uTan", vr.hands.tanX, vr.hands.tanY); s.f("uFade", fade)
                    glBindTexture(GLenum(GL_TEXTURE_2D), camTex); glDrawArrays(GLenum(GL_TRIANGLES), 0, 3) }
            } else if shown >= 0 {
                let env = oldRooms(); env.use(); glUniformMatrix3fv(env.u("uRot"), 1, GLboolean(GL_TRUE), head.list); env.f3("uEye", e); env.f4("uView", vw); env.f("uDim", cfg.dim); env.f3("uTint", V3(0.3, 0.3, 0.35)); env.f("uScreen", 0.12); env.f("uTime", time); env.f("uDay", light); env.f2("uCamTan", vr.hands.tanX, vr.hands.tanY)
                glBindTexture(GLenum(GL_TEXTURE_2D), camTex); if fade < 1 { glEnable(GLenum(GL_BLEND)); glBlendFunc(GLenum(GL_SRC_ALPHA), GLenum(GL_ONE_MINUS_SRC_ALPHA)) }
                env.i("uEnv", shown == 99 ? 9 : shown); env.f("uFade", fade); glDrawArrays(GLenum(GL_TRIANGLES), 0, 3); glDisable(GLenum(GL_BLEND))
            }
            mark("room drawn"); glBindTexture(GLenum(GL_TEXTURE_2D), envTex[eye]); glGenerateMipmap(GLenum(GL_TEXTURE_2D))
            glBindFramebuffer(GLenum(GL_FRAMEBUFFER), eyeFbo[eye]); glViewport(0, 0, GLsizei(SW), GLsizei(SH)); glDisable(GLenum(GL_BLEND)); copy.use(); glDrawArrays(GLenum(GL_TRIANGLES), 0, 3)

            glEnable(GLenum(GL_BLEND)); glBlendFunc(GLenum(GL_ONE), GLenum(GL_ONE_MINUS_SRC_ALPHA))
            common(panel, head, e, vw, flipped); glActiveTexture(GLenum(GL_TEXTURE1)); glBindTexture(GLenum(GL_TEXTURE_2D), envTex[eye]); glActiveTexture(GLenum(GL_TEXTURE0)); panel.i("uRoom", 1); panel.i("uTex", 0)
            panel.f("uTime", time); panel.f("uLite", 0); panel.f2("uSize", Float(SW), Float(SH)); panel.f2("uBend", 1.25 / vw[2], 1.25 / vw[3]); panel.f("uDay", day)
            for s in sheets {
                let p = s.p, l = s.look, g = p.goo, n = Float(p.slices)
                glBindTexture(GLenum(GL_TEXTURE_2D), p.tex)
                panel.f("uAlpha", p.ring != nil ? 1 : g.alpha); panel.f("uShow", p.drawn ? g.show : 0); panel.f("uFar", l.far); panel.f("uHover", p.hover.x); panel.f("uHeld", p.held.x); panel.f2("uHot", p.hotX, p.hotY); panel.f("uGlow", cfg.edge)
                let count = min(p.solids.count / 4, 24); panel.i("uSolids", count); if count > 0 { glUniform4fv(panel.u("uSolid[0]"), GLsizei(count), p.solids) }
                panel.f("uPlain", 0); panel.f("uPlate", p.slices > 1 ? 1 : 0); panel.f("uBase", p.ring == nil ? 1 : 0); panel.f2("uSlice", 0, 1)
                panel.f2("uLag", g.lagX, g.lagY); panel.f2("uGrab", g.grabX, g.grabY); panel.f2("uRip", g.ripple * l.far, g.phase)
                let k = min(s.blobs.count / 4, 12); panel.i("uBlobs", k); panel.f("uK", s.melt); panel.f("uRing", p.ring?.reach ?? 0); if k > 0 { glUniform4fv(panel.u("uBlob[0]"), GLsizei(k), s.blobs) }
                panel.f("uBtnA", s.light == nil ? 0 : p.ring.map { $0.glint.w * 1.4 } ?? p.flow.alpha * g.show * (1 + 0.9 * p.touched)); if let z = s.light { panel.f4("uBtn", z); panel.f("uBtnR", p.slices > 1 || p.ring != nil ? 9 : 0.016 * l.far) }
                panel.f2("uHalf", l.hw, l.hh); panel.f("uRad", l.rad); panel.f2("uGrow", s.growX, s.growY); panel.f3("uC", l.c); panel.f3("uR", l.q.r * l.hw); panel.f3("uU", l.q.u * l.hh); quad()
                if p.slices > 1 && p.drawn && g.show > 0.01 {                  // the icons float on the bar and trail with it
                    panel.f("uPlain", 1); panel.f2("uGrow", 1, 1)
                    for (i, q) in p.quads.enumerated() {
                        let up = p.lift[i].x, size = (0.8 + 0.2 * g.show) * (1 + 0.22 * up), x = p.slotX(Float(i)) - g.grabX * l.hw, y = g.grabY * l.hh, m = 1 - exp(-(x * x + y * y) / ((l.hw + l.hh) * (l.hw + l.hh)) * 3.5)
                        panel.f2("uSlice", Float(i) / n, 1 / n); panel.f3("uC", q.c * (1 - 0.05 * up) - q.r * (g.lagX * m) - q.u * (g.lagY * m)); panel.f3("uR", q.r * (q.hw * size)); panel.f3("uU", q.u * (q.hh * size)); quad()
                    }
                }
            }
            glBlendFunc(GLenum(GL_SRC_ALPHA), GLenum(GL_ONE_MINUS_SRC_ALPHA))
            mark("windows drawn"); common(hand, head, e, vw, straight); hand.f2("uGrow", 1, 1); hand.i("uStyle", cfg.mode == 2 ? 2 : cfg.hand)
            for (i, p) in poses.enumerated() { if let p = p { let q = vr.pointers[i]; drawHand(p, head, 1 - 0.7 * q.edge, q.cursorDist * (0.80 + 0.19 * q.press.clamped(0, 1)), q.touch) } }
            mark("hands drawn"); common(dot, head, e, vw, straight); dot.f2("uGrow", 1, 1)
            let r = head.c0, up = head.c1
            for p in vr.pointers where p.active && !p.idle {
                let d = p.cursorDist, at = p.show * d, g = p.poking ? max(p.grip, p.press.clamped(0, 1)) : p.grip, see: Float = p.over || p.gaze ? 1 : 0.45, ring = d * (0.0225 - 0.0115 * g), size = d * (0.0062 + 0.0030 * g)
                // a ring as wide as the fingers are apart, with a dot in the middle. It closes as they close.
                func put(_ kind: Float, _ alpha: Float, _ fill: Float, _ z: Float) { dot.f("uRing", kind); dot.f("uAlpha", alpha); dot.f("uGrip", 1); dot.f("uFill", fill); dot.f3("uC", at); dot.f3("uR", r * z); dot.f3("uU", up * z); quad() }
                put(1, 0.92 * see, 0, ring); put(0, see, 0, size); if p.dwell > 0.01 { put(0, see, p.dwell, d * 0.0155) }
                if p.way != 0 {                    // two arrows: it is scrolling
                    let z = d * 0.017, w = Float(p.way), y = d * (0.036 + 0.006 * abs(Float(now.truncatingRemainder(dividingBy: 0.7)) / 0.35 - 1)) * w
                    for n in 0..<2 { dot.f("uWay", w); dot.f("uAlpha", n == 0 ? 0.95 : 0.5); dot.f3("uC", at + up * (y + Float(n) * w * d * 0.013)); dot.f3("uR", r * z); dot.f3("uU", up * z); quad() }
                    dot.f("uWay", 0); dot.f3("uC", at)
                }
                let rip = Float((now - p.clickAt) / 0.28)
                if rip >= 0 && rip <= 1 { let z = d * (0.012 + 0.030 * rip); dot.f("uRing", 1); dot.f("uAlpha", (1 - rip) * 0.8); dot.f3("uR", r * z); dot.f3("uU", up * z); quad() }
            }
        }
        glBindFramebuffer(GLenum(GL_FRAMEBUFFER), fb); glDisable(GLenum(GL_BLEND)); glClearColor(0, 0, 0, 1); glViewport(0, 0, GLsizei(w), GLsizei(h)); glClear(GLbitfield(GL_COLOR_BUFFER_BIT))
        lens.use(); lens.f2("uK", k1, k2); lens.f3("uTone", vr.tone); glEnable(GLenum(GL_SCISSOR_TEST))
        for eye in 0..<2 {
            glScissor(GLint(eye == 0 ? 0 : w / 2), 0, GLsizei(w / 2), GLsizei(h))
            lens.f2("uMid", Float(w) / 2 + (eye == 0 ? -1 : 1) * cfg.ipd / 2 * mm, Float(h) / 2 + cfg.lift * mm); lens.f4("uView", view[eye]); lens.f2("uScale", 1 / (mm * cfg.lens), 1 / (mm * cfg.lens))
            glBindTexture(GLenum(GL_TEXTURE_2D), eyeTex[eye]); glDrawArrays(GLenum(GL_TRIANGLES), 0, 3)
        }
        glDisable(GLenum(GL_SCISSOR_TEST)); if Demo.on { Demo.log("frame \(w)x\(h) gl \(glGetError()) fb \(glCheckFramebufferStatus(GLenum(GL_FRAMEBUFFER)) == GLenum(GL_FRAMEBUFFER_COMPLETE)) took \(Int((CACurrentMediaTime() - now) * 1000)) ms", 40) }
        glBindRenderbuffer(GLenum(GL_RENDERBUFFER), rb); ctx.presentRenderbuffer(Int(GL_RENDERBUFFER))
    }
    /// The hand is drawn in a plane that faces the eyes, so it keeps its shape anywhere in view.
    private func drawHand(_ js: [V3], _ head: M3, _ alpha: Float, _ at: Float, _ touch: Float) {
        let mid = js.reduce(V3(0, 0, 0), +) / 21, real = simd_length(mid); if real < 0.05 { return }
        let f = mid / real, r = Geo.norm(simd_cross(f, head.c1)), v = simd_cross(r, f), usual = 1 / (0.10 / real.clamped(0.2, 0.9) + 0.90 / 1.6), away = usual + (at - usual) * touch
        var p = [SIMD2<Float>](); for j in js { let d = simd_dot(j, f); if d < 0.05 { return }; p.append(SIMD2(simd_dot(j, r), simd_dot(j, v)) / d * away) }
        let s = max(simd_length(js[0] - js[9]), simd_length(js[5] - js[17]) * 1.35).clamped(0.05, 0.14) * away / real
        let m = (p[5] + p[9] + p[13] + p[17]) / 4, arm = p[0] + (p[0] - m) / max(simd_length(p[0] - m), 1e-4) * s * 0.3
        var lo = arm, hi = arm; for q in p { lo = simd_min(lo, q); hi = simd_max(hi, q) }
        let c = (lo + hi) / 2, half = (hi - lo) / 2 + SIMD2(repeating: s * 0.45)
        let flat = p.flatMap { [$0.x - c.x, $0.y - c.y] }
        glUniform2fv(hand.u("uPt[0]"), 21, flat); hand.f2("uHalf", half.x, half.y); hand.f("uS", s); hand.f("uAlpha", alpha)
        hand.f3("uC", f * away + r * c.x + v * c.y); hand.f3("uR", r * half.x); hand.f3("uU", v * half.y); quad()
    }
}
