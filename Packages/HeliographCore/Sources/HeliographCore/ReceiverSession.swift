/**
 * ReceiverSession: reassembles transfers from QR text, in any order.
 *
 *   let receiver = ReceiverSession()
 *   receiver.onComplete = { item in ... }            // item: ReceivedItem
 *   receiver.onProgress = { snapshot in ... }
 *   receiver.setPassphrase(textAsTyped)              // may be called before or after scanning starts
 *   await receiver.ingestText(qrText)                // for every QR code the camera reads
 *   receiver.lock()                                  // on leaving the receiving page: forgets what has not arrived
 *   receiver.dispose()
 *
 * A transfer is encrypted with a passphrase, or not encrypted at all, and
 * every frame says which. An unencrypted frame needs no passphrase: it is read
 * as it is.
 *
 * For an encrypted frame the passphrase is taken as it was typed, in any case
 * and with or without symbols. The frame carries the KDF id it was made with,
 * and the passphrase is brought into the form that id was defined on: the
 * current one, which ignores case and symbols, or the first one, which used
 * the typed text as it was. So a receiver on this version still reads what the
 * first version sent.
 *
 * Encrypted frames are authenticated and decrypted one by one; a frame the
 * passphrase does not open is dropped. Three such failures without a single
 * success mark the transfer as rejected and the passphrase is reported as
 * wrong. The key is kept all the same: the frames that did not open may have
 * been forged by someone who photographed the transfer's salt, and the first
 * frame that really belongs to the transfer then picks it up again by itself.
 *
 * Keys are expensive to derive (Argon2id, 64 MiB), so stray QR codes must not
 * cost much:
 *
 *   - At most 8 derivations a minute, and one at a time, whichever transfer
 *     asks. The limit is looked at before anything of a transfer is touched.
 *   - A transfer keeps a key for each passphrase form a frame of its has asked
 *     for. A frame that claims the other form never costs the transfer the key
 *     that works.
 *   - A transfer that has proved nothing yet, no authenticated frame and no
 *     content in the clear, is owed nothing: two minutes without one of its
 *     frames and it is gone, and when the table is full it is the first to
 *     make room. Transfers are tracked six at a time.
 *   - A transfer that has begun keeps its keys and its decrypted chunks for as
 *     long as its frames keep coming, and for fifteen minutes after the last.
 *
 * A transfer is only delivered when its manifest and every data frame have
 * arrived and the SHA-256 of the assembled content matches the manifest.
 *
 * An unencrypted frame proves nothing about itself: anyone can make one, and
 * the same salt is printed in every frame of a transfer for all to read. So no
 * such frame is ever allowed to spoil a transfer:
 *
 *   - A transfer that has accepted an authenticated frame is that kind of
 *     transfer for good. Frames of any other kind are ignored for it.
 *   - An unencrypted frame that does not hold together is dropped on the spot,
 *     and the transfer is left exactly as it was.
 *   - Whatever unencrypted frames have stored is forgotten the moment an
 *     authenticated frame of the same transfer arrives, and before that frame is
 *     compared with any of it.
 *   - A transfer that is over with nothing but clear content, arrived or
 *     failed, is not over for an authenticated frame of its salt: the frame
 *     takes the transfer over.
 *
 * What cannot be prevented is simpler: an unencrypted frame that does hold
 * together is received as what it claims to be, from whoever shows it. That is
 * what sending without a passphrase means.
 *
 * Nothing here touches storage; everything lives in this object and is
 * discarded by dispose(), or by lock() for what has not arrived yet.
 */

import CryptoKit
import Foundation

public let MAX_PLAINTEXT_BYTES = 64 * 1024 * 1024

