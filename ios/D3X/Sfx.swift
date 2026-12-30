import AVFoundation

/// The small sounds of the interface: soft, short and low, each from the side where it happens. The same sounds as in the Android app.
final class Sfx {
    enum Kind: Int, CaseIterable { case open, close, grab, drop, click, key, hover, tick, aim, hide, ring, no }
    private var bank: [Kind: [AVAudioPlayer]] = [:], turn: [Kind: Int] = [:], air: AVAudioPlayer?, blowing = false
    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var b: [Kind: [AVAudioPlayer]] = [:]
            for k in Kind.allCases { if let u = Bundle.main.url(forResource: "sfx_\(k.rawValue)", withExtension: "wav") { b[k] = (0..<2).compactMap { _ in let p = try? AVAudioPlayer(contentsOf: u); p?.prepareToPlay(); return p } } }
            let a = Bundle.main.url(forResource: "sfx_air", withExtension: "wav").flatMap { try? AVAudioPlayer(contentsOf: $0) }; a?.numberOfLoops = -1; a?.volume = 0; a?.prepareToPlay()
            DispatchQueue.main.async { self?.bank = b; self?.air = a }
        }
    }
    func play(_ k: Kind, _ loud: Float = 1, _ pan: Float = 0) {
        let v = Cfg.it.fx * loud; guard v > 0.005, let l = bank[k], !l.isEmpty else { return }
        let n = (turn[k] ?? 0) % l.count; turn[k] = n + 1; let p = l[n]; p.volume = v; p.pan = pan.clamped(-1, 1) * 0.6; p.currentTime = 0; p.play()
    }
    /// Air moving past a window that is being carried. strength 0..1 follows its speed.
    func wind(_ strength: Float, _ pan: Float) {
        guard let a = air else { return }; let v = Cfg.it.fx * strength.clamped(0, 1)
        if v > 0.004 { if !blowing { blowing = true; a.play() }; a.volume = v; a.pan = pan.clamped(-1, 1) * 0.6 } else if blowing { blowing = false; a.volume = 0; a.pause() }
    }
    func stop() { wind(0, 0) }
}
