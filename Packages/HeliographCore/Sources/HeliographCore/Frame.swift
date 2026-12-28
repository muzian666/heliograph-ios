/**
 * Frame container (protocol versions 1 and 2).
 *
 * A frame is what one QR code carries. Only the first 25 bytes are in the
 * clear, and none of them depends on the content:
 *
 *   offset  size  field
 *   0       3     magic "QTX"
 *   3       1     protocol version (0x02; 0x01 is still read)
 *   4       1     KDF id (none, or Argon2id, 64 MiB, t=3, p=1, over the passphrase in a given form)
 *   5       16    transfer salt (random, per transfer)
 *   21      4     frame nonce
 *   25      n     AES-256-GCM ciphertext ending with the 16-byte tag, or, when there is no key, the plaintext itself
 *
 * Encrypted frames. The nonce is the frame index put through a permutation
 * that is keyed with the transfer key (see nonceForIndex). Neither end needs
 * to read the index back: the true index travels encrypted. To anyone else
 * the nonce is an opaque label, and neighbouring frames look unrelated.
 *
 * Unencrypted frames (KDF id 0) are for transfers that choose no passphrase.
 * They have the same header and the same plaintext layout, padded the same
 * way, and nothing else: no key, no tag. Anyone who photographs the code can
 * read the content, and anyone can make one. The nonce field is simply the
 * frame index, big-endian, because there is nothing left to hide.
 *
 * The 25-byte header is the AEAD's additional authenticated data.
 */

public let MAGIC: [UInt8] = [0x51, 0x54, 0x58]

/**
 * The protocol version every new frame goes out with.
 *
 * Version 2 lays a frame out exactly as version 1 did. The one thing that
 * changed is what the check code on the sending screen is made from (see
 * CheckCode.swift): since version 2 it covers the name, the type and the
 * length of the content as well as the content itself.
 */
public let PROTOCOL_VERSION: UInt8 = 0x02

/// Every protocol version this build reads, newest first.
public let SUPPORTED_VERSIONS: [UInt8] = [PROTOCOL_VERSION, 0x01]

public func isSupportedVersion(_ value: UInt8) -> Bool {
    SUPPORTED_VERSIONS.contains(value)
}

/**
 * What stands between a frame and whoever photographs it, as byte 4 says.
 *
 * 0 is nothing at all: the body is the plaintext, and no passphrase is needed
 * to read it. 1 and 2 are the same Argon2id; what differs is the form the
 * passphrase is in before it is derived (see KDF.swift). Id 1 is the first
 * version of the page, which used the passphrase exactly as it was typed.
 * Id 2 ignores case and symbols, so a one-time code can be typed without its
 * dashes.
 */
public enum KdfId: UInt8, CaseIterable, Hashable, Sendable {
    case none = 0x00
    case argon2idV1 = 0x01
    case argon2idV2 = 0x02

    /// The ids that derive a key from a passphrase.
    public static let encrypted: [KdfId] = [.argon2idV2, .argon2idV1]

    /// Every kind of frame this build can read.
    public static let supported: [KdfId] = [.argon2idV2, .argon2idV1, .none]

    /// The KDF id every new encrypted transfer goes out with.
    public static let current: KdfId = .argon2idV2

    public var isEncrypted: Bool { self != .none }
}

public func isSupportedKdfId(_ value: UInt8) -> Bool {
    KdfId.supported.contains { $0.rawValue == value }
}

public let SALT_LEN = 16
public let NONCE_LEN = 4
public let TAG_LEN = 16
public let HEADER_LEN = 3 + 1 + 1 + SALT_LEN + NONCE_LEN

/// What an encrypted frame carries besides its plaintext: the header and the tag.
public let FRAME_FIXED_OVERHEAD = HEADER_LEN + TAG_LEN

/// Smallest plaintext the protocol can produce: index, count, type.
public let MIN_PLAINTEXT_LEN = 5
public let MIN_FRAME_LEN = HEADER_LEN + TAG_LEN + MIN_PLAINTEXT_LEN

/// A fixed bijection of the 32-bit words. Each step is one-to-one (a word
/// shifted against itself, a multiply by an odd constant), so distinct inputs
/// always give distinct outputs.
public func mix32(_ input: UInt32) -> UInt32 {
    var x = input
    x ^= x >> 16
    x = x &* 0x21f0aaad
    x ^= x >> 15
    x = x &* 0x735a2d97
    x ^= x >> 15
    return x
}