public struct ReceiverLimits: Sendable {
    /// Transfers tracked at once; completed ones still absorb repeated frames.
    public var maxTransfers = 6
    /// Argon2id is expensive, so stray QR codes cannot trigger endless derivations.
    public var maxDerivationsPerMinute = 8
    /// Consecutive authentication failures, without a success, that mean "wrong passphrase".
    public var rejectionThreshold = 3
    /// Frames already accepted, to skip the same QR code read several times.
    public var acceptedFrames = 64
    /// Minimum interval between two prompts about the same transfer.
    public var promptInterval: TimeInterval = 1.5
    /// How long a transfer that has proved nothing is kept without one of its frames.
    public var unprovenIdle: TimeInterval = 2 * 60
    /// How long a transfer that has begun is kept without one of its frames, keys and chunks with it.
    public var transferIdle: TimeInterval = 15 * 60

    public init() {}
}

public enum TransferState: String, Sendable {
    case awaitingPassphrase = "awaiting-passphrase"
    case deriving
    case active
    case rejected = "bad-passphrase"
    case assembling
    case complete
    case failed

    var isFinished: Bool { self == .complete || self == .failed }
}

/// The reasons a transfer can be dropped, as the interface translates them.
public enum TransferFailure: String, Sendable {
    case keyDerivationFailed = "key-derivation-failed"
    case malformed
    case inconsistent
    case tooLarge = "too-large"
    case sizeMismatch = "size-mismatch"
    case hashMismatch = "hash-mismatch"
}

/// The receiver's advisory remarks, as the interface translates them.
public enum ReceiverNotice: String, Sendable {
    case unsupportedVersion
    case unsupportedKdf
    case busy
    case derivationThrottled
    case malformedFrame
}

/// What a completed transfer delivers. A file stays out of sight until the user has compared the check code, and so does a text when the interface is set to ask for it.
public struct ReceivedItem {
    public let kind: ContentKind
    public let name: String
    public var bytes: [UInt8]
    public let size: Int
    /// SHA-256 of the content, as lowercase hex.
    public let sha256: String
    /// What the check code is read from on the sending screen, as lowercase hex.
    public let fingerprint: String
    /// True when the sender showed the plain content hash, being on protocol version 1.
    public let legacyCheck: Bool
    /// False when the frames were in the clear, so no passphrase protected them.
    public let encrypted: Bool
    public let receivedAt: Date
}

/// Plain description of a transfer for the interface.
public struct TransferSnapshot: Sendable, Equatable {
    public let id: String
    public let state: TransferState
    /// The kind of the last frame handled: none when the transfer is unencrypted, else the form of the passphrase.
    public let kdfId: KdfId
    /// Whether a frame of this transfer has been authenticated, which fixes its kind.
    public let authenticated: Bool
    public let kind: ContentKind?
    public let name: String
    public let size: Int?
    public let totalDataFrames: Int?
    public let receivedDataFrames: Int
    public let hasManifest: Bool
    /// Fraction of data frames received; 1 once complete.
    public let progress: Double
    public let failure: TransferFailure?
    public let startedAt: Date
    /// When a frame of this transfer was last seen.
    public let lastSeenAt: Date
    public let completedAt: Date?
}

extension DecodedFrame {
    var frameCount: Int {
        switch self {
        case .manifest(let m): return m.count
        case .data(let d): return d.count
        }
    }
}

/// A key with what it needs: the IV prefix that goes with the transfer's salt.
struct KeyMaterial {
    let key: SymmetricKey
    let ivPrefix: [UInt8]
}

