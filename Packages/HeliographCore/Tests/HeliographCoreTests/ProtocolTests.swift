import XCTest
@testable import HeliographCore

/// The conformance vectors of the protocol specification (docs/SECURITY), reproduced here.
enum Vectors {
    static let passphrase = "unit-test pass phrase"
    static let salt = Hex.decode("000102030405060708090a0b0c0d0e0f")!
    static let keyCurrent = "14a6498a6a0a0067a67aa586a81a5f5292dd9e4df45159eaef2d3c286d12ee43"
    static let keyLegacy = "83e12a74ac11d4b92c3710f5001ec48999e5d6f8d5b8eb70a4c717f24d5a176c"
    static let ivPrefix = "284af1915dc7278f"
    static let nonceMask = "f90c85ed"

    static let interopText = "interop test vector"
    static let interopContentHash = "893172dfdcad692fac4bece098717fc451d4da2e054b694bc8e64f0c67361336"
    static let interopCheckAsText = "f702bd830a60c09dcc29fc6b6631e9d13724114e575af49433269ea55dfe9a23"
    static let interopCheckAsFile = "bcd1a691f8a238f59ff79adfd6a27e7d89f181cf83f1bca2b64538cd754bd64c"

    // Version 10, error correction M: a frame of 207 bytes, 311 characters. Encrypted, KDF id 02, both protocol versions.
    static let encryptedFrameV1 = """
    5154580102000102030405060708090a0b0c0d0e0f6a61e4b89a409bf707b0de
    55e4ae4ac6e6568cd023f0e63086eb8fff5cde5debc29aff091c31a0db82693e
    bd55f0b2a25ee8c8a09e5d0c6657cd9afded53c7015954bd533d666df48c0660
    f5a8c0a5541bb56e93af330175516d0b7432cf608f6bc48414d5403b0cae4f59
    e5421286d6b8ee9430f4465856c4a0d29114d943433828b1dbeebe264c13711b
    e4c78fa0daf623e64017261498f44ae2e8d31c020ab6371841a9438df7795e0b
    99ff9510daf3e673e1a57e7b545f9f
    """
    static let encryptedFrameV1Sha = "70c6af50412984e9e8573433f17122777933165f50e79152f23e9c914502ccd2"
    static let encryptedFrameV2 = """
    5154580202000102030405060708090a0b0c0d0e0f6a61e4b89a409bf707b0de
    55e4ae4ac6e6568cd023f0e63086eb8fff5cde5debc29aff091c31a0db82693e
    bd55f0b2a25ee8c8a09e5d0c6657cd9afded53c7015954bd533d666df48c0660
    f5a8c0a5541bb56e93af330175516d0b7432cf608f6bc48414d5403b0cae4f59
    e5421286d6b8ee9430f4465856c4a0d29114d943433828b1dbeebe264c13711b
    e4c78fa0daf623e64017261498f44ae2e8d31c020ab6371841a9438df7795e29
    16fe2d60de4378784d3555c4087eb0
    """
    static let encryptedFrameV2Sha = "2fd21638473e798aba4a1f6dafadeb6e70d7d8ffeb23641372d0ea9618f47b93"

    // The same text unencrypted: the manifest's plaintext as it is, padded with zeros. Both protocol versions.
    static let plainFrame = """
    5154580100000102030405060708090a0b0c0d0e0f0000000000000001000100
    00000000000000130120893172dfdcad692fac4bece098717fc451d4da2e054b
    694bc8e64f0c673613360013696e7465726f70207465737420766563746f7200
    0000000000000000000000000000000000000000000000000000000000000000
    0000000000000000000000000000000000000000000000000000000000000000
    0000000000000000000000000000000000000000000000000000000000000000
    000000000000000000000000000000
    """
    static let plainFrameV1Sha = "262e6f2cadd684c7e19cd67956905ea30b9c595cd9416856cb35dfe6577adeee"
    static let plainFrameV2Sha = "58936e5f51aa3e6f512c3938e3c071f64e86572892aebcf3ccb3d75bc6ab71f5"

