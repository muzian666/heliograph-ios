import XCTest
#if canImport(Vision)
import Vision
import CoreImage
#endif
@testable import HeliographCore

final class QREncoderTests: XCTestCase {
    private let alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:")

    /// Random text of the alphanumeric alphabet, exactly `chars` characters long.
    private func alphanumericText(_ chars: Int, seed: inout UInt64) -> String {
        var out = ""
        for _ in 0..<chars {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let byte = UInt8(truncatingIfNeeded: seed >> 33)
            out.append(alphabet[Int(byte) % alphabet.count])
        }
        return out
    }

    /// Reads the format information back out of a matrix and checks its BCH code.
    private func formatBits(_ matrix: QRMatrix) -> (data: Int, valid: Bool)? {
        let size = matrix.size
        func bit(_ x: Int, _ y: Int) -> Int { matrix.isDark(row: y, col: x) ? 1 : 0 }
        var bits = 0
        for i in 0...5 { bits |= bit(8, i) << i }
        bits |= bit(8, 7) << 6
        bits |= bit(8, 8) << 7
        bits |= bit(7, 8) << 8
        for i in 9..<15 { bits |= bit(14 - i, 8) << i }
        let raw = bits ^ 0x5412
        let data = raw >> 10
        var rem = data
        for _ in 0..<10 { rem = (rem << 1) ^ ((rem >> 9) * 0x537) }
        let valid = ((data << 10) | (rem & 0x3FF)) == raw
        // The second copy must say the same.
        var second = 0
        for i in 0..<8 { second |= bit(size - 1 - i, 8) << i }
        for i in 8..<15 { second |= bit(8, size - 15 + i) << i }
        return (data, valid && second == bits)
    }

    /// Reads the version information (versions 7 and up) back out of a matrix.
    private func versionBits(_ matrix: QRMatrix) -> Int? {
        func bit(_ x: Int, _ y: Int) -> Int { matrix.isDark(row: y, col: x) ? 1 : 0 }
        let size = matrix.size
        var bits = 0
        for i in 0..<18 {
            let a = size - 11 + i % 3
            let b = i / 3
            bits |= bit(a, b) << i
        }
        var mirror = 0
        for i in 0..<18 {
            let a = size - 11 + i % 3
            let b = i / 3
            mirror |= bit(b, a) << i
        }
        guard bits == mirror else { return nil }
        var rem = bits >> 12
        for _ in 0..<12 { rem = (rem << 1) ^ ((rem >> 11) * 0x1F25) }
        guard ((bits >> 12) << 12 | (rem & 0xFFF)) == bits else { return nil }
        return bits >> 12
    }

    func testCapacityTableMatchesTheEncoder() throws {
        // The data codewords the encoder assumes must be the ones the web page's table records.
        for version in 1...40 {
            for ecc in ECCLevel.allCases {
                XCTAssertEqual(QRTables.dataCodewords(version: version, ecc: ecc), DATA_CODEWORDS[version]![ECCLevel.allCases.firstIndex(of: ecc)!], "v\(version) \(ecc)")
            }
        }
    }

    func testAlphanumericCapacityMatchesWebTable() throws {
        // Capacity figures from the web page's README, which its own tests verified.
        // v15 H: 223 codewords, 321 characters, frame 214 bytes, 173 plaintext encrypted, 189 plain.
        let v15h = try frameCapacity(version: 15, ecc: .H, encrypted: true)
        XCTAssertEqual(v15h.chars, 321)
        XCTAssertEqual(v15h.frameBytes, 214)
        XCTAssertEqual(v15h.plaintextBytes, 173)
        let v15p = try frameCapacity(version: 15, ecc: .H, encrypted: false)
        XCTAssertEqual(v15p.plaintextBytes, 189)
        let v10m = try frameCapacity(version: 10, ecc: .M, encrypted: true)
        XCTAssertEqual(v10m.frameBytes, 207)
        XCTAssertEqual(v10m.plaintextBytes, 166)
        let v20m = try frameCapacity(version: 20, ecc: .M, encrypted: true)
        XCTAssertEqual(v20m.chars, 970)
        XCTAssertEqual(v20m.frameBytes, 646)
        XCTAssertEqual(v20m.plaintextBytes, 605)
    }

    func testAlignmentPatternPositions() {
        XCTAssertEqual(QRTables.alignmentPatternPositions(version: 1), [])
        XCTAssertEqual(QRTables.alignmentPatternPositions(version: 2), [6, 18])
        XCTAssertEqual(QRTables.alignmentPatternPositions(version: 7), [6, 22, 38])
        XCTAssertEqual(QRTables.alignmentPatternPositions(version: 10), [6, 28, 50])
        XCTAssertEqual(QRTables.alignmentPatternPositions(version: 15), [6, 26, 48, 70])
        XCTAssertEqual(QRTables.alignmentPatternPositions(version: 20), [6, 34, 62, 90])
        XCTAssertEqual(QRTables.alignmentPatternPositions(version: 26), [6, 30, 58, 86, 114])
        XCTAssertEqual(QRTables.alignmentPatternPositions(version: 32), [6, 34, 60, 86, 112, 138])
        XCTAssertEqual(QRTables.alignmentPatternPositions(version: 40), [6, 30, 58, 86, 114, 142, 170])
    }