/// One transfer as the session tracks it.
final class Transfer {
    let id: String
    let salt: [UInt8]
    let protocolVersion: UInt8
    /// The kind of the last frame handled for this transfer: unencrypted, or the form of the passphrase.
    var kdfId: KdfId
    var state: TransferState = .awaitingPassphrase
    /// One for each passphrase form a frame has asked for.
    var keys: [KdfId: KeyMaterial] = [:]
    /// The form whose key is being derived right now.
    var derivingKdfId: KdfId?
    /// An authenticated frame has been accepted: the transfer is that kind for good.
    var locked = false
    /// What is stored so far came from unencrypted frames, and is owed nothing.
    var unauthenticated = false
    /// Passphrase generation the keys were derived with.
    var epoch = -1
    var count = 0
    var manifest: DecryptedManifest?
    var safeName = ""
    /// The name as it travelled, which the check code is made from.
    var nameBytes: [UInt8]? = nil
    var chunks: [Int: [UInt8]] = [:]
    var receivedData = 0
    var bytesReceived = 0
    var failures = 0
    var successes = 0
    var failure: TransferFailure? = nil
    let startedAt: Date
    var lastSeenAt: Date
    var completedAt: Date? = nil
    var lastPromptAt = Date.distantPast
    /// Forgotten by lock(), a sweep or eviction: nothing more is stored in it.
    var dropped = false

    init(salt: [UInt8], kdfId: KdfId, protocolVersion: UInt8, now: Date) {
        id = Hex.encode(salt)
        self.salt = salt
        self.protocolVersion = protocolVersion
        self.kdfId = kdfId
        startedAt = now
        lastSeenAt = now
    }

    /// A frame has vouched for this transfer: an authenticated one, or clear content it has stored.
    var begun: Bool { locked || unauthenticated }

    var snapshot: TransferSnapshot {
        let complete = state == .complete
        let total = count > 0 ? count - 1 : nil
        return TransferSnapshot(
            id: id,
            state: state,
            kdfId: kdfId,
            authenticated: locked,
            kind: manifest?.kind,
            name: safeName,
            size: manifest.map { Int($0.size) },
            totalDataFrames: total,
            receivedDataFrames: receivedData,
            hasManifest: manifest != nil,
            progress: complete ? 1 : total.map { Double(receivedData) / Double($0) } ?? 0,
            failure: failure,
            startedAt: startedAt,
            lastSeenAt: lastSeenAt,
            completedAt: completedAt
        )
    }
}

enum Prompt {
    case required
    case rejected
}

@MainActor
public final class ReceiverSession {
    public var maxPlaintextBytes = MAX_PLAINTEXT_BYTES
    public let limits: ReceiverLimits
    private let now: () -> Date
    /// The key derivation, Argon2id unless a test puts a counter in its place.
    private let kdf: ([UInt8], [UInt8]) async throws -> [UInt8]

    public var onComplete: ((ReceivedItem) -> Void)?
    public var onProgress: ((TransferSnapshot) -> Void)?
    public var onError: ((TransferFailure) -> Void)?
    public var onPassphraseRequired: ((_ transferId: String) -> Void)?
    public var onPassphraseRejected: ((_ transferId: String) -> Void)?
    public var onPassphraseAccepted: ((_ transferId: String) -> Void)?
    public var onForget: ((_ transferId: String) -> Void)?
    public var onNotice: ((ReceiverNotice) -> Void)?

    private var transfers: [String: Transfer] = [:]
    /// Insertion order of the ids, oldest first.
    private var order: [String] = []
    private var accepted: [String] = []
    private var derivations: [Date] = []
    /// Derivations run one after another: each waits for the one before it.
    private var derivationTail: Task<Void, Never>?
    /// The passphrase as UTF-8 bytes, in the form each encrypted KDF id derives from.
    private var passwords: [KdfId: [UInt8]] = [:]
    private var epoch = 0
    private var disposed = false

    public init(limits: ReceiverLimits = ReceiverLimits(), now: @escaping () -> Date = Date.init,
                kdf: @escaping ([UInt8], [UInt8]) async throws -> [UInt8] = ReceiverSession.defaultKDF) {
        self.limits = limits
        self.now = now
        self.kdf = kdf
    }

    /// Argon2id off the main actor: it takes a moment and a good deal of memory.
    public static func defaultKDF(_ password: [UInt8], _ salt: [UInt8]) async throws -> [UInt8] {
        try await Task.detached(priority: .userInitiated) {
            try deriveKeyBytes(password: password, salt: salt)
        }.value
    }

