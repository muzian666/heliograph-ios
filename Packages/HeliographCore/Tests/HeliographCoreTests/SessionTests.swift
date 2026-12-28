import XCTest
@testable import HeliographCore

/// A clock the tests move by hand.
final class TestClock {
    var current = Date(timeIntervalSince1970: 1_700_000_000)
    func advance(_ seconds: TimeInterval) { current = current.addingTimeInterval(seconds) }
    var now: () -> Date { { self.current } }
}

/// What a receiver reported during a test.
@MainActor
final class ReceiverLog {
    var items: [ReceivedItem] = []
    var progress: [TransferSnapshot] = []
    var failures: [TransferFailure] = []
    var notices: [ReceiverNotice] = []
    var required = 0
    var rejected = 0
    var accepted = 0
    var forgot = 0

    func attach(_ receiver: ReceiverSession) {
        receiver.onComplete = { [weak self] in self?.items.append($0) }
        receiver.onProgress = { [weak self] in self?.progress.append($0) }
        receiver.onError = { [weak self] in self?.failures.append($0) }
        receiver.onNotice = { [weak self] in self?.notices.append($0) }
        receiver.onPassphraseRequired = { [weak self] _ in self?.required += 1 }
        receiver.onPassphraseRejected = { [weak self] _ in self?.rejected += 1 }
        receiver.onPassphraseAccepted = { [weak self] _ in self?.accepted += 1 }
        receiver.onForget = { [weak self] _ in self?.forgot += 1 }
    }
}

/// Holds a key derivation until the test lets it go, and says when it is being held.
private actor DerivationGate {
    private var held: CheckedContinuation<Void, Never>?
    private var watchers: [CheckedContinuation<Void, Never>] = []
    private var isHolding = false

    func hold() async {
        isHolding = true
        for watcher in watchers { watcher.resume() }
        watchers = []
        await withCheckedContinuation { held = $0 }
    }

    func waitUntilHeld() async {
        guard !isHolding else { return }
        await withCheckedContinuation { watchers.append($0) }
    }

    func release() {
        held?.resume()
        held = nil
    }
}

@MainActor
final class SessionTests: XCTestCase {
    private let passphrase = "MPFX-EKB3-VBW5-5HJX"

    /// Every frame text of a transfer made by a real sender.
    private func frames(kind: ContentKind, name: String? = nil, content: [UInt8], passphrase: String?, version: Int = 15, ecc: ECCLevel = .H,
                        allowWeak: Bool = false) async throws -> (SenderSession, [String]) {
        let session = try await SenderSession.create(SenderInput(kind: kind, name: name, bytes: content, passphrase: passphrase, version: version, ecc: ecc, allowWeakPassphrase: allowWeak, allowUnencrypted: passphrase == nil))
        let texts = try (0..<session.frameCount).map { try session.frameText(index: $0) }
        return (session, texts)
    }

    private func feed(_ receiver: ReceiverSession, _ texts: [String]) async {
        for text in texts { await receiver.ingestText(text) }
    }

    func testEncryptedTextRoundTripInAnyOrderWithNoise() async throws {
        let content = StrictUTF8.encode(String(repeating: "隔离网络 transfer №", count: 120)) // about 2.6 KiB
        let (sender, texts) = try await frames(kind: .text, content: content, passphrase: passphrase)
        XCTAssertGreaterThan(texts.count, 8)
        let receiver = ReceiverSession()
        let log = ReceiverLog()
        log.attach(receiver)
        receiver.setPassphrase(passphrase)
        // Reverse order, every frame twice, with foreign codes and a code from another transfer in between.
        let (other, otherTexts) = try await frames(kind: .text, content: StrictUTF8.encode("some other transfer"), passphrase: "another-passphrase")
        XCTAssertNotEqual(otherTexts[0], texts[0])
        var stream = [String]()
        for text in texts.reversed() {
            stream.append("https://example.invalid/")
            stream.append(text)
            stream.append(text)
        }
        stream.append(otherTexts[0])
        await feed(receiver, stream)
        XCTAssertEqual(log.items.count, 1)
        let item = log.items[0]
        XCTAssertEqual(item.kind, .text)
        XCTAssertEqual(item.bytes, content)
        XCTAssertEqual(item.name, "")
        XCTAssertEqual(item.sha256, sender.hashHex)
        XCTAssertEqual(item.fingerprint, sender.checkHex)
        XCTAssertEqual(item.fingerprint, try checkCodeHex(CheckCodeFields(kind: .text, nameBytes: [], size: UInt64(content.count), contentHash: Cipher.sha256(content))))
        XCTAssertTrue(item.encrypted)
        XCTAssertFalse(item.legacyCheck)
        XCTAssertEqual(log.failures, [])
        XCTAssertEqual(log.rejected, 0)
        // The other transfer was tried against this passphrase and did not open: it waits, with nothing of it stored.
        XCTAssertEqual(receiver.pending().count, 1)
        XCTAssertEqual(receiver.pending().first?.state, .active)
        XCTAssertEqual(receiver.pending().first?.hasManifest, false)
        sender.dispose()
        other.dispose()
    }

