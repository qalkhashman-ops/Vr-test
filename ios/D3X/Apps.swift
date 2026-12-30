import UIKit

/// The dock, windows, keyboard and palm ring inside VR.
final class Apps {
    private unowned let vr: VRController; private var cfg: Cfg { Cfg.it }
    private var dock: Panel!, toast: Panel!, keys: Panel!, focused: Panel?; private(set) var wheel: Panel!
    private var toastText = "", toastUntil = 0.0
    init(_ vr: VRController) { self.vr = vr }
    private func R(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }

    func start() {
        let icons: [(String, () -> Void)] = [(Ico.grid, { [unowned self] in launcher() }), (Ico.web, { [unowned self] in browser() }), (Ico.play, { [unowned self] in youtube() }), (Ico.chat, { [unowned self] in discord() }), (Ico.hill, { [unowned self] in rooms() }), (Ico.set, { [unowned self] in settings() }), (Ico.aim, { [unowned self] in vr.recenter(); say("Centred") }), (Ico.half, { [unowned self] in cfg.light.toggle(); cfg.save(); say(cfg.light ? "Light mode" : "Dark mode") })]
        dock = Panel("dock", 160 * icons.count, 160, 0.15 * Float(icons.count), chrome: false, slices: icons.count, tilt: true)
        dock.build = { _ in icons.enumerated().map { i, a in Item(rect: CGRect(x: 160 * i, y: 0, width: 160, height: 160), icon: a.0, tap: a.1) } }
        if abs(cfg.dockYaw) > 1.2 { cfg.dockYaw = 0; cfg.dockPitch = dockLow; cfg.dockDist = dockFar }; dock.place(cfg.dockYaw, cfg.dockPitch, cfg.dockDist); vr.panels.append(dock)
        toast = Panel("toast", 900, 90, 0.85, chrome: false); toast.build = { [unowned self] _ in [Item(rect: R(20, 5, 860, 80), text: toastText, size: 27, lines: 2)] }; toast.place(0, 0.34, 1.5); toast.headLocked = true; toast.visible = false; vr.panels.append(toast)
        wheel = Panel("wheel", 760, 760, 0.60, chrome: false, tilt: true); wheel.round = true; wheel.visible = false; wheel.ring = Ring([], 0.1); vr.panels.append(wheel)
        makeKeys(); restore()
    }
    func say(_ s: String) { toastText = s; toast.refresh(); toast.visible = true; vr.raise(toast); toastUntil = CACurrentMediaTime() + 3.5 }