    // --- the passphrase -------------------------------------------------------

    /// The passphrase as it was typed, or nil to clear it. Safe to call at any time.
    public func setPassphrase(_ passphrase: String?) {
        guard !disposed else { return }
        wipePasswords()
        if let passphrase {
            for kdfId in KdfId.encrypted {
                // Symbols on their own are no passphrase: nothing is kept for that form.
                if let password = (try? passwordBytes(passphrase, kdfId: kdfId)) ?? nil {
                    passwords[kdfId] = password
                }
            }
        }
        epoch += 1
        // A key that never opened a frame was made from a passphrase that is gone, and
        // may have been the wrong one: the next passphrase is derived in its place. A key
        // that has opened a frame is the right one, whatever is typed from now on.
        for transfer in transfers.values where transfer.successes == 0 {
            transfer.keys.removeAll()
        }
    }

    private func wipePasswords() {
        for key in Array(passwords.keys) {
            if var password = passwords[key] {
                passwords[key] = nil
                wipe(&password)
            }
        }
    }

    /// Snapshots of the tracked transfers, oldest first.
    public func snapshot() -> [TransferSnapshot] {
        order.compactMap { transfers[$0]?.snapshot }
    }

    /// The transfers still being received, oldest first; those gone stale are forgotten first.
    public func pending() -> [TransferSnapshot] {
        guard !disposed else { return [] }
        sweep()
        return order.compactMap { transfers[$0] }.filter { !$0.state.isFinished }.map { $0.snapshot }
    }

    /// Forgets every transfer that has not arrived, with its keys and its decrypted chunks, and the passphrase with them.
    /// Transfers that are over stay, so that their frames, shown again, are still recognised and not delivered twice.
    public func lock() {
        guard !disposed else { return }
        for transfer in Array(transfers.values) where !transfer.state.isFinished {
            drop(transfer)
        }
        wipePasswords()
        epoch += 1
    }

    // --- frames ----------------------------------------------------------------

    /// Feeds one decoded QR text into the session. Returns the item when this frame completed a transfer.
    @discardableResult
    public func ingestText(_ text: String) async -> ReceivedItem? {
        guard !disposed else { return nil }
        // Only frames that were accepted are skipped. A frame the passphrase did
        // not open must be retried, or a wrong passphrase would never be reported.
        guard !accepted.contains(text) else { return nil }

        let frame: ParsedFrame
        switch parseFrameText(text) {
        case .success(let parsed): frame = parsed
        case .failure(let reason):
            if reason != .foreign { notice(reason == .unsupportedVersion ? .unsupportedVersion : .unsupportedKdf) }
            return nil
        }
        let id = Hex.encode(frame.salt)
        sweep()
        if transfers[id] == nil {
            guard openTransfer(salt: frame.salt, id: id, kdfId: frame.kdfId, protocolVersion: frame.version) != nil else {
                notice(.busy)
                return nil
            }
        }
        guard let transfer = transfers[id] else { return nil }
        transfer.lastSeenAt = now()
        if transfer.state == .assembling { return nil }
        // A transfer is over for good once an authenticated frame has made it so.
        // One that is over with nothing but clear content, arrived or failed, is owed
        // nothing: an authenticated frame of its salt takes the transfer over, as it
        // would have before anything of the clear had come.
        if transfer.state.isFinished {
            if transfer.locked || frame.kdfId == .none { return nil }
            reopen(transfer)
            onProgress?(transfer.snapshot)
        }
        // A transfer that has accepted an authenticated frame is that kind for good.
        // A frame of any other kind is left alone, whatever it says about itself.
        if transfer.locked && transfer.kdfId != frame.kdfId { return nil }

        do {
            return try await take(transfer, kdfId: frame.kdfId, nonce: frame.nonce, header: frame.header, body: frame.body, text: text)
        } catch {
            // Nothing may leave a transfer half dealt with, or throw at the page: a
            // frame that got past the rules above is dropped, and the transfer with it.
            if transfer.dropped { return nil }
            return fail(transfer, .malformed)
        }
    }