    func testFileRoundTripKeepsNameAndCheckCode() async throws {
        var content = [UInt8](repeating: 0, count: 1500)
        for i in 0..<content.count { content[i] = UInt8(truncatingIfNeeded: i &* 7 &+ 3) }
        var generator = XCTestGenerator(seed: 1)
        for (version, ecc) in [(20, ECCLevel.Q), (10, .M), (40, .L), (15, .H)] {
            let (sender, texts) = try await frames(kind: .file, name: "wallet-addresses.txt", content: content, passphrase: passphrase, version: version, ecc: ecc)
            let receiver = ReceiverSession()
            let log = ReceiverLog()
            log.attach(receiver)
            receiver.setPassphrase(passphrase.lowercased()) // case does not matter
            await feed(receiver, texts.shuffled(using: &generator))
            XCTAssertEqual(log.items.count, 1, "v\(version) \(ecc)")
            let item = log.items[0]
            XCTAssertEqual(item.kind, .file)
            XCTAssertEqual(item.name, "wallet-addresses.txt")
            XCTAssertEqual(item.bytes, content)
            XCTAssertEqual(item.fingerprint, sender.checkHex)
            XCTAssertEqual(sender.name, "wallet-addresses.txt")
            XCTAssertEqual(log.failures, [])
            sender.dispose()
        }
    }

    func testPlainRoundTripNeedsNoPassphrase() async throws {
        let content = StrictUTF8.encode("a wallet address: bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq")
        let (sender, texts) = try await frames(kind: .text, content: content, passphrase: nil)
        XCTAssertEqual(texts.count, 1)
        XCTAssertFalse(sender.encrypted)
        XCTAssertEqual(sender.kdfId, .none)
        // The content can simply be read out of the frame.
        let frame = try XCTUnwrap(base45Decode(texts[0]))
        XCTAssertEqual(frame[4], 0)
        XCTAssertEqual(Array(frame[21..<25]), [0, 0, 0, 0])
        let receiver = ReceiverSession()
        let log = ReceiverLog()
        log.attach(receiver)
        await feed(receiver, texts)
        XCTAssertEqual(log.items.count, 1)
        XCTAssertFalse(log.items[0].encrypted)
        XCTAssertEqual(log.items[0].bytes, content)
        XCTAssertEqual(log.items[0].fingerprint, sender.checkHex)
        XCTAssertEqual(log.required, 0)
        sender.dispose()
    }

    func testCheckCodeDependsOnTheTransferAlone() async throws {
        let content = StrictUTF8.encode("the same content, sent many ways")
        var codes = Set<String>()
        for passphrase in [self.passphrase, "a-different-one", nil] as [String?] {
            for (version, ecc) in [(10, ECCLevel.L), (15, .H), (26, .M), (40, .L)] {
                let (sender, _) = try await frames(kind: .text, content: content, passphrase: passphrase, version: version, ecc: ecc)
                codes.insert(sender.checkHex)
                sender.dispose()
            }
        }
        XCTAssertEqual(codes.count, 1)
        // A file with the same content has another code, and so has the file under another name.
        let (file, _) = try await frames(kind: .file, name: "notes.bin", content: content, passphrase: nil)
        XCTAssertNotEqual(file.checkHex, codes.first)
        let (renamed, _) = try await frames(kind: .file, name: "other.bin", content: content, passphrase: nil)
        XCTAssertNotEqual(renamed.checkHex, file.checkHex)
        file.dispose()
        renamed.dispose()
    }

    /// Every frame encrypts to the same bytes however often it is shown, and no two share a nonce.
    func testFramesAreStableAcrossLoops() async throws {
        let content = randomBytes(3000)
        let (sender, _) = try await frames(kind: .file, name: "blob.bin", content: content, passphrase: passphrase)
        XCTAssertGreaterThan(sender.frameCount, 8) // more frames than the cache holds
        let first = try (0..<sender.frameCount).map { try sender.frameBytes(index: $0) }
        // Loop several times, in the order the stage shows them.
        for _ in 0..<3 {
            for i in 0..<sender.frameCount {
                XCTAssertEqual(try sender.frameBytes(index: i), first[i], "frame \(i) must be the same every time")
            }
        }
        var nonces = Set<[UInt8]>()
        for frame in first { nonces.insert(Array(frame[21..<25])) }
        XCTAssertEqual(nonces.count, sender.frameCount)
        // The frame is exactly as long as the code can carry, and the first 25 bytes are the header.
        let capacity = sender.capacity
        for frame in first {
            XCTAssertEqual(frame.count, capacity.frameBytes)
            XCTAssertEqual(Array(frame[0..<5]), [0x51, 0x54, 0x58, 0x02, 0x02])
        }
        sender.dispose()
        XCTAssertThrowsError(try sender.frameBytes(index: 0))
    }

    func testTamperedEncryptedFramesAreRefused() async throws {
        let content = StrictUTF8.encode("tamper test")
        let (sender, texts) = try await frames(kind: .text, content: content, passphrase: passphrase)
        let frame = try XCTUnwrap(base45Decode(texts[0]))
        // Changing any one byte of the frame must stop it from being received as that frame.
        for i in [0, 3, 4, 5, 12, 21, 24, 25, 26, frame.count / 2, frame.count - 17, frame.count - 1] {
            var changed = frame
            changed[i] ^= 0x01
            let receiver = ReceiverSession()
            let log = ReceiverLog()
            log.attach(receiver)
            receiver.setPassphrase(passphrase)
            await receiver.ingestText(encodeFrameText(changed))
            XCTAssertTrue(log.items.isEmpty, "byte \(i) was changed and the frame was still accepted")
        }
        // Three frames that do not open, without a single success, say "wrong passphrase" once.
        let receiver = ReceiverSession()
        let log = ReceiverLog()
        log.attach(receiver)
        receiver.setPassphrase(passphrase)
        for i in 0..<5 {
            var forged = frame
            forged[frame.count - 1] ^= UInt8(i + 1)
            await receiver.ingestText(encodeFrameText(forged))
        }
        XCTAssertEqual(log.rejected, 1)
        XCTAssertEqual(log.items.count, 0)
        XCTAssertEqual(receiver.pending().first?.state, .rejected)
        // The frames were forged, not under another passphrase: the real frame picks the transfer up again.
        await receiver.ingestText(texts[0])
        XCTAssertEqual(log.accepted, 1)
        XCTAssertEqual(log.items.count, 1)
        XCTAssertEqual(log.items[0].bytes, content)
        sender.dispose()
    }