    // ---------- windows ----------
    private func window(_ id: String, _ title: String, _ w: Int, _ h: Int, _ metres: Float, _ body: @escaping (Panel) -> [Item]) -> Panel? {
        if let p = vr.panels.first(where: { $0.id == id && !$0.closing }) { if !p.visible { vr.sound(.open, 0.8, p) }; bloom(p); focus(p); return nil }
        if vr.panels.filter({ $0.chrome && !$0.closing }).count >= 5 { vr.sound(.no); say("Close a screen first. Five is the limit."); return nil }
        let p = Panel(id, w, h, metres), W = CGFloat(w), H = CGFloat(h)
        p.build = { [unowned self] p in
            var i = [Item(rect: R(22, 8, W - 14 - p.btn * 3 - 22, 44), text: p.web?.view.title.flatMap { $0.isEmpty ? nil : $0 } ?? title, size: 24, bg: Ink.raise, corner: 22, left: true)]
            let top: [(String, () -> Void)] = [("\u{2013}", { [unowned self, unowned p] in sink(p); vr.sound(.hide, 1, p); hideKeys(); say("Minimised. Open it again from Apps.") }), ("\u{25CE}", { [unowned self, unowned p] in p.pinned.toggle(); say(p.pinned ? "Pinned in place" : "Unpinned") }), ("\u{2715}", { [unowned self, unowned p] in hideKeys(); vr.close(p) })]
            for n in 0..<3 { i.append(Item(rect: R(W - 6 - p.btn * CGFloat(3 - n), 0, p.btn, p.bar), text: top[n].0, size: 26, color: n == 1 && p.pinned ? .white : Ink.dim, tap: top[n].1)) }
            i.append(Item(rect: R(0, 60, W, 2), bg: Ink.hair, corner: 0)); i += body(p); return i
        }
        let base = Geo.yawOf(vr.head), used = vr.panels.filter { $0.chrome && $0.visible && !$0.closing }
        let spot = ([0, -0.95, 0.95, -1.9, 1.9, 2.8] as [Float]).first { s in !used.contains { abs(Geo.wrap($0.yaw - base - s)) < 0.6 } } ?? 0
        p.place(Geo.wrap(base + spot), eye + rise, 1.9 * stretch); bloom(p); vr.panels.append(p); focus(p); vr.sound(.open, 1, p); return p
    }
    /// A window grows out of the button that opened it, as a drop.
    private func bloom(_ p: Panel) { if !p.goo.alive { let at = cfg.liquid > 0 ? vr.pressed : nil; p.goo.via(at?.at, at != nil && at!.on === dock ? dock.goo : nil) }; p.visible = true }
    /// And flows back into the bar when it is minimised.
    private func sink(_ p: Panel) { if p.visible && cfg.liquid > 0 { p.goo.via(dock.quads[p.id == "yt" ? 2 : p.id == "discord" ? 3 : p.id == "rooms" ? 4 : p.id == "settings" ? 5 : p.web != nil ? 1 : 0].c, dock.goo) }; p.visible = false }
    /// Takes a window, or the bar, to the front before it is carried. The bar never gets the keyboard.
    func hold(_ p: Panel) { if p === dock { vr.raise(p) } else { focus(p) } }
    private let dockLow: Float = -0.44, dockFar: Float = 1.7
    private func homeDock(_ snap: Bool = false) { dock.place(swept, dockLow + rise, dockFar * stretch, snap: snap); keepDock(true) }
    /// Remembers where the bar was put. Close to its first place it goes right there.
    func keepDock(_ quiet: Bool) {
        var y = Geo.wrap(dock.goalYaw - swept), p = dock.goalPitch - rise
        if !quiet && abs(y) < 0.07 && abs(p - dockLow) < 0.06 { y = 0; p = dockLow; dock.goalYaw = swept; dock.goalPitch = p + rise }
        cfg.dockYaw = y; cfg.dockPitch = p; cfg.dockDist = dock.goalDist / stretch; cfg.save()
    }
    /// Goes one step back: the keyboard first, then the window in front.
    func back() { if keys.visible { hideKeys(); return }; if let p = vr.panels.last(where: { $0.chrome && $0.visible && !$0.closing }) { sink(p); vr.sound(.hide, 1, p) } }
    func focus(_ p: Panel) { focused = p; vr.panels.forEach { $0.web?.fast = $0 === p }; vr.raise(p); vr.raise(dock); if keys.visible { vr.raise(keys); placeKeyboard() } }
    private func button(_ r: CGRect, _ t: String, _ on: Bool = false, _ a: @escaping () -> Void) -> Item { Item(rect: r, text: t, size: 24, bg: on ? Ink.pick : Ink.raise, tap: a) }

    func launcher() {
        let mine = Pins.all(); var a: [(String, String, () -> Void)] = [(Ico.play, "YouTube", { [unowned self] in youtube() }), (Ico.clip, "TikTok", { [unowned self] in tiktok() }), (Ico.chat, "Discord", { [unowned self] in discord() }), (Ico.talk, "WhatsApp", { [unowned self] in whatsapp() }), (Ico.web, "Browser", { [unowned self] in browser() }), (Ico.find, "Google", { [unowned self] in open("google", "https://www.google.com") }), (Ico.hill, "Rooms", { [unowned self] in rooms() }), (Ico.set, "Settings", { [unowned self] in settings() })]
        for q in mine { a.append((Ico.star, short(q.name), { [unowned self] in pinned(q) })) }; let every = a
        _ = window("launcher", "Apps", 1000, mine.isEmpty ? 540 : 760, 1.35) { [unowned self] _ in every.enumerated().map { i, x in Item(rect: R(30 + 235 * CGFloat(i % 4), 80 + 220 * CGFloat(i / 4), 235, 205), text: x.1, icon: x.0, tap: x.2) } }
    }
    private func pinned(_ q: Pins.Pin) { open("pin-\(q.name)", q.url, q.desktop) }
    private func short(_ s: String) -> String { s.count > 15 ? String(s.prefix(14)) + "\u{2026}" : s }
    func youtube() { open("yt", "https://m.youtube.com") }
    func tiktok() { open("tiktok", "https://www.tiktok.com/foryou", true) }
    func discord() { open("discord", "https://discord.com/app", true) }
    func whatsapp() { open("whatsapp", "https://web.whatsapp.com", true) }
    private var tabs = 0
    func browser() { if let p = vr.panels.last(where: { $0.id.hasPrefix("web") && !$0.visible && !$0.closing }) { bloom(p); focus(p) } else { tabs += 1; open("web\(tabs)", "https://duckduckgo.com") } }

