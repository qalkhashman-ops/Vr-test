import SwiftUI
import WebKit

@main final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        Demo.say("launched"); window = UIWindow(frame: UIScreen.main.bounds); let r = Home(rootView: MenuView()); r.rootView.home = r; window!.rootViewController = r; window!.makeKeyAndVisible()
        if Demo.name == "signin" { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { r.signIn("WhatsApp", "https://web.whatsapp.com", true) } }
        else if Demo.on && Demo.name != "menu" { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { r.start() } }
        return true
    }
}
final class Home: UIHostingController<MenuView> {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    func start() { Cfg.it.save(); let v = VRController(); v.modalPresentationStyle = .fullScreen; present(v, animated: true) }
    func signIn(_ name: String, _ url: String, _ desktop: Bool) { let n = UINavigationController(rootViewController: SignIn(name, url, desktop)); n.modalPresentationStyle = .fullScreen; present(n, animated: true) }
}

/// The menu you see on the phone, before it goes into the headset.
struct MenuView: View {
    weak var home: Home?
    @ObservedObject var cfg = Cfg.it
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) { Image("logo").resizable().frame(width: 58, height: 58); Text("D3X").font(.system(size: 42, weight: .semibold)) }.padding(.top, 14)
                Text("Press Start, turn the phone so its top points left, and slide it into your headset.").foregroundColor(.secondary)
                Button { home?.start() } label: { Text("Start").font(.system(size: 24, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 76).foregroundColor(cfg.light ? .white : .black).background(Color.primary).clipShape(RoundedRectangle(cornerRadius: 38, style: .continuous)) }.padding(.vertical, 6)
                box("Sign in to websites") {
                    Text("Log in here with the normal keyboard. The windows in VR will already be signed in.").font(.subheadline).foregroundColor(.secondary)
                    HStack { site("TikTok", "https://www.tiktok.com/login", false); site("Discord", "https://discord.com/login", false) }
                    HStack { site("YouTube", "https://m.youtube.com", false); site("WhatsApp", "https://web.whatsapp.com", true) }
                }
                box("Room") { pick(["3D room", "My real room"], Binding(get: { cfg.mode == 2 ? 1 : 0 }, set: { cfg.mode = $0 == 1 ? 2 : 0 })); if cfg.mode == 2 { pick(["Walk around", "Wide view"], Binding(get: { cfg.walk ? 0 : 1 }, set: { cfg.walk = $0 == 0 })) }; Text(cfg.mode != 2 ? "My real room shows what the camera sees, with your windows in front of it. Good for eating or drinking while you watch." : cfg.walk ? "Windows stay where you put them while you walk. The camera sees a bit less of the room." : "The camera sees more of the room, but the windows follow you when you walk. Good for eating.").font(.subheadline).foregroundColor(.secondary); list(Cfg.order.map { Cfg.rooms[$0] }, Cfg.order.firstIndex(of: cfg.env) ?? 0) { cfg.env = Cfg.order[$0] }; pick(["Night", "Day"], Binding(get: { cfg.light ? 1 : 0 }, set: { cfg.light = $0 == 1 })); slide("Room lights", $cfg.dim, 0...1, "\(Int(cfg.dim * 100))%"); Text("Room sounds (rain, waves, wind)").padding(.top, 4); pick(["Off", "On"], Binding(get: { cfg.sounds ? 1 : 0 }, set: { cfg.sounds = $0 == 1 })); Text("Storm bed has lightning. Rainforest and Beach flash softly at night.").font(.subheadline).foregroundColor(.secondary) }
                box("Hands") { list(Cfg.hands, cfg.hand) { cfg.hand = $0 }; pick(["One hand (faster)", "Two hands"], Binding(get: { cfg.twoHands ? 1 : 0 }, set: { cfg.twoHands = $0 == 1 })); Text("Camera for hands").padding(.top, 4); pick(["Main", "Ultra-wide"], Binding(get: { cfg.wide ? 1 : 0 }, set: { cfg.wide = $0 == 1 })); Text(cfg.wide ? "Sees more, but hands are less exact." : "Best for hands. Your hands fade when they reach the edge of its view.").font(.subheadline).foregroundColor(.secondary) }
                box("Finger moves") {
                    Toggle("Grab windows with a fist", isOn: $cfg.fist); Toggle("Press buttons with one finger", isOn: $cfg.poke); Toggle("Scroll with a finger up or down", isOn: $cfg.fingerScroll)
                    slide("Scroll speed", $cfg.pace, 0.4...2.5, String(format: "%.1fx", cfg.pace)); slide("Look at a key for", $cfg.lookWait, 0.4...3, String(format: "%.1f s", cfg.lookWait))
                }
                box("Comfort") {
                    slide("Interface sounds", $cfg.fx, 0...1, cfg.fx < 0.01 ? "Off" : "\(Int(cfg.fx * 100))%"); slide("Edge glow", $cfg.edge, 0...1, cfg.edge < 0.01 ? "Off" : "\(Int(cfg.edge * 100))%"); slide("Warm light", $cfg.warm, 0...1, "\(Int(cfg.warm * 100))%"); slide("Brightness", $cfg.bright, 0.25...1, "\(Int(cfg.bright * 100))%")
                    Toggle("Lying down", isOn: $cfg.lying); Text("The room turns with your head, on your back or on your side. Press Recentre once you lie comfortably.").font(.subheadline).foregroundColor(.secondary)
                    Text("Windows move like liquid"); pick(Cfg.liquids, $cfg.liquid)
                    Text("Push and pull a window you hold"); pick(Cfg.pulls, $cfg.pull)
                }
                box("Headset fit") {
                    slide("Eye distance", $cfg.ipd, 50...74, String(format: "%.1f mm", cfg.ipd)); slide("View size", $cfg.lens, 30...60, String(format: "%.0f", cfg.lens)); slide("Lens curve", $cfg.curve, 0...1.6, String(format: "%.2f", cfg.curve)); slide("Picture height", $cfg.lift, -10...10, String(format: "%.1f mm", cfg.lift))
                    pill("Back to standard") { cfg.standardLens() }
                }
                box("In VR") {
                    Text("Pinch to click, or press with your pointer finger: aim at a button, then reach out to it. Close your hand to a fist at a window to grab it anywhere, or pinch its top bar: reach out to push it away, pull your hand back to bring it closer. Drag a lower corner to change its size. Hold an open palm to your face for a menu. Point one finger up or down to scroll. Point two fingers up, with the others closed, to carry all windows. Look at a key to type it.").font(.subheadline).foregroundColor(.secondary)
                }
            }.padding(.horizontal, 20).padding(.bottom, 30)
        }
        .background(LinearGradient(colors: cfg.light ? [Color(white: 0.97), Color(white: 0.84)] : [Color(white: 0.13), .black], startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea())
        .preferredColorScheme(cfg.light ? .light : .dark).tint(.primary)
    }
    private func box<V: View>(_ t: String, @ViewBuilder _ v: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 12) { Text(t).font(.system(size: 18, weight: .semibold)); v() }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Color.white.opacity(cfg.light ? 0.9 : 0.22), lineWidth: 1))
    }
    private func pill(_ t: String, _ a: @escaping () -> Void) -> some View { Button(action: a) { Text(t).font(.system(size: 16, weight: .medium)).frame(maxWidth: .infinity, minHeight: 48).background(Color.primary.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)) }.foregroundColor(.primary) }
    private func site(_ n: String, _ u: String, _ d: Bool) -> some View { pill(n) { home?.signIn(n, u, d) } }
    private func pick(_ n: [String], _ b: Binding<Int>) -> some View { Picker("", selection: b) { ForEach(n.indices, id: \.self) { Text(n[$0]).tag($0) } }.pickerStyle(.segmented) }
    private func list(_ n: [String], _ now: Int, _ set: @escaping (Int) -> Void) -> some View { VStack(spacing: 0) { ForEach(n.indices, id: \.self) { i in Button { set(i); cfg.save() } label: { HStack { Text(n[i]); Spacer(); if i == now { Image(systemName: "checkmark") } }.frame(minHeight: 42).contentShape(Rectangle()) }.foregroundColor(.primary) } } }
    private func slide(_ n: String, _ v: Binding<Float>, _ r: ClosedRange<Float>, _ s: String) -> some View { VStack(spacing: 2) { HStack { Text(n); Spacer(); Text(s).foregroundColor(.secondary) }; Slider(value: v, in: r) } }
}