    func testWrongPassphraseIsReportedOnceAndTheRightOneWorks() async throws {
        let (sender, texts) = try await frames(kind: .text, content: StrictUTF8.encode("secret message"), passphrase: passphrase)
        let receiver = ReceiverSession()
        let log = ReceiverLog()
        log.attach(receiver)
        receiver.setPassphrase("WRONG-PASS-PHRASE-1234")
        // The same frame several times: it is not accepted, so it is retried, and the rejection is said once.
        for _ in 0..<5 { await receiver.ingestText(texts[0]) }
        XCTAssertEqual(log.items.count, 0)
        XCTAssertEqual(log.rejected, 1)
        // The right passphrase, typed in another form, carries on the same transfer.
        receiver.setPassphrase("mpfx ekb3 vbw5 5hjx")
        await receiver.ingestText(texts[0])
        XCTAssertEqual(log.items.count, 1)
        sender.dispose()
    }

    func testPassphraseFormsAgree() async throws {
        let content = StrictUTF8.encode("case and symbols do not count")
        // Full-width letters and digits, as a Chinese IME types them.
        let (sender, texts) = try await frames(kind: .text, content: content, passphrase: "ｍｐｆｘ－ｅｋｂ３－ｖｂｗ５－５ｈｊｘ")
        let receiver = ReceiverSession()
        let log = ReceiverLog()
        log.attach(receiver)
        receiver.setPassphrase("MpFxEkB3VbW55HjX")
        await feed(receiver, texts)
        XCTAssertEqual(log.items.count, 1)
        XCTAssertEqual(log.items[0].bytes, content)
        sender.dispose()
    }

    /// Frames of the first version: KDF id 01 derives from the text as typed, and protocol version 1 shows the plain content hash.
    func testLegacyFramesAreStillReceived() async throws {
        let content = StrictUTF8.encode("from the first version")
        let typed = "Case-Matters-Here"
        let legacyFrame = try buildEncryptedFrame(passphrase: typed, salt: randomBytes(16), protocolVersion: 1, kdfId: .argon2idV1, content: content)
        let receiver = ReceiverSession()
        let log = ReceiverLog()
        log.attach(receiver)
        // Another case is another passphrase to the first version.
        receiver.setPassphrase(typed.lowercased())
        for _ in 0..<3 { await receiver.ingestText(encodeFrameText(legacyFrame)) }
        XCTAssertEqual(log.items.count, 0)
        XCTAssertEqual(log.rejected, 1)
        XCTAssertEqual(receiver.snapshot().first?.kdfId, .argon2idV1)
        // Typed exactly, it opens; the check code is the content hash, as the old screen showed it.
        receiver.setPassphrase(typed)
        await receiver.ingestText(encodeFrameText(legacyFrame))
        XCTAssertEqual(log.items.count, 1)
        let item = log.items[0]
        XCTAssertEqual(item.bytes, content)
        XCTAssertTrue(item.legacyCheck)
        XCTAssertEqual(item.fingerprint, item.sha256)
        XCTAssertEqual(item.fingerprint, sha256Hex(content))
        // The current form does not open a legacy frame and the other way round.
        let current = try buildEncryptedFrame(passphrase: typed, salt: randomBytes(16), protocolVersion: 2, kdfId: .argon2idV2, content: content)
        let receiver2 = ReceiverSession()
        let log2 = ReceiverLog()
        log2.attach(receiver2)
        receiver2.setPassphrase(typed)
        await receiver2.ingestText(encodeFrameText(current))
        XCTAssertEqual(log2.items.count, 1)
        XCTAssertFalse(log2.items[0].legacyCheck)
        // A frame with its KDF id changed does not open at all: the id is authenticated.
        var relabelled = current
        relabelled[4] = 0x01
        let receiver3 = ReceiverSession()
        let log3 = ReceiverLog()
        log3.attach(receiver3)
        receiver3.setPassphrase(typed)
        await receiver3.ingestText(encodeFrameText(relabelled))
        XCTAssertEqual(log3.items.count, 0)
    }

