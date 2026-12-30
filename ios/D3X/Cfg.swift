import UIKit

/// Everything the user can tune. Saved on the phone.
final class Cfg: ObservableObject {
    static let it = Cfg()
    private let d = UserDefaults.standard
    @Published var env = 8
    @Published var mode = 0
    @Published var hand = 0
    @Published var ipd: Float = 60
    @Published var lens: Float = 42
    @Published var curve: Float = 1
    @Published var lift: Float = -3.3
    @Published var pinch: Float = 1
    @Published var dim: Float = 0.6
    @Published var lookWait: Float = 1
    @Published var light = false
    @Published var lookType = true
    @Published var twoHands = true
    @Published var dwell = false
    @Published var poke = true                     // press by resting the pointer finger on a button
    @Published var walk = true                      // the real room: windows stay put while you walk
    @Published var seeWide = true                   // the real room through the ultra-wide lens
    @Published var rests = false                    // resting the finger on a button for a moment presses it too
    static let pokes = ["Off", "Reach out", "Reach or rest"]
    @Published var fist = true                     // a fist takes hold of a window anywhere
    @Published var fingerScroll = true             // scroll with the pointer finger up or down
    @Published var pace: Float = 1
    @Published var fx: Float = 0.6                 // interface sounds, 0 off .. 1
    @Published var warm: Float = 0                 // eye comfort: warmer and dimmer picture
    @Published var bright: Float = 1
    @Published var lying = false                   // recentring takes the whole pose of the head, also lying down
    @Published var pull = 1                        // moving a held window nearer or further: 0 off, 1 gentle, 2 normal
    static let pulls = ["Off", "Gentle", "Normal"], calmPinch: [Float] = [0, 0.7, 1], calmFist: [Float] = [0, 0.35, 0.55]
    @Published var liquid = 2                      // how liquid the windows move: 0 off, 1 gentle, 2 full
    @Published var edge: Float = 0.65              // light around windows, bar and menus
    static let liquids = ["Off", "Gentle", "Full"]; var much: Float { [0, 0.5, 1][min(max(liquid, 0), 2)] }
    var dockYaw: Float = 0, dockPitch: Float = -0.44, dockDist: Float = 1.7       // where the bottom bar was put
    var news = 0                                   // the last version whose new moves were announced
    @Published var glide = 1                       // how the cursor follows the hand: 0 quick, 1 balanced, 2 smooth
    @Published var sharp = true                    // short exposures, so a moving hand does not smear
    @Published var sounds = false                  // rain and thunder, silent until switched on
    @Published var wide = false                    // camera for hands: false main, true ultra-wide
    static let hands = ["Shadow", "Glass", "Outline", "Bones", "White"], rooms = ["Cinema", "Night loft", "Zen void", "Station", "Rainy cabin", "Void", "Bedroom", "Storm bed", "Cabin v2", "Rainforest", "Beach", "Antarctica", "Rainy lake"], order = [9, 10, 11, 12, 7, 8, 6, 5, 4, 0, 1, 3, 2]
    /// Rooms with lightning. The new ones only have a far flash now and then, at night.
    static func stormy(_ env: Int, _ day: Bool) -> Bool { env == 7 || !day && (env == 9 || env == 10) }
    static let glides = ["Quick", "Balanced", "Smooth"], brisk: [Float] = [1.4, 1, 0.6]
    static let icons = [Ico.film, Ico.cityM, Ico.hill, Ico.planetM, Ico.cabinM, Ico.moon, Ico.bed, Ico.bolt, Ico.fire, Ico.leaf, Ico.wave, Ico.flake, Ico.drop]
    private init() {
        func f(_ k: String, _ v: Float) -> Float { d.object(forKey: k) == nil ? v : d.float(forKey: k) }
        func b(_ k: String, _ v: Bool) -> Bool { d.object(forKey: k) == nil ? v : d.bool(forKey: k) }
        env = Int(f("env2", 8)); if env < 0 || env >= Cfg.rooms.count { env = 8 }; mode = Int(f("mode", 0)); hand = Int(f("hand", 0)); ipd = f("ipd", 60); lens = f("lens", 42); curve = f("curve", 1); lift = f("lift", -3.3)
        pinch = f("pinch", 1); dim = f("dim", 0.6); lookWait = f("lookWait2", 1); fist = b("fist", true); fingerScroll = b("fingerScroll", true); pace = f("pace", 1); news = Int(f("news", 0)); fx = f("fx", 0.6); warm = f("warm", 0); bright = f("bright", 1); lying = b("lying", false); pull = min(max(Int(f("pull", 1)), 0), 2)
        liquid = Int(f("liquid", 2)); edge = f("edge", 0.65); dockYaw = f("dockYaw", 0); dockPitch = f("dockPitch", -0.44); dockDist = f("dockDist", 1.7)
        light = b("light", false); lookType = b("lookType", true); twoHands = b("twoHands", true); dwell = b("dwell", false); wide = b("wide", false); poke = b("poke", true); rests = b("rests", false); seeWide = b("seeWide", true); walk = b("walk", true); sounds = b("sounds", false); sharp = b("sharp", true); glide = Int(f("glide", 1)); HandTrack.names = f("names", 0.4)
    }
    func save() {
        var numbers: [(String, Float)] = []
        numbers += [("env2", Float(env)), ("mode", Float(mode)), ("glide", Float(glide)), ("hand", Float(hand)), ("ipd", ipd), ("lens", lens)] as [(String, Float)]
        numbers += [("curve", curve), ("lift", lift), ("pinch", pinch), ("dim", dim), ("lookWait2", lookWait), ("pace", pace)] as [(String, Float)]
        numbers += [("news", Float(news)), ("fx", fx), ("warm", warm), ("bright", bright), ("pull", Float(pull)), ("liquid", Float(liquid))] as [(String, Float)]
        numbers += [("edge", edge), ("dockYaw", dockYaw), ("dockPitch", dockPitch), ("dockDist", dockDist), ("names", HandTrack.names)] as [(String, Float)]
        for (k, v) in numbers { d.set(v, forKey: k) }
        let switches: [(String, Bool)] = [("light", light), ("lookType", lookType), ("twoHands", twoHands), ("dwell", dwell), ("wide", wide), ("poke", poke), ("rests", rests), ("seeWide", seeWide), ("walk", walk), ("fist", fist), ("lying", lying), ("fingerScroll", fingerScroll), ("sounds", sounds), ("sharp", sharp)]
        for (k, v) in switches { d.set(v, forKey: k) }
    }
    func standardLens() { ipd = 60; lens = 42; curve = 1; lift = -3.3; save() }

