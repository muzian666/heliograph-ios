import AVFoundation
import HeliographCore
import ImageIO
import SwiftUI
import XCTest
@testable import Heliograph

/// The parts of the app that need a device: the system's decoder reading what the app encodes,
/// pictures read from disk, the camera's availability, and the words.
@MainActor
final class HeliographTests: XCTestCase {
    /// Some simulators have no decoder: Vision cannot create its inference context there. The tests that need
    /// one are skipped with a reason rather than failed; a device or the Mac (the core package tests) has it.
    private func decodeWithVision(_ image: CGImage) throws -> [String] {
        do {
            return try QRDecoder.decode(cgImage: image)
        } catch let error as NSError where error.domain == "com.apple.Vision" && error.code == 9 {
            throw XCTSkip("this simulator has no Vision inference context (Could not create inference context); the decoding path is covered by the core package tests on the Mac")
        }
    }

    private var visionUnavailableOnThisSimulator: Bool {
        let size = 64
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        do {
            _ = try QRDecoder.decode(cgImage: ctx.makeImage()!)
            return false
        } catch let error as NSError {
            return error.domain == "com.apple.Vision" && error.code == 9
        } catch {
            return false
        }
    }

    private func pngData(_ image: CGImage) -> Data {
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    /// A transfer made by the sender, drawn by the renderer, read back by Vision, and received: the whole path minus the camera.
    func testRenderedFramesAreReadByVisionAndReceived() async throws {
        let passphrase = "MPFX-EKB3-VBW5-5HJX"
        let content = StrictUTF8.encode(String(repeating: "round trip through the screen ", count: 20))
        let sender = try await SenderSession.create(SenderInput(kind: .text, bytes: content, passphrase: passphrase, version: 15, ecc: .H))
        let receiver = ReceiverSession()
        var received: ReceivedItem?
        receiver.onComplete = { received = $0 }
        receiver.setPassphrase(passphrase)
        for index in (0..<sender.frameCount).reversed() {
            let matrix = try QREncoder.encode(try sender.frameText(index: index), ecc: .H)
            let image = matrix.render(pixelsPerModule: 4)
            let texts = try decodeWithVision(image)
            XCTAssertEqual(texts.count, 1, "frame \(index)")
            await receiver.ingestText(texts[0])
        }
        XCTAssertEqual(receiver.pending().count, 0)
        XCTAssertEqual(received?.bytes, content)
        XCTAssertEqual(received?.fingerprint, sender.checkHex)
        XCTAssertTrue(received?.encrypted ?? false)
        sender.dispose()
    }

    func testImageReaderReadsAPictureAndRefusesALie() throws {
        // A picture of a code, through the same reader the photo picker uses.
        let matrix = try QREncoder.encode(encodeFrameText(try buildPlainFrameForTest()), ecc: .M)
        let picture = pngData(matrix.render(pixelsPerModule: 6))
        if !visionUnavailableOnThisSimulator {
            guard case .success(let texts) = ImageReader.decode(picture) else { return XCTFail("the picture should be read") }
            XCTAssertEqual(texts.count, 1)
            XCTAssertNotNil(base45Decode(texts[0]))
            // The count of one choice is bounded, and the rest are counted, not read.
            let result = ImageReader.read((0..<12).map { _ in ("code.png", picture) })
            XCTAssertEqual(result.ignored, 2)
            XCTAssertEqual(result.texts.count, 10)
        }

        // A tiny file whose header claims to be a huge image: nothing is decoded. ImageIO will not even
        // vouch for its size, so it is refused as unreadable, which costs nothing either.
        let bundle = Bundle(for: HeliographTests.self)
        let url = bundle.url(forResource: "HugeClaim", withExtension: "bin")!
        let lie = try Data(contentsOf: url)
        XCTAssertLessThan(lie.count, 1000)
        XCTAssertEqual(ImageReader.decode(lie), .failure(.unreadable))
        // A real picture of that size, whose header can be read, is refused by its dimensions before any pixel is.
        XCTAssertNil(ImageReader.sizeProblem(width: 3000, height: 3000))
        XCTAssertNil(ImageReader.sizeProblem(width: 80_000, height: 1000))
        XCTAssertEqual(ImageReader.sizeProblem(width: 30_000, height: 30_000), .tooLarge)
        XCTAssertEqual(ImageReader.sizeProblem(width: 80_001, height: 1000), .tooLarge)
        XCTAssertEqual(ImageReader.sizeProblem(width: 0, height: 10), .unreadable)
        // Not an image at all.
        XCTAssertEqual(ImageReader.decode(Data("not an image".utf8)), .failure(.unsupported))
        XCTAssertEqual(ImageReader.decode(Data()), .failure(.unsupported))

        let empty = ImageReader.read([])
        XCTAssertEqual(empty.texts.count, 0)
    }

    func testCameraAvailabilityIsReportedNotAssumed() async throws {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if !CameraScanner.hasCamera {
            // A device without a camera (this simulator): the scanner says so, and asks for no permission.
            let scanner = CameraScanner()
            do {
                try await scanner.start { _ in }
                XCTFail("expected the missing camera to be reported")
            } catch let error as CameraError {
                XCTAssertEqual(error, .notFound)
            }
            scanner.stop()
        } else if status == .authorized {
            // A camera the test is allowed to use: the session starts and stops cleanly.
            let scanner = CameraScanner()
            try await scanner.start { _ in }
            scanner.stop()
        } else {
            // The prompt has not been answered here: starting would raise it, which a test must not do.
            XCTAssertEqual(CameraScanner.hasCamera, true)
            throw XCTSkip("camera permission not decided on this simulator")
        }
    }

    // --- the camera is let go once everything has arrived ---

    /// The rule, as on the page: the camera is let go with an arrival only when it is on and nothing else is being
    /// received, and the arrival message says so only then.
    func testTheCameraIsLetGoOnlyOnceEverythingHasArrived() {
        XCTAssertTrue(ReceiveModel.letsCameraGo(cameraOn: true, pending: 0), "the last of them has arrived")
        XCTAssertFalse(ReceiveModel.letsCameraGo(cameraOn: true, pending: 1), "another transfer is still on its way")
        XCTAssertFalse(ReceiveModel.letsCameraGo(cameraOn: true, pending: 2), "two of them are")
        XCTAssertFalse(ReceiveModel.letsCameraGo(cameraOn: false, pending: 0), "read from images: there is no camera to let go")
        XCTAssertEqual(ReceiveModel.arrival("Arrived.", cameraOff: true, cameraSentence: "Camera off."), "Arrived. Camera off.")
        XCTAssertEqual(ReceiveModel.arrival("Arrived.", cameraOff: false, cameraSentence: "Camera off."), "Arrived.")
    }

    /// Something that arrives with no camera on is said to have arrived, and nothing is said about a camera.
    func testAnArrivalWithoutTheCameraSaysNothingAboutOne() async throws {
        let app = AppModel.shared
        defer { app.receive.leave(); app.staging.clear() }
        await app.receiver.ingestText(encodeFrameText(try singlePlainFrameForTest()))
        XCTAssertEqual(app.staging.count(), 1)
        XCTAssertEqual(app.receive.status?.text, app.t("receive.done.plain.text.open"))
        XCTAssertFalse(app.receive.scanning)
    }

    /// A scan or a transfer can outlast the idle time with nobody touching the app. The idle time is counted afresh
    /// when it ends, so that what has just arrived is not wiped for having taken long to arrive.
    func testTheIdleTimeIsCountedAfreshWhenAScanEnds() throws {
        let app = AppModel.shared
        let realNow = app.now
        let realLimit = app.settings.autoWipeMinutes
        defer {
            app.now = realNow
            app.settings.autoWipeMinutes = realLimit
            app.setBusy(false)
        }
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        app.now = { clock }
        app.settings.autoWipeMinutes = 5
        let bytes: [UInt8] = [1, 2, 3]
        _ = try app.staging.add(kind: .text, name: "", bytes: bytes, sha256: Hex.encode(Cipher.sha256(bytes)))

        // The camera looks at nothing for longer than the idle time: a scan is never interrupted.
        app.setBusy(true)
        clock = clock.addingTimeInterval(6 * 60)
        app.checkIdle()
        XCTAssertEqual(app.staging.count(), 1, "the scan goes on")

        // It ends, and what arrived with it gets its whole idle time from that moment on.
        app.setBusy(false)
        app.checkIdle()
        XCTAssertEqual(app.staging.count(), 1, "not wiped for having taken long to arrive")
        clock = clock.addingTimeInterval(4 * 60 + 1)
        app.checkIdle()
        XCTAssertEqual(app.staging.count(), 1, "and not before the time is up")
        clock = clock.addingTimeInterval(60)
        app.checkIdle()
        XCTAssertEqual(app.staging.count(), 0, "but wiped once it is")
    }

    /// On a device with a camera the test may use: the camera is let go as soon as everything being received has arrived,
    /// and stays off until it is started again. It stays on while another transfer is still on its way, and after a
    /// transfer that failed or could not be kept, since its codes have to be shown once more. A simulator has no
    /// camera, and there this is skipped.
    func testTheCameraIsLetGoOnceEverythingHasArrivedOnADevice() async throws {
        guard CameraScanner.hasCamera else { throw XCTSkip("no camera on this simulator") }
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { throw XCTSkip("camera permission not decided on this device") }
        let app = AppModel.shared
        let receive = app.receive
        receive.enter()
        defer { receive.leave(); app.staging.clear() }
        let arrived = app.t("receive.done.plain.text.open")
        let cameraSentence = app.t("receive.camera.released")

        // It arrives, and the camera is let go with it: the page says both, and nothing runs any more.
        await receive.startScanning()
        XCTAssertTrue(receive.scanning, "the camera is on")
        XCTAssertTrue(app.isBusy)
        await app.receiver.ingestText(encodeFrameText(try singlePlainFrameForTest()))
        XCTAssertEqual(app.staging.count(), 1)
        XCTAssertFalse(receive.scanning, "released as soon as the transfer has arrived")
        XCTAssertFalse(app.isBusy, "nothing runs any more")
        XCTAssertEqual(receive.status?.text, "\(arrived) \(cameraSentence)")

        // Started again by hand. Two are on their way at once: the first to arrive leaves the camera on.
        await receive.startScanning()
        XCTAssertTrue(receive.scanning, "started again by hand")
        let both = try plainFramesForTest(StrictUTF8.encode(String(repeating: "two frames at least ", count: 20)))
        XCTAssertGreaterThan(both.count, 1, "a transfer of several frames")
        await app.receiver.ingestText(both[0])
        XCTAssertEqual(app.receiver.pending().count, 1)
        await app.receiver.ingestText(encodeFrameText(try singlePlainFrameForTest()))
        XCTAssertEqual(app.staging.count(), 2, "the first of the two to arrive")
        XCTAssertTrue(receive.scanning, "the camera stays on for the other")
        XCTAssertTrue(app.isBusy)
        XCTAssertEqual(receive.status?.text, arrived, "and nothing says it went off")
        // The other arrives, and that is what lets the camera go.
        for text in both.dropFirst() { await app.receiver.ingestText(text) }
        XCTAssertEqual(app.staging.count(), 3)
        XCTAssertFalse(receive.scanning, "let go once the last of them has arrived")
        XCTAssertFalse(app.isBusy)
        XCTAssertEqual(receive.status?.text, "\(arrived) \(cameraSentence)")

        // A transfer that failed leaves the camera on.
        await receive.startScanning()
        let lying = try plainFramesForTest(StrictUTF8.encode(String(repeating: "not what the hash says ", count: 20)), hash: randomBytes(32))
        XCTAssertGreaterThan(lying.count, 1)
        for text in lying { await app.receiver.ingestText(text) }
        XCTAssertEqual(app.staging.count(), 3, "nothing of it is kept")
        XCTAssertTrue(receive.scanning, "the camera stays on after a failure")
        XCTAssertTrue(app.isBusy)

        // So does what could not be kept, with the staging area full.
        while app.staging.count() < app.staging.limits.maxItems {
            _ = try app.staging.add(kind: .text, name: "", bytes: [0], sha256: Hex.encode(Cipher.sha256([0])))
        }
        await app.receiver.ingestText(encodeFrameText(try singlePlainFrameForTest()))
        XCTAssertEqual(app.staging.count(), app.staging.limits.maxItems)
        XCTAssertTrue(receive.scanning, "the camera stays on when the staging area is full")
        XCTAssertTrue(app.isBusy)
    }

    func testStringsExistInBothLanguages() {
        for key in Strings.allKeys {
            let entry = Strings.lookup(key)
            XCTAssertFalse(entry?.en.isEmpty ?? true, key)
            XCTAssertFalse(entry?.zh.isEmpty ?? true, key)
        }
        XCTAssertEqual(Strings.get("verify.first", language: .en, ["n": 8]), "First 8")
        XCTAssertEqual(Strings.get("verify.first", language: .zh, ["n": 8]), "前 8 位")
        XCTAssertEqual(Strings.get("does.not.exist", language: .en), "does.not.exist")
        XCTAssertEqual(Strings.get("item.download", language: .zh), "存储文件")
        XCTAssertEqual(Strings.get("home.send.title", language: .en), "Send")
        // As on the page since its check of a text became optional: a text is shown at once unless a setting asks for its check code first.
        XCTAssertEqual(Strings.get("brand.name", language: .zh), "隔空传码")
        XCTAssertTrue(Strings.get("receive.done.encrypted.text.open", language: .en).contains("at once"))
        XCTAssertTrue(Strings.get("receive.done.encrypted.text", language: .en).contains("once it matches"))
        XCTAssertTrue(Strings.get("receive.done.plain.text.open", language: .zh).contains("建议先对照发送端核对校验码"))
        XCTAssertTrue(Strings.get("settings.checkTexts.title", language: .zh) == "接收文本也要核对校验码")
        XCTAssertTrue(Strings.get("verify.hint.required", language: .zh, ["n": 8]).hasSuffix("核对通过后才能显示或存储。"))
        XCTAssertTrue(Strings.get("verify.hint.optional", language: .zh, ["n": 8]).contains("确认这就是它显示的那次传输"))
        XCTAssertTrue(Strings.get("item.text.unchecked", language: .en).hasPrefix("Not checked yet."))
        XCTAssertTrue(Strings.get("home.assure.3.text", language: .zh).contains("文本收到即可显示和复制"))
        XCTAssertEqual(Strings.get("splash.subtitle", language: .zh), "HELIOGRAPH · 离线二维码摆渡")
        XCTAssertEqual(Strings.get("onboarding.1.title", language: .en), "Transfer Across the Air Gap")
        XCTAssertEqual(Strings.get("onboarding.4.title", language: .zh), "两跳中转接力，关闭即彻底销毁")
        XCTAssertEqual(Strings.get("onboarding.reopen", language: .en), "View introduction")
    }

    func testOnboardingGIFsAreBundledAndAnimated() {
        let names = [
            "onboarding-1-bridge",
            "onboarding-2-scan",
            "onboarding-3-verify",
            "onboarding-4-memory",
        ]
        for name in names {
            guard let gif = GIFLoader.load(named: name) else {
                XCTFail("missing bundled GIF \(name).gif")
                continue
            }
            XCTAssertEqual(gif.width, 640, name)
            XCTAssertEqual(gif.height, 440, name)
            XCTAssertGreaterThanOrEqual(gif.frames.count, 20, name)
            XCTAssertGreaterThan(gif.totalDuration, 1.5, name)
        }
    }

    func testOnboardingFlagRoundTrip() {
        let original = OnboardingFlag.hasSeen
        defer {
            if original {
                OnboardingFlag.markSeen()
            } else {
                OnboardingFlag.reset()
            }
        }
        OnboardingFlag.reset()
        XCTAssertFalse(OnboardingFlag.hasSeen)
        OnboardingFlag.markSeen()
        XCTAssertTrue(OnboardingFlag.hasSeen)
    }

    /// A symbol name that does not exist draws nothing and says nothing: every one the interface uses is vouched for here.
    func testEveryIconExists() {
        for name in Icon.all {
            XCTAssertNotNil(UIImage(systemName: name), "no symbol named \(name)")
        }
        XCTAssertEqual(Set(Icon.all).count, Icon.all.count, "the catalogue has no duplicates")
    }

    /// Every illustration the page draws is one the app can draw too: read whole, and lying on its grid.
    /// A construct the reader has never met fails here, not quietly on screen.
    func testEveryIllustrationIsReadWhole() throws {
        XCTAssertEqual(Set(Art.Name.allCases).count, Art.assets.count, "every illustration has its data")
        XCTAssertEqual(Set(Art.Name.allCases).count, 9, "the page draws nine illustrations; a new one wants its data fetched (make art)")
        for name in Art.Name.allCases {
            let nodes = try Art.read(Art.assets[name] ?? "")
            XCTAssertFalse(nodes.isEmpty, "\(name.rawValue) draws nothing")
            let box = nodes.reduce(CGRect.null) { $0.union($1.path.boundingRect) }
            XCTAssertGreaterThanOrEqual(box.minX, 0, name.rawValue)
            XCTAssertGreaterThanOrEqual(box.minY, 0, name.rawValue)
            XCTAssertLessThanOrEqual(box.maxX, 48, name.rawValue)
            XCTAssertLessThanOrEqual(box.maxY, 48, name.rawValue)
            XCTAssertEqual(Art.nodes[name]?.count, nodes.count, "\(name.rawValue) is what the interface draws")
        }
        // What the reader refuses, rather than drawing something else.
        XCTAssertThrowsError(try Art.read(#"<ellipse cx="12" cy="12" rx="4" ry="2" class="a-fill"/>"#))
        XCTAssertThrowsError(try Art.read(#"<rect x="1" y="1" width="2" height="2" class="a-plaid"/>"#))
        XCTAssertThrowsError(try Art.read(#"<rect x="1" y="1" width="2" height="2"/> trailing text"#))
        XCTAssertThrowsError(try SVGPath.read("M0 0R5 5"))
        XCTAssertThrowsError(try SVGPath.read("1 2 3"))
        XCTAssertThrowsError(try SVGPath.read("Z"))
    }

    private struct Element {
        let type: CGPathElementType
        let points: [CGPoint]
    }

    /// The path element by element. A path lends its points only while it is being walked, so they are copied here.
    private func elements(of path: Path) -> [Element] {
        var found: [Element] = []
        path.cgPath.applyWithBlock { pointer in
            let element = pointer.pointee
            let count: Int
            switch element.type {
            case .moveToPoint, .addLineToPoint: count = 1
            case .addQuadCurveToPoint: count = 2
            case .addCurveToPoint: count = 3
            case .closeSubpath: count = 0
            @unknown default: count = 0
            }
            found.append(Element(type: element.type, points: (0..<count).map { element.points[$0] }))
        }
        return found
    }

    private func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

    /// Within a thousandth: curves come out of sines and cosines, which are never exact.
    private func almost(_ a: CGPoint, _ b: CGPoint, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThan(hypot(a.x - b.x, a.y - b.y), 0.001, "\(message): \(a) is not \(b)", file: file, line: line)
    }

    private func almost(_ a: CGRect, _ b: CGRect, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        almost(a.origin, b.origin, message, file: file, line: line)
        almost(point(a.width, a.height), point(b.width, b.height), message, file: file, line: line)
    }

    func testPathDataIsReadAsThePageMeansIt() throws {
        // Lines in absolute and relative form, the second command carried on by its numbers.
        let lines = elements(of: try SVGPath.read("M24 5l15 5.4v11.8L24 22.2h-20"))
        XCTAssertEqual(lines.count, 5)
        for (element, expected) in zip(lines, [point(24, 5), point(39, 10.4), point(39, 22.2), point(24, 22.2), point(4, 22.2)]) {
            almost(element.points[0], expected, "where the path goes")
        }
        XCTAssertEqual(elements(of: try SVGPath.read("M0 0L10 0L10 10z")).last?.type, .closeSubpath)

        // An arc: a quarter of a circle round the top-left corner of a viewfinder, as one cubic curve.
        let corner = elements(of: try SVGPath.read("M6 15V9.5A3.5 3.5 0 0 1 9.5 6H15"))
        XCTAssertEqual(corner.map(\.type), [.moveToPoint, .addLineToPoint, .addCurveToPoint, .addLineToPoint])
        almost(corner[1].points[0], point(6, 9.5), "the arc starts at the end of the line")
        almost(corner[2].points[0], point(6, 7.567), "first control point")
        almost(corner[2].points[1], point(7.567, 6), "second control point")
        almost(corner[2].points[2], point(9.5, 6), "the arc ends where the next line begins")
        almost(corner[3].points[0], point(15, 6), "the line after the arc")

        // A whole circle out of two half turns, the flags written without a space before what follows.
        let circle = try SVGPath.read("M7 12a5 5 0 1 0 10 0a5 5 0 1 0-10 0z")
        almost(circle.boundingRect, CGRect(x: 7, y: 7, width: 10, height: 10), "a circle of radius 5 about (12, 12)")
        XCTAssertEqual(elements(of: circle).filter { $0.type == .addCurveToPoint }.count, 4)

        // A smooth curve carries on the one before it: its control point is the last one mirrored.
        let smooth = elements(of: try SVGPath.read("M0 0Q5 0 10 10T20 0S25 10 30 0"))
        XCTAssertEqual(smooth.map(\.type), [.moveToPoint, .addQuadCurveToPoint, .addQuadCurveToPoint, .addCurveToPoint])
        XCTAssertEqual(smooth[1].points[0], point(5, 0))
        XCTAssertEqual(smooth[2].points[0], point(15, 20))
        XCTAssertEqual(smooth[3].points[0], point(25, -20))
        XCTAssertEqual(smooth[3].points[1], point(25, 10))
        XCTAssertEqual(smooth[3].points[2], point(30, 0))

        // Radii too small for the endpoints grow until they reach both: a half turn as wide as the gap.
        let grown = try SVGPath.read("M0 10a1 1 0 0 1 20 0")
        almost(grown.boundingRect, CGRect(x: 0, y: 0, width: 20, height: 10), "a half turn from (0, 10) to (20, 10)")

        // The brand mark's flash.
        let flash = try SVGPath.read("M32 12.5 Q33.6 30.4 51.5 32 Q33.6 33.6 32 51.5 Q30.4 33.6 12.5 32 Q30.4 30.4 32 12.5 Z")
        almost(flash.boundingRect, CGRect(x: 12.5, y: 12.5, width: 39, height: 39), "the flash")
    }

    func testLanguageDetection() {
        XCTAssertEqual(Language.detect(["zh-Hans-CN", "en-US"]), .zh)
        XCTAssertEqual(Language.detect(["en-GB"]), .en)
        XCTAssertEqual(Language.detect(["fr-FR"]), .en)
        XCTAssertEqual(Language.detect([]), .en)
    }

    func testFormattingMatchesThePage() {
        XCTAssertEqual(formatBytes(0), "0 B")
        XCTAssertEqual(formatBytes(1023), "1023 B")
        XCTAssertEqual(formatBytes(1024), "1.00 KB")
        XCTAssertEqual(formatBytes(1536), "1.50 KB")
        XCTAssertEqual(formatBytes(10 * 1024), "10.0 KB")
        XCTAssertEqual(formatBytes(100 * 1024), "100 KB")
        XCTAssertEqual(formatBytes(64 * 1024 * 1024), "64.0 MB")
        let t: (String, [String: CustomStringConvertible]) -> String = { Strings.get($0, language: .en, $1) }
        XCTAssertEqual(formatDuration(700, t), "1 s")
        XCTAssertEqual(formatDuration(14 * 700, t), "10 s")
        XCTAssertEqual(formatDuration(61_000, t), "1 min 1 s")
        XCTAssertEqual(formatDuration(120_000, t), "2 min")
        XCTAssertEqual(formatDuration(3_600_000, t), "1 h 0 min")
        XCTAssertEqual(fingerprintParts("f702bd830a60c09dcc29fc6b6631e9d13724114e575af49433269ea55dfe9a23", 8).head, "F702BD83")
        XCTAssertEqual(fingerprintParts("f702bd830a60c09dcc29fc6b6631e9d13724114e575af49433269ea55dfe9a23", 8).tail, "5DFE9A23")
        XCTAssertEqual(formatHash("0011223344556677"), "00112233 44556677")
    }

    func testTempFilesAreWrittenUnderASafeNameAndCleaned() throws {
        TempFiles.clean()
        let url = try TempFiles.write([1, 2, 3], name: "notes.txt")
        XCTAssertEqual(try Data(contentsOf: url), Data([1, 2, 3]))
        XCTAssertTrue(url.path.contains("/Export/"))
        TempFiles.clean()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(try TempFiles.write([1], name: "").lastPathComponent, "received.bin")
        TempFiles.clean()
    }
}

func buildPlainFrameForTest() throws -> [UInt8] {
    let capacity = try frameCapacity(version: 10, ecc: .M, encrypted: false)
    let content = StrictUTF8.encode("a picture of a code")
    let hash = Cipher.sha256(content)
    let plain = try encodeManifest(count: 1, kind: .text, nameBytes: [], size: UInt64(content.count), hash: hash, lead: content, plaintextLength: capacity.plaintextBytes)
    return try buildFrame(header: try buildHeader(salt: randomBytes(SALT_LEN), nonce: try plainNonceForIndex(0), kdfId: .none), body: plain, frameLength: capacity.frameBytes)
}

/// A clear transfer of one frame under a fresh salt, carrying `text`.
func singlePlainFrameForTest(_ text: String = "a picture of a code") throws -> [UInt8] {
    let capacity = try frameCapacity(version: 10, ecc: .M, encrypted: false)
    let content = StrictUTF8.encode(text)
    let plain = try encodeManifest(count: 1, kind: .text, nameBytes: [], size: UInt64(content.count), hash: Cipher.sha256(content), lead: content, plaintextLength: capacity.plaintextBytes)
    return try buildFrame(header: buildHeader(salt: randomBytes(SALT_LEN), nonce: try plainNonceForIndex(0), kdfId: .none), body: plain, frameLength: capacity.frameBytes)
}

/// Every frame of a clear transfer of `content`, under one fresh salt, as the QR text of each: version 10 at level M.
/// With another `hash`, the transfer lies about its content and fails as it is assembled.
func plainFramesForTest(_ content: [UInt8], hash: [UInt8]? = nil) throws -> [String] {
    let salt = randomBytes(SALT_LEN)
    let capacity = try frameCapacity(version: 10, ecc: .M, encrypted: false)
    let plan = try planTransfer(size: content.count, capacity: capacity, nameByteLength: 0)
    var texts: [String] = []
    for index in 0..<plan.count {
        let plain: [UInt8]
        if index == 0 {
            plain = try encodeManifest(count: UInt16(plan.count), kind: .text, nameBytes: [], size: UInt64(content.count), hash: hash ?? Cipher.sha256(content), lead: Array(content[0..<plan.chunkSize]), plaintextLength: capacity.plaintextBytes)
        } else {
            let start = plan.chunkSize * index
            plain = try encodeData(index: index, count: plan.count, chunk: Array(content[start..<min(content.count, start + plan.chunkSize)]), plaintextLength: capacity.plaintextBytes)
        }
        let header = try buildHeader(salt: salt, nonce: try plainNonceForIndex(index), kdfId: .none)
        texts.append(encodeFrameText(try buildFrame(header: header, body: plain, frameLength: capacity.frameBytes)))
    }
    return texts
}