    func testSpecificationFramesAreReceived() async throws {
        // Each vector frame goes into a receiver of its own: the three share a salt, so they are one transfer to a receiver.
        let encrypted = ReceiverSession()
        let log = ReceiverLog()
        log.attach(encrypted)
        encrypted.setPassphrase(Vectors.passphrase)
        await encrypted.ingestText(encodeFrameText(Vectors.bytes(Vectors.encryptedFrameV2)))
        XCTAssertEqual(log.items.count, 1)
        XCTAssertEqual(log.items[0].bytes, StrictUTF8.encode(Vectors.interopText))
        XCTAssertEqual(log.items[0].sha256, Vectors.interopContentHash)
        XCTAssertEqual(log.items[0].fingerprint, Vectors.interopCheckAsText)
        XCTAssertFalse(log.items[0].legacyCheck)
        XCTAssertTrue(log.items[0].encrypted)

        let legacy = ReceiverSession()
        let logLegacy = ReceiverLog()
        logLegacy.attach(legacy)
        legacy.setPassphrase(Vectors.passphrase)
        await legacy.ingestText(encodeFrameText(Vectors.bytes(Vectors.encryptedFrameV1)))
        XCTAssertEqual(logLegacy.items.count, 1)
        XCTAssertEqual(logLegacy.items[0].fingerprint, Vectors.interopContentHash)
        XCTAssertTrue(logLegacy.items[0].legacyCheck)

        let plain = ReceiverSession()
        let logPlain = ReceiverLog()
        logPlain.attach(plain)
        await plain.ingestText(encodeFrameText(Vectors.bytes(Vectors.plainFrame)))
        XCTAssertEqual(logPlain.items.count, 1)
        XCTAssertFalse(logPlain.items[0].encrypted)
        // The plain vector is of protocol version 1, so its sender showed the plain content hash.
        XCTAssertTrue(logPlain.items[0].legacyCheck)
        XCTAssertEqual(logPlain.items[0].fingerprint, Vectors.interopContentHash)

        // Codes from a newer version are reported, and nothing is attempted.
        var newer = Vectors.bytes(Vectors.encryptedFrameV2)
        newer[3] = 0x09
        await encrypted.ingestText(encodeFrameText(newer))
        var newerKdf = newer
        newerKdf[3] = 0x02
        newerKdf[4] = 0x09
        await encrypted.ingestText(encodeFrameText(newerKdf))
        XCTAssertEqual(log.notices, [.unsupportedVersion, .unsupportedKdf])
        XCTAssertEqual(log.items.count, 1)
    }

    /// Unencrypted frames prove nothing, so they may never spoil a transfer.
    func testPlainFramesCannotSpoilAnEncryptedTransfer() async throws {
        let content = StrictUTF8.encode("the real content of the transfer")
        let (sender, texts) = try await frames(kind: .text, content: content, passphrase: passphrase)
        let salt = Array(try XCTUnwrap(base45Decode(texts[0]))[5..<21])
        let receiver = ReceiverSession()
        let log = ReceiverLog()
        log.attach(receiver)
        receiver.setPassphrase(passphrase)
        // Before any authenticated frame: a forged plain frame with the transfer's salt is read...
        let forged = try buildPlainFrame(salt: salt, content: StrictUTF8.encode(String(repeating: "forged content ", count: 20)), version: 15, ecc: .H)
        await receiver.ingestText(encodeFrameText(forged))
        XCTAssertEqual(receiver.pending().first?.kdfId, KdfId.none)
        XCTAssertEqual(receiver.pending().first?.size, 15 * 20)
        // ...and the real frame then throws the forgery out and completes the real transfer.
        await receiver.ingestText(texts[0])
        XCTAssertEqual(log.items.count, 1)
        XCTAssertEqual(log.items[0].bytes, content)
        XCTAssertTrue(log.items[0].encrypted)
        // Once it is over, the transfer pays no attention to plain frames of its salt.
        await receiver.ingestText(encodeFrameText(forged))
        XCTAssertEqual(log.items.count, 1)
        sender.dispose()
    }

    func testAuthenticatedFrameTakesOverFromPlainOnes() async throws {
        let content = StrictUTF8.encode("arrives encrypted in the end")
        let salt = randomBytes(16)
        // A plain transfer of several frames, of which only the first is shown: it has begun and waits.
        let standIn = StrictUTF8.encode(String(repeating: "plain stand-in ", count: 30))
        let forged = try buildPlainFrame(salt: salt, content: standIn, version: 10, ecc: .M)
        let real = try buildEncryptedFrame(passphrase: "take-over-pass", salt: salt, content: content)
        let receiver = ReceiverSession()
        let log = ReceiverLog()
        log.attach(receiver)
        receiver.setPassphrase("take-over-pass")
        await receiver.ingestText(encodeFrameText(forged))
        XCTAssertEqual(receiver.pending().first?.size, standIn.count)
        XCTAssertEqual(receiver.pending().first?.kdfId, KdfId.none)
        // The authenticated frame proves the transfer is encrypted: what the plain frames stored is forgotten.
        await receiver.ingestText(encodeFrameText(real))
        XCTAssertEqual(log.items.count, 1)
        XCTAssertEqual(log.items[0].bytes, content)
        XCTAssertTrue(log.items[0].encrypted)
        // And a plain frame shown afterwards is ignored for good.
        await receiver.ingestText(encodeFrameText(forged))
        XCTAssertEqual(log.items.count, 1)
        XCTAssertEqual(receiver.pending().count, 0)
    }

