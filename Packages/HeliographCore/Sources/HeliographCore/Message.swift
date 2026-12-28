/**
 * The plaintext carried inside each frame: in the clear for an unencrypted
 * frame, inside the AEAD for an encrypted one. The layout is the same either
 * way.
 *
 *   offset  size  field
 *   0       2     frame index (0 = manifest)
 *   2       2     frame count
 *   4       1     frame type: 0 = manifest, 1 = data
 *   5       ...   type-specific body
 *
 * Manifest body (frame 0). It also carries the first chunk of the content, so
 * a short message such as a wallet address is a single QR code, not two.
 *   1     content kind: 1 = text, 2 = file
 *   1     name length n
 *   n     name, UTF-8 (file name; empty for text)
 *   8     content size in bytes, big-endian
 *   1     hash algorithm: 1 = SHA-256
 *   1     hash length h
 *   h     hash of the full content
 *   2     lead length L
 *   L     first chunk of the content
 *
 * Data body (frame index >= 1):
 *   2     chunk length L
 *   L     next chunk of the content
 *
 * Chunk i covers content bytes [i * chunkSize, (i + 1) * chunkSize). The
 * receiver does not need to know chunkSize: it concatenates chunks in index
 * order and checks the length and the hash from the manifest.
 *
 * A frame's plaintext is always as long as the frame can carry, encrypted or
 * not. The sender pads what the fields leave over with zero bytes, so the
 * length of a frame never gives away the length of its chunk. The padding is
 * zero, not random, because an encrypted frame is not encrypted once: the
 * sender drops frames from its cache and encrypts them again when the
 * transfer loops. A frame always goes out under the same nonce, so it must
 * encrypt to the same bytes every time. The receiver therefore accepts zero
 * padding only.
 */

public enum FrameType: UInt8 {
    case manifest = 0
    case data = 1
}

public enum ContentKind: UInt8, CaseIterable, Hashable, Sendable {
    case text = 1
    case file = 2
}

public let HASH_ALG_SHA256: UInt8 = 1
public let SUPPORTED_HASH_ALGS: [UInt8] = [HASH_ALG_SHA256]

public let PLAINTEXT_HEADER_LEN = 5
public let HASH_LEN = 32
public let MAX_NAME_BYTES = 255
/// Defensive receive-side bound; the largest legitimate chunk is about 2.8 KiB.
public let MAX_CHUNK_BYTES = 4096

public struct ProtocolError: Error, Equatable {
    public let code: String
    public init(_ code: String) { self.code = code }
}

/// Size of a manifest frame's plaintext for a given name length and lead length.
public func manifestPlaintextLength(_ nameByteLength: Int, _ leadLength: Int) -> Int {
    PLAINTEXT_HEADER_LEN + 1 + 1 + nameByteLength + 8 + 1 + 1 + HASH_LEN + 2 + leadLength
}

public func dataPlaintextLength(_ chunkLength: Int) -> Int {
    PLAINTEXT_HEADER_LEN + 2 + chunkLength
}

private func isZero(_ bytes: ArraySlice<UInt8>) -> Bool {
    for byte in bytes where byte != 0 { return false }
    return true
}

/// `plaintextLength` is the capacity of the frame; the rest of it is zero padding.
public func encodeManifest(count: UInt16, kind: ContentKind, nameBytes: [UInt8], size: UInt64, hash: [UInt8], lead: [UInt8], plaintextLength: Int) throws -> [UInt8] {
    guard plaintextLength >= manifestPlaintextLength(nameBytes.count, lead.count) else {
        throw ProtocolError("manifest-does-not-fit")
    }
    var plain = [UInt8](repeating: 0, count: plaintextLength)
    plain.replaceSubrange(0..<2, with: BigEndian.u16(0)) // the manifest is frame 0
    plain.replaceSubrange(2..<4, with: BigEndian.u16(count))
    plain[4] = FrameType.manifest.rawValue
    plain[5] = kind.rawValue
    plain[6] = UInt8(nameBytes.count)
    plain.replaceSubrange(7..<(7 + nameBytes.count), with: nameBytes)
    var o = 7 + nameBytes.count
    plain.replaceSubrange(o..<(o + 8), with: BigEndian.u64(size))
    o += 8
    plain[o] = HASH_ALG_SHA256
    plain[o + 1] = UInt8(hash.count)
    plain.replaceSubrange((o + 2)..<(o + 2 + hash.count), with: hash)
    o += 2 + hash.count
    plain.replaceSubrange(o..<(o + 2), with: BigEndian.u16(UInt16(lead.count)))
    plain.replaceSubrange((o + 2)..<(o + 2 + lead.count), with: lead)
    return plain
}

public func encodeData(index: Int, count: Int, chunk: [UInt8], plaintextLength: Int) throws -> [UInt8] {
    guard !chunk.isEmpty, chunk.count <= MAX_CHUNK_BYTES else { throw ProtocolError("bad-chunk-length") }
    guard plaintextLength >= dataPlaintextLength(chunk.count) else { throw ProtocolError("chunk-does-not-fit") }
    var plain = [UInt8](repeating: 0, count: plaintextLength)
    plain.replaceSubrange(0..<2, with: BigEndian.u16(UInt16(index)))
    plain.replaceSubrange(2..<4, with: BigEndian.u16(UInt16(count)))
    plain[4] = FrameType.data.rawValue
    plain.replaceSubrange(5..<7, with: BigEndian.u16(UInt16(chunk.count)))
    plain.replaceSubrange(7..<(7 + chunk.count), with: chunk)
    return plain
}

/// A manifest as decrypted and validated.
public struct DecryptedManifest {
    public let kind: ContentKind
    public let nameBytes: [UInt8]
    public let size: UInt64
    public let hashAlg: UInt8
    public let hash: [UInt8]
}