/**
 * The nonce of frame `index`, big-endian: the index XOR the transfer's mask,
 * then scrambled. It is one-to-one, so distinct frames still get distinct
 * nonces. The scrambling is what a bare XOR would lack: frames 0 to 9 would
 * then have nonces that all sit side by side in one block of sixteen, which
 * shows anyone how the frames are numbered.
 */
public func nonceForIndex(_ index: Int, mask: [UInt8]) throws -> [UInt8] {
    guard (0...Int(UInt32.max)).contains(index) else { throw FrameError.indexOutOfRange }
    guard mask.count == NONCE_LEN else { throw FrameError.badNonceMaskLength }
    let maskWord = BigEndian.u32(mask, at: 0)
    let masked = UInt32(truncatingIfNeeded: index) ^ maskWord
    return BigEndian.u32(mix32(masked))
}

/// The nonce field of an unencrypted frame: the frame index itself, big-endian.
public func plainNonceForIndex(_ index: Int) throws -> [UInt8] {
    guard (0...Int(UInt32.max)).contains(index) else { throw FrameError.indexOutOfRange }
    return BigEndian.u32(UInt32(truncatingIfNeeded: index))
}

public enum FrameError: Error, Equatable {
    case indexOutOfRange
    case badNonceMaskLength
    case badSaltOrNonceLength
    case unknownKdfId
    case unknownProtocolVersion
    case frameLengthMismatch
    case frameIndexOutOfRange
    case sessionDisposed
}

/// `kdfId` says what protects the frame; `version` is the protocol version.
public func buildHeader(salt: [UInt8], nonce: [UInt8], kdfId: KdfId = .current, version: UInt8 = PROTOCOL_VERSION) throws -> [UInt8] {
    guard salt.count == SALT_LEN, nonce.count == NONCE_LEN else { throw FrameError.badSaltOrNonceLength }
    guard isSupportedKdfId(kdfId.rawValue) else { throw FrameError.unknownKdfId }
    guard isSupportedVersion(version) else { throw FrameError.unknownProtocolVersion }
    var header = [UInt8](repeating: 0, count: HEADER_LEN)
    header[0] = MAGIC[0]
    header[1] = MAGIC[1]
    header[2] = MAGIC[2]
    header[3] = version
    header[4] = kdfId.rawValue
    header.replaceSubrange(5..<21, with: salt)
    header.replaceSubrange(21..<25, with: nonce)
    return header
}

/// A frame is exactly as long as the QR code can carry: the header, then the ciphertext or the plaintext.
public func buildFrame(header: [UInt8], body: [UInt8], frameLength: Int) throws -> [UInt8] {
    guard header.count == HEADER_LEN, header.count + body.count == frameLength else {
        throw FrameError.frameLengthMismatch
    }
    var frame = [UInt8](repeating: 0, count: frameLength)
    frame.replaceSubrange(0..<HEADER_LEN, with: header)
    frame.replaceSubrange(HEADER_LEN..<frameLength, with: body)
    return frame
}

public func encodeFrameText(_ frame: [UInt8]) -> String {
    base45Encode(frame)
}

/// A frame as read from a QR code.
public struct ParsedFrame: Equatable {
    public let version: UInt8
    public let kdfId: KdfId
    public let salt: [UInt8]
    public let nonce: [UInt8]
    public let header: [UInt8]
    /// The ciphertext ending with its tag, or the plaintext of an unencrypted frame.
    public let body: [UInt8]
}

public enum FrameParseError: Error, Equatable {
    /// Not a Heliograph frame at all: ignored silently.
    case foreign
    case unsupportedVersion
    case unsupportedKdf
}

/// Parse a string read from a QR code.
public func parseFrameText(_ text: String) -> Result<ParsedFrame, FrameParseError> {
    guard let bytes = base45Decode(text), bytes.count >= MIN_FRAME_LEN else { return .failure(.foreign) }
    guard bytes[0] == MAGIC[0], bytes[1] == MAGIC[1], bytes[2] == MAGIC[2] else { return .failure(.foreign) }
    guard isSupportedVersion(bytes[3]) else { return .failure(.unsupportedVersion) }
    guard let kdfId = KdfId(rawValue: bytes[4]), isSupportedKdfId(bytes[4]) else { return .failure(.unsupportedKdf) }
    return .success(ParsedFrame(
        version: bytes[3],
        kdfId: kdfId,
        salt: Array(bytes[5..<21]),
        nonce: Array(bytes[21..<25]),
        header: Array(bytes[0..<HEADER_LEN]),
        body: Array(bytes[HEADER_LEN...])
    ))
}