    static func bytes(_ hex: String) -> [UInt8] {
        Hex.decode(hex.split(separator: "\n").joined())!
    }
}

func sha256Hex(_ bytes: [UInt8]) -> String {
    Hex.encode(Cipher.sha256(bytes))
}

func XCTAssertSuccess<T, E>(_ result: Result<T, E>, file: StaticString = #filePath, line: UInt = #line) {
    if case .failure(let error) = result { XCTFail("expected success, got \(error)", file: file, line: line) }
}

func XCTAssertFailure<T, E: Equatable>(_ result: Result<T, E>, _ expected: E, file: StaticString = #filePath, line: UInt = #line) {
    if case .success = result { XCTFail("expected failure \(expected)", file: file, line: line) }
    else if case .failure(let error) = result, error != expected { XCTFail("expected \(expected), got \(error)", file: file, line: line) }
}

final class Base45Tests: XCTestCase {
    func testRoundTripAndLengths() {
        for length in 1...300 { // an empty text is not Base45
            let bytes = randomBytes(length)
            let text = base45Encode(bytes)
            XCTAssertEqual(text.count, base45EncodedLength(length), "length \(length)")
            XCTAssertEqual(base45Decode(text), bytes, "length \(length)")
        }
    }

    func testKnownValues() {
        XCTAssertEqual(base45Decode(base45Encode(Vectors.bytes(Vectors.plainFrame))), Vectors.bytes(Vectors.plainFrame))
        XCTAssertEqual(base45Encode([0x00, 0x00]), "000")
        XCTAssertEqual(base45Encode([0x00]), "00")
        XCTAssertEqual(base45Encode([0xff, 0xff]), "FGW") // 65535 = 32*2025 + 16*45 + 10... digits 15, 16, 32
        XCTAssertEqual(base45MaxBytes(311), 207)
        XCTAssertEqual(base45MaxBytes(321), 214)
        XCTAssertEqual(base45MaxBytes(2), 1)
        XCTAssertEqual(base45MaxBytes(1), 0)
        XCTAssertEqual(base45EncodedLength(207), 311)
        // An encoded frame never starts or ends with a space: the first digit of a full pair is at most 32.
        let frameText = encodeFrameText(Vectors.bytes(Vectors.encryptedFrameV2))
        XCTAssertFalse(frameText.hasPrefix(" "))
        XCTAssertFalse(frameText.hasSuffix(" "))
        XCTAssertEqual(frameText.count, 311)
    }

    func testStrictDecoding() {
        XCTAssertNil(base45Decode(""))
        XCTAssertNil(base45Decode("A")) // length % 3 == 1
        XCTAssertNil(base45Decode("abc")) // lower case is not in the alphabet
        XCTAssertNil(base45Decode("A~B"))
        XCTAssertNil(base45Decode("A_B"))
        XCTAssertNil(base45Decode(":::")) // 44 + 44*45 + 44*2025 overflows 16 bits
        XCTAssertNil(base45Decode("::Z")) // 72899 overflows 16 bits
        XCTAssertNotNil(base45Decode("::V")) // 64799 fits
        XCTAssertEqual(base45Decode("::V"), [0xfd, 0x1f]) // 44 + 44*45 + 31*2025 = 64799
        XCTAssertNil(base45Decode("AB")) // 10 + 11*45 = 505 overflows the single trailing byte
        XCTAssertEqual(base45Decode("A1"), [55]) // 10 + 1*45
        XCTAssertEqual(base45Decode("A"), nil)
        XCTAssertNil(base45Decode("é"))
    }
}

final class FrameTests: XCTestCase {
    func testMix32() {
        XCTAssertEqual(Hex.encode(BigEndian.u32(mix32(1))), "86d2fa73")
        XCTAssertEqual(Hex.encode(BigEndian.u32(mix32(0xdeadbeef))), "2a2acaf2")
        // A bijection: distinct inputs give distinct outputs over a stretch of indices.
        var seen = Set<UInt32>()
        for i in 0..<10_000 { seen.insert(mix32(UInt32(i))) }
        XCTAssertEqual(seen.count, 10_000)
    }

