/**
 * Base45 in the alphabet of RFC 9285. Its alphabet is exactly the 45
 * characters of the QR "alphanumeric mode", so a frame costs 5.5 bits per byte
 * instead of 8 and every QR decoder returns the text unchanged.
 *
 * One deliberate difference from the RFC: two bytes are read as one big-endian
 * number, not a little-endian one, as everywhere else on the wire. Both ends of
 * a transfer are Heliograph, so nothing else ever reads a frame.
 *
 * Two properties matter here:
 *  - an encoded string never starts or ends with a space when it starts with
 *    the ASCII frame magic, because the most significant digit of a full pair
 *    is at most 32 and a trailing single byte contributes a digit below 6;
 *  - decoding is strict, so a foreign QR code is rejected, never reinterpreted.
 */

let BASE45_ALPHABET = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:".utf8)

/// Value of a character, or -1 when it is not in the alphabet.
private func base45Code(_ c: UInt8) -> Int {
    guard c < 128 else { return -1 }
    return BASE45_CODES[Int(c)]
}

private let BASE45_CODES: [Int] = {
    var codes = [Int](repeating: -1, count: 128)
    for (i, c) in BASE45_ALPHABET.enumerated() { codes[Int(c)] = i }
    return codes
}()

public func base45Encode(_ bytes: [UInt8]) -> String {
    var out = [UInt8]()
    out.reserveCapacity(bytes.count / 2 * 3 + 2)
    var i = 0
    while i + 1 < bytes.count {
        let v = Int(bytes[i]) * 256 + Int(bytes[i + 1])
        out.append(BASE45_ALPHABET[v % 45])
        out.append(BASE45_ALPHABET[(v / 45) % 45])
        out.append(BASE45_ALPHABET[v / 2025])
        i += 2
    }
    if bytes.count % 2 == 1 {
        let v = Int(bytes[bytes.count - 1])
        out.append(BASE45_ALPHABET[v % 45])
        out.append(BASE45_ALPHABET[v / 45])
    }
    return String(decoding: out, as: UTF8.self)
}

/// The decoded bytes, or nil when the text is not valid Base45.
public func base45Decode(_ text: String) -> [UInt8]? {
    let source = Array(text.utf8)
    let len = source.count
    guard len > 0, len % 3 != 1 else { return nil }
    var out = [UInt8]()
    out.reserveCapacity(base45MaxBytes(len))
    let tripleEnd = len - (len % 3)
    var i = 0
    while i < tripleEnd {
        let c0 = base45Code(source[i])
        let c1 = base45Code(source[i + 1])
        let c2 = base45Code(source[i + 2])
        guard c0 >= 0, c1 >= 0, c2 >= 0 else { return nil }
        let v = c0 + c1 * 45 + c2 * 2025
        guard v <= 0xffff else { return nil }
        out.append(UInt8(v >> 8))
        out.append(UInt8(v & 0xff))
        i += 3
    }
    if len % 3 == 2 {
        let c0 = base45Code(source[i])
        let c1 = base45Code(source[i + 1])
        guard c0 >= 0, c1 >= 0 else { return nil }
        let v = c0 + c1 * 45
        guard v <= 0xff else { return nil }
        out.append(UInt8(v))
    }
    return out
}

/// Number of characters base45Encode produces for n bytes.
public func base45EncodedLength(_ n: Int) -> Int {
    (n / 2) * 3 + (n % 2) * 2
}

/// Largest number of bytes whose Base45 form fits in `chars` characters.
public func base45MaxBytes(_ chars: Int) -> Int {
    (chars / 3) * 2 + (chars % 3 == 2 ? 1 : 0)
}