    /// A forged clear transfer that is already over — arrived, or failed — must not keep the real
    /// frames out: an authenticated frame of its salt takes the transfer over. One forged frame in
    /// the clear is a transfer all by itself, and it used to be over for its salt for good.
    func testAForgedClearTransferThatIsOverDoesNotKeepTheRealFramesOut() async throws {
        let content = StrictUTF8.encode("the real content, one frame long")
        let (sender, texts) = try await frames(kind: .text, content: content, passphrase: passphrase, version: 20, ecc: .M)
        XCTAssertEqual(texts.count, 1, "the real transfer is one frame, as a forged one can be")
        let salt = Array(try XCTUnwrap(base45Decode(texts[0]))[5..<21])
        let standIn = StrictUTF8.encode("forged stand-in content, by whoever photographed the codes")
        // The forgery arrives: its content is what its manifest says.
        let arrived = try buildPlainFrame(salt: salt, content: standIn, version: 20, ecc: .M)
        // The forgery fails: its content is not what its manifest claims.
        let clear = try frameCapacity(version: 20, ecc: .M, encrypted: false)
        let lying = try encodeManifest(count: 1, kind: .text, nameBytes: [], size: UInt64(standIn.count), hash: randomBytes(32), lead: standIn, plaintextLength: clear.plaintextBytes)
        let failed = try buildFrame(header: buildHeader(salt: salt, nonce: plainNonceForIndex(0), kdfId: .none), body: lying, frameLength: clear.frameBytes)

        for (forged, outcome, failures) in [(encodeFrameText(arrived), TransferState.complete, []), (encodeFrameText(failed), .failed, [TransferFailure.hashMismatch])] {
            let receiver = ReceiverSession()
            let log = ReceiverLog()
            log.attach(receiver)
            receiver.setPassphrase(passphrase)
            // The forgery is received as what it claims to be, or fails.
            await receiver.ingestText(forged)
            XCTAssertEqual(receiver.snapshot().first?.state, outcome)
            XCTAssertEqual(log.failures, failures)
            let delivered = outcome == .complete ? 1 : 0
            XCTAssertEqual(log.items.count, delivered)
            if let item = log.items.first {
                XCTAssertFalse(item.encrypted)
                XCTAssertEqual(item.bytes, standIn)
            }
            // The real frame of the same salt takes the transfer over.
            await feed(receiver, texts)
            XCTAssertEqual(log.items.count, delivered + 1, "each transfer is delivered once")
            let real = try XCTUnwrap(log.items.last)
            XCTAssertEqual(real.bytes, content, "and the real transfer arrives all the same")
            XCTAssertTrue(real.encrypted)
            XCTAssertEqual(receiver.snapshot().first?.state, .complete)
            XCTAssertNil(receiver.snapshot().first?.failure)
            // Over and done with: the forged frame is paid no more attention.
            await receiver.ingestText(forged)
            XCTAssertEqual(log.items.count, delivered + 1)
        }
        sender.dispose()
    }

    /// A real frame may be waiting for its key while a forged clear transfer finishes under the same
    /// salt. The real frame then takes the transfer back, instead of finding a manifest already there.
    func testAClearTransferFinishedWhileARealFrameWaitsForItsKeyIsTakenBack() async throws {
        let content = StrictUTF8.encode("the real content, one frame long")
        let (sender, texts) = try await frames(kind: .text, content: content, passphrase: passphrase, version: 20, ecc: .M)
        XCTAssertEqual(texts.count, 1)
        let salt = Array(try XCTUnwrap(base45Decode(texts[0]))[5..<21])
        let standIn = StrictUTF8.encode("forged stand-in content")
        let forged = try buildPlainFrame(salt: salt, content: standIn, version: 20, ecc: .M)
        // A derivation the test holds, and lets go of, by hand.
        let gate = DerivationGate()
        let receiver = ReceiverSession(kdf: { password, salt in
            await gate.hold()
            return try await ReceiverSession.defaultKDF(password, salt)
        })
        let log = ReceiverLog()
        log.attach(receiver)
        receiver.setPassphrase(passphrase)
        let real = Task { @MainActor in await receiver.ingestText(texts[0]) }
        await gate.waitUntilHeld()
        // Meanwhile the forged frame arrives, and the clear finishes the transfer.
        await receiver.ingestText(encodeFrameText(forged))
        XCTAssertEqual(log.items.count, 1)
        XCTAssertEqual(log.items[0].bytes, standIn)
        XCTAssertEqual(receiver.snapshot().first?.state, .complete)
        // Let the key come: the real frame takes the transfer back and completes it again.
        await gate.release()
        let item = await real.value
        XCTAssertEqual(item?.bytes, content)
        XCTAssertEqual(item?.encrypted, true)
        XCTAssertEqual(log.items.count, 2, "each transfer is delivered once")
        XCTAssertEqual(receiver.snapshot().first?.state, .complete)
        XCTAssertNil(receiver.snapshot().first?.failure)
        sender.dispose()
    }