    @discardableResult func open(_ id: String, _ url: String, _ desktop: Bool = false) -> Panel? {
        var address: String?                                                                  // what is being typed in the address bar
        guard let p = window(id, "Loading", 1280, 800, 1.9, { [unowned self] p in
            guard let w = p.web else { return [] }
            var i = [button(R(18, 68, 58, 52), "\u{2039}") { w.view.goBack() }, button(R(84, 68, 58, 52), "\u{203A}") { w.view.goForward() }, button(R(150, 68, 58, 52), "\u{21BB}") { w.view.reload() }]
            i.append(Item(rect: R(216, 68, 640, 52), text: address.map { $0 + "|" } ?? w.url, size: 24, bg: Ink.raise, left: true, tap: { [unowned self, unowned p] in address = ""; p.refresh(); p.typing = { s in
                if s == "\u{8}" { address = String((address ?? "").dropLast()) } else if s == "\n" { let q = address ?? ""; address = nil; p.typing = { w.type($0) }; hideKeys(); w.open(q) } else { address = (address ?? "") + s }; p.refresh() }; showKeys() }))
            i.append(button(R(864, 68, 98, 52), Pins.has(w.url) ? "Unpin" : "Pin") { [unowned self, unowned p] in say(Pins.flip(w.url, w.desktop)); p.refresh(); if let l = vr.panels.first(where: { $0.id == "launcher" && !$0.closing }) { vr.close(l) } })
            i.append(button(R(970, 68, 130, 52), w.desktop ? "Desktop" : "Mobile") { w.flip() }); i.append(button(R(1108, 68, 88, 52), "Keys", keys.visible) { [unowned self] in keys.visible ? hideKeys() : showKeys() }); i.append(button(R(1204, 68, 58, 52), "+") { [unowned self] in tabs += 1; open("web\(tabs)", "https://duckduckgo.com") })
            return i
        }) else { return nil }
        let area = R(0, 128, 1280, 672), w = Web(p, area, url, desktop: desktop, host: vr.webHost)
        p.web = w; p.solids = [0, 1 - Float(area.midY) / 400, 1, Float(area.height) / 800]; p.typing = { w.type($0) }
        w.changed = { [weak p] in p?.refresh() }; w.wantsKeys = { [weak self, weak p] in address = nil; p?.typing = { w.type($0) }; p?.refresh(); self?.showKeys() }; w.note = { [weak self] in self?.say($0) }
        focus(p); return p
    }
    func remember() {
        let l = vr.panels.filter { $0.web != nil && !$0.closing }.map { p -> [String: Any] in let h = p.spot; return ["id": p.id, "url": p.web!.url, "desktop": p.web!.desktop, "yaw": Geo.wrap(h.0 - (carried(p) ? swept : 0)), "pitch": h.1 - (carried(p) ? rise : 0), "width": p.goalWidth, "dist": carried(p) ? h.2 / stretch : h.2, "open": p.visible] }
        UserDefaults.standard.set(l, forKey: "windows")
    }
    private func restore() {
        for o in (UserDefaults.standard.array(forKey: "windows") as? [[String: Any]] ?? []).prefix(4) {
            guard !Demo.on, let id = o["id"] as? String, let u = o["url"] as? String, u.hasPrefix("http") else { continue }
            if let n = Int(id.dropFirst(3)), id.hasPrefix("web") { tabs = max(tabs, n) }
            if let p = open(id, u, o["desktop"] as? Bool ?? false) { p.place((o["yaw"] as? NSNumber)?.floatValue ?? 0, (o["pitch"] as? NSNumber)?.floatValue ?? 0.04, ((o["dist"] as? NSNumber)?.floatValue ?? 1.9).clamped(0.45, 5)); p.goalWidth = (o["width"] as? NSNumber)?.floatValue ?? 1.9; p.visible = o["open"] as? Bool ?? true }
        }
        if !Demo.on && !vr.panels.contains(where: { $0.web != nil && $0.visible }) { launcher() }
    }

