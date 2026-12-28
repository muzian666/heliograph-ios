/**
 * SenderSession: turns text or a file into the frames of a transfer, encrypted
 * with a passphrase or left in the clear.
 *
 *   let session = try await SenderSession.create(.init(kind: .text, bytes: ..., passphrase: ..., version: 15, ecc: .H))
 *   for i in 0..<session.count { show(session.frameText(i)) }
 *   session.dispose()
 *
 * The passphrase may be typed in any form: case and symbols are ignored, here
 * as on the receiving side. It is used once to derive the key and then
 * dropped; the session keeps only the key and a 4-byte nonce mask derived from it.
 *
 * A weak passphrase is refused unless `allowWeakPassphrase` is set, which the
 * interface does only after the operator has confirmed that they know the risk.
 *
 * No passphrase at all is an unencrypted transfer: the frames carry the
 * plaintext, and anyone who photographs the code can read it. It is refused
 * unless `allowUnencrypted` is set, so that no caller can send in the clear
 * without having decided to.
 *
 * The session also holds the check code the sending screen shows: it is made
 * from the name, the type, the length and the hash of the content, none of
 * which depends on the passphrase, so it is the same whether the transfer is
 * encrypted or not.
 */

import CryptoKit
import Foundation

public struct SenderInput {
    public let kind: ContentKind
    public let name: String?
    public let bytes: [UInt8]
    /// nil for an unencrypted transfer, which needs `allowUnencrypted`.
    public let passphrase: String?
    public let version: Int
    public let ecc: ECCLevel
    public var allowWeakPassphrase = false
    public var allowUnencrypted = false

    public init(kind: ContentKind, name: String? = nil, bytes: [UInt8], passphrase: String?, version: Int, ecc: ECCLevel, allowWeakPassphrase: Bool = false, allowUnencrypted: Bool = false) {
        self.kind = kind
        self.name = name
        self.bytes = bytes
        self.passphrase = passphrase
        self.version = version
        self.ecc = ecc
        self.allowWeakPassphrase = allowWeakPassphrase
        self.allowUnencrypted = allowUnencrypted
    }
}

public enum SenderError: Error, Equatable {
    case badContentKind
    case emptyContent
    case passphraseRequired
    /// The passphrase is one of the common ones, or too short to stand up to guessing.
    case weakPassphrase
}

private let CACHE_ENTRIES = 8

@MainActor
public final class SenderSession {
    public let kind: ContentKind
    /// The name as it goes out: sanitised, and cut short where the frame leaves no room. Empty for a text.
    public let nameBytes: [UInt8]
    /// SHA-256 of the content, as lowercase hex: what a relay keeps across hops.
    public let hashHex: String
    /// The check code of the sending screen, as lowercase hex.
    public let checkHex: String
    public let capacity: FrameCapacity
    public let chunkSize: Int
    public let size: Int
    /// The protocol version every frame of this session goes out with.
    public let version: UInt8 = PROTOCOL_VERSION

    private let count: Int
    private var bytes: [UInt8]?
    private let hash: [UInt8]
    private let salt: [UInt8]
    private let key: SymmetricKey?
    private let ivPrefix: [UInt8]
    private var nonceMask: [UInt8]
    private var cache: [(index: Int, frame: [UInt8])] = []
    private var disposed = false

    /// Total number of frames (QR codes) in the transfer.
    public var frameCount: Int { count }

    /// The name as it goes out, or '' for a text.
    public var name: String {
        guard kind == .file else { return "" }
        return (try? StrictUTF8.decode(nameBytes)) ?? ""
    }

    /// Whether a passphrase is needed to read this transfer.
    public var encrypted: Bool { key != nil }

    /// What protects the frames, as byte 4 of each of them says.
    public var kdfId: KdfId { encrypted ? .current : .none }