    func testIvPrefixAndNonceMask() async throws {
        let password = try passwordBytes(Vectors.passphrase)!
        let key = try deriveKeyBytes(password: password, salt: Vectors.salt)
        XCTAssertEqual(Hex.encode(key), Vectors.keyCurrent)
        var raw = key
        let imported = try importAesKey(&raw, usage: .encrypt)
        XCTAssertEqual(raw, [UInt8](repeating: 0, count: 32), "the raw key bytes must be zeroed")
        let ivPrefix = Cipher.deriveIvPrefix(salt: Vectors.salt)
        XCTAssertEqual(Hex.encode(ivPrefix), Vectors.ivPrefix)
        let mask = try Cipher.deriveNonceMask(key: imported, ivPrefix: ivPrefix)
        XCTAssertEqual(Hex.encode(mask), Vectors.nonceMask)
        // Every frame index gets a nonce of its own, and none of them shows the index.
        var nonces = Set<[UInt8]>()
        for i in 0..<1000 { nonces.insert(try nonceForIndex(i, mask: mask)) }
        XCTAssertEqual(nonces.count, 1000)
        XCTAssertNotEqual(try nonceForIndex(0, mask: mask), BigEndian.u32(0))
        XCTAssertEqual(try plainNonceForIndex(5), [0, 0, 0, 5])
        XCTAssertThrowsError(try nonceForIndex(-1, mask: mask))
    }

    /// A whole encrypted frame, built from the specification's rules alone, must be the specification's frame.
    func testEncryptedFrameVector() async throws {
        let v1 = try buildEncryptedFrame(passphrase: Vectors.passphrase, salt: Vectors.salt, protocolVersion: 1)
        XCTAssertEqual(Hex.encode(v1), Hex.encode(Vectors.bytes(Vectors.encryptedFrameV1)))
        XCTAssertEqual(sha256Hex(v1), Vectors.encryptedFrameV1Sha)
        let v2 = try buildEncryptedFrame(passphrase: Vectors.passphrase, salt: Vectors.salt, protocolVersion: 2)
        XCTAssertEqual(Hex.encode(v2), Hex.encode(Vectors.bytes(Vectors.encryptedFrameV2)))
        XCTAssertEqual(sha256Hex(v2), Vectors.encryptedFrameV2Sha)
        // KDF id 01 (the first version's passphrase form) derives from the text as typed.
        let legacy = try deriveKeyBytes(password: try passwordBytes(Vectors.passphrase, kdfId: .argon2idV1)!, salt: Vectors.salt)
        XCTAssertEqual(Hex.encode(legacy), Vectors.keyLegacy)
        // The frame fits exactly in the code: 207 bytes become 311 characters, and the code is version 10.
        XCTAssertEqual(encodeFrameText(v2).count, 311)
        XCTAssertEqual(try QREncoder.encode(encodeFrameText(v2), ecc: .M).version, 10)
    }

    func testPlainFrameVector() throws {
        let expected = Vectors.bytes(Vectors.plainFrame)
        for (version, sha) in [(UInt8(1), Vectors.plainFrameV1Sha), (UInt8(2), Vectors.plainFrameV2Sha)] {
            var frame = try buildPlainFrame(protocolVersion: version)
            XCTAssertEqual(frame[3], version)
            frame[3] = 0x01
            XCTAssertEqual(Hex.encode(frame), Hex.encode(expected), "protocol version \(version)")
            XCTAssertEqual(sha256Hex(try buildPlainFrame(protocolVersion: version)), sha)
        }
        // The text lies in the frame as plain UTF-8, which is the point of an unencrypted frame.
        let frame = try buildPlainFrame(protocolVersion: 2)
        let text = Array(Vectors.interopText.utf8)
        let range = (0...(frame.count - text.count)).first { Array(frame[$0..<($0 + text.count)]) == text }
        XCTAssertEqual(range, 25 + 5 + 1 + 1 + 8 + 1 + 1 + 32 + 2, "right after the manifest header")
    }

