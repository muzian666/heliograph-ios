// Interoperability with the web page, both ways, through real pictures of codes.
//
//   interop-swift make <dir>       the iOS sender draws every frame of several transfers
//   interop-swift read <dir>       the iOS receiver reads what the web page drew
//
// The pictures are written as PNG (to look at) and as raw RGBA (for the other
// side to read without a PNG decoder). `read` expects dir/manifest.json, which
// the web side's script writes, and checks every transfer against it.
//
// Build it from the core's own sources, so that it is the same code the app runs:
//
//   swiftc -O -o build/interop-swift tools/interop/main.swift Packages/HeliographCore/Sources/HeliographCore/*.swift
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

struct TransferSpec: Codable {
    var name: String
    var kind: String // "text" | "file"
    var fileName: String
    var contentBase64: String
    var passphrase: String? // nil: unencrypted
    var version: Int
    var ecc: String
    /// What the sending screen shows; set by the iOS sender, read by the web side.
    var checkHex: String?
}

struct Manifest: Codable {
    var transfers: [TransferSpec]
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(("FAIL " + message + "\n").data(using: .utf8)!)
    exit(1)
}

func pass(_ message: String) {
    print("PASS " + message)
}

/// A picture of a matrix, in both forms.
func writePictures(_ matrix: QRMatrix, to base: URL) throws {
    let image = matrix.render(pixelsPerModule: 6)
    let png = base.appendingPathExtension("png")
    guard let destination = CGImageDestinationCreateWithURL(png as CFURL, UTType.png.identifier as CFString, 1, nil) else { fail("no destination") }
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)

    // Raw RGBA: 8 bytes of little-endian width and height, then the pixels.
    let width = image.width, height = image.height
    var rgba = [UInt8](repeating: 0, count: width * height * 4)
    let context = CGContext(data: &rgba, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    var head = [UInt8]()
    for value in [UInt32(width), UInt32(height)] { for shift in stride(from: 0, to: 32, by: 8) { head.append(UInt8((value >> UInt32(shift)) & 0xff)) } }
    try (Data(head) + Data(rgba)).write(to: base.appendingPathExtension("rgba"))
}