    public func dispose() {
        disposed = true
        for transfer in transfers.values {
            transfer.dropped = true
            dropChunks(transfer)
            transfer.keys.removeAll()
        }
        transfers.removeAll()
        order.removeAll()
        accepted.removeAll()
        derivationTail?.cancel()
        derivationTail = nil
        wipePasswords()
        onComplete = nil
        onProgress = nil
        onError = nil
        onPassphraseRequired = nil
        onPassphraseRejected = nil
        onPassphraseAccepted = nil
        onForget = nil
        onNotice = nil
    }

    /// Deals with one frame of a transfer that is still being received.
    private func take(_ transfer: Transfer, kdfId: KdfId, nonce: [UInt8], header: [UInt8], body: [UInt8], text: String) async throws -> ReceivedItem? {
        let unauthenticated = kdfId == .none
        if unauthenticated { transfer.kdfId = kdfId }
        var plain: [UInt8]? = unauthenticated ? body : await open(transfer, kdfId: kdfId, nonce: nonce, header: header, body: body)
        if disposed || transfer.dropped { return nil }
        guard var plaintext = plain else { return nil }
        plain = nil
        defer { wipe(&plaintext) }

        // Nothing is changed until the frame has held together.
        let decoded: DecodedFrame
        do {
            decoded = try decodePlaintext(plaintext)
        } catch {
            return reject(transfer, unauthenticated: unauthenticated, .malformed)
        }
        // An authenticated frame that got this far is real, and the transfer is its
        // own from here: whatever unencrypted frames put there first is forgotten,
        // before anything of theirs is held against it. Otherwise a forged frame in
        // the clear, claiming another frame count or showing a manifest first, would
        // make the transfer's own first frame look inconsistent. The clear may even
        // have finished the transfer while this frame was waiting for its key: then
        // the transfer is taken back first.
        if !unauthenticated, transfer.state.isFinished, !transfer.locked { reopen(transfer) }
        if !unauthenticated && transfer.unauthenticated { forgetContent(transfer) }
        if transfer.count != 0, decoded.frameCount != transfer.count {
            return reject(transfer, unauthenticated: unauthenticated, .inconsistent)
        }

        var manifest: DecryptedManifest? = nil
        var safeName = ""
        let index: Int
        let chunk: [UInt8]
        switch decoded {
        case .manifest(let m):
            if transfer.manifest != nil { return nil } // already have it
            guard m.manifest.size <= UInt64(maxPlaintextBytes) else {
                return reject(transfer, unauthenticated: unauthenticated, .tooLarge)
            }
            if m.manifest.kind == .file {
                do {
                    safeName = try sanitizeName(m.manifest.nameBytes)
                } catch {
                    return reject(transfer, unauthenticated: unauthenticated, .malformed)
                }
            }
            manifest = m.manifest
            index = 0
            chunk = m.lead
        case .data(let d):
            index = d.index
            chunk = d.chunk
        }

        transfer.count = decoded.frameCount
        if unauthenticated {
            transfer.unauthenticated = true
        } else {
            // An authenticated frame has been accepted: from here on the transfer is this kind for good.
            transfer.locked = true
            transfer.kdfId = kdfId
        }
        if let manifest {
            transfer.manifest = manifest
            transfer.safeName = safeName
            transfer.nameBytes = manifest.kind == .file ? manifest.nameBytes : []
        }
        if !storeChunk(transfer, index: index, chunk: chunk, unauthenticated: unauthenticated) { return nil }

        accept(text)
        onProgress?(transfer.snapshot)
        if transfer.manifest == nil || transfer.receivedData < transfer.count - 1 { return nil }

        transfer.state = .assembling
        return await assemble(transfer)
    }

