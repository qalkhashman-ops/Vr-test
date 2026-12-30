import AVFoundation
import GameController
import UIKit
import CoreMotion
import simd

/// Seconds between drawing a picture and seeing it.
let lookAhead = 0.03

/// A hand, or the point straight ahead.
final class Pointer {
    let gaze: Bool, track = HandTrack()
    var dir = V3(0, 0, -1), seen = -9.0, pinch = false, fresh = true, active = false, down = false, cursorDist: Float = 1.9, dwell: Float = 0
    var menu = false, palmFor: Float = 0, sweeping = false, hush = false, born = 0, bornAt = -9.0, ratio: Float = 1, grip: Float = 0, clickAt = -9.0
    let aimer = Aimer(); var pointFor: Float = 0, distAt = -9.0, show = V3(0, 0, -1), shift = V3(0, 0, 0), over = false     // show: where the cursor is drawn. shift: keeps the drawn hand with it. over: it is on a window
    let poke = Poke(); var poking = false, pokeUntil = -9.0     // pressing with the pointer finger
    var press: Float = 0, touch: Float = 0      // press: 0 the finger hovers in front of the window, 1 it touches. touch: 1 while the hand is drawn in front of the window it points at
    let right = Earned(); var hint: V3?         // may it act at all, and where it was read last
    var way = 0                                 // scrolling: 1 up, -1 down
    var fistFor: Float = 0, fisted = false      // a fist holds a window
    var demo: [V3]?
    var edge: Float = 0                              // 0 well in view, 1 leaving the camera's view
    var idle: Bool { menu || sweeping || hush }
    init(_ gaze: Bool) { self.gaze = gaze }
    func forget() { aimer.reset() }
}