/// Logging in on the phone itself. It shares cookies and storage with the windows in VR.
final class SignIn: UIViewController {
    private let web: WKWebView, url: String; private var stay = UIBackgroundTaskIdentifier.invalid
    /// iOS stops apps soon after you leave them. This asks for as long as it allows, about half a minute, so a code can be typed in another app.
    @objc private func left() { if stay == .invalid { stay = UIApplication.shared.beginBackgroundTask { [weak self] in self?.back() } } }
    @objc private func back() { if stay != .invalid { UIApplication.shared.endBackgroundTask(stay); stay = .invalid } }
    deinit { NotificationCenter.default.removeObserver(self) }
    init(_ name: String, _ url: String, _ desktop: Bool) { web = WKWebView(frame: .zero, configuration: Web.config(desktop)); self.url = url; super.init(nibName: nil, bundle: nil); title = name }
    required init?(coder: NSCoder) { nil }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .black; web.allowsBackForwardNavigationGestures = true; web.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(web)
        NSLayoutConstraint.activate([web.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), web.leadingAnchor.constraint(equalTo: view.leadingAnchor), web.trailingAnchor.constraint(equalTo: view.trailingAnchor), web.bottomAnchor.constraint(equalTo: view.bottomAnchor)])
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .refresh, primaryAction: UIAction { [weak self] _ in self?.web.reload() })
        NotificationCenter.default.addObserver(self, selector: #selector(left), name: UIApplication.willResignActiveNotification, object: nil); NotificationCenter.default.addObserver(self, selector: #selector(back), name: UIApplication.didBecomeActiveNotification, object: nil)
        if let u = URL(string: url) { web.load(URLRequest(url: u)) }
    }
}

