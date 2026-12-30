import UIKit
import OpenGLES

/// One thing on a panel: a label, a button or a slider.
struct Item {
    var rect: CGRect
    var text = "", icon = ""
    var size: CGFloat = 26, color = UIColor.white, bg: UIColor? = nil, corner: CGFloat = 16
    var disc = false                                // icon and name in the middle of a round button
    var left = false, fill: CGFloat = 0, lines = 1
    var slide: CGFloat? = nil                       // 0..1: draws a slider
    var tap: (() -> Void)? = nil
    var drag: ((CGFloat) -> Void)? = nil
}
enum Ink {
    static let raise = UIColor(white: 0.118, alpha: 1), pick = UIColor(white: 0.29, alpha: 1), hot = UIColor(white: 0.36, alpha: 1), dim = UIColor(white: 0.706, alpha: 1), hair = UIColor(white: 0.416, alpha: 1), fill = UIColor(white: 0.44, alpha: 1)
}

/// A flat floating screen. Its picture is drawn on the processor and shown on a flat rectangle, once per eye.
final class Panel {
    let id: String, pw: Int, ph: Int, chrome: Bool, slices: Int, tilt: Bool
    var yaw: Float = 0, pitch: Float = 0, dist: Float = 1.9, width: Float
    var goalYaw: Float = 0, goalPitch: Float = 0, goalDist: Float = 1.9, goalWidth: Float
    let goo = Goo(); var flow = Flow()
    var ring: Ring?                                 // set for the palm menu: it is drawn as single drops
    var hover = Spring(0), held = Spring(0), lift: [Spring]
    var visible = true, closing = false, dead = false, pinned = false, round = false, headLocked = false, drawn = false
    var hotX: Float = 0, hotY: Float = 0, solids: [Float] = []
    var tex: GLuint = 0, sized = false
    let bar: CGFloat = 60, btn: CGFloat = 72, grip: CGFloat = 96
    var items: [Item] = [], build: ((Panel) -> [Item])?
    var typing: ((String) -> Void)?, web: Web?, onClose: (() -> Void)?
    var slow = false                                // held by a fist: follows more softly
    var touched: Float = 0, reached: Float = 0      // how far a finger has reached out to this window, 0..1
    var ready = false                               // glows a little when the cursor could take hold of the window here
    private var dirty = true, wait = 0.0
    var redrawEvery = 0.0
    let ctx: CGContext

    init(_ id: String, _ pw: Int, _ ph: Int, _ width: Float, chrome: Bool = true, slices: Int = 1, tilt: Bool = false) {
        self.id = id; self.pw = pw; self.ph = ph; self.width = width; goalWidth = width; self.chrome = chrome; self.slices = slices; self.tilt = tilt
        lift = [Spring](repeating: Spring(0), count: slices)
        ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.translateBy(x: 0, y: CGFloat(ph)); ctx.scaleBy(x: 1, y: -1)
    }
    deinit { }
    func refresh() { dirty = true }
    /// Walking: where this window has moved to as seen from the eyes since it was put here, in metres, and how far it is turned away from them.
    private var walked = V3(0, 0, 0); private(set) var turn: Float = 0; private var aim: Float = 0          // aim: how it really stands to you. turn: no more than that, so it can always be read
    /// The head has moved by this much. The window stays where it is in the room, and keeps its angle until you look at it from far aside.
    func walk(_ m: V3) {
        let old = yaw; (yaw, pitch, dist) = Geo.moved(yaw, pitch, dist, m); (goalYaw, goalPitch, goalDist) = Geo.moved(goalYaw, goalPitch, goalDist, m); walked += m
        if chrome { let d = Geo.wrap(yaw - old); aim = Geo.wrap(aim - d); turn = (turn - d).clamped(-0.95, 0.95) }
    }
    /// Where it would be if you had not walked: turn, height, distance.
    var spot: (Float, Float, Float) { Geo.moved(goalYaw, goalPitch, goalDist, -walked) }
    /// Brings it along to where you are now.
    func unwalk() { if walked == V3(0, 0, 0) { return }; (goalYaw, goalPitch, goalDist) = spot; settle() }
    /// This is its place now.
    func settle() { walked = V3(0, 0, 0) }
    func place(_ y: Float, _ p: Float, _ d: Float? = nil, snap: Bool = true) { if snap { walked = V3(0, 0, 0); turn = 0; aim = 0 }; goalYaw = y; goalPitch = p; if let d = d { goalDist = d }; if snap { yaw = y; pitch = p; dist = goalDist } }
    func shift(_ y: Float, _ p: Float, snap: Bool) { walked = Geo.ry(y).rot(walked); goalYaw = Geo.wrap(goalYaw + y); goalPitch += p; if snap { yaw = goalYaw; pitch = goalPitch } }

