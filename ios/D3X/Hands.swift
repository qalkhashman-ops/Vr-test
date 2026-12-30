import AVFoundation
import MediaPipeTasksVision
import QuartzCore

/// Camera in, hands out. Pictures are read one at a time on their own thread; newer ones replace each other meanwhile, so the next one read is always fresh.
final class Hands: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    struct Seen { let x: [Float], y: [Float], w: [V3], label: Int, tips: Bool, whole: Bool, edge: Float }
    private let session = AVCaptureSession(), queue = DispatchQueue(label: "hands", qos: .userInteractive)
    private var solo: HandLandmarker?, duo: HandLandmarker?, both = false, alone = 0, lastMs = 0
    // Searching for the second hand takes as long as several readings. It happens on the side, so the hand in use never has to wait for it.
    private let scout = DispatchQueue(label: "scout", qos: .userInitiated); private var scouting = false, scoutAt = 0.0, duoMs = 0
    /// The hand in use is not busy: a second hand is usually raised while the first one rests.
    var calm = true
    private(set) var tanX: Float = 1.2, tanY: Float = 0.9
    private(set) var eyeToCamera = V3(-0.060, 0.022, -0.055)
    /// Changes to the lens chosen in the settings.
    func relens() { queue.async { [self] in session.stopRunning(); closeRoom(); for i in session.inputs { session.removeInput(i) }; for o in session.outputs { session.removeOutput(o) }; both = false; camera() } }
    var found: (([Seen], Double, Double) -> Void)?, failed: ((String) -> Void)?
    var wantBoth = false, two = true, keep = false
    var latest: (px: CVPixelBuffer, taken: Double)?       // the camera's picture and when it was taken, while the real room is shown
    private(set) var rate = 0, delay = 0, work = 0, onGpu = false
    private var readAt = 0.0, handAt = 0.0
    private var frames = 0, delays = 0.0, works = 0.0, since = 0.0
    let grace = 0.45

    func start() {
        queue.async { [self] in
            guard let model = Bundle.main.path(forResource: "hand_landmarker", ofType: "task") else { say("The hand model is missing"); return }
            func make(_ n: Int, _ gpu: Bool) -> HandLandmarker? {
                let o = HandLandmarkerOptions(); o.baseOptions.modelAssetPath = model; o.baseOptions.delegate = gpu ? .GPU : .CPU
                o.runningMode = .video; o.numHands = n; o.minHandDetectionConfidence = 0.30; o.minHandPresenceConfidence = 0.35; o.minTrackingConfidence = 0.30
                return try? HandLandmarker(options: o)
            }
            solo = make(1, true); onGpu = solo != nil; if solo == nil { solo = make(1, false) }
            if two { duo = make(2, onGpu) }
            if solo == nil { say("Hand tracking did not start") }
            camera()
        }
    }
    func stop() { queue.async { [self] in session.stopRunning(); closeRoom(); solo = nil; duo = nil } }
    private func say(_ s: String) { DispatchQueue.main.async { self.failed?(s) } }
    /// Set while the room tracker has the camera. The newest look of it is for the main thread.
    private var room: RoomEye?, cannotWalk = false; var shot: Shot?
    private func closeRoom() { if let r = room { r.stop(); room = nil; DispatchQueue.main.async { self.shot = nil } } }
    private func startRoom() -> Bool {
        guard Cfg.it.mode == 2, Cfg.it.walk, !cannotWalk else { return false }
        if !RoomEye.works { cannotWalk = true; say("This iPhone cannot track the room, so the windows follow you when you walk."); return false }
        let r = RoomEye(queue, eyeToCamera); room = r
        r.shot = { [weak self] s in DispatchQueue.main.async { self?.shot = s } }
        r.seen = { [weak self, weak r] px, taken, tx, ty in guard let self = self, r != nil, self.room === r else { return }; self.tanX = tx; self.tanY = ty; self.read(px, taken, CACurrentMediaTime()) }
        r.failed = { [weak self] why in guard let self = self else { return }; self.cannotWalk = true; self.say("The room tracker stopped: \(why). Windows follow you when you walk."); self.relens() }
        r.start(); return true
    }
    private func camera() {
        if startRoom() { return }
        let real = Cfg.it.mode == 2, kinds: [AVCaptureDevice.DeviceType] = (real ? Cfg.it.seeWide : Cfg.it.wide) ? [.builtInUltraWideCamera, .builtInWideAngleCamera] : [.builtInWideAngleCamera, .builtInUltraWideCamera]
        guard let dev = kinds.lazy.compactMap({ AVCaptureDevice.default($0, for: .video, position: .back) }).first, let input = try? AVCaptureDeviceInput(device: dev) else { say("No camera found. Look at things and tap the screen to click."); return }
        session.beginConfiguration(); session.sessionPreset = .inputPriority
        if session.canAddInput(input) { session.addInput(input) }
        // the whole height of the sensor, medium size, as many pictures a second as it can up to 60
        func fps(_ f: AVCaptureDevice.Format) -> Double { min(60, f.videoSupportedFrameRateRanges.map { $0.maxFrameRate }.max() ?? 30) }
        let all = dev.formats.filter { let d = CMVideoFormatDescriptionGetDimensions($0.formatDescription); return d.width * 3 == d.height * 4 && d.width >= 640 && d.width <= 2100 && CMFormatDescriptionGetMediaSubType($0.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange }
        let best = all.max { a, b in
            let fa = fps(a), fb = fps(b); if fa != fb { return fa < fb }
            let wa = abs(Int(CMVideoFormatDescriptionGetDimensions(a.formatDescription).width) - (real ? 1440 : 1100)), wb = abs(Int(CMVideoFormatDescriptionGetDimensions(b.formatDescription).width) - (real ? 1440 : 1100)); return wa > wb
        }
        if let f = best, (try? dev.lockForConfiguration()) != nil {
            dev.activeFormat = f; let t = CMTime(value: 1, timescale: CMTimeScale(fps(f))); dev.activeVideoMinFrameDuration = t; dev.activeVideoMaxFrameDuration = t
            // short exposures: indoors cameras like to keep the shutter open for long, and a moving hand becomes a smear
            if Cfg.it.sharp && !real { let least = f.minExposureDuration, most = f.maxExposureDuration, want = CMTime(value: 1, timescale: 120); dev.activeMaxExposureDuration = CMTimeMaximum(least, CMTimeMinimum(most, want)) }
            if dev.isGeometricDistortionCorrectionSupported { dev.isGeometricDistortionCorrectionEnabled = true }
            // hands are at arm's length, so do not let the focus hunt far away
            if dev.isAutoFocusRangeRestrictionSupported && !real { dev.autoFocusRangeRestriction = .near }; if dev.isFocusModeSupported(.continuousAutoFocus) { dev.focusMode = .continuousAutoFocus }
            dev.unlockForConfiguration()
        } else { session.sessionPreset = .vga640x480 }
        let out = AVCaptureVideoDataOutput(); out.alwaysDiscardsLateVideoFrames = true; out.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]; out.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(out) { session.addOutput(out) }
        if let c = out.connection(with: .video) { if c.isVideoOrientationSupported { c.videoOrientation = .landscapeRight }; if c.isVideoStabilizationSupported { c.preferredVideoStabilizationMode = .off } }
        session.commitConfiguration()
        let f = dev.activeFormat, wide = dev.isGeometricDistortionCorrectionEnabled ? f.geometricDistortionCorrectedVideoFieldOfView : f.videoFieldOfView
        tanX = tan((wide > 10 ? wide : 65) * .pi / 360).clamped(0.2, 2)
        session.startRunning()
    }
    private var lookout = Lookout()
    /// Copies a part of the picture into one of its own.
    private func piece(_ px: CVPixelBuffer, _ ox: Float, _ oy: Float, _ os: Float) -> CVPixelBuffer? {
        let w = CVPixelBufferGetWidth(px), h = CVPixelBufferGetHeight(px), cw = Int(Float(w) * os) & ~1, ch = Int(Float(h) * os) & ~1, x = min(Int(Float(w) * ox), w - cw), y = min(Int(Float(h) * oy), h - ch); var out: CVPixelBuffer?
        CVPixelBufferCreate(nil, cw, ch, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &out); guard let q = out else { return nil }
        CVPixelBufferLockBaseAddress(px, .readOnly); CVPixelBufferLockBaseAddress(q, []); defer { CVPixelBufferUnlockBaseAddress(q, []); CVPixelBufferUnlockBaseAddress(px, .readOnly) }
        guard let a = CVPixelBufferGetBaseAddress(px), let b = CVPixelBufferGetBaseAddress(q) else { return nil }; let ra = CVPixelBufferGetBytesPerRow(px), rb = CVPixelBufferGetBytesPerRow(q)
        for i in 0..<ch { memcpy(b + i * rb, a + (y + i) * ra + x * 4, cw * 4) }; return q
    }
    func captureOutput(_ o: AVCaptureOutput, didOutput s: CMSampleBuffer, from c: AVCaptureConnection) {
        guard let px = CMSampleBufferGetImageBuffer(s) else { return }
        let w = CVPixelBufferGetWidth(px), h = CVPixelBufferGetHeight(px); tanY = tanX * (h < w ? Float(h) / Float(w) : 0.75)
        let from = CACurrentMediaTime(); var taken = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(s)); if !(from - taken > 0 && from - taken < 0.4) { taken = from - 0.04 }
        read(px, taken, from)
    }
    private func read(_ px: CVPixelBuffer, _ taken: Double, _ from: Double) {
        if keep { let shot = (px: px, taken: taken); DispatchQueue.main.async { self.latest = shot } }
        guard let one = solo else { return }
        // about 30 readings a second are plenty, the drawing smooths between them. With no hand in sight half of that will find one.
        if from - readAt < (from - handAt > 1.5 ? 0.060 : 0.026) { return }; readAt = from;
        let ox = lookout.x, oy = lookout.y, os = lookout.s, full = lookout.whole
        guard let pic = try? MPImage(pixelBuffer: full ? px : piece(px, ox, oy, os) ?? px) else { return }
        let ms = max(Int(taken * 1000), lastMs + 1); lastMs = ms
        var r: HandLandmarkerResult?
        if let d = duo, both, !scouting, full {
            duoMs = max(ms, duoMs + 1); r = try? d.detect(videoFrame: pic, timestampInMilliseconds: duoMs)
            // Back to the quick reader for one hand, but only once that one really has the hand. Letting go first would lose it.
            let n = r?.landmarks.count ?? 0
            if n >= 2 { alone = 0 } else { alone += 1
                if n == 0 { if alone > 3 { both = false; alone = 0; scoutAt = from } }
                else if alone > (wantBoth ? 12 : 5) { if let q = try? one.detect(videoFrame: pic, timestampInMilliseconds: ms), !q.landmarks.isEmpty { r = q; both = false; alone = 0; scoutAt = from } else { alone -= 3 } } }
        } else {
            r = try? one.detect(videoFrame: pic, timestampInMilliseconds: ms)
            if let d = duo, full, r?.landmarks.count == 1, !scouting, from - scoutAt > (wantBoth ? 0.35 : calm ? 1.2 : 4) {
                scouting = true; scoutAt = from; duoMs = max(ms, duoMs + 1); let at = duoMs
                scout.async { [self] in let n = (try? MPImage(pixelBuffer: px)).flatMap { try? d.detect(videoFrame: $0, timestampInMilliseconds: at) }?.landmarks.count ?? 0; queue.async { self.scouting = false; if n == 2 { self.both = true; self.alone = 0 } } }
            }
        }
        let now = CACurrentMediaTime(); frames += 1; delays += now - taken; works += now - from
        if now - since > 1 { rate = Int((Double(frames) / (now - since)).rounded()); delay = Int(delays / Double(frames) * 1000); work = Int(works / Double(frames) * 1000); frames = 0; delays = 0; works = 0; since = now }
        guard let g = r, let h = g.landmarks.first, h.count == 21 else { if !both { lookout.nothing() }; return }
        handAt = now; let palm = [0, 5, 9, 13, 17]; lookout.found(ox + os * palm.reduce(Float(0)) { $0 + h[$1].x } / 5, oy + os * palm.reduce(Float(0)) { $0 + h[$1].y } / 5)
        var list: [Seen] = []; let tx = tanX, ty = tanY
        for (n, lm) in g.landmarks.prefix(2).enumerated() where lm.count == 21 && n < g.worldLandmarks.count {
            // Points outside the picture are guesses. A hand that is mostly outside is left where it was last seen well, instead of twisting.
            let px = lm.map { ox + $0.x * os }, py = lm.map { oy + $0.y * os }      // as shares of the whole picture
            let room = zip(px, py).map { min(min($0, 1 - $0), min($1, 1 - $1)) }; if room.filter({ $0 < 0 }).count >= 9 { continue }
            let name = n < g.handedness.count ? g.handedness[n].first?.categoryName : nil
            let x = px.map { ($0 - 0.5) * 2 * tx }, y = py.map { (0.5 - $0) * 2 * ty }
            list.append(Seen(x: x, y: y, w: g.worldLandmarks[n].map { V3($0.x, -$0.y, $0.z) }, label: name == "Left" ? -1 : name == "Right" ? 1 : 0, tips: room[4] > -0.01 && room[8] > -0.01, whole: (room.min() ?? 0) > 0.01, edge: ((0.05 - (room.min() ?? 1)) / 0.10).clamped(0, 1)))
        }
        DispatchQueue.main.async { self.found?(list, taken, now) }
    }
}