    public static func create(_ input: SenderInput) async throws -> SenderSession {
        guard input.kind == .text || input.kind == .file else { throw SenderError.badContentKind }
        guard !input.bytes.isEmpty else { throw SenderError.emptyContent }
        // No passphrase at all means no encryption. That is a decision too, and it is enforced here.
        let encrypted = input.passphrase != nil
        if !encrypted, !input.allowUnencrypted { throw SenderError.passphraseRequired }

        var password: [UInt8]? = nil
        if let passphrase = input.passphrase {
            // One function turns the typed passphrase into what the KDF derives from, here and on the receiving side.
            password = try passwordBytes(passphrase)
            guard password != nil else { throw SenderError.passphraseRequired }
            // The interface warns about a weak passphrase and asks for confirmation.
            // Here that decision is enforced, so that no caller can forget to make it.
            if !input.allowWeakPassphrase, !estimateStrength(passphrase).acceptable { throw SenderError.weakPassphrase }
        }

        let capacity = try frameCapacity(version: input.version, ecc: input.ecc, encrypted: encrypted)
        let nameBytes = input.kind == .file
            ? encodeName(input.name ?? "", maxBytes: capacity.plaintextBytes - manifestPlaintextLength(0, 0) - MIN_CHUNK_BYTES)
            : []
        let plan = try planTransfer(size: input.bytes.count, capacity: capacity, nameByteLength: nameBytes.count)

        let salt = randomBytes(SALT_LEN)
        // The expensive steps run off the main actor; the content is only read, never changed.
        let content = input.bytes
        let passwordForTask = password
        let (rawKey, hash) = try await Task.detached(priority: .userInitiated) { () throws -> ([UInt8]?, [UInt8]) in
            var derived: [UInt8]? = nil
            if var secret = passwordForTask {
                defer { wipe(&secret) }
                derived = try deriveKeyBytes(password: secret, salt: salt)
            }
            return (derived, Cipher.sha256(content))
        }.value
        if var secret = password { wipe(&secret) }

        var key: SymmetricKey? = nil
        var ivPrefix: [UInt8] = []
        var nonceMask: [UInt8] = []
        if var raw = rawKey {
            let imported = try importAesKey(&raw, usage: .encrypt)
            key = imported
            ivPrefix = Cipher.deriveIvPrefix(salt: salt)
            nonceMask = try Cipher.deriveNonceMask(key: imported, ivPrefix: ivPrefix)
        }
        let checkHex = try checkCodeHex(CheckCodeFields(kind: input.kind, nameBytes: nameBytes, size: UInt64(content.count), contentHash: hash))
        return SenderSession(
            kind: input.kind, nameBytes: nameBytes, hashHex: Hex.encode(hash), checkHex: checkHex, capacity: capacity,
            chunkSize: plan.chunkSize, count: plan.count, bytes: content, hash: hash, salt: salt,
            key: key, ivPrefix: ivPrefix, nonceMask: nonceMask
        )
    }

    private init(kind: ContentKind, nameBytes: [UInt8], hashHex: String, checkHex: String, capacity: FrameCapacity, chunkSize: Int, count: Int, bytes: [UInt8], hash: [UInt8], salt: [UInt8], key: SymmetricKey?, ivPrefix: [UInt8], nonceMask: [UInt8]) {
        self.kind = kind
        self.nameBytes = nameBytes
        self.hashHex = hashHex
        self.checkHex = checkHex
        self.capacity = capacity
        self.chunkSize = chunkSize
        self.count = count
        self.size = bytes.count
        self.bytes = bytes
        self.hash = hash
        self.salt = salt
        self.key = key
        self.ivPrefix = ivPrefix
        self.nonceMask = nonceMask
    }

    /// The wire bytes of one frame.
    public func frameBytes(index: Int) throws -> [UInt8] {
        guard !disposed else { throw FrameError.sessionDisposed }
        guard (0..<count).contains(index) else { throw FrameError.frameIndexOutOfRange }
        if key != nil, let cached = cache.first(where: { $0.index == index })?.frame { return cached }

        guard let bytes else { throw FrameError.sessionDisposed }
        // Every frame is padded up to the QR capacity, so that no frame is shorter
        // than another and none betrays its content. For an encrypted frame the
        // padding also has to stay fixed: a cache miss encrypts the frame again
        // under the same nonce, which is sound only for the very same plaintext.
        let plaintextLength = capacity.plaintextBytes
        var plain: [UInt8]
        if index == 0 {
            plain = try encodeManifest(count: UInt16(count), kind: kind, nameBytes: nameBytes, size: UInt64(bytes.count), hash: hash, lead: Array(bytes[0..<chunkSize]), plaintextLength: plaintextLength)
        } else {
            let start = index * chunkSize
            plain = try encodeData(index: index, count: count, chunk: Array(bytes[start..<min(bytes.count, start + chunkSize)]), plaintextLength: plaintextLength)
        }

        guard let key else {
            // Nothing to encrypt: the frame is its header and the plaintext. It is the
            // same every time it is built, so there is nothing to keep in a cache.
            let frame = try buildFrame(header: try buildHeader(salt: salt, nonce: try plainNonceForIndex(index), kdfId: .none), body: plain, frameLength: capacity.frameBytes)
            wipe(&plain)
            return frame
        }

        let nonce = try nonceForIndex(index, mask: nonceMask)
        let header = try buildHeader(salt: salt, nonce: nonce)
        let cipher = try Cipher.seal(key: key, iv: Cipher.buildIv(ivPrefix, nonce), aad: header, plaintext: plain)
        wipe(&plain)
        let frame = try buildFrame(header: header, body: cipher, frameLength: capacity.frameBytes)

        cache.append((index, frame))
        if cache.count > CACHE_ENTRIES { cache.removeFirst() }
        return frame
    }

    /// The frame as the text to put in a QR code.
    public func frameText(index: Int) throws -> String {
        encodeFrameText(try frameBytes(index: index))
    }

    public func dispose() {
        cache.removeAll()
        disposed = true
        if var remaining = bytes {
            bytes = nil
            wipe(&remaining)
        }
        wipe(&nonceMask)
    }
}
