import ARKit
import Accelerate

/// Knows where the head is in the real room, not only where it looks, so windows can stay where they are while you walk. Apple's room tracker (ARKit) does the measuring.
/// It needs the main camera for itself, so the picture of the room and the pictures for the hands come from it as well.
final class RoomEye: NSObject, ARSessionDelegate {
    static var works: Bool { ARWorldTrackingConfiguration.isSupported }
    private let session = ARSession(), lens: V3
    /// A picture in ordinary colours, when it was taken, and how wide it sees.
    var seen: ((CVPixelBuffer, Double, Float, Float) -> Void)?
    var shot: ((Shot) -> Void)?, failed: ((String) -> Void)?
    init(_ queue: DispatchQueue, _ lens: V3) { self.lens = lens; super.init(); session.delegate = self; session.delegateQueue = queue }
    func start() {
        let c = ARWorldTrackingConfiguration(); c.worldAlignment = .gravity; c.isAutoFocusEnabled = true; c.planeDetection = []; c.environmentTexturing = .none; c.isLightEstimationEnabled = false
        // the tallest picture there is: it shows the table as well. Sharp enough, and 30 a second are plenty
        func worth(_ f: ARConfiguration.VideoFormat) -> Double { let w = Double(f.imageResolution.width), h = Double(f.imageResolution.height); return (h / w > 0.7 ? 4 : 0) - abs(w - 1600) / 1600 - (f.framesPerSecond > 30 ? 0.3 : 0) }
        if let f = ARWorldTrackingConfiguration.supportedVideoFormats.max(by: { worth($0) < worth($1) }) { c.videoFormat = f }
        session.run(c, options: [.resetTracking, .removeExistingAnchors])
    }
    func stop() { session.pause(); session.delegate = nil }
    func session(_ s: ARSession, didFailWithError e: Error) { failed?(e.localizedDescription) }
    func session(_ s: ARSession, didUpdate f: ARFrame) {
        let c = f.camera, m = c.transform, i = c.intrinsics, size = c.imageResolution
        let turn = M3(x: V3(m.columns.0.x, m.columns.1.x, m.columns.2.x), y: V3(m.columns.0.y, m.columns.1.y, m.columns.2.y), z: V3(m.columns.0.z, m.columns.1.z, m.columns.2.z))
        var ok = false; switch c.trackingState { case .normal: ok = true; case .limited(let why): if case .excessiveMotion = why { ok = true }; default: break }
        // the lens sits beside and in front of the eyes: without this, turning the head would look like a step
        shot?(Shot(ok: ok, turn: turn, at: V3(m.columns.3.x, m.columns.3.y, m.columns.3.z) - turn.rot(lens), taken: f.timestamp))
        if let p = plain(f.capturedImage) { seen?(p, f.timestamp, Float(size.width) / 2 / i.columns.0.x, Float(size.height) / 2 / i.columns.1.y) }
    }
    private var info = vImage_YpCbCrToARGB(), ready = false, pool: CVPixelBufferPool?, pooled = 0
    /// The tracker's picture in brightness and colour, as an ordinary one.
    private func plain(_ px: CVPixelBuffer) -> CVPixelBuffer? {
        if !ready {
            var r = vImage_YpCbCrPixelRange(Yp_bias: 0, CbCr_bias: 128, YpRangeMax: 255, CbCrRangeMax: 255, YpMax: 255, YpMin: 1, CbCrMax: 255, CbCrMin: 0)
            ready = vImageConvert_YpCbCrToARGB_GenerateConversion(kvImage_YpCbCrToARGBMatrix_ITU_R_601_4!, &r, &info, kvImage420Yp8_CbCr8, kvImageARGB8888, vImage_Flags(kvImageNoFlags)) == kvImageNoError
            if !ready { return nil }
        }
        let w = CVPixelBufferGetWidth(px), h = CVPixelBufferGetHeight(px)
        if pool == nil || pooled != w * 10000 + h {
            pooled = w * 10000 + h; pool = nil
            let a: [CFString: Any] = [kCVPixelBufferPixelFormatTypeKey: Int(kCVPixelFormatType_32BGRA), kCVPixelBufferWidthKey: w, kCVPixelBufferHeightKey: h, kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()]
            CVPixelBufferPoolCreate(nil, nil, a as CFDictionary, &pool)
        }
        var made: CVPixelBuffer?; if let p = pool { CVPixelBufferPoolCreatePixelBuffer(nil, p, &made) }
        guard let out = made, CVPixelBufferGetPlaneCount(px) == 2 else { return nil }
        CVPixelBufferLockBaseAddress(px, .readOnly); CVPixelBufferLockBaseAddress(out, [])
        defer { CVPixelBufferUnlockBaseAddress(out, []); CVPixelBufferUnlockBaseAddress(px, .readOnly) }
        func plane(_ n: Int) -> vImage_Buffer { vImage_Buffer(data: CVPixelBufferGetBaseAddressOfPlane(px, n), height: vImagePixelCount(CVPixelBufferGetHeightOfPlane(px, n)), width: vImagePixelCount(CVPixelBufferGetWidthOfPlane(px, n)), rowBytes: CVPixelBufferGetBytesPerRowOfPlane(px, n)) }
        var y = plane(0), c = plane(1), d = vImage_Buffer(data: CVPixelBufferGetBaseAddress(out), height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: CVPixelBufferGetBytesPerRow(out))
        let order: [UInt8] = [3, 2, 1, 0]
        return vImageConvert_420Yp8_CbCr8ToARGB8888(&y, &c, &d, &info, order, 255, vImage_Flags(kvImageNoFlags)) == kvImageNoError ? out : nil
    }
}
