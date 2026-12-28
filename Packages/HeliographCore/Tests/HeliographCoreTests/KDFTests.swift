import XCTest
@testable import HeliographCore

final class KDFTests: XCTestCase {
    private func repeatByte(_ b: UInt8, _ n: Int) -> [UInt8] { [UInt8](repeating: b, count: n) }

    func testBlake2bAbc() {
        let digest = Blake2b.hash(Array("abc".utf8), outputLength: 64)
        XCTAssertEqual(Hex.encode(digest), "ba80a53f981c4d0d6a2797b69f12f6e94c212f14685ac4b74b12bb6fdbffa2d17d87c5392aab792dc252d5de4533cc9518d38aa8dbf1925ab92386edd4009923")
        // BLAKE2b-64 of "abc": the standard test vector with a shorter digest.
        XCTAssertEqual(Hex.encode(Blake2b.hash(Array("abc".utf8), outputLength: 32)), "bddd813c634239723171ef3fee98579b94964e3bb1cb3e427262c8c068d52319")
    }

    func testArgon2idRFC9106Vector() throws {
        let start = Date()
        let tag = try argon2id(password: repeatByte(0x01, 32), salt: repeatByte(0x02, 16), memoryKiB: 32, iterations: 3, parallelism: 4, tagLength: 32,
                               secret: repeatByte(0x03, 8), associatedData: repeatByte(0x04, 12))
        XCTAssertEqual(Hex.encode(tag), "0d640df58d78766c08c037a34a8b53c9d01ef0452d75b65eb52520e96b01e659")
        print("argon2 32KiB: \(Date().timeIntervalSince(start)) s")
    }

    func testProtocolProfileVectors() throws {
        let salt = Hex.encode([UInt8](0...15)).isEmpty ? [] : Hex.decode("000102030405060708090a0b0c0d0e0f")!
        let typed = "unit-test pass phrase"
        let start = Date()
        let current = try deriveKeyBytes(password: passwordBytes(typed)!, salt: salt)
        let mid = Date()
        XCTAssertEqual(Hex.encode(current), "14a6498a6a0a0067a67aa586a81a5f5292dd9e4df45159eaef2d3c286d12ee43")
        let legacy = try deriveKeyBytes(password: passwordBytes(typed, kdfId: .argon2idV1)!, salt: salt)
        XCTAssertEqual(Hex.encode(legacy), "83e12a74ac11d4b92c3710f5001ec48999e5d6f8d5b8eb70a4c717f24d5a176c")
        print("argon2 64MiB each: \(mid.timeIntervalSince(start)) s, \(Date().timeIntervalSince(mid)) s")
    }
}
