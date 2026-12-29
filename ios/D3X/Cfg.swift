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
    @Published var start: Float = 0.185
    @Published var dim: Float = 0.6
    @Published var lookWait: Float = 2.5
    @Published var light = false
    @Published var lookType = true
    @Published var twoHands = true
    @Published var dwell = false
    @Published var poke = true                     // press by resting the pointer finger on a button
    @Published var sounds = false                  // rain and thunder, silent until switched on
    @Published var wide = false                    // camera for hands: false main, true ultra-wide
    static let hands = ["Shadow", "Glass", "Outline", "Bones", "White"], rooms = ["Cinema", "Night loft", "Zen void", "Station", "Rainy cabin", "Void", "Bedroom", "Storm bed", "Cabin v2"], order = [8, 6, 7, 5, 4, 0, 1, 3, 2]
    static let icons = [Ico.film, Ico.cityM, Ico.hill, Ico.planetM, Ico.cabinM, Ico.moon, Ico.bed, Ico.bolt, Ico.fire]
    private init() {
        func f(_ k: String, _ v: Float) -> Float { d.object(forKey: k) == nil ? v : d.float(forKey: k) }
        func b(_ k: String, _ v: Bool) -> Bool { d.object(forKey: k) == nil ? v : d.bool(forKey: k) }
        env = Int(f("env2", 8)); if env < 0 || env > 8 { env = 8 }; mode = Int(f("mode", 0)); hand = Int(f("hand", 0)); ipd = f("ipd", 60); lens = f("lens", 42); curve = f("curve", 1); lift = f("lift", -3.3)
        pinch = f("pinch", 1); start = f("start", 0.185); dim = f("dim", 0.6); lookWait = f("lookWait", 2.5)
        light = b("light", false); lookType = b("lookType", true); twoHands = b("twoHands", true); dwell = b("dwell", false); wide = b("wide", false); poke = b("poke", true); sounds = b("sounds", false); HandTrack.names = f("names", 0.4)
    }
    func save() {
        for (k, v) in [("env2", Float(env)), ("mode", Float(mode)), ("hand", Float(hand)), ("ipd", ipd), ("lens", lens), ("curve", curve), ("lift", lift), ("pinch", pinch), ("start", start), ("dim", dim), ("lookWait", lookWait), ("names", HandTrack.names)] { d.set(v, forKey: k) }
        for (k, v) in [("light", light), ("lookType", lookType), ("twoHands", twoHands), ("dwell", dwell), ("wide", wide), ("poke", poke), ("sounds", sounds)] { d.set(v, forKey: k) }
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
