import XCTest
@testable import HeliographCore

@MainActor
final class PassphraseTests: XCTestCase {
    private func issue(_ input: String) -> PassphraseIssue? { estimateStrength(input).issue }

    /// Estimates pinned against the web page's own, so that both ends rate a passphrase alike.
    func testStrengthMatchesTheWebPage() {
        let cases: [(String, Double, Int, Bool, PassphraseIssue?)] = [
            ("MpFx-EkB3-VbW5-5hjx", 79.267, 4, true, nil),
            ("password", 37.604, 2, false, .common),
            ("12345678", 6.644, 1, false, .common),
            ("aaaa", 9.401, 1, false, .short(min: 8)),
            ("1234abcd", 20.680, 1, false, .weak(bits: 21)),
            ("abcabcabcabc", 18.802, 1, false, .weak(bits: 19)),
            ("Tr0ub4dor&3", 51.699, 2, true, nil),
            ("correct horse battery staple", 117.511, 4, true, nil),
            ("DCBA9876", 20.680, 1, false, .weak(bits: 21)),
            ("999999999", 6.644, 1, false, .weak(bits: 7)),
            ("asdfghjkl", 42.304, 2, false, .weak(bits: 42)),
            ("P@ssw0rd!", 36.189, 2, false, .short(min: 8)),
            ("aaaaaaaaaaaaaaaa", 9.401, 1, false, .weak(bits: 9)),
            ("abcdabcdabcdabcd", 23.502, 1, false, .weak(bits: 24)),
            ("17", 6.644, 1, false, .short(min: 8)),
            ("1234567890123456", 13.288, 1, false, .weak(bits: 13)),
            ("hello world", 47.004, 2, false, .weak(bits: 47)),
        ]
        for (input, bits, score, acceptable, issue) in cases {
            let strength = estimateStrength(input)
            XCTAssertEqual(strength.bits, bits, accuracy: 0.001, input)
            XCTAssertEqual(strength.score, score, input)
            XCTAssertEqual(strength.acceptable, acceptable, input)
            XCTAssertEqual(strength.issue, issue, input)
            XCTAssertEqual(strength.label, "pass.label.\(score)", input)
        }
    }

    func testEmptyAndSymbolsOnly() {
        XCTAssertEqual(issue(""), .empty)
        XCTAssertEqual(issue("   "), .empty)
        XCTAssertEqual(issue("----"), .symbolsOnly)
        XCTAssertEqual(issue("!@#$%^&*()"), .symbolsOnly)
        XCTAssertEqual(estimateStrength("").score, 0)
        XCTAssertEqual(estimateStrength("....").label, "pass.label.0")
    }

    func testNormalisation() {
        XCTAssertEqual(normalizePassphrase("ＭｐＦｘ-ＥｋＢ３-ＶｂＷ５-５ｈｊｘ Ａ１"), "MPFXEKB3VBW55HJXA1")
        XCTAssertEqual(normalizePassphrase("mpfx ekb3 vbw5 5hjx"), "MPFXEKB3VBW55HJX")
        XCTAssertEqual(normalizePassphrase("straße"), "STRASSE")
        XCTAssertEqual(normalizePassphrase("οδός"), "ΟΔΌΣ") // the final sigma becomes a capital sigma; its tonos stays
        // A letter with a combining mark that NFKC cannot compose loses the mark, as letters-and-digits means.
        XCTAssertEqual(normalizePassphrase("٣٤٥"), "٣٤٥") // Arabic-Indic digits are numbers
        XCTAssertEqual(normalizePassphraseLegacy("  ＭｐＦｘ \n"), "MpFx")
        XCTAssertEqual(normalizePassphraseLegacy("MpFx-EkB3-VbW5-5hjx"), "MpFx-EkB3-VbW5-5hjx")
    }

