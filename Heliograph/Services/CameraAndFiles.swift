import AVFoundation
import CryptoKit
import Foundation
import HeliographCore
import ImageIO
import os
import SwiftUI
import UniformTypeIdentifiers
import Vision

// --- decoding QR codes with the system's own decoder ---------------------------------

/// Reads QR text out of camera frames and pictures with Vision. Only QR codes are ever
/// interpreted, and only as text; what the text means is decided later, by the protocol layer.
enum QRDecoder {
    static func decode(pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation = .right) throws -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation).perform([request])
        return texts(request)
    }

    static func decode(cgImage: CGImage) throws -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try VNImageRequestHandler(cgImage: cgImage).perform([request])
        return texts(request)
    }

    private static func texts(_ request: VNDetectBarcodesRequest) -> [String] {
        (request.results ?? []).compactMap { observation in
            guard let payload = observation.payloadStringValue, !payload.isEmpty else { return nil }
            return payload
        }
    }
}

/// A camera that cannot be used. The `code` names a reason the interface translates (`camera.*`).
enum CameraError: Error, Equatable {
    case notAllowed
    case notFound
    case notReadable
    case unavailable
    case failed
}

/**
 * Live camera scanning with the back camera.
 *
 *   let scanner = CameraScanner()
 *   try await scanner.start { texts in ... }
 *   scanner.stop()
 *
 * Frames are read one at a time: each decode finishes before the next starts, so a
 * slow device degrades the frame rate instead of piling up work. The camera is
 * used for nothing else: no audio is ever captured, which is why the app has no
 * microphone description and is never asked for that permission.
 */
final class CameraScanner: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    // Its state is touched only on its two queues and the main actor: the session is configured
    // on the session queue, frames are decoded one at a time on the decode queue. Whether the
    // camera is off is the one piece both queues need, so it sits behind a lock.
    enum Event {
        case started
        case texts([String])
        case ended
    }

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.muzian666.heliograph.camera.session")
    private let decodeQueue = DispatchQueue(label: "com.muzian666.heliograph.camera.decode", qos: .userInitiated)
    private let output = AVCaptureVideoDataOutput()
    private var onEvent: ((Event) -> Void)?
    private var isDecoding = false
    /// Written on the session queue, read on the decode queue.
    private let stopped = OSAllocatedUnfairLock(initialState: true)

    private var isStopped: Bool { stopped.withLock { $0 } }

    static var hasCamera: Bool {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
            || AVCaptureDevice.default(for: .video) != nil
    }

    /// Reports whether this device has a camera at all, before anyone is asked for permission.
    func requireCamera() throws {
        guard AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
            || AVCaptureDevice.default(for: .video) != nil else { throw CameraError.notFound }
    }

    /// Asks for the camera permission if it has not been decided, then runs the session.
    func start(_ onEvent: @escaping (Event) -> Void) async throws {
        self.onEvent = onEvent
        try requireCamera()
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            break
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            guard granted else { throw CameraError.notAllowed }
        case .denied, .restricted:
            throw CameraError.notAllowed
        @unknown default:
            throw CameraError.notAllowed
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            sessionQueue.async { [self] in
                do {
                    try configureAndRun()
                    continuation.resume()
                } catch {
                    // Whatever was built so far must not hold on to the camera or to this scanner.
                    takeApart()
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// From the session queue.
    private func configureAndRun() throws {
        try configure()
        stopped.withLock { $0 = false }
        // Only after the configuration is committed. Started between beginConfiguration and
        // commitConfiguration, the session raises an exception, which no Swift `catch` sees.
        session.startRunning()
    }

    /// Everything the session consists of.
    private func configure() throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.inputs.forEach(session.removeInput)
        session.outputs.forEach(session.removeOutput)
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(for: .video) else { throw CameraError.notFound }
        do {
            let input = try AVCaptureDeviceInput(device: device)
            if session.canSetSessionPreset(.hd1920x1080) { session.sessionPreset = .hd1920x1080 }
            guard session.canAddInput(input) else { throw CameraError.failed }
            session.addInput(input)
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: decodeQueue)
            guard session.canAddOutput(output) else { throw CameraError.failed }
            session.addOutput(output)
        } catch {
            throw CameraError.failed
        }
        // Focus and exposure follow the code by themselves; no torch, no zoom.
        if (try? device.lockForConfiguration()) != nil {
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            device.unlockForConfiguration()
        }
    }

    func stop() {
        sessionQueue.async { [self] in
            let wasStopped = stopped.withLock { flag -> Bool in
                defer { flag = true }
                return flag
            }
            guard !wasStopped else { return }
            takeApart()
        }
    }

    /// From the session queue: lets go of the camera, and of the delegate the output holds on to
    /// (which is this scanner, so without that nothing of a finished scan would ever be freed).
    private func takeApart() {
        session.stopRunning()
        output.setSampleBufferDelegate(nil, queue: nil)
    }

    /// From the session queue: the connection to the preview layer.
    func previewLayer() -> AVCaptureVideoPreviewLayer {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        return layer
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard !isStopped, !isDecoding, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        isDecoding = true
        defer { isDecoding = false }
        guard let texts = try? QRDecoder.decode(pixelBuffer: buffer), !texts.isEmpty else { return }
        if !isStopped { onEvent?(.texts(texts)) }
    }
}