func readRGBA(_ url: URL) -> CGImage? {
    guard let data = try? Data(contentsOf: url), data.count > 8 else { return nil }
    let bytes = [UInt8](data)
    func u32(_ at: Int) -> Int { Int(bytes[at]) | Int(bytes[at + 1]) << 8 | Int(bytes[at + 2]) << 16 | Int(bytes[at + 3]) << 24 }
    let width = u32(0), height = u32(4)
    guard width > 0, height > 0, data.count == 8 + width * height * 4 else { return nil }
    return bytes.withUnsafeBufferPointer { buffer in
        CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: CGDataProvider(data: Data(buffer[8...]) as CFData)!,
                decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

let arguments = CommandLine.arguments
guard arguments.count == 3, arguments[1] == "make" || arguments[1] == "read" else {
    FileHandle.standardError.write("usage: interop-swift make|read <dir>\n".data(using: .utf8)!)
    exit(2)
}
let directory = URL(fileURLWithPath: arguments[2], isDirectory: true)
try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

if arguments[1] == "make" {
    // Several transfers, in both protections, with names and content the other end must reproduce exactly.
    let text = String(repeating: "隔空传码 interop through a picture of a code. ", count: 9)
    var fileBytes = [UInt8](repeating: 0, count: 2200)
    var state: UInt32 = 12345
    for i in 0..<fileBytes.count {
        state = state &* 1664525 &+ 1013904223
        fileBytes[i] = UInt8(truncatingIfNeeded: state >> 24)
    }
    let specs: [(kind: ContentKind, fileName: String, bytes: [UInt8], passphrase: String?, version: Int, ecc: ECCLevel, name: String)] = [
        (.text, "", Array(text.utf8), "MPFX-EKB3-VBW5-5HJX", 15, .H, "encrypted-text"),
        (.text, "", Array(text.utf8), nil, 15, .H, "plain-text"),
        (.file, "钱包地址-notes.bin", fileBytes, "correct horse battery staple", 20, .M, "encrypted-file"),
        (.file, "blob.bin", fileBytes, nil, 26, .L, "plain-file-large"),
        (.text, "", Array("a single frame".utf8), "small-pass-1234", 10, .M, "small-encrypted"),
    ]
    var manifest = Manifest(transfers: [])
    for spec in specs {
        let session = try await SenderSession.create(SenderInput(
            kind: spec.kind, name: spec.fileName, bytes: spec.bytes, passphrase: spec.passphrase, version: spec.version, ecc: spec.ecc,
            allowWeakPassphrase: true, allowUnencrypted: spec.passphrase == nil
        ))
        let folder = directory.appendingPathComponent(spec.name, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for index in 0..<session.frameCount {
            let matrix = try QREncoder.encode(try session.frameText(index: index), ecc: spec.ecc)
            try writePictures(matrix, to: folder.appendingPathComponent(String(format: "%03d", index)))
        }
        manifest.transfers.append(TransferSpec(
            name: spec.name, kind: spec.kind == .text ? "text" : "file", fileName: session.name,
            contentBase64: Data(spec.bytes).base64EncodedString(), passphrase: spec.passphrase, version: spec.version, ecc: spec.ecc.rawValue, checkHex: session.checkHex
        ))
        pass("drew \(session.frameCount) frames of \(spec.name) (\(session.checkHex))")
        session.dispose()
    }
    try JSONEncoder().encode(manifest).write(to: directory.appendingPathComponent("manifest.json"))
} else {
    let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: directory.appendingPathComponent("manifest.json")))
    var failures = 0
    for spec in manifest.transfers {
        let folder = directory.appendingPathComponent(spec.name, isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "rgba" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var texts: [String] = []
        for file in files {
            guard let image = readRGBA(file) else { fail("\(spec.name): unreadable \(file.lastPathComponent)") }
            let found = try QRDecoderLike.decode(image)
            guard found.count == 1 else { fail("\(spec.name): \(file.lastPathComponent) held \(found.count) codes") }
            texts.append(found[0])
        }
        let receiver = ReceiverSession()
        var items: [ReceivedItem] = []
        receiver.onComplete = { items.append($0) }
        receiver.setPassphrase(spec.passphrase)
        // Out of order, as a camera would read them.
        for text in texts.reversed() { await receiver.ingestText(text) }
        let expected = [UInt8](Data(base64Encoded: spec.contentBase64)!)
        guard items.count == 1 else { fail("\(spec.name): received \(items.count) items, pending \(receiver.pending().count)"); failures += 1; continue }
        let item = items[0]
        let ok = item.bytes == expected && item.name == spec.fileName && (item.encrypted == (spec.passphrase != nil))
        if ok {
            pass("\(spec.name): \(texts.count) frames, \(expected.count) bytes, name '\(item.name)', check \(item.fingerprint.prefix(8))…\(item.fingerprint.suffix(8))")
        } else {
            fail("\(spec.name): content, name or protection differs (name '\(item.name)' vs '\(spec.fileName)', \(item.bytes.count) vs \(expected.count) bytes)")
            failures += 1
        }
        if spec.passphrase != nil, !item.legacyCheck {
            // The check code the iOS screen would show must be the same for the same transfer.
            // (A transfer of protocol version 1 shows the plain content hash instead.)
            let again = try checkCodeHex(CheckCodeFields(kind: item.kind, nameBytes: spec.kind == "file" ? Array(spec.fileName.utf8) : [], size: UInt64(expected.count), contentHash: Cipher.sha256(expected)))
            if again != item.fingerprint { fail("\(spec.name): check code differs from what a sender would show here"); failures += 1 }
        }
    }
    exit(failures == 0 ? 0 : 1)
}

/// Vision, as the app uses it.
enum QRDecoderLike {
    static func decode(_ image: CGImage) throws -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { $0.payloadStringValue }
    }
}