    func testParseFrameText() {
        XCTAssertSuccess(parseFrameText(encodeFrameText(Vectors.bytes(Vectors.encryptedFrameV2))))
        guard case .success(let frame) = parseFrameText(encodeFrameText(Vectors.bytes(Vectors.encryptedFrameV2))) else { return XCTFail("should parse") }
        XCTAssertEqual(frame.version, 2)
        XCTAssertEqual(frame.kdfId, .argon2idV2)
        XCTAssertEqual(frame.salt, Vectors.salt)
        XCTAssertEqual(frame.header.count, HEADER_LEN)
        XCTAssertEqual(frame.body.count, 207 - HEADER_LEN)
        // Foreign codes are ignored silently; newer versions are reported.
        XCTAssertEqual(parseFrameText("https://example.com/"), .failure(.foreign))
        XCTAssertEqual(parseFrameText("HELLO WORLD"), .failure(.foreign))
        XCTAssertEqual(parseFrameText(""), .failure(.foreign))
        var newer = Vectors.bytes(Vectors.encryptedFrameV2)
        newer[3] = 0x03
        XCTAssertEqual(parseFrameText(encodeFrameText(newer)), .failure(.unsupportedVersion))
        var kdf = Vectors.bytes(Vectors.encryptedFrameV2)
        kdf[4] = 0x03
        XCTAssertEqual(parseFrameText(encodeFrameText(kdf)), .failure(.unsupportedKdf))
        // Too short to be a frame.
        XCTAssertEqual(parseFrameText(encodeFrameText([0x51, 0x54, 0x58, 2, 0, 0, 0, 0])), .failure(.foreign))
        // The magic must be exact.
        XCTAssertEqual(parseFrameText(encodeFrameText(Array(Vectors.bytes(Vectors.plainFrame).dropFirst(1)))), .failure(.foreign))
    }

    func testCheckCodeVector() throws {
        let hash = Vectors.bytes(Vectors.interopContentHash)
        let asText = try checkCodeHex(CheckCodeFields(kind: .text, nameBytes: [], size: 19, contentHash: hash))
        XCTAssertEqual(asText, Vectors.interopCheckAsText)
        let asFile = try checkCodeHex(CheckCodeFields(kind: .file, nameBytes: Array("manual.bin".utf8), size: 19, contentHash: hash))
        XCTAssertEqual(asFile, Vectors.interopCheckAsFile)
        // The name, the type and the length each change it.
        XCTAssertNotEqual(asFile, try checkCodeHex(CheckCodeFields(kind: .file, nameBytes: Array("manual.txt".utf8), size: 19, contentHash: hash)))
        XCTAssertNotEqual(asFile, try checkCodeHex(CheckCodeFields(kind: .file, nameBytes: Array("manual.bin".utf8), size: 20, contentHash: hash)))
        XCTAssertNotEqual(asText, asFile)
        XCTAssertThrowsError(try checkCodeHex(CheckCodeFields(kind: .text, nameBytes: [], size: 19, contentHash: [UInt8](repeating: 0, count: 31))))
    }

    func testPasswordBytesByKdfId() throws {
        for form in ["MpFx-EkB3-VbW5-5hjx", "mpfx ekb3 vbw5 5hjx", "MPFXEKB3VBW55HJX"] {
            XCTAssertEqual(Hex.encode(try passwordBytes(form)!), "4d504658454b42335642573535484a58")
        }
        XCTAssertEqual(try passwordBytes("MpFx-EkB3-VbW5-5hjx", kdfId: .argon2idV1), Array("MpFx-EkB3-VbW5-5hjx".utf8))
        XCTAssertNil(try passwordBytes("", kdfId: .argon2idV1))
        XCTAssertNil(try passwordBytes(nil))
        XCTAssertNil(try passwordBytes("----"))
        XCTAssertNil(try passwordBytes("   "))
        XCTAssertEqual(try passwordBytes("----", kdfId: .argon2idV1), [0x2d, 0x2d, 0x2d, 0x2d])
        XCTAssertThrowsError(try passwordBytes("x", kdfId: .none))
    }
}