    /// much: how liquid everything moves, 0 stiff .. 1.
    func animate(_ dt: Float, grabbed: Bool, hovered: Bool, slice: Int, much: Float) {
        hover.step(hovered ? 1 + touched : 0, dt, 160, 24); held.step(grabbed ? 1 : ready ? 0.5 : 0, dt, 160, 24)
        for i in lift.indices { lift[i].step(!hovered || slice < 0 || slices == 1 ? 0 : i == slice ? 1 : abs(i - slice) == 1 ? 0.3 : 0, dt, 300, 26 - 10 * much) }
        var under: [Float]?
        if hovered && visible {
            if slices > 1 { if slice >= 0 { let w = Float(pw) / Float(slices); under = [Float(slice) * w, 0, Float(slice + 1) * w, Float(ph)] } }
            else if ring == nil, let b = buttonAt(CGFloat(hotX) * CGFloat(pw), CGFloat(1 - hotY) * CGFloat(ph)) { under = [Float(b.minX), Float(b.minY), Float(b.maxX), Float(b.maxY)] }
        }
        flow.step(dt, under); goo.ready = drawn; ring?.step(dt, visible, much)
        if headLocked { goo.step(dt, visible, much: much); return }
        if grabbed || walked == V3(0, 0, 0) { aim *= exp(-dt * 7) }; turn += (aim.clamped(-0.95, 0.95) - turn) * (1 - exp(-dt * 9))
        let oy = yaw, op = pitch
        let k = 1 - exp(-dt * (grabbed ? (slow ? 10 : 17) : 8))
        yaw = Geo.wrap(yaw + Geo.wrap(goalYaw - yaw) * k); pitch += (goalPitch - pitch) * k; dist += (goalDist - dist) * k; width += (goalWidth - width) * k
        goo.step(dt, visible, -Geo.wrap(yaw - oy) * dist / dt, (pitch - op) * dist / dt, most: 0.05 * (width + outline.hh * 2), much: much)
    }
    var quads: [Quad] {
        let w = width / Float(slices), h = width * Float(ph) / Float(pw)
        let q = Quad(yaw, pitch, dist, w / 2, h / 2, tilt, turn); return slices == 1 ? [q] : (0..<slices).map { q.aside((Float($0) - Float(slices - 1) / 2) * gap) }
    }
    /// The bar at the bottom: icons on a pill of glass. It can be carried like a window.
    var portable: Bool { slices > 1 }
    /// From icon to icon in metres. It belongs to the size of the bar and never changes with the distance, so the icons always stay inside.
    private var gap: Float { width / Float(slices) * 1.11 }
    /// Distance of an icon from the middle of the bar, metres to the right, on the glass a little behind the icons.
    func slotX(_ i: Float) -> Float { (dist + 0.07) / dist * (i - Float(slices - 1) / 2) * gap }
    /// The glass as one flat rectangle. For the bar: the pill behind the icons.
    var outline: Quad { slices > 1 ? Quad(yaw, pitch, dist + 0.07, width * 0.5 + 0.11, width / Float(slices) * 0.78, tilt) : Quad(yaw, pitch, dist, width / 2, width * Float(ph) / Float(pw) / 2, tilt, turn) }
    /// The pill beside the icons: a pinch here takes the bar at once.
    private func onRim(_ d: V3) -> Bool { let q = outline; guard let h = q.hit(d) else { return false }; let x = abs(h.x) * q.hw, y = h.y * q.hh; return x < q.hw + 0.05 && y < q.hh && y > -q.hh - 0.045 && (x > slotX(Float(slices - 1)) + 0.088 || abs(y) > 0.098) }
    /// How far beside the window the cursor is, 0 on it, in radians.
    func beside(_ d: V3) -> Float { let q = outline; guard let h = q.hit(d) else { return 9 }; return hypotf(max(0, abs(h.x) - 1) * q.hw, max(0, abs(h.y) - 1) * q.hh) / h.z }
    /// Ray to pixel position on this panel, and the distance.
    func hit(_ d: V3, clamp: Bool = false, margin: Float = 0) -> (CGFloat, CGFloat, Float)? {
        for (i, q) in quads.enumerated() {
            guard let h = q.hit(d) else { continue }
            let mx = 1 + margin / q.hw, my = 1 + margin / q.hh
            let inside = round ? h.x * h.x + h.y * h.y <= mx * mx : abs(h.x) <= mx && abs(h.y) <= my
            if inside || (clamp && slices == 1) {
                let sw = Float(pw) / Float(slices)
                return (CGFloat((Float(i) + (h.x.clamped(-1, 1) + 1) / 2) * sw), CGFloat((1 - h.y.clamped(-1, 1)) / 2 * Float(ph)), h.z)
            }
        }
        return nil
    }
    func dirTo(_ x: CGFloat, _ y: CGFloat) -> V3 {
        let sw = Float(pw) / Float(slices), i = min(max(Int(Float(x) / sw), 0), slices - 1)
        return Geo.norm(quads[i].point((Float(x) / sw - Float(i)) * 2 - 1, 1 - Float(y) / Float(ph) * 2))
    }
    /// Buttons, sliders and the grab bar, for the magnetic cursor.
    var targets: [CGRect] {
        var r = items.filter { $0.tap != nil || $0.drag != nil }.map { $0.rect }
        if chrome { r.append(CGRect(x: 0, y: 0, width: CGFloat(pw) - btn * 3, height: bar)); for x in [0, CGFloat(pw) - grip] { r.append(CGRect(x: x, y: CGFloat(ph) - grip, width: grip, height: grip)) } }
        return r
    }
    /// The button at this spot, if there is one. The grab bar and corners do not count.
    func buttonAt(_ x: CGFloat, _ y: CGFloat) -> CGRect? { items.last { ($0.tap != nil || $0.drag != nil) && $0.rect.contains(CGPoint(x: x, y: y)) }?.rect }
    /// Is the cursor on, or a bit above, the bar that moves this window? Much bigger than the bar itself, so it is easy to catch.
    func onBar(_ d: V3) -> Bool {
        if portable { return visible && onRim(d) }; if !chrome || !visible { return false }; guard let h = quads[0].hit(d), abs(h.x) <= 1.02, h.y >= 0 else { return false }
        let y = (1 - h.y) / 2 * Float(ph); return y < 0 ? -y * width / Float(pw) < 0.055 * dist : y < Float(bar) + 14 && (h.x + 1) / 2 * Float(pw) < Float(pw) - Float(btn) * 3
    }
    /// Nothing here reacts to a touch. Such places can be used to move the window.
    func idle(_ x: CGFloat, _ y: CGFloat) -> Bool { chrome && buttonAt(x, y) == nil && !(web?.area.contains(CGPoint(x: x, y: y)) ?? false) }
    func inCorner(_ x: CGFloat, _ y: CGFloat) -> Bool { chrome && y > CGFloat(ph) - grip && (x < grip || x > CGFloat(pw) - grip) }