    func testMalformedPlainFramesAreDroppedOnTheSpot() async throws {
        // A plain transfer of four frames that is waiting for its data frames.
        let content = StrictUTF8.encode(String(repeating: "x", count: 400))
        let salt = randomBytes(16)
        let manifest = try buildPlainFrame(salt: salt, content: content, version: 10, ecc: .M)
        let receiver = ReceiverSession()
        let log = ReceiverLog()
        log.attach(receiver)
        await receiver.ingestText(encodeFrameText(manifest))
        XCTAssertEqual(receiver.pending().count, 1)
        XCTAssertEqual(receiver.pending().first?.totalDataFrames, 3)
        // A data frame with padding that is not zero, one that claims another frame count, one that lies about its length.
        var badPadding = try buildPlainFrame(salt: salt, content: content, index: 1, version: 10, ecc: .M)
        badPadding[badPadding.count - 1] = 1
        await receiver.ingestText(encodeFrameText(badPadding))
        let otherCount = try buildPlainFrame(salt: salt, content: content, index: 1, count: 9, version: 10, ecc: .M)
        await receiver.ingestText(encodeFrameText(otherCount))
        var lying = try buildPlainFrame(salt: salt, content: content, index: 1, version: 10, ecc: .M)
        lying[25 + 5] = 0x10 // chunk length 4097
        await receiver.ingestText(encodeFrameText(lying))
        XCTAssertEqual(log.notices, [.malformedFrame, .malformedFrame, .malformedFrame])
        XCTAssertEqual(log.failures, [])
        XCTAssertEqual(receiver.pending().first?.receivedDataFrames, 0, "the transfer is exactly as it was")
        // The real data frames complete it.
        for index in 1...3 {
            let data = try buildPlainFrame(salt: salt, content: content, index: index, version: 10, ecc: .M)
            await receiver.ingestText(encodeFrameText(data))
        }
        XCTAssertEqual(log.items.count, 1)
        XCTAssertEqual(log.items[0].bytes, content)
    }

    /// Transfers that have proved nothing make room when the table is full, and are forgotten after two minutes.
    func testUnprovenTransfersMakeRoomAndAreSwept() async throws {
        let clock = TestClock()
        let receiver = ReceiverSession(now: clock.now)
        let log = ReceiverLog()
        log.attach(receiver)
        var frames: [[UInt8]] = []
        for i in 0..<6 {
            let frame = try buildPlainFrame(salt: [UInt8](repeating: UInt8(i + 1), count: 16), content: StrictUTF8.encode(String(repeating: "w", count: 300)), version: 10, ecc: .M)
            frames.append(frame)
            await receiver.ingestText(encodeFrameText(frame))
        }
        // These have stored content, so they have begun and keep their places...
        XCTAssertEqual(receiver.pending().count, 6)
        let seventh = try buildPlainFrame(salt: [UInt8](repeating: 0x77, count: 16), content: StrictUTF8.encode(String(repeating: "s", count: 300)), version: 10, ecc: .M)
        await receiver.ingestText(encodeFrameText(seventh))
        XCTAssertEqual(log.notices, [.busy], "every place is taken by a transfer that has begun")
        XCTAssertEqual(receiver.pending().count, 6)
        // ...until fifteen minutes pass without a frame.
        clock.advance(15 * 60 + 1)
        await receiver.ingestText(encodeFrameText(seventh))
        XCTAssertEqual(log.forgot, 6)
        XCTAssertEqual(receiver.pending().count, 1)

        // Transfers waiting for a passphrase have proved nothing: the oldest of them makes room at once.
        let waiting = ReceiverSession(now: clock.now)
        let logWaiting = ReceiverLog()
        logWaiting.attach(waiting)
        for i in 0..<7 {
            let frame = try buildEncryptedFrame(passphrase: "never-typed", salt: [UInt8](repeating: UInt8(i + 1), count: 16), content: StrictUTF8.encode("waiting"))
            await waiting.ingestText(encodeFrameText(frame))
        }
        XCTAssertEqual(waiting.pending().count, 6)
        XCTAssertEqual(logWaiting.forgot, 1)
        XCTAssertEqual(logWaiting.notices, [])
        // Two minutes without a frame, and what has proved nothing is gone.
        clock.advance(121)
        XCTAssertTrue(waiting.pending().isEmpty)
        XCTAssertEqual(logWaiting.forgot, 7)
    }

    func testLockForgetsWhatHasNotArrived() async throws {
        let clock = TestClock()
        let receiver = ReceiverSession(now: clock.now)
        let log = ReceiverLog()
        log.attach(receiver)
        let content = StrictUTF8.encode(String(repeating: "y", count: 300))
        let (sender, texts) = try await frames(kind: .text, content: content, passphrase: passphrase, version: 10, ecc: .M)
        receiver.setPassphrase(passphrase)
        await receiver.ingestText(texts[0])
        XCTAssertEqual(receiver.pending().count, 1)
        clock.advance(700)
        XCTAssertEqual(receiver.pending().count, 1, "a transfer that has begun is kept for fifteen minutes")
        clock.advance(201)
        XCTAssertTrue(receiver.pending().isEmpty)
        // A finished transfer keeps its place after lock(), and its frames shown again are not delivered twice.
        receiver.setPassphrase(passphrase)
        await feed(receiver, texts)
        XCTAssertEqual(log.items.count, 1)
        let (other, otherTexts) = try await frames(kind: .text, content: StrictUTF8.encode(String(repeating: "z", count: 300)), passphrase: "OTHER-PASS-1234-ABCD", version: 10, ecc: .M)
        receiver.setPassphrase("OTHER-PASS-1234-ABCD")
        await receiver.ingestText(otherTexts[0])
        XCTAssertEqual(receiver.pending().count, 1)
        receiver.lock()
        XCTAssertTrue(receiver.pending().isEmpty)
        XCTAssertEqual(receiver.snapshot().count, 1)
        XCTAssertEqual(receiver.snapshot().first?.state, .complete)
        await receiver.ingestText(texts[0])
        XCTAssertEqual(log.items.count, 1)
        sender.dispose()
        other.dispose()
    }