/// Builds one encrypted frame from the specification's rules alone, with the given passphrase and salt.
func buildEncryptedFrame(passphrase: String, salt: [UInt8], protocolVersion: UInt8 = 2, kdfId: KdfId = .argon2idV2,
                         kind: ContentKind = .text, name: String = "", content: [UInt8]? = nil, index: Int = 0, count: Int? = nil,
                         version: Int = 10, ecc: ECCLevel = .M, claimedSize: UInt64? = nil) throws -> [UInt8] {
    let password = try passwordBytes(passphrase, kdfId: kdfId)!
    let key = try deriveKeyBytes(password: password, salt: salt)
    var raw = key
    let imported = try importAesKey(&raw, usage: .encrypt)
    let capacity = try frameCapacity(version: version, ecc: ecc, encrypted: true)
    let nameBytes = kind == .file ? encodeName(name, maxBytes: capacity.plaintextBytes - 51 - MIN_CHUNK_BYTES) : []
    let content = content ?? StrictUTF8.encode(Vectors.interopText)
    let hash = Cipher.sha256(content)
    let plan = try planTransfer(size: content.count, capacity: capacity, nameByteLength: nameBytes.count)
    let ivPrefix = Cipher.deriveIvPrefix(salt: salt)
    let mask = try Cipher.deriveNonceMask(key: imported, ivPrefix: ivPrefix)
    let plain = try plaintextFor(content: content, kind: kind, nameBytes: nameBytes, hash: hash, plan: plan, capacity: capacity, index: index, count: count, claimedSize: claimedSize)
    let nonce = try nonceForIndex(index, mask: mask)
    let header = try buildHeader(salt: salt, nonce: nonce, kdfId: kdfId, version: protocolVersion)
    let cipher = try Cipher.seal(key: imported, iv: try Cipher.buildIv(ivPrefix, nonce), aad: header, plaintext: plain)
    return try buildFrame(header: header, body: cipher, frameLength: capacity.frameBytes)
}

func buildPlainFrame(salt: [UInt8] = Vectors.salt, protocolVersion: UInt8 = 2, kind: ContentKind = .text, name: String = "", content: [UInt8]? = nil,
                     index: Int = 0, count: Int? = nil, version: Int = 10, ecc: ECCLevel = .M, claimedSize: UInt64? = nil) throws -> [UInt8] {
    let capacity = try frameCapacity(version: version, ecc: ecc, encrypted: false)
    let nameBytes = kind == .file ? encodeName(name, maxBytes: capacity.plaintextBytes - 51 - MIN_CHUNK_BYTES) : []
    let content = content ?? StrictUTF8.encode(Vectors.interopText)
    let hash = Cipher.sha256(content)
    let plan = try planTransfer(size: content.count, capacity: capacity, nameByteLength: nameBytes.count)
    let plain = try plaintextFor(content: content, kind: kind, nameBytes: nameBytes, hash: hash, plan: plan, capacity: capacity, index: index, count: count, claimedSize: claimedSize)
    let header = try buildHeader(salt: salt, nonce: try plainNonceForIndex(index), kdfId: .none, version: protocolVersion)
    return try buildFrame(header: header, body: plain, frameLength: capacity.frameBytes)
}

private func plaintextFor(content: [UInt8], kind: ContentKind, nameBytes: [UInt8], hash: [UInt8], plan: (count: Int, chunkSize: Int), capacity: FrameCapacity, index: Int, count: Int?, claimedSize: UInt64? = nil) throws -> [UInt8] {
    let frameCount = count ?? plan.count
    if index == 0 {
        return try encodeManifest(count: UInt16(frameCount), kind: kind, nameBytes: nameBytes, size: claimedSize ?? UInt64(content.count), hash: hash, lead: Array(content[0..<plan.chunkSize]), plaintextLength: capacity.plaintextBytes)
    }
    let start = plan.chunkSize * index
    return try encodeData(index: index, count: frameCount, chunk: Array(content[start..<min(content.count, start + plan.chunkSize)]), plaintextLength: capacity.plaintextBytes)
}