    /// Can a fist take this window?
    var movable: Bool { (chrome || portable) && !pinned && visible && !dead && !headLocked && !closing }

    // ---- touch, in panel pixels
    private var pressed: Int?
    /// A plain button that can be clicked the moment the fingers touch, so not a slider.
    func instant(_ x: CGFloat, _ y: CGFloat) -> Bool { guard let i = items.last(where: { ($0.tap != nil || $0.drag != nil) && $0.rect.contains(CGPoint(x: x, y: y)) }) else { return false }; return i.tap != nil && i.drag == nil }
    func down(_ x: CGFloat, _ y: CGFloat) {
        pressed = items.lastIndex { ($0.tap != nil || $0.drag != nil) && $0.rect.contains(CGPoint(x: x, y: y)) }
        if let i = pressed { if let d = items[i].drag { slideTo(i, x, d) } } else { web?.down(x, y) }
    }
    func move(_ x: CGFloat, _ y: CGFloat) { if let i = pressed { if i < items.count, let d = items[i].drag { slideTo(i, x, d) } } else { web?.move(x, y) } }
    func up(_ x: CGFloat, _ y: CGFloat, cancel: Bool) {
        if let i = pressed { pressed = nil; if !cancel, i < items.count, items[i].rect.insetBy(dx: -14, dy: -14).contains(CGPoint(x: x, y: y)) { items[i].tap?() }; refresh() } else { web?.up(x, y, cancel: cancel) }
    }
    private func slideTo(_ i: Int, _ x: CGFloat, _ d: (CGFloat) -> Void) { let r = items[i].rect.insetBy(dx: 14, dy: 0); d(((x - r.minX) / r.width).clamped(0, 1)); refresh() }

