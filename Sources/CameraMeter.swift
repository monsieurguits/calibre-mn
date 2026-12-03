import AVFoundation
import Combine
import simd

/// Pilote la caméra arrière comme un « posemètre » d'écran :
/// balance des blancs verrouillée sur 6500 K, exposition verrouillée,
/// mise au point à l'infini pour flouter les sous-pixels.
final class CameraMeter: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()

    @Published var live: Reading?
    @Published var status = "Préparation de la caméra…"
    @Published var exposureLocked = false
    @Published var raw: SIMD3<Double>?          // valeurs caméra linéaires, avant correction
    @Published private(set) var isCalibrated = false

    private var device: AVCaptureDevice?
    private let queue = DispatchQueue(label: "calibre.video")
    private var smoothed: SIMD3<Double>?
    private var exposureFactor: Double = 0
    private var configured = false
    private var matrix: simd_double3x3?
    private var sampling = false
    private var acc = SIMD3<Double>(repeating: 0)
    private var accN = 0
    private var accClip = false

    /// Mesure propre : attend que l'image se stabilise, puis moyenne les images brutes pendant 1 s.
    func sample(completion: @escaping (SIMD3<Double>?, Bool) -> Void) {
        queue.asyncAfter(deadline: .now() + 0.8) {
            self.acc = SIMD3(repeating: 0)
            self.accN = 0
            self.accClip = false
            self.sampling = true
            self.queue.asyncAfter(deadline: .now() + 1.0) {
                self.sampling = false
                let r: SIMD3<Double>? = self.accN > 0 ? self.acc / Double(self.accN) : nil
                let c = self.accClip
                DispatchQueue.main.async { completion(r, c) }
            }
        }
    }

    override init() {
        super.init()
        if let a = UserDefaults.standard.array(forKey: "calMatrix") as? [Double], a.count == 9 {
            matrix = simd_double3x3(columns: (SIMD3(a[0], a[1], a[2]),
                                              SIMD3(a[3], a[4], a[5]),
                                              SIMD3(a[6], a[7], a[8])))
            isCalibrated = true
        }
    }

    /// Enregistre (ou supprime) la correction de la caméra. La luminosité de référence
    /// change d'unité, elle est donc remise à zéro.
    func setCalibration(_ m: simd_double3x3?) {
        queue.async { self.matrix = m }
        let d = UserDefaults.standard
        if let m {
            let cols = [m.columns.0, m.columns.1, m.columns.2]
            d.set(cols.flatMap { [$0.x, $0.y, $0.z] }, forKey: "calMatrix")
        } else {
            d.removeObject(forKey: "calMatrix")
        }
        d.set(0.0, forKey: "refLum")
        isCalibrated = m != nil
    }

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configure()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                if ok { self.configure() } else { self.setStatus("Accès à la caméra refusé.") }
            }
        default:
            setStatus("Autorisez la caméra dans Réglages › Confidentialité et sécurité › Caméra.")
        }
    }

    private func setStatus(_ s: String) {
        DispatchQueue.main.async { self.status = s }
    }

    private func configure() {
        queue.async {
            guard !self.configured else { return }
            guard let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let input = try? AVCaptureDeviceInput(device: dev) else {
                self.setStatus("Caméra indisponible.")
                return
            }
            self.session.beginConfiguration()
            self.session.sessionPreset = .hd1280x720
            self.session.automaticallyConfiguresCaptureDeviceForWideColor = false
            if self.session.canAddInput(input) { self.session.addInput(input) }
            let out = AVCaptureVideoDataOutput()
            out.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            out.alwaysDiscardsLateVideoFrames = true
            out.setSampleBufferDelegate(self, queue: self.queue)
            if self.session.canAddOutput(out) { self.session.addOutput(out) }
            self.session.commitConfiguration()
            self.device = dev
            self.configured = true

            do {
                try dev.lockForConfiguration()
                if dev.activeFormat.supportedColorSpaces.contains(.sRGB) {
                    dev.activeColorSpace = .sRGB
                }
                // Courbe de tons identique sur toute l'image, sans HDR vidéo.
                if dev.activeFormat.isGlobalToneMappingSupported {
                    dev.isGlobalToneMappingEnabled = true
                }
                if dev.activeFormat.isVideoHDRSupported {
                    dev.automaticallyAdjustsVideoHDREnabled = false
                    dev.isVideoHDREnabled = false
                }
                if dev.isLockingFocusWithCustomLensPositionSupported {
                    dev.setFocusModeLocked(lensPosition: 1.0, completionHandler: nil)
                }
                dev.unlockForConfiguration()
            } catch {}

            self.session.startRunning()
            self.lockWhiteBalanceD65()
            self.setStatus("Visez le patch blanc, puis verrouillez l'exposition.")
        }
    }

    /// Gains qui rendent neutre un illuminant D65 : un écran à 6500 K donnera R = V = B.
    private func lockWhiteBalanceD65() {
        guard let dev = device, dev.isWhiteBalanceModeSupported(.locked) else { return }
        do {
            try dev.lockForConfiguration()
            var g = dev.deviceWhiteBalanceGains(
                for: AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: 6500, tint: 0))
            let m = dev.maxWhiteBalanceGain
            g.redGain = min(max(g.redGain, 1), m)
            g.greenGain = min(max(g.greenGain, 1), m)
            g.blueGain = min(max(g.blueGain, 1), m)
            dev.setWhiteBalanceModeLocked(with: g, completionHandler: nil)
            dev.unlockForConfiguration()
        } catch {}
    }

    /// Laisse l'auto-exposition se caler un stop en dessous (pour éviter l'écrêtage), puis verrouille.
    func lockExposure() {
        queue.async {
            guard let dev = self.device else { return }
            do {
                try dev.lockForConfiguration()
                dev.exposureMode = .continuousAutoExposure
                dev.setExposureTargetBias(max(dev.minExposureTargetBias, -1.0), completionHandler: nil)
                dev.unlockForConfiguration()
            } catch { return }
            DispatchQueue.main.async {
                self.exposureLocked = false
                self.status = "Réglage de l'exposition…"
            }
            self.queue.asyncAfter(deadline: .now() + 1.5) {
                do {
                    try dev.lockForConfiguration()
                    dev.exposureMode = .locked
                    dev.unlockForConfiguration()
                } catch { return }
                self.exposureFactor = CMTimeGetSeconds(dev.exposureDuration) * Double(dev.iso)
                self.smoothed = nil
                DispatchQueue.main.async {
                    self.exposureLocked = true
                    self.status = "Exposition verrouillée. Ne bougez plus la luminosité de la pièce."
                }
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return }

        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        let bpr = CVPixelBufferGetBytesPerRow(pb)
        let p = base.assumingMemoryBound(to: UInt8.self)
        let lut = ColorMath.lut

        // Zone centrale (20 % × 20 %), un pixel sur quatre.
        var r = 0.0, g = 0.0, b = 0.0, n = 0.0, clip = 0.0
        for yy in stride(from: h * 2 / 5, to: h * 3 / 5, by: 4) {
            let row = p + yy * bpr
            for xx in stride(from: w * 2 / 5, to: w * 3 / 5, by: 4) {
                let px = row + xx * 4
                let B = Int(px[0]), G = Int(px[1]), R = Int(px[2])
                if R >= 250 || G >= 250 || B >= 250 { clip += 1 }
                r += lut[R]; g += lut[G]; b += lut[B]; n += 1
            }
        }
        guard n > 0 else { return }

        let cur = SIMD3(r / n, g / n, b / n)
        if sampling {
            acc += cur
            accN += 1
            if clip / n > 0.02 { accClip = true }
        }
        let s = smoothed.map { $0 * 0.85 + cur * 0.15 } ?? cur
        smoothed = s
        let reading = ColorMath.reading(linear: s, matrix: matrix, exposureFactor: exposureFactor, clipped: clip / n > 0.02)
        DispatchQueue.main.async {
            self.live = reading
            self.raw = s
        }
    }
}