    /// Authenticates and decrypts one encrypted frame, deriving the key for its
    /// kind when there is none. Returns nil when the frame is refused, still
    /// waiting for a passphrase, or failed.
    private func open(_ transfer: Transfer, kdfId: KdfId, nonce: [UInt8], header: [UInt8], body: [UInt8]) async -> [UInt8]? {
        // The passphrase takes the form of the frame's KDF id, so a frame made with
        // the other one needs a key of its own, and leaves this one's key alone.
        var material = transfer.keys[kdfId]
        if material == nil {
            if transfer.derivingKdfId == kdfId { return nil }
            guard passwords[kdfId] != nil else {
                prompt(transfer, .required)
                return nil
            }
            // The passphrase that was found wrong is not derived again until another one is entered.
            if transfer.state == .rejected && transfer.epoch == epoch { return nil }
            // The limit comes before anything of the transfer is touched: a refused
            // derivation must leave a working transfer exactly as it was.
            guard takeDerivationSlot() else {
                notice(.derivationThrottled)
                return nil
            }
            material = await derive(transfer, kdfId: kdfId)
            if material == nil { return nil }
        }
        guard let material else { return nil }

        guard let iv = try? Cipher.buildIv(material.ivPrefix, nonce),
              let plain = Cipher.open(key: material.key, iv: iv, aad: header, ciphertext: body) else {
            if disposed || transfer.dropped { return nil }
            transfer.failures += 1
            // Said once per passphrase. The key stays: the frames that did not open may
            // have been forged, and the first real one then picks the transfer up again.
            if transfer.successes == 0, transfer.failures >= limits.rejectionThreshold, transfer.state != .rejected {
                transfer.state = .rejected
                prompt(transfer, .rejected)
                onProgress?(transfer.snapshot)
            }
            return nil
        }
        if disposed || transfer.dropped { return nil }
        transfer.failures = 0
        transfer.successes += 1
        if transfer.state == .rejected {
            // It was the frames that were wrong, not the passphrase.
            transfer.state = .active
            onPassphraseAccepted?(transfer.id)
            onProgress?(transfer.snapshot)
        }
        return plain
    }

    /// Derives the key for one passphrase form, one derivation at a time.
    /// Returns nil when the derivation failed, or when it no longer belongs to
    /// anything: the passphrase changed, the transfer was forgotten, or the
    /// session was disposed while it ran.
    private func derive(_ transfer: Transfer, kdfId: KdfId) async -> KeyMaterial? {
        let epochAtStart = epoch
        guard let password = passwords[kdfId] else { return nil }
        transfer.epoch = epochAtStart
        transfer.derivingKdfId = kdfId
        transfer.failures = 0
        transfer.successes = 0
        let first = transfer.keys.isEmpty
        if first { transfer.state = .deriving }
        onProgress?(transfer.snapshot)
        let salt = transfer.salt
        let stale = { [weak self, weak transfer] () -> Bool in
            guard let self, let transfer else { return true }
            return self.disposed || transfer.dropped || transfer.epoch != self.epoch
        }
        let run = Task<[UInt8]?, Never> { @MainActor [kdf, derivationTail = derivationTail] in
            // One at a time, so that stray codes cannot pile up blocks of 64 MiB.
            await derivationTail?.value
            if stale() { return nil }
            return try? await kdf(password, salt)
        }
        derivationTail = Task { _ = await run.value }
        let rawKey = await run.value
        if transfer.dropped { return nil }
        transfer.derivingKdfId = nil
        guard var raw = rawKey else {
            if !disposed, !transfer.dropped { fail(transfer, .keyDerivationFailed) }
            return nil
        }
        do {
            let key = try importAesKey(&raw, usage: .decrypt)
            if stale() { return nil }
            let material = KeyMaterial(key: key, ivPrefix: Cipher.deriveIvPrefix(salt: salt))
            transfer.keys[kdfId] = material
            if transfer.state == .deriving { transfer.state = .active }
            onProgress?(transfer.snapshot)
            return material
        } catch {
            fail(transfer, .keyDerivationFailed)
            return nil
        }
    }