    func testFormatAndVersionInformationAreConsistent() throws {
        for ecc in ECCLevel.allCases {
            for version in [1, 6, 7, 15, 40] {
                let capacity = try alphanumericChars(version: version, ecc: ecc)
                var seed = UInt64(version * 100 + ecc.formatBits)
                let text = alphanumericText(capacity - 3, seed: &seed)
                let matrix = try QREncoder.encode(text, ecc: ecc)
                XCTAssertEqual(matrix.version, version)
                XCTAssertEqual(matrix.size, version * 4 + 17)
                let format = try XCTUnwrap(formatBits(matrix))
                XCTAssertTrue(format.valid, "format information v\(version) \(ecc)")
                XCTAssertEqual(format.data >> 3, Int(ecc.formatBits))
                XCTAssertEqual(format.data & 7, matrix.mask)
                if version >= 7 { XCTAssertEqual(versionBits(matrix), version) } else { XCTAssertNil(versionBits(matrix).flatMap { $0 != 0 ? $0 : nil }) }
            }
        }
    }

    func testFinderPatternsAndDarkModule() throws {
        let matrix = try QREncoder.encode("HELLO WORLD", ecc: .Q)
        // Finder pattern at the top-left: 7x7 with the centre 3x3 dark and a light ring.
        XCTAssertTrue(matrix.isDark(row: 0, col: 0))
        XCTAssertTrue(matrix.isDark(row: 3, col: 3))
        XCTAssertFalse(matrix.isDark(row: 1, col: 1))
        XCTAssertTrue(matrix.isDark(row: 6, col: 0))
        XCTAssertFalse(matrix.isDark(row: 7, col: 7)) // separator
        XCTAssertTrue(matrix.isDark(row: 0, col: matrix.size - 1))
        XCTAssertTrue(matrix.isDark(row: matrix.size - 1, col: 0))
        // The dark module, at (row 8, col size - 8) in this encoder's orientation... (4v + 9, 8).
        XCTAssertTrue(matrix.isDark(row: matrix.size - 8, col: 8))
    }

    func testRejectsTextOutsideTheAlphabet() {
        XCTAssertThrowsError(try QREncoder.encode("lower case", ecc: .M))
        XCTAssertThrowsError(try QREncoder.encode("", ecc: .M))
        XCTAssertNoThrow(try QREncoder.encode("0123ABC$/", ecc: .M))
    }

    func testOverflow() throws {
        // The largest frame the protocol ever makes fits at version 40 L; one more character does not.
        let capacity = try alphanumericChars(version: 40, ecc: .L)
        var seed: UInt64 = 7
        let full = alphanumericText(capacity, seed: &seed)
        XCTAssertNoThrow(try QREncoder.encode(full, ecc: .L))
        XCTAssertThrowsError(try QREncoder.encode(full + "A", ecc: .L)) { error in
            XCTAssertEqual(error as? QREncodeError, .overflow)
        }
    }

    #if canImport(Vision)
    /// Every one of the 160 combinations, read back by Apple's own decoder.
    func testVisionReadsEveryVersionAndLevel() throws {
        var seed: UInt64 = 42
        var failures: [String] = []
        for version in 1...40 {
            for ecc in ECCLevel.allCases {
                let capacity = try alphanumericChars(version: version, ecc: ecc)
                let text = alphanumericText(max(1, capacity - 7), seed: &seed)
                let matrix = try QREncoder.encode(text, ecc: ecc)
                XCTAssertEqual(matrix.version, version, "the text was sized for v\(version) \(ecc)")
                let image = matrix.render(pixelsPerModule: 4)
                let request = VNDetectBarcodesRequest()
                request.symbologies = [.qr]
                try VNImageRequestHandler(cgImage: image).perform([request])
                let payload = request.results?.first?.payloadStringValue
                if payload != text { failures.append("v\(version) \(ecc): \(payload == nil ? "not found" : "wrong text")") }
            }
        }
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    /// A frame that fills the code to the last byte, at the protocol's default settings.
    func testVisionReadsAFullFrame() throws {
        let capacity = try frameCapacity(version: 15, ecc: .H, encrypted: false)
        var seed: UInt64 = 99
        let frameText = alphanumericText(capacity.chars, seed: &seed)
        XCTAssertEqual(frameText.count, capacity.chars)
        let matrix = try QREncoder.encode(frameText, ecc: .H)
        XCTAssertEqual(matrix.version, 15)
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try VNImageRequestHandler(cgImage: matrix.render(pixelsPerModule: 3)).perform([request])
        XCTAssertEqual(request.results?.first?.payloadStringValue, frameText)
    }
    #endif
}