/// Lets the build machine open a scene by itself and take a picture. Does nothing on a normal phone.
enum Demo {
    static let name = ProcessInfo.processInfo.environment["D3X_DEMO"] ?? ""
    static var on: Bool { !name.isEmpty }
    private static var t0 = 0.0, did = 0, count = 0
    static let born = CACurrentMediaTime()
    static func say(_ s: String) { if on { fputs(String(format: "D3X %.1f %@\n", CACurrentMediaTime() - born, s), stderr) } }
    static func log(_ s: String, _ every: Int = 1) { count += 1; if count == 1 || count % every == 0 { fputs("D3X \(s)\n", stderr) } }
    static func begin(_ vr: VRController) { t0 = CACurrentMediaTime(); if on { let r = name.components(separatedBy: "-"); Cfg.it.env = r.count > 1 ? Int(r[1]) ?? 8 : 8; Cfg.it.light = r.count > 2; say("VR loaded") } }
    static func step(_ vr: VRController, _ now: Double) {
        if !on { return }
        let t = now - t0
        if did == 0 && t > 1 { did = 1
            switch name.components(separatedBy: "-")[0] {
            case "yt": vr.apps.open("yt", "https://m.youtube.com/watch?v=aqz-KE-bpKQ")
            case "tiktok": vr.apps.tiktok()
            case "video", "cross":
                let p = vr.apps.open("v", "about:blank", true)
                p?.web?.view.loadHTMLString("<title>clip</title><body style='margin:0;background:#224'><video id=v autoplay muted loop playsinline style='width:560px;height:315px;margin:40px' src='https://www.w3schools.com/html/mov_bbb.mp4'></video><b style='position:absolute;left:60px;top:300px;color:#fff;font:30px sans-serif'>text on top</b>", baseURL: URL(string: name == "video" ? "https://www.w3schools.com/" : "https://example.com/"))
            case "keys": vr.apps.open("web1", "https://duckduckgo.com"); vr.apps.showKeys()
            case "rooms": vr.apps.rooms()
            case "none": break
            case "wheel": vr.apps.launcher(); vr.apps.wheel.place(0, 0, 0.95); vr.apps.openWheel()
            default: vr.apps.settings() } }
        if did == 1 && t > 14 { did = 2; if name == "keys", let w = vr.panels.last(where: { $0.web != nil })?.web { w.view.evaluateJavaScript("(()=>{const e=document.querySelector('input[type=text],input[type=search],input[name=q],textarea');if(!e)return 'none';const r=e.getBoundingClientRect();return [r.left+r.width/3,r.top+r.height/2]})()") { r, _ in if let a = r as? [NSNumber] { let x = CGFloat(a[0].doubleValue) * 1.5, y = CGFloat(a[1].doubleValue) * 1.5 + 128; w.down(x, y); w.up(x, y, cancel: false); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { for c in "hallp" { w.type(String(c)) }; w.type("\u{8}"); w.type("o d3x") } } } } }
        if did == 2 && t > 40 { did = 3; for p in vr.panels { if let w = p.web { log("page \(p.id): \(w.shots) copies, \(Int(w.shotTime / Double(max(w.shots, 1)) * 1000)) ms each, \(w.seen), \(w.films) frames, title \(w.view.title ?? "")") } }; log("screen \(vr.fps) per second") }
        let k: Float = 0.092, open: [Float] = [0, 0, -0.32, 0.17, -0.60, 0.40, -0.80, 0.62, -0.96, 0.80, -0.30, 0.92, -0.40, 1.28, -0.45, 1.50, -0.49, 1.70, -0.06, 0.98, -0.09, 1.38, -0.11, 1.64, -0.13, 1.86, 0.16, 0.93, 0.18, 1.30, 0.19, 1.54, 0.20, 1.74, 0.36, 0.82, 0.44, 1.10, 0.48, 1.28, 0.51, 1.44]
        for (i, x) in [(0, Float(0.17)), (1, Float(-0.24))] where !(name == "keys" && i == 0) { let p = vr.pointers[i], s: Float = i == 0 ? 1 : -1; p.seen = now; p.demo = (0..<21).map { V3(x + open[$0 * 2] * k * s, -0.09 + (open[$0 * 2 + 1] - 0.7) * k, -0.45) }; p.dir = Geo.norm(p.demo![8] + V3(0, 0.03, 0)) }
    }
}