    func testDerivationsAreLimitedAndRunOneAtATime() async throws {
        let clock = TestClock()
        let counter = DerivationCounter()
        let receiver = ReceiverSession(now: clock.now, kdf: { password, salt in try await counter.derive(password, salt) })
        let log = ReceiverLog()
        log.attach(receiver)
        receiver.setPassphrase("anything")
        // Eight transfers, one frame each: every new one costs a derivation, and the table of six makes room as it fills.
        for i in 0..<8 {
            let encrypted = try buildEncryptedFrame(passphrase: "anything", salt: [UInt8](repeating: UInt8(i + 1), count: 16), content: StrictUTF8.encode("n\(i)"))
            await receiver.ingestText(encodeFrameText(encrypted))
        }
        var derived = await counter.count
        XCTAssertEqual(derived, 8)
        let busiest = await counter.maxInFlight
        XCTAssertEqual(busiest, 1, "derivations run one at a time")
        XCTAssertEqual(receiver.pending().count, 6)
        // The ninth derivation in the minute is refused, and the transfer is left as it was.
        let ninth = try buildEncryptedFrame(passphrase: "anything", salt: [UInt8](repeating: 0xEE, count: 16), content: StrictUTF8.encode("n9"))
        await receiver.ingestText(encodeFrameText(ninth))
        XCTAssertEqual(log.notices, [.derivationThrottled])
        derived = await counter.count
        XCTAssertEqual(derived, 8)
        let waiting = receiver.pending().first { $0.kdfId == .argon2idV2 && $0.state == .awaitingPassphrase }
        XCTAssertNotNil(waiting, "the ninth transfer waits for its derivation")
        XCTAssertEqual(receiver.pending().count, 6)
        // A minute later it goes through.
        clock.advance(61)
        await receiver.ingestText(encodeFrameText(ninth))
        derived = await counter.count
        XCTAssertEqual(derived, 9)
        XCTAssertEqual(receiver.pending().filter { $0.state == .active }.count, 6)
    }

    func testForgedFramesWithOwnSaltReportThePassphraseOnceAndDeriveOnce() async throws {
        let counter = DerivationCounter()
        let content = StrictUTF8.encode("forgery test")
        let (sender, texts) = try await frames(kind: .text, content: content, passphrase: passphrase)
        // The real derivation, counted, so that the genuine frame can complete the transfer.
        let receiver = ReceiverSession(kdf: { password, salt in
            let key = try await deriveKeyBytes(password: password, salt: salt)
            await counter.record()
            return key
        })
        let log = ReceiverLog()
        log.attach(receiver)
        receiver.setPassphrase(passphrase)
        // Someone who photographed the salt shows three frames that do not open: one complaint, one derivation.
        for i in 0..<3 {
            var forged = try XCTUnwrap(base45Decode(texts[0]))
            forged[forged.count - 1] ^= UInt8(i + 1)
            await receiver.ingestText(encodeFrameText(forged))
        }
        XCTAssertEqual(log.rejected, 1)
        var derived = await counter.count
        XCTAssertEqual(derived, 1)
        // The real frame then completes the transfer without anyone typing anything.
        await receiver.ingestText(texts[0])
        XCTAssertEqual(log.items.count, 1)
        XCTAssertEqual(log.items[0].bytes, content)
        derived = await counter.count
        XCTAssertEqual(derived, 1)
        sender.dispose()
    }

    /// A transfer that lies about its length ends as a failed one, never as a stuck one.
    func testLiesAboutLengthEndAsFailures() async throws {
        let content = StrictUTF8.encode(String(repeating: "abc", count: 100)) // 300 bytes, several frames
        let receiver = ReceiverSession()
        let log = ReceiverLog()
        log.attach(receiver)
        // A manifest that claims more than the limit: dropped on the spot, the frame and not a transfer.
        let oversized = try buildPlainFrame(content: content, version: 10, ecc: .M, claimedSize: UInt64(MAX_PLAINTEXT_BYTES) + 1)
        await receiver.ingestText(encodeFrameText(oversized))
        XCTAssertEqual(log.items.count, 0)
        XCTAssertEqual(log.notices, [.malformedFrame])
        // The frame is dropped and not a transfer: an entry with nothing in it stays until the idle sweep.
        XCTAssertEqual(receiver.pending().count, 1)
        XCTAssertEqual(receiver.pending().first?.hasManifest, false)
        XCTAssertEqual(receiver.pending().first?.receivedDataFrames, 0)
        // The same, authenticated: the transfer is dropped with a failure.
        let passphrase = "length-lies"
        let salt = randomBytes(16)
        let encryptedManifest = try buildEncryptedFrame(passphrase: passphrase, salt: salt, content: content, count: 3, version: 10, ecc: .M, claimedSize: UInt64(MAX_PLAINTEXT_BYTES) + 1)
        receiver.setPassphrase(passphrase)
        await receiver.ingestText(encodeFrameText(encryptedManifest))
        XCTAssertEqual(log.failures, [.tooLarge])
        XCTAssertEqual(receiver.snapshot().filter { $0.state == .failed }.count, 1)
        // A manifest that claims one byte less than the content: the last frame overruns it.
        let salt2 = randomBytes(16)
        let short = try buildEncryptedFrame(passphrase: passphrase, salt: salt2, content: content, count: 3, version: 10, ecc: .M, claimedSize: UInt64(content.count - 1))
        let second = try buildEncryptedFrame(passphrase: passphrase, salt: salt2, content: content, index: 1, count: 3, version: 10, ecc: .M, claimedSize: UInt64(content.count - 1))
        let third = try buildEncryptedFrame(passphrase: passphrase, salt: salt2, content: content, index: 2, count: 3, version: 10, ecc: .M, claimedSize: UInt64(content.count - 1))
        await feed(receiver, [short, second, third].map(encodeFrameText))
        XCTAssertEqual(log.failures, [.tooLarge, .sizeMismatch])
        XCTAssertEqual(log.items.count, 0)
        // And a manifest that claims a frame count that the data frames contradict.
        let salt3 = randomBytes(16)
        let inconsistent = try buildPlainFrame(salt: salt3, content: content, version: 10, ecc: .M)
        let contradicting = try buildPlainFrame(salt: salt3, content: content, index: 1, count: 7, version: 10, ecc: .M)
        await feed(receiver, [inconsistent, contradicting].map(encodeFrameText))
        XCTAssertEqual(log.notices, [.malformedFrame, .malformedFrame])
    }