    // ---------- rooms and settings ----------
    func rooms() {
        _ = window("rooms", "Rooms", 1100, 850, 1.4) { [unowned self] p in
            var i = Cfg.order.enumerated().map { k, n in Item(rect: R(20 + 152 * CGFloat(k % 7), 78 + 186 * CGFloat(k / 7), 146, 176), text: Cfg.rooms[n], icon: Cfg.icons[n], size: 20, bg: cfg.env == n && cfg.mode != 2 ? Ink.pick : nil, corner: 24, tap: { [unowned self, unowned p] in cfg.env = n; if cfg.mode == 2 { vr.see(0) }; cfg.save(); p.refresh() }) }
            i += slider(R(30, 460, 1040, 90), "Room lights", 0, 1, cfg.dim, "\(Int(cfg.dim * 100))%") { [unowned self] in cfg.dim = $0 }
            i += choose(30, 662, 1040, "Room or camera", ["3D room", "My room: walk around", "My room: wide view"], cfg.mode != 2 ? 0 : cfg.walk ? 1 : 2, p) { [unowned self] in let w = cfg.walk; if $0 > 0 { cfg.walk = $0 == 1 }; if $0 > 0 && cfg.mode == 2 && w != cfg.walk { gather(); vr.hands.relens() }; vr.see($0 == 0 ? 0 : 2) }
            i += choose(30, 556, 1040, "Room sounds (rain, waves, wind, thunder)", ["Off", "On"], cfg.sounds ? 1 : 0, p) { [unowned self] in cfg.sounds = $0 == 1 }
            i.append(Item(rect: R(110, 764, 880, 60), text: "Storm bed has lightning. Rainforest and Beach flash softly at night.", size: 22, color: Ink.dim)); return i }
    }
    private func slider(_ r: CGRect, _ name: String, _ lo: Float, _ hi: Float, _ now: Float, _ show: String, _ set: @escaping (Float) -> Void) -> [Item] {
        [Item(rect: R(r.minX, r.minY, r.width * 0.7, 34), text: name, left: true), Item(rect: R(r.maxX - 140, r.minY, 140, 34), text: show, color: Ink.dim), Item(rect: R(r.minX, r.minY + 36, r.width, 44), slide: CGFloat((now - lo) / (hi - lo)), drag: { set(lo + (hi - lo) * Float($0)) })]
    }
    private func choose(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ name: String, _ all: [String], _ now: Int, _ p: Panel, _ set: @escaping (Int) -> Void) -> [Item] {
        let k = w / CGFloat(all.count); return [Item(rect: R(x, y, w, 32), text: name, left: true)] + all.enumerated().map { n, t in var b = button(R(x + k * CGFloat(n), y + 36, k - 8, 52), t, n == now) { [unowned self, unowned p] in set(n); cfg.save(); p.refresh() }; b.size = all.count > 4 ? 19 : 22; return b }
    }
    private var second = false                      // the settings have two pages, so nothing hides behind the bar
    func settings() {
        let p = window("settings", "Settings", 1200, 1230, 1.4) { [unowned self] p in
            let a: CGFloat = 30, b: CGFloat = 620, w: CGFloat = 550; var i = [Item]()
            i += choose(a, 78, w, "Hand style", Cfg.hands, cfg.hand, p) { [unowned self] in cfg.hand = $0 }
            i += choose(a, 180, w, "View", ["3D room", "No depth", "My real room"], cfg.mode, p) { [unowned self] in vr.see($0) }
            i += choose(a, 282, w, "Appearance", ["Dark (night)", "Light (day)"], cfg.light ? 1 : 0, p) { [unowned self] in cfg.light = $0 == 1 }
            i += choose(a, 384, w, "Type on the keyboard by", ["Pinching", "Looking"], cfg.lookType ? 1 : 0, p) { [unowned self] in cfg.lookType = $0 == 1 }
            i += choose(a, 486, w, "Look to click when no hand is seen", ["Off", "On"], cfg.dwell ? 1 : 0, p) { [unowned self] in cfg.dwell = $0 == 1 }
            i += choose(a, 588, w, "Hands to track (from next start)", ["One (faster)", "Two"], cfg.twoHands ? 1 : 0, p) { [unowned self] in cfg.twoHands = $0 == 1 }
            i += choose(b, 726, w, "Pointer finger: aim, then reach out to press", Cfg.pokes, !cfg.poke ? 0 : cfg.rests ? 2 : 1, p) { [unowned self] in cfg.poke = $0 > 0; cfg.rests = $0 == 2 }
            i += choose(a, 798, w, "Room sounds (rain, waves, wind, thunder)", ["Off", "On"], cfg.sounds ? 1 : 0, p) { [unowned self] in cfg.sounds = $0 == 1 }
            i += choose(a, 900, w, "Cursor follows your hand", Cfg.glides, cfg.glide, p) { [unowned self] in cfg.glide = $0 }
            i += choose(b, 930, w, "Camera shutter", ["Short (sharper)", "Automatic"], cfg.sharp ? 0 : 1, p) { [unowned self] in cfg.sharp = $0 == 0; vr.hands.relens() }
            i += slider(R(a, 1134, w, 88), "Interface sounds", 0, 1, cfg.fx, cfg.fx < 0.01 ? "Off" : "\(Int(cfg.fx * 100))%") { [unowned self] in cfg.fx = $0 }
            i += slider(R(a, 1236, w, 88), "Warm light (easier on the eyes)", 0, 1, cfg.warm, "\(Int(cfg.warm * 100))%") { [unowned self] in cfg.warm = $0 }
            i += slider(R(b, 1236, w, 88), "Brightness", 0.25, 1, cfg.bright, "\(Int(cfg.bright * 100))%") { [unowned self] in cfg.bright = $0 }
            i += choose(a, 1338, w, "Push and pull a window you hold", Cfg.pulls, cfg.pull, p) { [unowned self] in cfg.pull = $0 }
            i += choose(b, 1338, w, "Fall asleep: fade out and close after", ["Off", "30 min", "60 min", "90 min"], vr.sleepIn < 0 ? 0 : vr.sleepIn <= 1800 ? 1 : vr.sleepIn <= 3600 ? 2 : 3, p) { [unowned self] in vr.sleepIn = $0 == 0 ? -1 : Float($0) * 1800 }
            i += choose(a, 1440, w, "Lying down (the room turns with your head)", ["Off", "On"], cfg.lying ? 1 : 0, p) { [unowned self] in cfg.lying = $0 == 1; say("Look straight ahead. Centring now"); DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.vr.recenter(); self?.vr.sound(.aim) } }
            i += choose(b, 1440, w, "Windows move like liquid", Cfg.liquids, cfg.liquid, p) { [unowned self] in cfg.liquid = $0 }
            i += slider(R(a, 1548, w, 88), "Edge glow", 0, 1, cfg.edge, cfg.edge < 0.01 ? "Off" : "\(Int(cfg.edge * 100))%") { [unowned self] in cfg.edge = $0 }
            i.append(button(R(b, 1568, 548, 60), "Put the bottom bar back in its place") { [unowned self] in homeDock() })
            i += choose(a, 1032, w, "Grab windows with a fist", ["Off", "On"], cfg.fist ? 1 : 0, p) { [unowned self] in cfg.fist = $0 == 1 }
            i += choose(b, 1032, w, "Scroll by pointing one finger up or down", ["Off", "On"], cfg.fingerScroll ? 1 : 0, p) { [unowned self] in cfg.fingerScroll = $0 == 1 }
            i += slider(R(b, 1134, w, 88), "Scroll speed", 0.4, 2.5, cfg.pace, String(format: "%.1fx", cfg.pace)) { [unowned self] in cfg.pace = $0 }
            i += choose(b, 828, w, "Camera for hands", ["Main", "Ultra-wide"], cfg.wide ? 1 : 0, p) { [unowned self] in cfg.wide = $0 == 1; vr.hands.relens() }
            i += slider(R(b, 78, w, 88), "Eye distance", 50, 74, cfg.ipd, String(format: "%.1f mm", cfg.ipd)) { [unowned self] in cfg.ipd = $0 }
            i += slider(R(b, 172, w, 88), "View size", 30, 60, cfg.lens, String(format: "%.0f", cfg.lens)) { [unowned self] in cfg.lens = $0 }
            i += slider(R(b, 266, w, 88), "Lens curve", 0, 1.6, cfg.curve, String(format: "%.2f", cfg.curve)) { [unowned self] in cfg.curve = $0 }
            i += slider(R(b, 360, w, 88), "Picture height", -10, 10, cfg.lift, String(format: "%.1f mm", cfg.lift)) { [unowned self] in cfg.lift = $0 }
            i += slider(R(b, 454, w, 88), "Pinch (higher clicks more easily)", 0.6, 1.6, cfg.pinch, String(format: "%.2fx", cfg.pinch)) { [unowned self] in cfg.pinch = $0 }
            i += slider(R(b, 548, w, 88), "Look at a key for (shorter types faster)", 0.4, 3, cfg.lookWait, String(format: "%.1f s", cfg.lookWait)) { [unowned self] in cfg.lookWait = $0 }
            i += [button(R(a, 704, 548, 60), "Reset lens") { [unowned self] in cfg.standardLens() }, button(R(b, 642, 265, 60), "Recentre") { [unowned self] in vr.recenter(); vr.sound(.aim) }, button(R(b + 283, 642, 265, 60), "Main menu") { [unowned self] in vr.leave() }]
            let h = vr.hands, n = vr.pointers.first { !$0.gaze && $0.active }, w8 = vr.panels.last { $0.web != nil }?.web
            i.append(Item(rect: R(120, 1665, 960, 110), text: "Hand tracking: \(h.rate) per second, \(h.delay) ms old, \(h.work) ms each on the \(h.onGpu ? "graphics chip" : "processor")   Screen \(vr.fps)\n" + (n.map { String(format: "Finger gap %.2f, clicks below %.2f, hand at %.0f cm", $0.ratio, $0.track.pinch.limit, $0.track.depth * 100) } ?? "No hand in view") + (w8.map { "\nPage: \($0.shots) copies, \(Int($0.shotTime / Double(max($0.shots, 1)) * 1000)) ms each. \($0.seen), \($0.films) frames" } ?? ""), size: 21, color: Ink.dim, left: true, lines: 3))
            i = i.filter { ($0.rect.minY > 720) == self.second }.map { a in var b = a; if self.second { b.rect.origin.y -= 648 }; return b }
            i.append(button(R(330, 1145, 540, 60), second ? "Back to the first page" : "More settings", true) { [unowned self, unowned p] in second.toggle(); p.refresh() }); return i }
        if let p = p { p.place(p.goalYaw, p.goalPitch + 0.09) }              // a tall window: its last row stays above the bar
        p?.redrawEvery = 0.5
    }

    // ---------- all windows together ----------
    private let eye: Float = -0.08          // windows open a little below eye level: that is where the eyes rest, and hands reach them without being held high
    private var swept: Float = 0, stretch: Float = 1; private(set) var rise: Float = 0
    /// Pushes everything away or pulls it closer, together.
    func scaleAll(_ k: Float) {
        let l = vr.panels.filter { carried($0) }; guard let lo = l.map({ $0.goalDist }).min(), let hi = l.map({ $0.goalDist }).max() else { return }
        if (k < 1 && lo * k < 0.45) || (k > 1 && hi * k > 6) { return }
        stretch *= k; for q in l { q.goalDist *= k }
    }
    func carried(_ p: Panel) -> Bool { !p.pinned && !p.headLocked && p !== wheel }
    /// The window that leads when all are carried together.
    var front: Panel? { focused.flatMap { $0.visible && !$0.closing && carried($0) ? $0 : nil } ?? vr.panels.last { $0.chrome && $0.visible && !$0.closing && carried($0) } ?? dock }
    func shiftAll(_ y: Float, _ p: Float, snap: Bool = false) { let to = (rise + p).clamped(-0.4, 0.7), up = to - rise; rise = to; swept = Geo.wrap(swept + y); for q in vr.panels where carried(q) { q.shift(y, up, snap: snap) } }
    /// The head has moved in the real room. Everything stays where it is. Only the bar comes along when it gets too far away.
    func walked(_ m: V3) {
        for q in vr.panels where !q.headLocked && q !== wheel { q.walk(m) }
        if dock.goalDist > 3.4 && !vr.panels.contains(where: { $0.portable && $0.held.x > 0.3 }) { dock.place(Geo.yawOf(vr.head), dockLow, dockFar, snap: false); dock.settle(); vr.sound(.tick, 0.5, dock) }
    }
    /// Brings everything along to where you are.
    func gather() { for q in vr.panels { q.unwalk() } }
    func unsweep() { gather(); dock.place(cfg.dockYaw + swept, cfg.dockPitch + rise, cfg.dockDist * stretch); if swept != 0 || rise != 0 { shiftAll(-swept, -rise, snap: true) }; swept = 0; rise = 0; if stretch != 1 { for q in vr.panels where carried(q) { q.goalDist /= stretch }; stretch = 1 }; if abs(Geo.wrap(dock.goalYaw)) > 1.2 { homeDock(true) } }

    // ---------- keyboard ----------
    private let looker = LookTyper(); private var rects: [CGRect] = [], acts: [() -> Void] = [], shift = false, keyAt = 0.0
    var typing: Bool { cfg.lookType && keys.visible }
    func isKeys(_ p: Panel?) -> Bool { p != nil && p === keys }
    private func makeKeys() {
        keys = Panel("keys", 1100, 430, 1.05, chrome: false, tilt: true); keys.visible = false; vr.panels.append(keys)
        func type(_ s: String) { focused?.typing?(s) }
        var names: [String] = []
        for (r, line) in ["1234567890", "qwertyuiop", "asdfghjkl@", "zxcvbnm.-/"].enumerated() { for (c, ch) in line.enumerated() { let s = String(ch); names.append(s); rects.append(R(16 + 106.8 * CGFloat(c) + 4, 14 + 80.4 * CGFloat(r) + 4, 98.8, 72.4)); acts.append { [unowned self] in type(shift ? s.uppercased() : s); if shift { shift = false; keys.refresh() } } } }
        var x: CGFloat = 16
        let low: [(String, CGFloat, () -> Void)] = [("Shift", 1.6, { [unowned self] in shift.toggle(); keys.refresh() }), (":", 1, { type(":") }), ("_", 1, { type("_") }), ("?", 1, { type("?") }), ("Space", 3, { type(" ") }), ("Delete", 1.7, { type("\u{8}") }), ("Enter", 1.7, { type("\n") }), ("Hide", 1.3, { [unowned self] in hideKeys() })]
        for (n, k, a) in low { let w = 1068 * k / 12.3; names.append(n); rects.append(R(x + 4, 14 + 321.6 + 4, w - 8, 72.4)); acts.append(a); x += w }
        keys.build = { [unowned self] _ in names.enumerated().map { i, n in Item(rect: rects[i], text: n.count == 1 && shift ? n.uppercased() : n, bg: i == looker.key ? Ink.hot : n == "Enter" || n == "Shift" && shift ? Ink.pick : Ink.raise, fill: i == looker.key ? CGFloat(max(0.06, looker.fill)) : 0, tap: acts[i]) } }
    }
    func showKeys() { let fresh = !keys.visible; if fresh { bloom(keys) }; placeKeyboard(fresh); vr.raise(keys); focused?.refresh() }
    func hideKeys() { if keys.visible { keys.goo.via(vr.pressed.flatMap { $0.on === keys ? $0.at : nil }, nil) }; keys.visible = false; focused?.refresh() }
    func placeKeyboard(_ snap: Bool = false) { if keys.visible, let f = focused { keys.place(f.goalYaw, -0.41 + rise, max(0.5, min(1.25, f.goalDist * 0.8)), snap: snap) } }
    func lookKeys(_ dt: Float, _ x: CGFloat, _ y: CGFloat) {
        let was = looker.key, hit = looker.step(dt, x, y, rects, cfg.lookWait), now = CACurrentMediaTime()
        if looker.key != was || hit >= 0 || now - keyAt > 0.05 { keyAt = now; keys.refresh() }
        if looker.key != was && looker.key >= 0 && hit < 0 { vr.sound(.hover, 0.35, keys) }
        if hit >= 0 { vr.tick(); vr.sound(.key, 1, keys); acts[hit]() }
    }
    func lookAway() { if looker.key >= 0 { looker.leave(); keys.refresh() } }
    /// Only once the look has settled on a key, so a stray pinch while the head is moving types nothing.
    func pressLooked() { let k = looker.key; if k >= 0 && looker.looked > 0.25 { looker.again(); vr.tick(); vr.sound(.key, 1, keys); acts[k]() } }

    // ---------- the palm ring ----------
    private var ring: [CGRect] = [], lit = -1, side: CGFloat = 208
    var wheelOpen: Bool { wheel.visible }
    func closeWheel() { wheel.visible = false }
    private var page = ""
    func openWheel() { page = ""; ringMain(); wheel.visible = true; vr.raise(wheel) }
    private func ringMain() {
        let f = DateFormatter(); f.timeStyle = .short
        func go(_ a: @escaping () -> Void) -> () -> Void { { [unowned self] in closeWheel(); a() } }
        fill("main", f.string(from: Date()), nil, [(Ico.play, "YouTube", go { [unowned self] in youtube() }), (Ico.clip, "TikTok", go { [unowned self] in tiktok() }), (Ico.chat, "Discord", go { [unowned self] in discord() }), (Ico.talk, "WhatsApp", go { [unowned self] in whatsapp() }), (Ico.hill, "Room", { [unowned self] in ringRooms() }), (Ico.eye, cfg.mode == 2 ? "VR room" : "My room", go { [unowned self] in vr.see(cfg.mode == 2 ? 0 : 2) }), (Ico.door, "Main menu", go { [unowned self] in vr.leave() }), (Ico.palm, "Hand", { [unowned self] in ringHands() })] + Pins.all().suffix(2).map { q in (Ico.star, short(q.name), go { [unowned self] in pinned(q) }) }, -1)
    }
    /// Seven rooms at a time, starting with the page the present room is on.
    private func ringRooms(_ at: Int? = nil) {
        let page = at ?? max(0, Cfg.order.firstIndex(of: cfg.env) ?? 0) / 7, pages = (Cfg.order.count + 6) / 7, l = Array(Cfg.order[(page * 7)..<min(page * 7 + 7, Cfg.order.count)])
        var all: [(String, String, () -> Void)] = l.map { n in (Cfg.icons[n], Cfg.rooms[n], { [unowned self] in cfg.env = n; if cfg.mode == 2 { vr.see(0) }; cfg.save(); ringRooms(page) }) }
        all.append((Ico.more, "More", { [unowned self] in ringRooms((page + 1) % pages) })); fill("rooms \(page)", "Back", { [unowned self] in ringMain() }, all, l.firstIndex(of: cfg.env) ?? -1)
    }
    private func ringHands() { fill("hands", "Back", { [unowned self] in ringMain() }, Cfg.hands.enumerated().map { n, t in (Ico.palm, t, { [unowned self] in cfg.hand = n; cfg.save(); ringHands() }) }, cfg.hand) }
    private func fill(_ name: String, _ middle: String, _ back: (() -> Void)?, _ all: [(String, String, () -> Void)], _ chosen: Int) {
        side = all.count > 7 ? 176 : 208; let far: CGFloat = all.count > 7 ? 288 : 270
        // another page: the drops run together and bud out again. The same page: they stay
        if name != page { let m: Float = 0.60 / 760; wheel.ring = Ring(all.indices.map { i in let a = 2 * Float.pi * Float(i) / Float(all.count) - .pi / 2; return V3(Float(far) * cos(a) * m, -Float(far) * sin(a) * m, Float(side) * 0.465 * m) }, (back == nil ? 116 : 84) * m, stands: !page.isEmpty); page = name }
        ring = all.indices.map { i in let a = 2 * CGFloat.pi * CGFloat(i) / CGFloat(all.count) - .pi / 2; return R(380 + far * cos(a) - side / 2, 380 + far * sin(a) - side / 2, side, side) }; lit = -1
        wheel.build = { [unowned self] _ in (chosen >= 0 && chosen < ring.count ? [Item(rect: ring[chosen].insetBy(dx: 13, dy: 13), bg: Ink.pick, corner: side / 2)] : []) + all.enumerated().map { i, x in Item(rect: ring[i], text: x.1, icon: x.0, disc: true, tap: x.2) } + [Item(rect: R(back == nil ? 270 : 300, 300, back == nil ? 220 : 160, 160), text: middle, size: back == nil ? 44 : 32, bg: back == nil ? nil : Ink.raise, corner: 80, tap: back)] }
        wheel.refresh()
    }
    func hover(_ p: Panel?, _ now: Double) {
        if toast.visible && now > toastUntil { toast.visible = false }
        if !wheel.visible { return }
        let x = CGFloat(wheel.hotX) * 760, y = CGFloat(1 - wheel.hotY) * 760, i = p === wheel ? ring.firstIndex { hypot(x - $0.midX, y - $0.midY) < side * 0.54 } ?? -1 : -1
        lit = i; wheel.ring?.lit = i
    }
}