/// The camera's picture, as a SwiftUI view.
struct CameraPreview: UIViewRepresentable {
    let scanner: CameraScanner

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = scanner.session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    /// The sensor hands its picture over sideways to a phone held upright. The view turns the
    /// picture to the way the device is being held, by following the angle the system works out for it.
    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

        private var rotation: AVCaptureDevice.RotationCoordinator?
        private var rotationWatch: NSKeyValueObservation?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            followRotation()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            followRotation()
        }

        /// Once the layer is in a window and the session has its camera, which is so by the time the page shows it.
        private func followRotation() {
            guard rotation == nil, window != nil,
                  let camera = previewLayer.session?.inputs.first as? AVCaptureDeviceInput else { return }
            let coordinator = AVCaptureDevice.RotationCoordinator(device: camera.device, previewLayer: previewLayer)
            rotation = coordinator
            rotationWatch = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { coordinator, _ in
                let angle = coordinator.videoRotationAngleForHorizonLevelPreview
                DispatchQueue.main.async { [weak self] in self?.turn(to: angle) }
            }
        }

        private func turn(to angle: CGFloat) {
            guard let connection = previewLayer.connection, connection.isVideoRotationAngleSupported(angle) else { return }
            connection.videoRotationAngle = angle
        }
    }
}

// --- reading codes from pictures ------------------------------------------------------

enum ImageReadError: Error, Equatable {
    case tooLarge
    case unsupported
    case unreadable
}

/// One picture of one choice, with what became of it.
struct ImageReadResult: Equatable {
    var texts: [String] = []
    var skippedTooLarge = 0
    var skippedUnsupported = 0
    var skippedUnreadable = 0
    var ignored = 0
}

/**
 * Codes out of pictures the person picks: from the photo library or from Files.
 *
 * Both pickers are the system's own and need no permission of ours: the person
 * chooses the pictures, and the app is handed only those. Every picture is
 * measured from its header before anything is decoded, so a small file that
 * claims to be a huge image costs nothing; then it is read at a modest size,
 * which is all a decoder needs.
 */
enum ImageReader {
    static let maxImages = 10
    static let maxPixels = 80_000_000
    static let maxBytes = 64 * 1024 * 1024
    static let decodeWidth: CGFloat = 2048

    static let allowedTypes: [UTType] = [.png, .jpeg, .gif, .bmp, .webP, .heic]

    static func read(_ images: [(name: String, data: Data)]) -> ImageReadResult {
        var result = ImageReadResult()
        if images.count > maxImages { result.ignored = images.count - maxImages }
        for image in images.prefix(maxImages) {
            switch decode(image.data) {
            case .success(let texts):
                result.texts.append(contentsOf: texts)
            case .failure(ImageReadError.tooLarge):
                result.skippedTooLarge += 1
            case .failure(ImageReadError.unsupported):
                result.skippedUnsupported += 1
            case .failure:
                result.skippedUnreadable += 1
            }
        }
        return result
    }

    /// Whether a picture of this many pixels may be read at all; nothing over 80 megapixels is decoded.
    static func sizeProblem(width: Int, height: Int) -> ImageReadError? {
        guard width > 0, height > 0 else { return .unreadable }
        return width * height <= maxPixels ? nil : .tooLarge
    }

    static func decode(_ data: Data) -> Result<[String], ImageReadError> {
        guard data.count <= maxBytes else { return .failure(.tooLarge) }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let typeIdentifier = CGImageSourceGetType(source) as String?,
              let type = UTType(typeIdentifier),
              allowedTypes.contains(where: { $0.identifier == typeIdentifier }) || allowedTypes.contains(where: { type.conforms(to: $0) }) else {
            return .failure(.unsupported)
        }
        // The size comes from the header: nothing has been decoded yet.
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            return .failure(.unreadable)
        }
        if let problem = sizeProblem(width: width, height: height) { return .failure(problem) }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: decodeWidth,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return .failure(.unreadable) }
        do {
            return .success(try QRDecoder.decode(cgImage: image))
        } catch {
            return .failure(.unreadable)
        }
    }
}

// --- files in and out ------------------------------------------------------------------

/// What a picked file became in memory. The bytes are zeroed when the choice is dropped.
struct PickedFile {
    let name: String
    var bytes: [UInt8]
    let sha256Hex: String

    static func read(_ url: URL, maxBytes: Int) async throws -> PickedFile {
        // The document picker hands over a security-scoped URL: the file is read where it is
        // and nothing is copied into the app's container.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        let size = values.fileSize ?? 0
        guard size <= maxBytes else { throw PickedFileError.tooLarge(size: size) }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= maxBytes else { throw PickedFileError.tooLarge(size: data.count) }
        let digest = Data(SHA256.hash(data: data)).byteArray
        return PickedFile(name: url.lastPathComponent, bytes: data.byteArray, sha256Hex: Hex.encode(digest))
    }
}

enum PickedFileError: Error {
    case tooLarge(size: Int)
    case unreadable
}

/// Files the app writes for the system to move elsewhere (saving, sharing). They live in a
/// folder of their own under the app's temporary directory, which is emptied at launch.
enum TempFiles {
    static var directory: URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Export", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func clean() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Writes bytes under a safe name and returns the URL.
    static func write(_ bytes: [UInt8], name: String) throws -> URL {
        let safe = name.isEmpty || name == "/" ? "received.bin" : name
        let url = directory.appendingPathComponent(safe)
        try Data(bytes).write(to: url, options: .atomic)
        return url
    }
}