    func testHashMismatchIsAFailure() async throws {
        let content = StrictUTF8.encode("content whose hash will not match")
        var manifest = try buildPlainFrame(salt: randomBytes(16), content: content, version: 10, ecc: .M)
        // Change the content hash in the manifest so that the assembled content cannot match.
        let hashOffset = 25 + 5 + 1 + 1 + 8 + 1 + 1
        manifest[hashOffset] ^= 0xff
        let receiver = ReceiverSession()
        let log = ReceiverLog()
        log.attach(receiver)
        await receiver.ingestText(encodeFrameText(manifest))
        XCTAssertEqual(log.failures, [.hashMismatch])
        XCTAssertEqual(log.items.count, 0)
        XCTAssertEqual(receiver.snapshot().first?.state, .failed)
    }

    func testSenderRefusesWhatWasNotDecided() async throws {
        let content = StrictUTF8.encode("x")
        do {
            _ = try await SenderSession.create(SenderInput(kind: .text, bytes: content, passphrase: nil, version: 15, ecc: .H))
            XCTFail("no passphrase without the decision")
        } catch { XCTAssertEqual(error as? SenderError, .passphraseRequired) }
        do {
            _ = try await SenderSession.create(SenderInput(kind: .text, bytes: content, passphrase: "password", version: 15, ecc: .H))
            XCTFail("a weak passphrase without confirmation")
        } catch { XCTAssertEqual(error as? SenderError, .weakPassphrase) }
        do {
            _ = try await SenderSession.create(SenderInput(kind: .text, bytes: content, passphrase: "----", version: 15, ecc: .H))
            XCTFail("symbols only")
        } catch { XCTAssertEqual(error as? SenderError, .passphraseRequired) }
        do {
            _ = try await SenderSession.create(SenderInput(kind: .text, bytes: [], passphrase: passphrase, version: 15, ecc: .H))
            XCTFail("empty content")
        } catch { XCTAssertEqual(error as? SenderError, .emptyContent) }
        // Confirmed, the weak passphrase is accepted.
        let session = try await SenderSession.create(SenderInput(kind: .text, bytes: content, passphrase: "password", version: 15, ecc: .H, allowWeakPassphrase: true))
        XCTAssertEqual(session.frameCount, 1)
        session.dispose()
    }

    func testNameIsCutShortWhereTheFrameLeavesNoRoom() async throws {
        let longName = String(repeating: "非常长的文件名-", count: 20) + ".txt"
        let session = try await SenderSession.create(SenderInput(kind: .file, name: longName, bytes: [1, 2, 3], passphrase: nil, version: 15, ecc: .H, allowUnencrypted: true))
        let name = session.name
        XCTAssertLessThan(Array(name.utf8).count, Array(longName.utf8).count)
        XCTAssertLessThanOrEqual(Array(name.utf8).count, 255)
        // The name that goes out is the one the check code is made from.
        XCTAssertEqual(session.checkHex, try checkCodeHex(CheckCodeFields(kind: .file, nameBytes: session.nameBytes, size: 3, contentHash: Cipher.sha256([1, 2, 3]))))
        session.dispose()
    }

    func testReplanningUnderANewSaltIsAnotherTransfer() async throws {
        let content = StrictUTF8.encode(String(repeating: "replan", count: 100))
        let first = try await SenderSession.create(SenderInput(kind: .text, bytes: content, passphrase: passphrase, version: 10, ecc: .M))
        let second = try await SenderSession.create(SenderInput(kind: .text, bytes: content, passphrase: passphrase, version: 26, ecc: .L))
        XCTAssertNotEqual(try first.frameBytes(index: 0)[5..<21], try second.frameBytes(index: 0)[5..<21])
        XCTAssertGreaterThan(first.frameCount, second.frameCount)
        XCTAssertEqual(first.checkHex, second.checkHex)
        first.dispose()
        second.dispose()
    }
}

/// Counts derivations and refuses to run two at a time.
actor DerivationCounter {
    private(set) var count = 0
    private(set) var inFlight = 0
    private(set) var maxInFlight = 0

    func record() {
        count += 1
    }

    /// A stand-in key, after a pause long enough for other frames to ask at the same time.
    func derive(_ password: [UInt8], _ salt: [UInt8]) async throws -> [UInt8] {
        count += 1
        inFlight += 1
        maxInFlight = max(maxInFlight, inFlight)
        try await Task.sleep(nanoseconds: 20_000_000)
        inFlight -= 1
        return Cipher.sha256(password + salt)
    }
}

struct XCTestGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
