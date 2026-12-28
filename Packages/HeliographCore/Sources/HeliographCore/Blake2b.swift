/**
 * BLAKE2b (RFC 7693), unkeyed, with any output length up to 64 bytes.
 *
 * Only Argon2 uses it: for the pre-hashing digest H0 and for the
 * variable-length hash H' that produces blocks and the tag.
 */

enum Blake2b {
    static let iv: [UInt64] = [
        0x6a09e667f3bcc908, 0xbb67ae8584caa73b, 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1,
        0x510e527fade682d1, 0x9b05688c2b3e6c1f, 0x1f83d9abfb41bd6b, 0x5be0cd19137e2179,
    ]

    static let sigma: [[Int]] = [
        [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
        [14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3],
        [11, 8, 12, 0, 5, 2, 15, 13, 10, 14, 3, 6, 7, 1, 9, 4],
        [7, 9, 3, 1, 13, 12, 11, 14, 2, 6, 5, 10, 4, 0, 15, 8],
        [9, 0, 5, 7, 2, 4, 10, 15, 14, 1, 11, 12, 6, 8, 3, 13],
        [2, 12, 6, 10, 0, 11, 8, 3, 4, 13, 7, 5, 15, 14, 1, 9],
        [12, 5, 1, 15, 14, 13, 4, 10, 0, 7, 6, 3, 9, 2, 8, 11],
        [13, 11, 7, 14, 12, 1, 3, 9, 5, 0, 15, 4, 8, 6, 2, 10],
        [6, 15, 14, 9, 11, 3, 0, 8, 12, 2, 13, 7, 1, 4, 10, 5],
        [10, 2, 8, 4, 7, 6, 1, 5, 15, 11, 9, 14, 3, 12, 13, 0],
    ]

    @inline(__always)
    static func rotr(_ x: UInt64, _ n: UInt64) -> UInt64 {
        (x >> n) | (x << (64 - n))
    }

    @inline(__always)
    static func loadLE64(_ bytes: [UInt8], _ offset: Int) -> UInt64 {
        var value: UInt64 = 0
        for i in (0..<8).reversed() {
            value = value << 8 | UInt64(bytes[offset + i])
        }
        return value
    }

    @inline(__always)
    static func g(_ a: inout UInt64, _ b: inout UInt64, _ c: inout UInt64, _ d: inout UInt64, _ x: UInt64, _ y: UInt64) {
        a = a &+ b &+ x
        d = rotr(d ^ a, 32)
        c = c &+ d
        b = rotr(b ^ c, 24)
        a = a &+ b &+ y
        d = rotr(d ^ a, 16)
        c = c &+ d
        b = rotr(b ^ c, 63)
    }

    /// One compression: mixes a 128-byte little-endian block into the state.
    static func compress(_ h: inout [UInt64], _ block: [UInt8], count: UInt64, last: Bool) {
        var v = [UInt64](repeating: 0, count: 16)
        for i in 0..<8 {
            v[i] = h[i]
            v[i + 8] = iv[i]
        }
        v[12] ^= count
        if last { v[14] = ~v[14] }
        var m = [UInt64](repeating: 0, count: 16)
        for i in 0..<16 { m[i] = loadLE64(block, i * 8) }

        // Through a pointer: the round mixes four words of one state at a time, which
        // array exclusivity checking would refuse.
        v.withUnsafeMutableBufferPointer { vp in
            let w = vp.baseAddress!
            for round in 0..<12 {
                let s = sigma[round % sigma.count] // 12 rounds over a table of 10 rows
                g(&w[0], &w[4], &w[8], &w[12], m[s[0]], m[s[1]])
                g(&w[1], &w[5], &w[9], &w[13], m[s[2]], m[s[3]])
                g(&w[2], &w[6], &w[10], &w[14], m[s[4]], m[s[5]])
                g(&w[3], &w[7], &w[11], &w[15], m[s[6]], m[s[7]])
                g(&w[0], &w[5], &w[10], &w[15], m[s[8]], m[s[9]])
                g(&w[1], &w[6], &w[11], &w[12], m[s[10]], m[s[11]])
                g(&w[2], &w[7], &w[8], &w[13], m[s[12]], m[s[13]])
                g(&w[3], &w[4], &w[9], &w[14], m[s[14]], m[s[15]])
            }
        }
        for i in 0..<8 { h[i] ^= v[i] ^ v[i + 8] }
    }

    /// The unkeyed hash of `input` with `outputLength` bytes of output (1...64).
    static func hash(_ input: [UInt8], outputLength: Int) -> [UInt8] {
        precondition((1...64).contains(outputLength))
        var h = iv
        // Parameter block for an unkeyed hash: digest length, no key, fanout 1, depth 1.
        h[0] ^= 0x01010000 | UInt64(outputLength) // digest length, no key, fanout 1, depth 1

        let blockLength = 128
        var count: UInt64 = 0
        var offset = 0
        // Every full block except the last one is compressed as a non-final block.
        while input.count - offset > blockLength {
            count &+= UInt64(blockLength)
            compress(&h, Array(input[offset..<(offset + blockLength)]), count: count, last: false)
            offset += blockLength
        }
        var last = Array(input[offset...])
        last.append(contentsOf: [UInt8](repeating: 0, count: blockLength - last.count))
        compress(&h, last, count: count &+ UInt64(input.count - offset), last: true)

        var out = [UInt8]()
        out.reserveCapacity(outputLength)
        for word in h {
            for i in 0..<8 { out.append(UInt8(truncatingIfNeeded: word >> (UInt64(i) * 8))) }
        }
        return Array(out.prefix(outputLength))
    }
}