final class VRController: UIViewController {
    let hands = Hands(), pointers = [Pointer(false), Pointer(false), Pointer(true)]
    var panels: [Panel] = [], apps: Apps!
    let webHost = UIView(); private let glView = GLView(); private var render: Render?, link: CADisplayLink?
    private(set) var head = M3.id; private var raw: M3?, rawAt = 0.0, yaw0: Float = 0, centred = false, turning = V3(0, 0, 0), past: [(Double, M3)] = []
    private let motion = CMMotionManager(); private var handAt = -9.0, button = false, drawnAt = 0.0, lastFrame = 0.0, bright: CGFloat = 0.5
    var fps: Int { render?.fps ?? 0 }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscapeRight }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { .landscapeRight }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }

    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .black; Demo.say("VR opening")
        webHost.isUserInteractionEnabled = false; view.addSubview(webHost); view.addSubview(glView)
        render = Render(glView); Demo.say("graphics ready \(render != nil)"); apps = Apps(self); apps.start()
        hands.two = Cfg.it.twoHands; hands.failed = { [weak self] in self?.apps.say($0) }; hands.found = { [weak self] in self?.accept($0, $1, $2) }
        if !Demo.on { AVCaptureDevice.requestAccess(for: .video) { ok in DispatchQueue.main.async { if ok { self.hands.start() } else { self.apps.say("No camera permission. Look at things and tap the screen to click.") } } } }
        if motion.isDeviceMotionAvailable { motion.deviceMotionUpdateInterval = 0.01; motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] m, _ in if let m = m { self?.turned(m) } } }
        for n in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification] { NotificationCenter.default.addObserver(self, selector: #selector(rest), name: n, object: nil) }
        NotificationCenter.default.addObserver(self, selector: #selector(wake), name: UIApplication.didBecomeActiveNotification, object: nil)
        Demo.begin(self)
    }
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); webHost.frame = view.bounds; glView.frame = view.bounds; glView.contentScaleFactor = UIScreen.main.nativeScale; render?.resize() }
    override func viewDidAppear(_ a: Bool) { super.viewDidAppear(a); Demo.say("VR shown \(view.bounds.size)"); UIApplication.shared.isIdleTimerDisabled = true; bright = UIScreen.main.brightness; UIScreen.main.brightness = 1; wake() }
    @objc private func wake() { if link != nil || view.window == nil { return }; lastFrame = CACurrentMediaTime(); link = CADisplayLink(target: self, selector: #selector(frame)); link!.preferredFramesPerSecond = 60; link!.add(to: .main, forMode: .common) }
    @objc private func rest() { link?.invalidate(); link = nil; sounds.pause(); sfx.stop(); release(true); Cfg.it.save(); apps.remember() }
    func leave() {
        rest(); hands.stop(); motion.stopDeviceMotionUpdates(); UIApplication.shared.isIdleTimerDisabled = false; UIScreen.main.brightness = bright; NotificationCenter.default.removeObserver(self)
        panels.forEach { $0.web?.close() }; dismiss(animated: true)
    }
    override func touchesBegan(_ t: Set<UITouch>, with e: UIEvent?) { button = true }
    override func touchesEnded(_ t: Set<UITouch>, with e: UIEvent?) { button = false }
    override func touchesCancelled(_ t: Set<UITouch>, with e: UIEvent?) { button = false }

    // ---------- head ----------
    var headSoon: M3 { Geo.turn(head, turning, Float(lookAhead)) }
    private func turned(_ m: CMDeviceMotion) {
        let q = m.attitude.rotationMatrix
        var s = M3(x: V3(Float(q.m11), Float(q.m12), Float(q.m13)), y: V3(Float(q.m21), Float(q.m22), Float(q.m23)), z: V3(Float(q.m31), Float(q.m32), Float(q.m33)))
        // We need the matrix that takes phone directions to room directions. Its last row is "up", which gravity confirms.
        let g = V3(Float(m.gravity.x), Float(m.gravity.y), Float(m.gravity.z)); if simd_length(g + s.t.z) < simd_length(g + s.z) { s = s.t }
        // The phone lies on its side with its top to the left.
        func side(_ r: V3) -> V3 { V3(-r.y, r.x, r.z) }
        let r = M3(x: side(s.x), y: side(s.z), z: -side(s.y)), gap = Float(m.timestamp - rawAt)
        if let o = raw { if gap > 0.001 && gap < 0.05 { let w = Geo.spin(o, r, gap); turning += (w - turning) * (1 - exp(-gap * 90)) } else if gap >= 0.05 { turning = .zero } }
        raw = r; rawAt = m.timestamp; if !centred { yaw0 = Geo.yawOf(r); centred = true }
        head = placed(r); past.append((m.timestamp, head)); if past.count > 120 { past.removeFirst(20) }
    }
    func headAt(_ t: Double) -> M3 { past.last { $0.0 <= t }?.1 ?? head }
    private var bed: M3?
    /// From the real room into the virtual one. Lying down, the whole pose of the head becomes the new front, so the room turns with you: on your back or on your side.
    private func placed(_ r: M3) -> M3 { if let b = bed { return b.t * r }; return Geo.ry(-yaw0) * r }
    /// 0 a room in 3D, 1 without depth, 2 the real room through the camera.
    func see(_ mode: Int) { let c = Cfg.it, was = c.mode == 2; c.mode = mode; c.save(); if was != (mode == 2) { hands.latest = nil; hands.relens(); if mode == 2 { apps.say(c.walk ? "Your real room. Look around once, then the windows stay where they are when you walk." : "Your real room, seen wide. The windows follow you when you walk.") } else { apps.gather() } } }
    // ---------- walking in the real room ----------
    private let tread = Steps(); private var trod: [(t: Double, at: V3)] = [], went = V3(0, 0, 0)
    private func walk(_ now: Double) {
        guard Cfg.it.mode == 2, bed == nil, let s = hands.shot else { tread.reset(); return }
        let m = tread.step(s, headAt(s.taken), now, Float(lookAhead)); yaw0 += tread.drift; guard let d = m else { return }
        went += d; trod.append((now, went)); if trod.count > 80 { trod.removeFirst(20) }; apps.walked(d)
    }
    /// How far the head has moved since then, in the virtual room.
    func moved(_ since: Double) -> V3 { guard let a = trod.last(where: { $0.t <= since }), let b = trod.last else { return V3(0, 0, 0) }; return b.at - a.at }
    func recenter() { tread.reset(); if let r = raw { yaw0 = Geo.yawOf(r); bed = Cfg.it.lying ? r : nil; head = placed(r) }; apps.unsweep() }

    // ---------- comfort: sounds, eyes, sleep, heat ----------
    let sfx = Sfx()
    func sound(_ k: Sfx.Kind, _ loud: Float = 1, _ at: Panel? = nil) { sfx.play(k, loud, at.map { side($0.yaw) } ?? 0) }
    private func side(_ yaw: Float) -> Float { -sin(Geo.wrap(yaw - Geo.yawOf(head))) }
    private var night: Float = 1
    var tone: V3 { let c = Cfg.it, b = c.bright * night; return V3(b, b * (1 - 0.30 * c.warm), b * (1 - 0.66 * c.warm)) }
    /// Seconds until D3X closes by itself, for falling asleep. Below 0: off.
    var sleepIn: Float = -1
    private var heatAt = 0.0, hot = false
    private func drowsy(_ dt: Float, _ now: Double) {
        if now - heatAt > 5 { heatAt = now; let h = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue; if h != hot { hot = h; UIScreen.main.brightness = h ? 0.65 : 1; if h { apps.say("The phone is getting hot. The picture is darker until it cools down.") } } }
        if sleepIn < 0 { night = min(1, night + dt); return }; sleepIn -= dt; night = (sleepIn / 30).clamped(0, 1); if sleepIn <= 0 { sleepIn = -1; leave() }
    }
    /// A game controller: right stick or cross scrolls, A or X clicks, B or circle goes back.
    private var padDown = false, padBack = false
    private func pad(_ dt: Float) {
        guard let g = GCController.controllers().first(where: { $0.extendedGamepad != nil })?.extendedGamepad else { return }
        let a = g.buttonA.isPressed; if a != padDown { padDown = a; button = a }; let b = g.buttonB.isPressed; if b != padBack { padBack = b; if b { apps.back() } }
        let y = [g.rightThumbstick.yAxis.value, g.leftThumbstick.yAxis.value, g.dpad.yAxis.value].max { abs($0) < abs($1) } ?? 0; if abs(y) < 0.18 { return }
        if let h = panelAt(headSoon.rot(V3(0, 0, -1))), let w = h.p.web { w.wheel(h.x.clamped(w.area.minX + 40, w.area.maxX - 40), h.y.clamped(w.area.minY + 40, w.area.maxY - 40), CGFloat(y * abs(y) * 1500 * Cfg.it.pace * dt)) }
    }
    // small sounds that follow what the hands do
    private var hoverOn: String?, hoverAt = 0.0, airYaw: Float = 0, airPitch: Float = 0, air: Float = 0; private weak var airOf: Panel?
    private func hoverTick(_ p: Panel?, _ slice: Int, _ now: Double) {
        if owner != nil || rolls { return }; var key: String?
        if let p = p, p.visible { if p.slices > 1 { key = "\(p.id) \(slice)" } else if let b = p.buttonAt(CGFloat(p.hotX) * CGFloat(p.pw), CGFloat(1 - p.hotY) * CGFloat(p.ph)) { key = "\(p.id) \(Int(b.minX)) \(Int(b.minY))" } }
        if key != hoverOn { if key != nil && now - hoverAt > 0.09 && !apps.isKeys(p) && !pointers.contains(where: { !$0.gaze && $0.active && $0.aimer.pace >= 1.4 }) { hoverAt = now; sound(.hover, 0.55, p) }; hoverOn = key }
    }
    private func breeze(_ dt: Float) {
        let t = grab == .move ? target : sweep.on ? apps.front : nil; if t == nil || t !== airOf { airOf = t; if let t = t { airYaw = t.yaw; airPitch = t.pitch } }
        var v: Float = 0; if let t = t { v = hypotf(Geo.wrap(t.yaw - airYaw), t.pitch - airPitch) / max(dt, 0.004); airYaw = t.yaw; airPitch = t.pitch }
        air += ((v * 0.55 - 0.05).clamped(0, 0.8) - air) * (1 - exp(-dt * 7)); sfx.wind(t == nil && air < 0.02 ? 0 : air, t.map { side($0.yaw) } ?? 0)
    }

    // ---------- hands ----------
    private func accept(_ list: [Hands.Seen], _ taken: Double, _ now: Double) {
        let head = headAt(taken), cfg = Cfg.it, cam = cfg.mode == 2 ? hands.eyeToCamera * 0.44 : hands.eyeToCamera; var used = [false, false], other: V3?
        for s in list {
            let here = Geo.norm(head.rot(V3(s.x[9], s.y[9], -1))); if let o = other, simd_dot(here, o) > 0.9965 { continue }; other = here
            func match(_ i: Int) -> Float { let p = pointers[i]; if used[i] { return -2 }; if !p.active { return now - p.bornAt < 0.4 ? p.hint.map { simd_dot($0, here) - 0.02 } ?? -2 : -2 }; guard let a = p.track.place(taken) else { return -2 }; return simd_dot(Geo.norm(a), here) }
            let a = match(0), b = match(1); let k: Int
            if a >= b && a > 0.85 { k = 0 } else if b > 0.85 { k = 1 } else if let f = [0, 1].first(where: { !used[$0] && !pointers[$0].active }) ?? [0, 1].first(where: { !used[$0] }) { k = f } else { continue }
            used[k] = true; let p = pointers[k], new = now - p.seen >= hands.grace; p.hint = here
            // a small hand that has done nothing yet is only watched: not drawn, no clicks
            func d(_ a: Int, _ b: Int) -> Float { hypotf(s.x[a] - s.x[b], s.y[a] - s.y[b]) }
            let mine = p.right.step(max(d(0, 9), 1.35 * d(5, 17)), here, s.x[9], s.y[9], taken, !pointers.contains { $0 !== p && !$0.gaze && $0.active && $0.right.ok })
            if new { if now - p.bornAt > 0.2 { p.born = 0 }; p.bornAt = now; p.born += 1; if p.born == 1 { p.track.lost(now - p.seen > 1); p.fresh = true } }
            p.track.add(s.x, s.y, s.w, head, cam, taken, cfg.pinch, s.label, tips: s.tips, whole: s.whole); p.edge += (s.edge - p.edge) * 0.3
            if !mine { continue }
            if new && p.born < 2 { continue }
            p.ratio = p.track.pinch.gap; p.pinch = p.track.pinch.on; p.seen = now
        }
    }

    // ---------- every frame ----------
    private enum Grab { case none, touch, move, resize, lift }                // lift: pinching an icon of the bar. Let go and it is a click, move or keep holding and the bar comes along
    private var grab = Grab.none, owner: Pointer?, target: Panel?, gx: CGFloat = 0, gy: CGFloat = 0, offYaw: Float = 0, offPitch: Float = 0, slipped = false, slipX: CGFloat = 0, slipY: CGFloat = 0, dwellAt = V3(0, 0, -1), dwellT: Float = 0
    typealias Hit = (p: Panel, x: CGFloat, y: CGFloat, d: Float)
    func panelAt(_ d: V3) -> Hit? {
        let l = panels.reversed().filter { $0.visible && !$0.dead && !$0.headLocked }
        for p in l { if let h = p.hit(d) { return (p, h.0, h.1, h.2) } }
        for p in l { if let h = p.hit(d, margin: 0.035 * p.dist / 1.9) { return (p, h.0, h.1, h.2) } }
        return nil
    }
    /// The cursor is never pulled anywhere. Instead a click that lands just beside a button counts for that button.
    private func beside(_ p: Panel, _ x: CGFloat, _ y: CGFloat) -> (CGFloat, CGFloat) {
        if let a = p.web?.area, a.contains(CGPoint(x: x, y: y)) { return (x, y) }             // inside a web page the exact spot counts
        var best = CGFloat(0.026 * p.dist / (p.width / Float(p.pw))), r = (x, y)
        for t in p.targets { if t.contains(CGPoint(x: x, y: y)) { return (x, y) }; let ix = min(10, t.width / 4), iy = min(10, t.height / 4), cx = x.clamped(t.minX + ix, t.maxX - ix), cy = y.clamped(t.minY + iy, t.maxY - iy), far = hypot(x - cx, y - cy); if far < best { best = far; r = (cx, cy) } }
        return r
    }

    /// The window whose bar is under the cursor. A window in front of it wins.
    private func barAt(_ d: V3) -> Panel? { for p in panels.reversed() where p.visible && !p.dead && !p.closing && !p.headLocked { if p.onBar(d) { return p.pinned ? nil : p }; if p.hit(d) != nil { return nil } }; return nil }
    /// The window a fist points at: the one under it, else one that is close by.
    private func fistAt(_ d: V3) -> Panel? { let l = panels.reversed().filter { $0.movable }; return l.first { $0.hit(d) != nil || $0.portable && $0.beside(d) == 0 } ?? l.min { $0.beside(d) < $1.beside(d) }.flatMap { $0.beside(d) < 0.17 ? $0 : nil } }
    private func take(_ t: Panel, _ p: Pointer, _ now: Double) { target = t; grab = .move; byFist = p.fisted; t.slow = p.fisted; path = []; tap = nil; t.settle(); t.goo.grabX = (t.hotX * 2 - 1).clamped(-1, 1); t.goo.grabY = (t.hotY * 2 - 1).clamped(-1, 1); t.goo.shake(0.005 * Cfg.it.much); sound(.grab, 1, t); tick(); offYaw = t.yaw - Geo.rayYaw(p.dir); offPitch = t.pitch - Geo.rayPitch(p.dir); if let r = reach(p, now) { pull.start(r, t.goalDist, (p.fisted ? Cfg.calmFist : Cfg.calmPinch)[Cfg.it.pull]) } }
    private var tap: V3?, pressDir = V3(0, 0, -1)
    /// The place in the room that was pressed last, and on what. New windows grow out of it.
    private var pressAt: V3?, pressTime = -9.0; private weak var pressOn: Panel?
    var pressed: (at: V3, on: Panel?)? { CACurrentMediaTime() - pressTime < 1.5 ? pressAt.map { ($0, pressOn) } : nil }
    private var byFist = false, path: [(t: Double, y: Float, p: Float, d: Float)] = []
    /// An opening fist gives a last little jolt. The window stays where it was just before.
    private func steady(_ t: Panel) { let now = CACurrentMediaTime(); guard byFist, let q = path.last(where: { now - $0.t > 0.17 }), abs(Geo.wrap(q.y - t.goalYaw)) + abs(q.p - t.goalPitch) < 0.30 else { return }; t.goalYaw = q.y; t.goalPitch = q.p; t.goalDist = q.d; apps.placeKeyboard() }

    @objc private func frame() {
        let now = CACurrentMediaTime(), dt = Float((now - lastFrame).clamped(0.001, 0.1)); lastFrame = now
        let cfg = Cfg.it, gaze = pointers[2]; var anyHand = false; hands.keep = cfg.mode == 2
        Demo.step(self, now)
        for p in pointers.prefix(2) {
            p.active = now - p.seen < hands.grace
            if !p.active { p.pinch = false; p.menu = false; p.sweeping = false; p.hush = false; p.poking = false; p.press = 0; p.touch = 0; p.fisted = false; p.fistFor = 0; p.poke.reset(); p.palmFor = 0; p.dwell = 0; p.forget(); p.grip = 0; continue }
            anyHand = true; handAt = now; if p.fresh { p.forget(); p.fresh = false }
            p.track.pinch.firm = p === owner && (grab == .move || grab == .resize)
            // the pointer finger only counts once it has clearly been held out for a moment, well inside the camera's view
            p.pointFor = p.track.pointing && p.edge < 0.5 ? p.pointFor + dt : 0
            p.poking = cfg.poke && p.pointFor > 0.16 && (owner !== p || now < p.pokeUntil + 0.05)
            let tip = p.poking ? p.track.tip(now + lookAhead) : nil; guard let aim = tip.map({ Geo.norm($0) }) ?? p.track.aim(now + lookAhead) else { continue }
            // a fist takes hold of the window it points at, anywhere on it. Only just after closing, so a fist passing by picks nothing up.
            let fist = cfg.fist && p.track.fist && !p.menu && !p.sweeping; p.fistFor = fist ? p.fistFor + dt : 0
            if fist && owner === p && !p.fisted { if grab == .move { p.fisted = true } else if now - p.clickAt < 0.7 { release(true); p.down = false } }      // the hand was closing all the way: never a click
            if !fist { p.fisted = false } else if !p.fisted && owner == nil && p.fistFor < 0.5 && !rolls && !apps.wheelOpen && fistAt(p.dir) != nil { p.fisted = true }
            p.dir = p.aimer.step(aim, p.pinch && !p.poking, now, dt, (Double(hands.delay) / 1000).clamped(0.02, 0.15), Cfg.brisk[min(max(cfg.glide, 0), 2)]); p.show = p.aimer.shown; if p.poking { p.dir = p.poke.steady(p.dir); p.show = p.dir }
            p.shift = (tip ?? p.track.between(now + lookAhead)).map { p.show * simd_length($0) - $0 } ?? .zero
            // The palm must be held up on purpose for most of a second. The dot fills like a clock meanwhile.
            let free = owner == nil && !apps.wheelOpen
            p.palmFor = p.track.palmShown && free ? p.palmFor + dt : max(0, p.palmFor - dt * 3)
            p.dwell = free && p.palmFor > 0.15 ? ((p.palmFor - 0.15) / (palmHold - 0.15)).clamped(0, 1) : 0
            if p.menu && (p.track.facing < 0.3 || p.pinch || !apps.wheelOpen) { p.menu = false }
            let a = p.track.pinch.limit, g: Float = p.down ? 1 : (1 - (p.ratio - a) / (a * 1.6)).clamped(0, 0.85); p.grip += (g - p.grip) * (1 - exp(-dt * 22))
        }
        walk(now); carry(dt, now); palmMenu(dt, now); scroll(dt, now); news(dt); drowsy(dt, now); pad(dt); breeze(dt)
        // While the keyboard is open the head does the typing and hands leave the keys alone.
        let typing = apps.typing; gaze.dir = headSoon.rot(V3(0, 0, -1)); var look: Hit?
        let fingers = pointers.prefix(2).contains { $0.active && $0.poking && apps.isKeys(panelAt($0.dir)?.p) }
        if typing && owner == nil && !fingers, let h = panelAt(gaze.dir), apps.isKeys(h.p) { look = h }
        gaze.active = owner === gaze || typing || (!anyHand && (button || now - handAt > 2.5));       // a hand that is lost for a moment must not send the cursor to the middle
        gaze.show = gaze.dir
        for p in pointers.prefix(2) { p.hush = typing && p.active && !p.poking && owner !== p && apps.isKeys(panelAt(p.dir)?.p) }
        if let l = look { apps.lookKeys(dt, l.x, l.y) } else { apps.lookAway() }
        gaze.grip += ((gaze.down || look != nil ? 1 : 0) - gaze.grip) * (1 - exp(-dt * 22))
        var hp: Panel?, hs = -1
        for p in pointers where p.active && !p.idle {
            var h: Hit?; if p === owner && grab != .none { if let t = target, let q = t.hit(p.dir, clamp: true) { h = (t, q.0, q.1, q.2) } } else { h = panelAt(p.dir) }
            let far = h?.d ?? 1.9; p.cursorDist = now - p.distAt > 0.2 ? far : p.cursorDist + (far - p.cursorDist) * (1 - exp(-dt * 12)); p.distAt = now       // glides between windows at different distances
            p.over = h != nil; p.touch += ((p.poking && p.over ? 1 : 0) - p.touch) * (1 - exp(-dt * 9))
            if let h = h, !(p.gaze && anyHand && look == nil) { hp = h.p; hs = h.p.slices > 1 ? Int(h.x) / (h.p.pw / h.p.slices) : -1; h.p.hotX = Float(h.x) / Float(h.p.pw); h.p.hotY = 1 - Float(h.y) / Float(h.p.ph) }
        }
        for p in panels { p.ready = false; p.touched = p.reached; p.reached = 0 }; for p in pointers where p.active && !p.idle && owner == nil && !p.gaze { barAt(p.dir)?.ready = true }
        for p in panels {
            p.animate(dt, grabbed: p === target && (grab == .move || grab == .resize) || sweep.on && apps.carried(p), hovered: p === hp, slice: p === hp ? hs : -1, much: cfg.much)
            if p.closing && !p.goo.alive { p.dead = true; p.web?.close(); p.onClose?(); render?.forget(p); p.build = nil; p.items = []; p.typing = nil }
        }
        panels.removeAll { $0.dead }
        apps.hover(hp, now); hoverTick(hp, hs, now)
        // touching with the pointer finger
        for p in pointers.prefix(2) {
            if !p.active || !p.poking || p.idle || owner != nil { if owner !== p { p.poke.idle(dt); p.press *= exp(-dt * 10) }; continue }
            let h = panelAt(p.dir), t = h?.p, b = h.flatMap { $0.p.buttonAt($0.x, $0.y) }
            let page = h.map { $0.p.chrome && $0.y > $0.p.bar && !$0.p.inCorner($0.x, $0.y) } ?? false
            let key = t.flatMap { t in b.map { "\(t.id) \($0.minX) \($0.minY)" } ?? (page ? "\(t.id) page" : nil) }
            let still: Float = b != nil || t == nil ? 0 : 0.020 * t!.dist / (t!.width / Float(t!.pw)), rests = cfg.rests && (p.track.finger == 0 || !cfg.fingerScroll || t == nil || t!.instant(h!.x, h!.y))
            // resting on it presses only if the user wants that, and never where an upright or hanging finger scrolls
            let wait: Float = !rests ? 0 : apps.isKeys(t) ? 0.45 : b != nil ? 0.60 : 1.3
            if p.poke.step(dt, key, Float(h?.x ?? 0), Float(h?.y ?? 0), still, wait, p.track.push.far, p.aimer.pace) { p.pokeUntil = now + 0.09; p.press = 1; glider.stop(); tick(); sound(.click, 1, t) }
            p.press += (max(p.poke.fill, min(p.poke.reach, 1)) - p.press) * (1 - exp(-dt * 24)); if let t = t { t.reached = max(t.reached, min(p.poke.reach, 1)) }
            p.dwell = max(p.dwell, p.poke.fill)
        }
        sounds.update(cfg.sounds && cfg.mode != 2 ? cfg.env : -1)
        let main = pointers.first { !$0.gaze && $0.active && !$0.menu && !$0.sweeping } ?? gaze
        for p in pointers {
            let want = p.active && !p.menu && !p.sweeping && (p.gaze ? button && (p === main || p === owner) : (p.pinch && !p.poking || now < p.pokeUntil || p.fisted) || (button && p === main))
            if want && !p.down && owner == nil { p.down = true; press(p, now) } else if p.down && !want && p === owner { p.down = false; release(false) } else if !want { p.down = false }
        }
        if let o = owner { drag(o, dt, now) }
        if cfg.dwell && gaze.active && owner == nil && look == nil && !(typing && anyHand) {
            if simd_dot(gaze.dir, dwellAt) < 0.9994 { dwellAt = gaze.dir; dwellT = 0 } else if dwellT >= 0 && panelAt(gaze.dir) != nil { dwellT += dt / 1.5; if dwellT >= 1 { dwellT = -1; press(gaze, now); release(false) } }
            gaze.dwell = ((dwellT - 0.2) / 0.8).clamped(0, 1)
        } else { gaze.dwell = 0 }
        if Demo.on { for p in panels where p.visible { p.web?.pump(now) }; if now - drawnAt < 2 { return }; drawnAt = CACurrentMediaTime() }
        render?.draw(self, now)
    }
    private func press(_ p: Pointer, _ now: Double) {
        owner = p; grab = .none; target = nil; p.clickAt = now
        if p.fisted { if let t = fistAt(p.dir) { apps.hold(t); take(t, p, now) }; return }
        if p.poking, let d = p.poke.at { p.dir = d }                    // where the finger was before the push
        if !p.gaze && !p.poking && apps.typing && !p.right.close && panelAt(p.dir) == nil { return }            // a hand far away, pointing at nothing, does not type
        if !p.gaze && !p.poking && apps.typing { let o = panelAt(p.dir)?.p; if o == nil || apps.isKeys(o) { apps.pressLooked(); return } }
        if let t = barAt(p.dir) { apps.hold(t); take(t, p, now); return }
        guard let h = panelAt(p.dir) else { return }
        let t = h.p; pressAt = p.dir * h.d; pressOn = t; pressTime = now; target = t; (gx, gy) = beside(t, h.x, h.y); slipped = false
        if t.chrome {
            apps.focus(t)
            if t.inCorner(gx, gy) { grab = .resize; sound(.grab, 0.7, t); return }
            if gy < t.bar && gx < CGFloat(t.pw) - t.btn * 3 { return }
            if !t.pinned && !p.poking && t.idle(gx, gy) { take(t, p, now); return }                                    // empty parts of a window move it too
        }
        t.goo.shake(0.0025 * Cfg.it.much); if !p.poking { sound(.click, t.buttonAt(gx, gy) != nil ? 0.9 : 0.45, t) }
        if t.portable && !p.poking { grab = .lift; pressDir = p.dir; return }
        // no waiting for the fingers to open again: a button works as soon as they touch
        if t.instant(gx, gy) { t.down(gx, gy); t.up(gx, gy, cancel: false); target = nil; return }
        firm = t.buttonAt(gx, gy).map { $0.width < $0.height * 6 } == true ? 4 : p.gaze ? 1 : 1.6       // on a button the hand may wander a lot and it is still a click, not a drag
        grab = .touch; t.down(gx, gy)
    }
    /// Lightning struck somewhere: the thunder arrives a moment later.
    func struck(_ near: Float) { if Cfg.it.sounds { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6 + 1.9 * Double(1 - near)) { [weak self] in if let s = self, s.link != nil, Cfg.it.sounds, Cfg.stormy(Cfg.it.env, Cfg.it.light) { s.sounds.thunder((0.35 + 0.4 * near) * (Cfg.it.env == 7 ? 1 : 0.45)) } } } }
    private let sounds = RoomSounds(), pull = Pull(), pullAll = Pull(); private var pulled: Float = 1, firm: Float = 1
    /// How far away the hand is, or nil for the head pointer.
    private func reach(_ p: Pointer, _ now: Double) -> Float? { p.gaze ? nil : p.track.place(now).map { simd_length($0) } }
    private func drag(_ p: Pointer, _ dt: Float, _ now: Double) {
        guard let t = target else { return }; if t.dead || t.closing { release(true); return }
        switch grab {
        case .touch:
            if now < p.pokeUntil + 0.06 { return }; guard let h = t.hit(p.dir, clamp: true) else { return }          // a poke is a click, however the finger moves meanwhile
            if !slipped && hypot(h.0 - gx, h.1 - gy) > CGFloat(0.022 * firm * t.dist / (t.width / Float(t.pw))) { slipped = true; slipX = h.0 - gx; slipY = h.1 - gy }
            if slipped { gx = h.0 - slipX; gy = h.1 - slipY; t.move(gx, gy) }
        case .move: t.goalYaw = Geo.wrap(Geo.rayYaw(p.dir) + offYaw); t.goalPitch = (Geo.rayPitch(p.dir) + offPitch).clamped(-1, 1.2); if let r = reach(p, now) { t.goalDist = pull.step(r, dt).clamped(t.portable ? 0.95 : 0.45, 5) }; path.append((now, t.goalYaw, t.goalPitch, t.goalDist)); if path.count > 40 { path.removeFirst() }; apps.placeKeyboard()
        case .resize: let q = t.quads[0]; if let h = q.hit(p.dir) { t.goalWidth = (abs(h.x) * q.hw * 2 + 0.02).clamped(0.4, 5); apps.placeKeyboard() }
        case .lift: let moved = simd_dot(p.dir, pressDir) < 0.9964; if moved || now - p.clickAt > 0.65 { apps.hold(t); take(t, p, now); tap = moved ? nil : pressDir }     // 5 degrees
        case .none: break
        }
    }
    private func release(_ cancel: Bool) {
        // the icon of the bar works when the fingers open again without having gone anywhere
        if let t = target, !t.dead {
            let now = CACurrentMediaTime(), still = tap.map { q in owner.map { simd_dot($0.dir, q) > 0.9985 && now - $0.clickAt < 1.6 } ?? false } ?? false, click = !cancel && (grab == .lift || grab == .move && still)
            if grab == .move { t.goo.shake(0.007 * Cfg.it.much); if t.portable { apps.keepDock(click) } }; tap = nil
            if click { pressTime = now; owner?.down = false; owner = nil; target = nil; grab = .none; t.down(gx, gy); t.up(gx, gy, cancel: false); return }
        }
        if let t = target, !t.dead, grab == .move || grab == .resize { if grab == .move { steady(t) }; sound(.drop, grab == .move ? 1 : 0.7, t) }; if grab == .touch, let t = target, !t.dead { t.up(gx, gy, cancel: cancel) }; owner?.down = false; owner = nil; target = nil; grab = .none }

    // ---------- pointer finger up or down: scroll ----------
    private let glider = Glider(); private var rolling: Panel?, rollX: CGFloat = 0, rollY: CGFloat = 0, rolls = false, rolled: Float = 0; private weak var roller: Pointer?
    private func scroll(_ dt: Float, _ now: Double) {
        let p = Cfg.it.fingerScroll && owner == nil ? pointers.first { !$0.gaze && $0.active && !$0.idle && $0.pointFor > 0.12 && $0.track.finger != 0 } : nil
        // resting on a button of the dock or the keyboard is pressing it, not scrolling
        let on = p.flatMap { panelAt($0.dir) }, button = on.map { $0.p.instant($0.x, $0.y) } ?? false, was = rolls
        let d = glider.step(dt, button ? 0 : p?.track.finger ?? 0, 340 * Cfg.it.pace); rolls = glider.going; if let p = p { roller = p }; for q in pointers { q.way = rolls && q === roller ? glider.way : 0 }
        func page(_ h: Hit?) -> Hit? { h.flatMap { $0.p.web != nil && $0.p.visible && !$0.p.closing ? $0 : nil } }
        if rolls && !was { rolled = 0; sound(.tick, 0.8)                                            // the window you look at, else the one under the finger
            let look = page(panelAt(headSoon.rot(V3(0, 0, -1)))) ?? page(on); rolling = look?.p
            if let l = look, let a = l.p.web?.area { rollX = l.x.clamped(a.minX + 40, a.maxX - 40); rollY = l.y.clamped(a.minY + 40, a.maxY - 40) }
        }
        guard let t = rolling else { return }; if d == 0 && !rolls { rolling = nil; return }
        if d != 0 && !t.dead && t.visible { t.web?.wheel(rollX, rollY, CGFloat(d) * CGFloat(t.ph) / 800); rolled += abs(d); if rolled > 110 { rolled = 0; sound(.tick, 0.30, t) } }
    }

    /// Tells about the new moves once, a while after the start.
    private var newsAt: Float = 0; private lazy var fresh: [String] = (Cfg.it.news < 29 ? ["New: finger press. Aim at a button, then reach out to it", "New: two fingers turn all windows from where they are, as often as you like"] : []) + ["New: My real room, under Rooms. Windows stay in place while you walk around"]
    private func news(_ dt: Float) {
        if Cfg.it.news >= 31 || Demo.on { return }; let was = newsAt; newsAt += dt
        for i in fresh.indices { let at = 7 + Float(i) * 4.2; if was < at && newsAt >= at { apps.say(fresh[i]) } }
        if newsAt > 7 + Float(fresh.count) * 4.2 { Cfg.it.news = 31; Cfg.it.save() }
    }

    // ---------- two fingers up: carry every window ----------
    private let sweep = Sweep(), steady = DirEuro(2, 22); private var sweeper: Pointer?
    private func carry(_ dt: Float, _ now: Double) {
        let h = sweep.on ? sweeper : pointers.first { !$0.gaze && $0.active && $0.track.twoUp }
        let at = h?.active == true ? h!.track.place(now + lookAhead) : nil
        let ok = at != nil && h!.track.twoUp && (sweep.on || owner == nil && !h!.menu)
        if h !== sweeper { steady.reset() }; sweeper = h
        let d = at.map { steady.step(Geo.norm($0), now) } ?? V3(0, 0, -1), was = sweep.on
        if let m = sweep.step(dt, ok, Geo.rayYaw(d), Geo.rayPitch(d)) { apps.shiftAll(m.0, m.1) }
        if sweep.on && !was { apps.closeWheel(); tick(); sound(.grab); if let r = reach(h!, now) { pullAll.start(r, 1, Cfg.calmPinch[Cfg.it.pull]) }; pulled = 1 } else if was && !sweep.on { sound(.drop) }
        if sweep.on && ok, let r = reach(h!, now) { let f = pullAll.step(r, dt); apps.scaleAll(f / pulled); pulled = f }
        for p in pointers.prefix(2) { p.sweeping = sweep.on && p === h; if !sweep.on && ok && p === h && sweep.progress > 0.25 { p.dwell = sweep.progress } }
        if !sweep.on && !ok { sweeper = nil }
    }
    private let buzz = UIImpactFeedbackGenerator(style: .light)
    func tick() { buzz.impactOccurred() }

    // ---------- the ring that opens beside an open palm ----------
    private let palmHold: Float = 0.8; private var linger: Float = 0, beside: Float = 1
    private func palmMenu(_ dt: Float, _ now: Double) {
        let open = apps.wheelOpen; hands.wantBoth = open; hands.calm = !pointers.contains { !$0.gaze && $0.active && ($0.track.pinch.on || $0.track.speed > 0.10) }
        let h = pointers.first { !$0.gaze && $0.active && (open ? $0.menu || $0.track.palmShown && panelAt($0.dir)?.p !== apps.wheel : $0.palmFor > palmHold) }
        if open { h?.menu = true }
        func put(_ h: Pointer, _ snap: Bool) { guard let d = h.track.place(now) else { return }; let n = Geo.norm(d), y = Geo.wrap(Geo.rayYaw(n) + beside * 0.47), p = (Geo.rayPitch(n) + 0.07).clamped(-0.7, 0.8); let w = apps.wheel!; if snap || abs(Geo.wrap(w.goalYaw - y)) + abs(w.goalPitch - p) > 0.05 { w.place(y, p, 0.95, snap: snap) } }
        if !open {
            if let h = h, owner == nil { h.menu = true; h.palmFor = 0; h.dwell = 0; beside = Geo.wrap(Geo.rayYaw(h.track.place(now) ?? h.dir) - Geo.yawOf(head)) >= 0 ? -1 : 1; put(h, true); apps.openWheel(); linger = 1; tick(); sound(.ring, 1, apps.wheel) }
            return
        }
        let used = pointers.contains { $0.active && !$0.menu && panelAt($0.dir)?.p === apps.wheel }
        if let h = h { linger = Cfg.it.twoHands ? 1.6 : 6; if !used { put(h, false) } } else if used { linger = max(linger, 1.2) } else { linger -= dt }
        if linger <= 0 { apps.closeWheel() }
    }
    func close(_ p: Panel) { if p.chrome && p.visible { sound(.close, 1, p) }; if p.visible { p.goo.via(pressed.flatMap { $0.on === p ? $0.at : nil }, nil) }; if target === p { target = nil; grab = .none }; p.closing = true; p.visible = false }
    func raise(_ p: Panel) { if panels.last !== p { panels.removeAll { $0 === p }; panels.append(p) } }
}