    private func accept(_ text: String) {
        accepted.append(text)
        if accepted.count > limits.acceptedFrames { accepted.removeFirst() }
    }

    /// Makes room for a new transfer when the table is full.
    private func openTransfer(salt: [UInt8], id: String, kdfId: KdfId, protocolVersion: UInt8) -> Transfer? {
        if transfers.count >= limits.maxTransfers {
            let oldest = { (list: [Transfer]) in list.min { $0.startedAt < $1.startedAt } }
            // Room is made first for a transfer that is over, then for one that has
            // proved nothing yet: neither is owed anything, and one that has begun keeps its place.
            let spare = oldest(Array(transfers.values).filter { $0.state.isFinished })
                ?? oldest(Array(transfers.values).filter { !$0.begun })
            guard let spare else { return nil }
            drop(spare)
        }
        let transfer = Transfer(salt: salt, kdfId: kdfId, protocolVersion: protocolVersion, now: now())
        transfers[id] = transfer
        order.append(id)
        return transfer
    }

    /// Forgets the transfers that no frame has come for in a long while.
    private func sweep() {
        let currentTime = now()
        for transfer in Array(transfers.values) where !transfer.state.isFinished {
            let idle = currentTime.timeIntervalSince(transfer.lastSeenAt)
            if idle > (transfer.begun ? limits.transferIdle : limits.unprovenIdle) {
                drop(transfer)
            }
        }
    }

    private func takeDerivationSlot() -> Bool {
        let currentTime = now()
        derivations.removeAll { currentTime.timeIntervalSince($0) >= 60 }
        guard derivations.count < limits.maxDerivationsPerMinute else { return false }
        derivations.append(currentTime)
        return true
    }

    private func prompt(_ transfer: Transfer, _ kind: Prompt) {
        let currentTime = now()
        if currentTime.timeIntervalSince(transfer.lastPromptAt) < limits.promptInterval { return }
        transfer.lastPromptAt = currentTime
        switch kind {
        case .required: onPassphraseRequired?(transfer.id)
        case .rejected: onPassphraseRejected?(transfer.id)
        }
    }

    private func notice(_ code: ReceiverNotice) {
        onNotice?(code)
    }

    /// A frame that does not hold together. An authenticated one has proved that
    /// it belongs to the transfer, so something is wrong with the transfer itself
    /// and it is dropped. An unencrypted one has proved nothing, and it is the
    /// frame that is dropped: the transfer stays as it was.
    private func reject(_ transfer: Transfer, unauthenticated: Bool, _ code: TransferFailure) -> ReceivedItem? {
        guard !unauthenticated else {
            notice(.malformedFrame)
            return nil
        }
        return fail(transfer, code)
    }

    private func storeChunk(_ transfer: Transfer, index: Int, chunk: [UInt8], unauthenticated: Bool) -> Bool {
        if transfer.chunks[index] != nil { return false }
        // More than the manifest, or the limit, allows: a frame of a transfer that
        // lies about its length. An authenticated one damns the transfer; a clear
        // one is just the frame that goes.
        if transfer.bytesReceived + chunk.count > maxPlaintextBytes {
            if unauthenticated { return false }
            _ = fail(transfer, .tooLarge)
            return false
        }
        if let manifest = transfer.manifest, transfer.bytesReceived + chunk.count > Int(manifest.size) {
            if unauthenticated { return false }
            _ = fail(transfer, .sizeMismatch)
            return false
        }
        transfer.chunks[index] = chunk
        transfer.bytesReceived += chunk.count
        if index > 0 { transfer.receivedData += 1 }
        return true
    }