final class MessageTests: XCTestCase {
    func testSanitizeName() throws {
        // Slashes become underscores, then the leading dots go: what is left of "../" is "_..".
        XCTAssertEqual(try sanitizeName(StrictUTF8.encode("../../etc/passwd")), "_.._etc_passwd")
        XCTAssertEqual(try sanitizeName(StrictUTF8.encode("  .hidden  ")), "hidden")
        XCTAssertEqual(try sanitizeName(StrictUTF8.encode("a\u{0}b\u{1F}c\u{202E}d")), "abcd")
        XCTAssertEqual(try sanitizeName(StrictUTF8.encode("report.pdf")), "report.pdf")
        XCTAssertEqual(try sanitizeName(StrictUTF8.encode("  ")), "")
        XCTAssertEqual(try sanitizeName(StrictUTF8.encode(String(repeating: "x", count: 200))), String(repeating: "x", count: 120))
        XCTAssertEqual(try sanitizeName(StrictUTF8.encode("a\u{00A0}b")), "a\u{00A0}b") // a no-break space inside stays
        XCTAssertThrowsError(try sanitizeName([0xff, 0xfe]))
        XCTAssertEqual(encodeName("  ../a/b/c.txt  ", maxBytes: 255), Array("_a_b_c.txt".utf8))
        XCTAssertEqual(encodeName("文件名.txt", maxBytes: 7), Array("文件".utf8))
    }

    func testDecodeRejectsMalformedPlaintexts() throws {
        let capacity = try frameCapacity(version: 10, ecc: .M, encrypted: true)
        let plain = try encodeManifest(count: 1, kind: .text, nameBytes: [], size: 3, hash: [UInt8](repeating: 7, count: 32), lead: [1, 2, 3], plaintextLength: capacity.plaintextBytes)
        guard case .manifest(let m) = try decodePlaintext(plain) else { return XCTFail("manifest expected") }
        XCTAssertEqual(m.lead, [1, 2, 3])
        XCTAssertEqual(m.manifest.size, 3)
        XCTAssertEqual(m.count, 1)
        func code(_ error: Error) -> String? { (error as? ProtocolError)?.code }
        // Zero count, index beyond the count, misplaced frames, padding that is not zero.
        var bad = plain; bad[2] = 0; bad[3] = 0
        XCTAssertThrowsError(try decodePlaintext(bad)) { XCTAssertEqual(code($0), "bad-index") }
        bad = plain; bad[1] = 1; bad[2] = 0; bad[3] = 2 // a manifest as frame 1 of 2
        XCTAssertThrowsError(try decodePlaintext(bad)) { XCTAssertEqual(code($0), "misplaced-manifest") }
        bad = plain; bad[4] = 1 // a data frame at index 0
        XCTAssertThrowsError(try decodePlaintext(bad)) { XCTAssertEqual(code($0), "misplaced-data") }
        bad = plain; bad[5] = 3
        XCTAssertThrowsError(try decodePlaintext(bad)) { XCTAssertEqual(code($0), "bad-kind") }
        bad = plain; bad[plain.count - 1] = 1
        XCTAssertThrowsError(try decodePlaintext(bad)) { XCTAssertEqual(code($0), "bad-padding") }
        bad = plain; bad[16] = 4 // a hash length other than 32
        XCTAssertThrowsError(try decodePlaintext(bad)) { XCTAssertEqual(code($0), "bad-hash") }
        bad = plain; bad[15] = 2 // another hash algorithm
        XCTAssertThrowsError(try decodePlaintext(bad)) { XCTAssertEqual(code($0), "bad-hash") }
        // A lead longer than the content.
        var lying = plain; lying[49] = 0; lying[50] = 4 // the lead length field
        XCTAssertThrowsError(try decodePlaintext(lying)) { XCTAssertEqual(code($0), "lead-too-long") }
        // Losing padding is fine; losing the manifest's fields is not.
        var truncated = plain
        truncated.removeLast(100)
        XCTAssertNoThrow(try decodePlaintext(truncated))
        truncated.removeLast(20)
        XCTAssertThrowsError(try decodePlaintext(truncated)) { XCTAssertEqual(code($0), "truncated") }

        // A data frame.
        let data = try encodeData(index: 1, count: 2, chunk: [9, 9], plaintextLength: capacity.plaintextBytes)
        guard case .data(let d) = try decodePlaintext(data) else { return XCTFail("data expected") }
        XCTAssertEqual(d.chunk, [9, 9])
        XCTAssertEqual(d.index, 1)
        var badData = data
        badData[0] = 0; badData[1] = 0 // index 0 is the manifest
        XCTAssertThrowsError(try decodePlaintext(badData)) { XCTAssertEqual(code($0), "misplaced-data") }
        badData = data; badData[5] = 0; badData[6] = 0 // a chunk of length 0
        XCTAssertThrowsError(try decodePlaintext(badData)) { XCTAssertEqual(code($0), "bad-chunk-length") }
        badData = data; badData[5] = 0x10; badData[6] = 1 // 4097 bytes: over the bound
        XCTAssertThrowsError(try decodePlaintext(badData)) { XCTAssertEqual(code($0), "bad-chunk-length") }
        badData = data; badData[9] = 1 // inside the padding
        XCTAssertThrowsError(try decodePlaintext(badData)) { XCTAssertEqual(code($0), "bad-padding") }
        badData = data; badData[4] = 7 // an unknown frame type
        XCTAssertThrowsError(try decodePlaintext(badData)) { XCTAssertEqual(code($0), "bad-type") }
    }

