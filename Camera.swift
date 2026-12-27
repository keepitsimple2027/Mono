import AVFoundation
import Combine
import CoreImage
import Photos
import UIKit

final class Camera: NSObject, ObservableObject,
    AVCaptureVideoDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate {

    @Published var preview: UIImage?
    @Published var message = ""
    @Published var busy = false
    @Published var doubleOn = false { didSet { if !doubleOn { queue.async { self.first = nil; self.ghost = nil; self.publishFirst() } } } }
    @Published var hasFirst = false
    @Published var look = Look() { didSet { let l = look; queue.async { self.current = l } } }

    @Published var manual = false { didSet { applyExposure() } }
    @Published var iso: Float = 100 { didSet { applyExposure() } }
    @Published var shutter: Double = -7 { didSet { applyExposure() } }   // log2 seconds
    @Published var bias: Float = 0 { didSet { applyExposure() } }
    @Published var isoRange: ClosedRange<Float> = 50...3200
    @Published var shutterRange: ClosedRange<Double> = -13...0

    private let session = AVCaptureSession()
    private let photo = AVCapturePhotoOutput()
    private let video = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "camera")
    private let context = CIContext()
    private var device: AVCaptureDevice?
    // Used only on `queue`
    private var current = Look()
    private var first: CIImage?     // untouched first frame
    private var ghost: CIImage?     // small copy of `first` for a smooth preview
    private var wantsDouble = false

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { ok in
            guard ok else { self.say("Allow camera access in Settings."); return }
            self.queue.async {
                if self.device == nil { self.configure() }
                if !self.session.isRunning { self.session.startRunning() }
            }
        }
    }

    func stop() { queue.async { self.session.stopRunning() } }

    private func configure() {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        guard let d = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: d),
              session.canAddInput(input), session.canAddOutput(photo), session.canAddOutput(video)
        else { say("Camera unavailable."); return }
        session.addInput(input)
        session.addOutput(photo)
        video.alwaysDiscardsLateVideoFrames = true
        video.setSampleBufferDelegate(self, queue: queue)
        session.addOutput(video)
        for output in [photo, video] as [AVCaptureOutput] {
            if let c = output.connection(with: .video), c.isVideoRotationAngleSupported(90) {
                c.videoRotationAngle = 90
            }
        }
        device = d
        let f = d.activeFormat
        DispatchQueue.main.async {
            self.isoRange = f.minISO...f.maxISO
            self.shutterRange = log2(f.minExposureDuration.seconds)...log2(f.maxExposureDuration.seconds)
            self.applyExposure()
        }
    }

    private func applyExposure() {
        let (manual, iso, shutter, bias) = (self.manual, self.iso, self.shutter, self.bias)
        queue.async {
            guard let d = self.device, (try? d.lockForConfiguration()) != nil else { return }
            defer { d.unlockForConfiguration() }
            let f = d.activeFormat
            if manual {
                let time = CMTime(seconds: pow(2, shutter), preferredTimescale: 1_000_000_000)
                let safe = CMTimeClampToRange(time, range: CMTimeRange(start: f.minExposureDuration, end: f.maxExposureDuration))
                d.setExposureModeCustom(duration: safe, iso: min(max(iso, f.minISO), f.maxISO))
            } else {
                d.exposureMode = .continuousAutoExposure
                d.setExposureTargetBias(min(max(bias, d.minExposureTargetBias), d.maxExposureTargetBias))
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixels = CMSampleBufferGetImageBuffer(buffer) else { return }
        var image = current.apply(to: CIImage(cvPixelBuffer: pixels))
        if let ghost { image = current.combine(current.apply(to: ghost), image) }
        guard let cg = context.createCGImage(image, from: image.extent) else { return }
        let ui = UIImage(cgImage: cg)
        DispatchQueue.main.async { self.preview = ui }
    }

    func shoot() {
        busy = true
        let double = doubleOn
        queue.async {
            guard self.session.isRunning else { self.finish("Camera not ready."); return }
            self.wantsDouble = double
            self.photo.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto shot: AVCapturePhoto, error: Error?) {
        let data = error == nil ? shot.fileDataRepresentation() : nil
        queue.async {
            guard let data, let original = CIImage(data: data, options: [.applyOrientationProperty: true])
            else { self.finish("Capture failed. Try again."); return }
            if self.wantsDouble && self.first == nil {
                self.first = original
                let k = 1440 / original.extent.width
                let small = original.transformed(by: CGAffineTransform(scaleX: k, y: k))
                self.ghost = self.context.createCGImage(small, from: small.extent).map { CIImage(cgImage: $0) }
                self.publishFirst()
                self.save([data], done: "Shot 1 saved. Take shot 2.")
                return
            }
            var result = self.current.apply(to: original)
            if let first = self.first { result = self.current.combine(self.current.apply(to: first), result) }
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let jpeg = self.context.jpegRepresentation(of: result, colorSpace: space)
            else { self.finish("Processing failed."); return }
            self.first = nil
            self.ghost = nil
            self.publishFirst()
            self.save([data, jpeg], done: "Saved.")
        }
    }

    private func save(_ files: [Data], done: String) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                self.finish("Allow Photos access in Settings."); return
            }
            PHPhotoLibrary.shared().performChanges({
                for data in files {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
                }
            }) { ok, _ in self.finish(ok ? done : "Could not save.") }
        }
    }

    private func publishFirst() {
        let has = first != nil
        DispatchQueue.main.async { self.hasFirst = has }
    }
    private func say(_ text: String) { DispatchQueue.main.async { self.message = text } }
    private func finish(_ text: String) {
        DispatchQueue.main.async { self.message = text; self.busy = false }
    }
}