    private func forgetContent(_ transfer: Transfer) {
        dropChunks(transfer)
        transfer.manifest = nil
        transfer.safeName = ""
        transfer.nameBytes = nil
        transfer.count = 0
        transfer.receivedData = 0
        transfer.bytesReceived = 0
        transfer.unauthenticated = false
    }

    /// Takes back a transfer that is over with nothing of it ever authenticated: what the clear
    /// frames left is forgotten, and it waits as a new one does.
    private func reopen(_ transfer: Transfer) {
        forgetContent(transfer)
        transfer.state = .awaitingPassphrase
        transfer.failure = nil
        transfer.completedAt = nil
    }

    private func dropChunks(_ transfer: Transfer) {
        for key in Array(transfer.chunks.keys) {
            if var chunk = transfer.chunks[key] {
                transfer.chunks[key] = nil
                wipe(&chunk)
            }
        }
    }

    /// Forgets a transfer for good: its decrypted chunks are zeroed and its keys
    /// let go. The texts of the frames already accepted go with it, since for a
    /// transfer in the clear they are the content itself.
    private func drop(_ transfer: Transfer) {
        transfer.dropped = true
        dropChunks(transfer)
        transfer.keys.removeAll()
        transfer.derivingKdfId = nil
        transfers[transfer.id] = nil
        order.removeAll { $0 == transfer.id }
        accepted.removeAll()
        onForget?(transfer.id)
    }

    @discardableResult
    private func fail(_ transfer: Transfer, _ code: TransferFailure) -> ReceivedItem? {
        dropChunks(transfer)
        transfer.keys.removeAll()
        transfer.state = .failed
        transfer.failure = code
        onError?(code)
        onProgress?(transfer.snapshot)
        return nil
    }

    /// Puts the chunks together in index order and checks the result against the
    /// manifest. The lengths are checked before a byte is copied, so a transfer
    /// that lies about its length ends as a failed one, never as a stuck one.
    private func assemble(_ transfer: Transfer) async -> ReceivedItem? {
        guard let manifest = transfer.manifest else { return fail(transfer, .inconsistent) }
        let size = Int(manifest.size)
        var total = 0
        for i in 0..<transfer.count {
            guard let chunk = transfer.chunks[i] else { return fail(transfer, .inconsistent) }
            total += chunk.count
            if total > size { return fail(transfer, .sizeMismatch) }
        }
        guard total == size else { return fail(transfer, .sizeMismatch) }

        var out = [UInt8](repeating: 0, count: size)
        var offset = 0
        for i in 0..<transfer.count {
            if let chunk = transfer.chunks[i] {
                out.replaceSubrange(offset..<(offset + chunk.count), with: chunk)
                offset += chunk.count
            }
        }
        dropChunks(transfer)
        let digest = await Task.detached(priority: .userInitiated) { Cipher.sha256(out) }.value
        if disposed || transfer.dropped {
            wipe(&out)
            return nil
        }
        guard constantTimeEqual(digest, manifest.hash) else {
            wipe(&out)
            return fail(transfer, .hashMismatch)
        }
        // The check code is the one the sending screen showed. A sender on protocol
        // version 1 showed the content hash itself and nothing more.
        let contentHash = Hex.encode(digest)
        let check = transfer.protocolVersion >= 2
            ? (try? checkCodeHex(CheckCodeFields(kind: manifest.kind, nameBytes: transfer.nameBytes ?? [], size: manifest.size, contentHash: digest)))
            : nil
        if disposed || transfer.dropped {
            wipe(&out)
            return nil
        }
        let item = ReceivedItem(
            kind: manifest.kind,
            name: transfer.safeName,
            bytes: out,
            size: size,
            sha256: contentHash,
            fingerprint: check ?? contentHash,
            legacyCheck: check == nil,
            encrypted: !transfer.unauthenticated,
            receivedAt: now()
        )
        transfer.state = .complete
        transfer.completedAt = item.receivedAt
        transfer.keys.removeAll()
        onProgress?(transfer.snapshot)
        onComplete?(item)
        return item
    }
}
