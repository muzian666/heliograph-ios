/**
 * The check code: the number a person compares between the two screens.
 *
 * The receiver never shows a code of its own. The sender's screen shows this
 * one, and the receiver types its first and last characters. It is made from
 * everything a transfer claims to be, so that a transfer with another name,
 * another type or another length cannot pass as the one on the sender's
 * screen, however its content was chosen:
 *
 *   hash       = SHA-256(content)
 *   check code = SHA-256("QRT check code v2" ‖ type ‖ length ‖ name length ‖ name ‖ hash)
 *
 * The type is one byte (1 text, 2 file), the length eight bytes, the name
 * length two bytes and the name exactly as it travels in the manifest frame,
 * all big-endian. A text has no name.
 *
 * Eight characters at each end are asked for, 64 bits. Finding a different
 * content with the same two ends takes about 2⁶⁴ attempts.
 *
 * Transfers of protocol version 1 have no such code: their sending screen
 * showed the content hash itself, and a receiver shows exactly that for them.
 */

let CHECK_CODE_LABEL: [UInt8] = Array("QRT check code v2".utf8)

/// Characters at each end that a person types.
public let CHECK_CODE_CHARS = 8

public struct CheckCodeFields {
    /// The name as it travels in the manifest; ignored for a text.
    public let kind: ContentKind
    public let nameBytes: [UInt8]
    public let size: UInt64
    public let contentHash: [UInt8]

    public init(kind: ContentKind, nameBytes: [UInt8], size: UInt64, contentHash: [UInt8]) {
        self.kind = kind
        self.nameBytes = nameBytes
        self.size = size
        self.contentHash = contentHash
    }
}

/// The check code of a transfer, as uppercase hex.
public func checkCodeHex(_ fields: CheckCodeFields) throws -> String {
    guard fields.contentHash.count == 32 else { throw CheckCodeError.badContentHash }
    let name = fields.kind == .file ? fields.nameBytes : []
    var head = [UInt8](repeating: 0, count: 11)
    head[0] = fields.kind.rawValue
    head.replaceSubrange(1..<5, with: BigEndian.u32(UInt32(fields.size >> 32)))
    head.replaceSubrange(5..<9, with: BigEndian.u32(UInt32(truncatingIfNeeded: fields.size)))
    head.replaceSubrange(9..<11, with: BigEndian.u16(UInt16(name.count)))
    return Hex.encode(Cipher.sha256(CHECK_CODE_LABEL + head + name + fields.contentHash))
}

public enum CheckCodeError: Error {
    case badContentHash
}