    func testStrictUtf8() throws {
        XCTAssertEqual(try StrictUTF8.decode(StrictUTF8.encode("a\u{FEFF}b")), "a\u{FEFF}b")
        XCTAssertEqual(try StrictUTF8.decode([0xEF, 0xBB, 0xBF, 0x61]), "\u{FEFF}a")
        XCTAssertEqual(try StrictUTF8.decode([0x00, 0x41]), "\u{0}A")
        XCTAssertThrowsError(try StrictUTF8.decode([0xff]))
        XCTAssertThrowsError(try StrictUTF8.decode([0xc3])) // truncated
        XCTAssertThrowsError(try StrictUTF8.decode([0xed, 0xa0, 0x80])) // a surrogate
        XCTAssertThrowsError(try StrictUTF8.decode([0xc0, 0x80])) // overlong
        XCTAssertEqual(StrictUTF8.truncate("héllo", maxBytes: 2), "h")
        XCTAssertEqual(StrictUTF8.truncate("héllo", maxBytes: 3), "hé")
        XCTAssertEqual(StrictUTF8.truncate("日本語", maxBytes: 7), "日本")
        XCTAssertEqual(StrictUTF8.byteLength("日本語"), 9)
    }

    func testHex() {
        XCTAssertEqual(Hex.encode([0x00, 0x0f, 0xff]), "000fff")
        XCTAssertEqual(Hex.decode("000fFF"), [0x00, 0x0f, 0xff])
        XCTAssertNil(Hex.decode("0"))
        XCTAssertNil(Hex.decode("0g"))
    }

    func testBigAndLittleEndian() {
        XCTAssertEqual(BigEndian.u64(0x0102030405060708), [1, 2, 3, 4, 5, 6, 7, 8])
        XCTAssertEqual(BigEndian.u64([1, 2, 3, 4, 5, 6, 7, 8], at: 0), 0x0102030405060708)
        XCTAssertEqual(LittleEndian.u32(0x01020304), [4, 3, 2, 1])
        XCTAssertEqual(LittleEndian.u64(1), [1, 0, 0, 0, 0, 0, 0, 0])
    }
}