    // ---- drawing
    /// Redraws the picture if something changed and hands it to the graphics chip.
    func upload(_ now: Double) {
        if redrawEvery > 0 && now - wait > redrawEvery { dirty = true }
        if dirty && (visible || !drawn) { dirty = false; wait = now; draw(); send(CGRect(x: 0, y: 0, width: pw, height: ph)) }
        if visible { web?.pump(now) }
    }
    func send(_ r: CGRect) {
        guard let data = ctx.data else { return }
        if tex == 0 {
            glGenTextures(1, &tex); glBindTexture(GLenum(GL_TEXTURE_2D), tex)
            for (k, v) in [(GL_TEXTURE_MIN_FILTER, GL_LINEAR), (GL_TEXTURE_MAG_FILTER, GL_LINEAR), (GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE), (GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE)] { glTexParameteri(GLenum(GL_TEXTURE_2D), GLenum(k), v) }
        }
        glBindTexture(GLenum(GL_TEXTURE_2D), tex)
        let x = Int(r.minX), y = Int(r.minY), w = min(Int(r.width), pw - x), h = min(Int(r.height), ph - y)
        if !sized { sized = true; glTexImage2D(GLenum(GL_TEXTURE_2D), 0, GL_RGBA8, GLsizei(pw), GLsizei(ph), 0, GLenum(GL_RGBA), GLenum(GL_UNSIGNED_BYTE), data) }
        else {
            glPixelStorei(GLenum(GL_UNPACK_ROW_LENGTH), GLint(pw))
            glTexSubImage2D(GLenum(GL_TEXTURE_2D), 0, GLint(x), GLint(y), GLsizei(w), GLsizei(h), GLenum(GL_RGBA), GLenum(GL_UNSIGNED_BYTE), data + (y * pw + x) * 4)
            glPixelStorei(GLenum(GL_UNPACK_ROW_LENGTH), 0)
        }
        drawn = true
    }
    private func draw() {
        if let b = build { items = b(self) }
        UIGraphicsPushContext(ctx); defer { UIGraphicsPopContext() }
        let page = web?.area
        UIColor.black.setFill()
        if let a = page { UIRectFill(CGRect(x: 0, y: 0, width: CGFloat(pw), height: a.minY)); UIRectFill(CGRect(x: 0, y: a.maxY, width: CGFloat(pw), height: CGFloat(ph) - a.maxY)); web?.paint(ctx) } else { UIRectFill(CGRect(x: 0, y: 0, width: pw, height: ph)) }
        for i in items { Panel.draw(i, ctx) }
        corners()
    }
    /// The curved handles in the lower corners: hold one and drag to change the size.
    func corners() {
        if !chrome { return }
        let W = CGFloat(pw), H = CGFloat(ph), m: CGFloat = 13, e: CGFloat = 40
        for left in [true, false] {
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: left ? x : W - x, y: H - y) }
            let p = UIBezierPath(); p.move(to: at(m, e + 18)); p.addLine(to: at(m, m + 30)); p.addQuadCurve(to: at(m + 30, m), controlPoint: at(m, m)); p.addLine(to: at(e + 18, m)); p.lineCapStyle = .round
            UIColor.black.withAlphaComponent(0.55).setStroke(); p.lineWidth = 14; p.stroke(); UIColor.white.setStroke(); p.lineWidth = 7; p.stroke()
        }
    }
    static func draw(_ i: Item, _ ctx: CGContext) {
        if let b = i.bg { b.setFill(); UIBezierPath(roundedRect: i.rect, cornerRadius: min(i.corner, i.rect.height / 2)).fill() }
        if i.fill > 0 { Ink.fill.setFill(); UIBezierPath(roundedRect: CGRect(x: i.rect.minX, y: i.rect.minY, width: i.rect.width * i.fill, height: i.rect.height), cornerRadius: 16).fill() }
        if let s = i.slide {
            let r = i.rect.insetBy(dx: 14, dy: 0), y = r.midY
            Ink.pick.setFill(); UIBezierPath(roundedRect: CGRect(x: r.minX, y: y - 4, width: r.width, height: 8), cornerRadius: 4).fill()
            UIColor.white.setFill(); UIBezierPath(roundedRect: CGRect(x: r.minX, y: y - 4, width: r.width * s, height: 8), cornerRadius: 4).fill()
            UIBezierPath(ovalIn: CGRect(x: r.minX + r.width * s - 14, y: y - 14, width: 28, height: 28)).fill()
        }
        if i.disc {
            // a long name gets smaller until it fits inside the circle
            let r = i.rect.width * 0.465, box = r * 0.66, gap = r * 0.07, line = r * 0.285, top = i.rect.midY - (box + gap + line) / 2 - r * 0.02
            ctx.saveGState(); ctx.translateBy(x: i.rect.midX - box / 2, y: top); ctx.scaleBy(x: box / 24, y: box / 24)
            let p = SVG.path(i.icon); p.lineWidth = 1.6; p.lineCapStyle = .round; p.lineJoinStyle = .round; i.color.setStroke(); p.stroke(); ctx.restoreGState()
            let low = top + box + gap + line - i.rect.midY, room = 2 * max(0, r * r - low * low).squareRoot() - r * 0.24
            func font(_ z: CGFloat) -> [NSAttributedString.Key: Any] { [.font: UIFont.systemFont(ofSize: z, weight: .medium), .foregroundColor: i.color] }
            var s = i.text, z = line; let wide = (s as NSString).size(withAttributes: font(z)).width; if wide > room { z *= max(0.66, room / wide) }
            while s.count > 3 && (s as NSString).size(withAttributes: font(z)).width > room { s = String(s.dropLast(2)) + "\u{2026}" }
            let size = (s as NSString).size(withAttributes: font(z)); (s as NSString).draw(at: CGPoint(x: i.rect.midX - size.width / 2, y: top + box + gap + line / 2 - size.height / 2), withAttributes: font(z)); return
        }
        var t = i.rect
        if !i.icon.isEmpty {
            let box = i.text.isEmpty ? min(t.width, t.height) * 0.46 : min(62, t.height * 0.42)
            let o = i.text.isEmpty ? CGPoint(x: t.midX - box / 2, y: t.midY - box / 2) : CGPoint(x: t.midX - box / 2, y: t.minY + t.height * 0.18)
            ctx.saveGState(); ctx.translateBy(x: o.x, y: o.y); ctx.scaleBy(x: box / 24, y: box / 24)
            let p = SVG.path(i.icon); p.lineWidth = 1.6; p.lineCapStyle = .round; p.lineJoinStyle = .round; i.color.setStroke(); p.stroke(); ctx.restoreGState()
            t = CGRect(x: t.minX, y: o.y + box + 6, width: t.width, height: i.size * 1.4)
        }
        if i.text.isEmpty { return }
        let ps = NSMutableParagraphStyle(); ps.alignment = i.left ? .left : .center; ps.lineBreakMode = i.lines == 1 ? .byTruncatingTail : .byWordWrapping
        let a: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: i.size, weight: .medium), .foregroundColor: i.color, .paragraphStyle: ps]
        let h = min(i.lines == 1 ? i.size * 1.25 : (i.text as NSString).boundingRect(with: CGSize(width: t.width, height: 9999), options: .usesLineFragmentOrigin, attributes: a, context: nil).height + 2, t.height)
        let pad: CGFloat = i.left && i.bg != nil ? 24 : 0
        (i.text as NSString).draw(with: CGRect(x: t.minX + pad, y: t.midY - h / 2, width: t.width - pad * 2, height: h), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: a, context: nil)
    }
}
