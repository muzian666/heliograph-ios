import Foundation
import Security

// Byte-level helpers shared by the protocol, QR and (indirectly) interface
// layers. Every multi-byte integer on the wire is big-endian; little-endian
// appears only inside Argon2 and BLAKE2, where the standard asks for it.

public enum Hex {
    private static let digits: [UInt8] = Array("0123456789abcdef".utf8)

    public static func encode(_ bytes: [UInt8]) -> String {
        var out = [UInt8]()
        out.reserveCapacity(bytes.count * 2)
        for byte in bytes {
            out.append(digits[Int(byte >> 4)])
            out.append(digits[Int(byte & 0x0f)])
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// Strict: odd length or any character outside 0-9, a-f, A-F gives nil.
    public static func decode(_ hex: String) -> [UInt8]? {
        let source = Array(hex.utf8)
        guard source.count % 2 == 0 else { return nil }
        func value(_ c: UInt8) -> UInt8? {
            switch c {
            case 0x30...0x39: return c - 0x30
            case 0x61...0x66: return c - 0x61 + 10
            case 0x41...0x46: return c - 0x41 + 10
            default: return nil
            }
        }
        var out = [UInt8]()
        out.reserveCapacity(source.count / 2)
        var i = 0
        while i < source.count {
            guard let hi = value(source[i]), let lo = value(source[i + 1]) else { return nil }
            out.append((hi << 4) | lo)
            i += 2
        }
        return out
    }
}

public func concatBytes(_ parts: [UInt8]...) -> [UInt8] {
    var count = 0
    for part in parts { count += part.count }
    var out = [UInt8]()
    out.reserveCapacity(count)
    for part in parts { out.append(contentsOf: part) }
    return out
}

/// Best-effort zeroisation of byte buffers holding secrets.
public func wipe(_ bytes: inout [UInt8]) {
    guard !bytes.isEmpty else { return }
    for i in 0..<bytes.count { bytes[i] = 0 }
}

/// Cryptographically secure random bytes from the system generator.
public func randomBytes(_ count: Int) -> [UInt8] {
    var out = [UInt8](repeating: 0, count: count)
    if count > 0 {
        let status = out.withUnsafeMutableBytes { buffer -> Int32 in
            SecRandomCopyBytes(kSecRandomDefault, count, buffer.baseAddress!)
        }
        precondition(status == errSecSuccess, "SecRandomCopyBytes failed: \(status)")
    }
    return out
}

/// Length-independent comparison for equal-length secrets.
public func constantTimeEqual(_ a: [UInt8], _ b: [UInt8]) -> Bool {
    guard a.count == b.count else { return false }
    var difference: UInt8 = 0
    for i in 0..<a.count { difference |= a[i] ^ b[i] }
    return difference == 0
}

public enum StrictUTF8 {
    public static func encode(_ text: String) -> [UInt8] {
        Array(text.utf8)
    }

    /// Throws on invalid byte sequences instead of silently substituting U+FFFD.
    /// A leading BOM stays a character, so this is a true inverse of `encode`.
    public static func decode(_ bytes: [UInt8]) throws -> String {
        // Foundation refuses invalid UTF-8 rather than repairing it. A leading BOM is put back as the
        // character it is, so that the decode is the exact inverse of `encode`.
        let body = bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? Array(bytes.dropFirst(3)) : bytes
        guard let text = String(bytes: body, encoding: .utf8) else {
            throw UTF8Error.invalidBytes
        }
        return bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? "\u{FEFF}" + text : text
    }

    /// Length in UTF-8 bytes, counted by code point.
    public static func byteLength(_ text: String) -> Int {
        text.utf8.count
    }

    /// Cuts a string so its UTF-8 form fits in maxBytes, without splitting a code point.
    public static func truncate(_ text: String, maxBytes: Int) -> String {
        var n = 0
        var out = ""
        for scalar in text.unicodeScalars {
            let width = UTF8.width(scalar)
            if n + width > maxBytes { break }
            n += width
            out.unicodeScalars.append(scalar)
        }
        return out
    }
}

public enum UTF8Error: Error {
    case invalidBytes
}

/// The whitespace JavaScript's `trim` and `\s` act on, which the name and passphrase rules are written against.
public let jsWhitespace: Set<UInt32> = {
    var set = Set<UInt32>()
    for scalar in "\t\n\u{0B}\u{0C}\r \u{00A0}\u{1680}\u{2028}\u{2029}\u{202F}\u{205F}\u{3000}\u{FEFF}".unicodeScalars {
        set.insert(scalar.value)
    }
    for v in UInt32(0x2000)...UInt32(0x200A) { set.insert(v) }
    return set
}()

public func isJsWhitespace(_ scalar: Unicode.Scalar) -> Bool {
    jsWhitespace.contains(scalar.value)
}

/// What JavaScript's `String.prototype.trim()` leaves: no leading or trailing whitespace.
public func jsTrim(_ text: String) -> String {
    let scalars = Array(text.unicodeScalars)
    var start = 0
    while start < scalars.count, isJsWhitespace(scalars[start]) { start += 1 }
    var end = scalars.count
    while end > start, isJsWhitespace(scalars[end - 1]) { end -= 1 }
    var out = ""
    out.unicodeScalars.append(contentsOf: scalars[start..<end])
    return out
}

extension Data {
    /// The whole contents as a fresh array.
    public var byteArray: [UInt8] { [UInt8](self) }
}

/// Big-endian readers over a byte array, used all over the wire formats.
public enum BigEndian {
    public static func u16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
    }

    public static func u32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset]) << 24 | UInt32(bytes[offset + 1]) << 16 | UInt32(bytes[offset + 2]) << 8 | UInt32(bytes[offset + 3])
    }

    public static func u64(_ bytes: [UInt8], at offset: Int) -> UInt64 {
        var value: UInt64 = 0
        for i in 0..<8 { value = value << 8 | UInt64(bytes[offset + i]) }
        return value
    }

    public static func u16(_ value: UInt16) -> [UInt8] {
        [UInt8(truncatingIfNeeded: value >> 8), UInt8(truncatingIfNeeded: value)]
    }

    public static func u32(_ value: UInt32) -> [UInt8] {
        (0..<4).reversed().map { UInt8(truncatingIfNeeded: value >> (UInt32($0) * 8)) }
    }

    public static func u64(_ value: UInt64) -> [UInt8] {
        (0..<8).reversed().map { UInt8(truncatingIfNeeded: value >> (UInt64($0) * 8)) }
    }
}

/// Little-endian writers, as Argon2 and BLAKE2 want them.
public enum LittleEndian {
    public static func u32(_ value: UInt32) -> [UInt8] {
        (0..<4).map { UInt8(truncatingIfNeeded: value >> (UInt32($0) * 8)) }
    }

    public static func u64(_ value: UInt64) -> [UInt8] {
        (0..<8).map { UInt8(truncatingIfNeeded: value >> (UInt64($0) * 8)) }
    }
}