public struct ManifestFrame {
    public let index: Int
    public let count: Int
    public let manifest: DecryptedManifest
    public let lead: [UInt8]
}

public struct DataChunkFrame {
    public let index: Int
    public let count: Int
    public let chunk: [UInt8]
}

public enum DecodedFrame {
    case manifest(ManifestFrame)
    case data(DataChunkFrame)
}

/// Decodes and fully validates a frame plaintext. Throws ProtocolError on anything malformed.
public func decodePlaintext(_ plain: [UInt8]) throws -> DecodedFrame {
    guard plain.count >= PLAINTEXT_HEADER_LEN else { throw ProtocolError("truncated") }
    let index = Int(BigEndian.u16(plain, at: 0))
    let count = Int(BigEndian.u16(plain, at: 2))
    let type = plain[4]
    guard count != 0, index < count else { throw ProtocolError("bad-index") }

    func need(_ n: Int, from o: Int) throws {
        guard o + n <= plain.count else { throw ProtocolError("truncated") }
    }

    if type == FrameType.manifest.rawValue {
        guard index == 0 else { throw ProtocolError("misplaced-manifest") }
        var o = PLAINTEXT_HEADER_LEN
        try need(2, from: o)
        guard let kind = ContentKind(rawValue: plain[o]) else { throw ProtocolError("bad-kind") }
        let nameLen = Int(plain[o + 1])
        o += 2
        try need(nameLen + 8 + 2, from: o)
        let nameBytes = Array(plain[o..<(o + nameLen)])
        o += nameLen
        let size = BigEndian.u64(plain, at: o)
        o += 8
        let hashAlg = plain[o]
        let hashLen = Int(plain[o + 1])
        o += 2
        guard SUPPORTED_HASH_ALGS.contains(hashAlg), hashLen == HASH_LEN else { throw ProtocolError("bad-hash") }
        try need(hashLen + 2, from: o)
        let hash = Array(plain[o..<(o + hashLen)])
        o += hashLen
        let leadLen = Int(BigEndian.u16(plain, at: o))
        o += 2
        try need(leadLen, from: o)
        let lead = Array(plain[o..<(o + leadLen)])
        guard UInt64(leadLen) <= size else { throw ProtocolError("lead-too-long") }
        guard isZero(plain[(o + leadLen)...]) else { throw ProtocolError("bad-padding") }
        return .manifest(ManifestFrame(
            index: index,
            count: count,
            manifest: DecryptedManifest(kind: kind, nameBytes: nameBytes, size: size, hashAlg: hashAlg, hash: hash),
            lead: lead
        ))
    }

    if type == FrameType.data.rawValue {
        guard index != 0 else { throw ProtocolError("misplaced-data") }
        guard plain.count >= PLAINTEXT_HEADER_LEN + 2 else { throw ProtocolError("truncated") }
        let chunkLen = Int(BigEndian.u16(plain, at: 5))
        guard chunkLen != 0, chunkLen <= MAX_CHUNK_BYTES else { throw ProtocolError("bad-chunk-length") }
        guard PLAINTEXT_HEADER_LEN + 2 + chunkLen <= plain.count else { throw ProtocolError("truncated") }
        let end = PLAINTEXT_HEADER_LEN + 2 + chunkLen
        guard isZero(plain[end...]) else { throw ProtocolError("bad-padding") }
        return .data(DataChunkFrame(index: index, count: count, chunk: Array(plain[7..<end])))
    }

    throw ProtocolError("bad-type")
}

/// Control characters and bidirectional controls: never shown, never in a file name.
private let nameStripped: Set<UInt32> = {
    var set = Set<UInt32>()
    for v in UInt32(0x0000)...UInt32(0x001F) { set.insert(v) }
    for v in UInt32(0x202A)...UInt32(0x202E) { set.insert(v) }
    for v in UInt32(0x2066)...UInt32(0x2069) { set.insert(v) }
    set.formUnion([0x007F, 0x200E, 0x200F, 0x061C])
    return set
}()

/**
 * Turns a name from the wire into one that is safe to display and to use as a
 * download file name: valid UTF-8, no control or bidi characters, no path
 * separators, no leading dot, bounded length. Returns '' when nothing is left.
 */
public func sanitizeName(_ nameBytes: [UInt8]) throws -> String {
    guard let name = try? StrictUTF8.decode(nameBytes) else { throw ProtocolError("bad-name") }
    var scalars: [Unicode.Scalar] = []
    scalars.reserveCapacity(name.unicodeScalars.count)
    for scalar in name.unicodeScalars {
        if nameStripped.contains(scalar.value) { continue }
        if scalar == "\\" || scalar == "/" {
            scalars.append("_")
        } else {
            scalars.append(scalar)
        }
    }
    // Leading dots and spaces would make a hidden file or a relative path.
    var start = 0
    while start < scalars.count, scalars[start] == "." || isJsWhitespace(scalars[start]) {
        start += 1
    }
    var end = scalars.count
    while end > start, isJsWhitespace(scalars[end - 1]) {
        end -= 1
    }
    var kept = Array(scalars[start..<end])
    if kept.count > 120 { kept = Array(kept.prefix(120)) }
    var out = ""
    out.unicodeScalars.append(contentsOf: kept)
    return out
}

/// Name bytes the sender puts on the wire.
public func encodeName(_ name: String, maxBytes: Int) -> [UInt8] {
    let sanitized: String
    do {
        sanitized = try sanitizeName(StrictUTF8.encode(name))
    } catch {
        sanitized = ""
    }
    return StrictUTF8.encode(StrictUTF8.truncate(sanitized, maxBytes: min(maxBytes, MAX_NAME_BYTES)))
}