    /// Real pixels per millimetre of this phone's screen, so both eye pictures come out the right size.
    static var pxPerMm: Float {
        let s = UIScreen.main.nativeBounds.size, ppi: Float
        switch (Int(min(s.width, s.height)), Int(max(s.width, s.height))) {
        case (1080, 2340): ppi = 476
        case (828, 1792), (750, 1334), (640, 1136): ppi = 326
        case (1125, 2436), (1242, 2688): ppi = 458
        case (1080, 1920): ppi = 401
        default: ppi = 460
        }
        return ppi / 25.4
    }
}

/// Websites the user pinned. They show up in Apps, and the two newest also in the palm menu.
enum Pins {
    struct Pin { let name: String, url: String, desktop: Bool }
    static func all() -> [Pin] { (UserDefaults.standard.array(forKey: "pins") as? [[String: Any]] ?? []).compactMap { o in guard let n = o["name"] as? String, let u = o["url"] as? String else { return nil }; return Pin(name: n, url: u, desktop: o["desktop"] as? Bool ?? false) } }
    private static func keep(_ l: [Pin]) { UserDefaults.standard.set(l.map { ["name": $0.name, "url": $0.url, "desktop": $0.desktop] as [String: Any] }, forKey: "pins") }
    static func site(_ url: String) -> String? { guard url.hasPrefix("http"), var h = URL(string: url)?.host, !h.isEmpty else { return nil }; for p in ["www.", "m."] where h.hasPrefix(p) { h.removeFirst(p.count) }; return h }
    static func has(_ url: String) -> Bool { let n = site(url); return all().contains { $0.name == n } }
    /// Pins or unpins the site of this address. Returns what to tell the user.
    static func flip(_ url: String, _ desktop: Bool) -> String {
        guard let n = site(url) else { return "Open a website first" }; let l = all()
        if l.contains(where: { $0.name == n }) { keep(l.filter { $0.name != n }); return "\(n) removed from your menus" }
        if l.count >= 4 { return "Four pinned sites is the limit. Unpin one first." }
        keep(l + [Pin(name: n, url: url, desktop: desktop)]); return "\(n) is now in Apps and in the palm menu"
    }
}