    func testGeneratedPassphrases() {
        var seen = Set<String>()
        for _ in 0..<50 {
            let code = generatePassphrase()
            XCTAssertEqual(code.count, 19)
            XCTAssertTrue(isGeneratedPassphrase(code), code)
            XCTAssertTrue(code.allSatisfy { "ABCDEFGHJKMNPQRSTUVWXYZ23456789-".contains($0) })
            // A random code can, rarely, contain a run such as "AAAA" or "2345", which the
            // estimate discounts as structure, exactly as the web page's does: then it rates a
            // little under the usual 79 bits, never below "strong".
            let strength = estimateStrength(code)
            XCTAssertGreaterThanOrEqual(strength.score, 3, code)
            XCTAssertGreaterThan(strength.bits, 55, code)
            XCTAssertTrue(strength.acceptable, code)
            seen.insert(code)
        }
        XCTAssertGreaterThan(seen.count, 49)
        XCTAssertTrue(isGeneratedPassphrase("MPFXEKB3-VBW55HJX"))
        XCTAssertFalse(isGeneratedPassphrase("mpfxekb3vbw55hjx")) // the pattern is upper case only
        XCTAssertFalse(isGeneratedPassphrase("AAAAAAAABBBBBBBBCCCCCCCC"))
        XCTAssertFalse(isGeneratedPassphrase("MPFX-EKB3-VBW5-5HJ"))
        XCTAssertFalse(isGeneratedPassphrase("MPFX-EKB3-VBW5-5HJXX"))
        XCTAssertFalse(isGeneratedPassphrase("0PFX-EKB3-VBW5-5HJX")) // 0, 1, I, L, O are never generated
    }
}

@MainActor
final class StagingTests: XCTestCase {
    func testAddListVerifyRemove() throws {
        let store = StagingStore()
        var changes = 0
        let cancel = store.subscribe { changes += 1 }
        defer { cancel() }
        let a = try store.add(kind: .text, name: "", bytes: [1, 2, 3], sha256: "aa", encrypted: false)
        let b = try store.add(kind: .file, name: "b.bin", bytes: [4, 5], sha256: "bb", fingerprint: "cc", legacyCheck: true, encrypted: true)
        XCTAssertEqual(changes, 2)
        XCTAssertEqual(store.count(), 2)
        XCTAssertEqual(store.totalBytes(), 5)
        XCTAssertEqual(store.list().map { $0.id }, [b.id, a.id], "newest first")
        XCTAssertFalse(a.verified)
        XCTAssertTrue(try store.markVerified(a.id)!.verified)
        XCTAssertTrue(store.get(a.id)!.verified)
        XCTAssertEqual(changes, 3)
        XCTAssertNil(store.markVerified("missing"))
        XCTAssertFalse(a.encrypted)
        XCTAssertEqual(a.fingerprint, "aa")
        XCTAssertEqual(b.fingerprint, "cc")
        XCTAssertTrue(b.legacyCheck)
        XCTAssertEqual(a.text(), "\u{1}\u{2}\u{3}")
        XCTAssertNil(b.text())
        store.remove(a.id)
        XCTAssertNil(store.get(a.id))
        XCTAssertEqual(a.bytes, [0, 0, 0], "removing zeroes the buffer")
        XCTAssertTrue(a.isReleased)
        XCTAssertEqual(changes, 4)
        XCTAssertEqual(store.count(), 1)
    }

    func testPinsKeepBytesUntilNobodyReadsThem() throws {
        let store = StagingStore()
        let item = try store.add(kind: .text, name: "", bytes: [9, 9, 9], sha256: "x")
        store.pin(item.id)
        store.pin(item.id)
        store.remove(item.id)
        XCTAssertNil(store.get(item.id))
        XCTAssertEqual(item.bytes, [9, 9, 9], "still being read by a sender")
        store.unpin(item.id)
        XCTAssertEqual(item.bytes, [9, 9, 9])
        store.unpin(item.id)
        XCTAssertEqual(item.bytes, [0, 0, 0], "zeroed once nobody reads it")
        // Unpinning what was never pinned does nothing.
        store.unpin(item.id)
        // An item that was never pinned is zeroed at once.
        let other = try store.add(kind: .text, name: "", bytes: [7], sha256: "y")
        store.clear()
        XCTAssertEqual(other.bytes, [0])
    }

    func testLimits() throws {
        let store = StagingStore(limits: StagingLimits(maxItems: 2, maxBytes: 10))
        _ = try store.add(kind: .text, name: "", bytes: [UInt8](repeating: 1, count: 6), sha256: "a")
        _ = try store.add(kind: .text, name: "", bytes: [UInt8](repeating: 2, count: 4), sha256: "b")
        XCTAssertThrowsError(try store.add(kind: .text, name: "", bytes: [1], sha256: "c")) // full by count
        store.clear()
        XCTAssertThrowsError(try store.add(kind: .text, name: "", bytes: [UInt8](repeating: 1, count: 11), sha256: "d")) // full by bytes
        XCTAssertEqual(store.count(), 0)
    }
}
