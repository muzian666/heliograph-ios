/**
 * Per-frame authenticated encryption with AES-256-GCM (CryptoKit).
 *
 * IV = 8-byte prefix derived from the transfer salt || 4-byte frame nonce.
 * The key is unique per transfer (it depends on the random salt), and the
 * sender gives every frame its own nonce, so an IV never repeats under a key.
 *
 * The primitives are the system's own, exactly as the web page uses the
 * browser's WebCrypto; no third-party cryptography is involved.
 */

import CryptoKit
import Foundation

public enum Cipher {
    public static let IV_LEN = 12
    public static let IV_PREFIX_LEN = 8
    static let IV_LABEL: [UInt8] = Array("QRT frame iv v1".utf8)
    static let NONCE_MASK_LABEL: [UInt8] = Array("QRT frame nonce mask v1".utf8)

    public static func sha256(_ bytes: [UInt8]) -> [UInt8] {
        Data(SHA256.hash(data: Data(bytes))).byteArray
    }

    public static func sha256(_ data: Data) -> [UInt8] {
        Data(SHA256.hash(data: data)).byteArray
    }

    public static func deriveIvPrefix(salt: [UInt8]) -> [UInt8] {
        Array(sha256(IV_LABEL + salt).prefix(IV_PREFIX_LEN))
    }

    /// The word that hides the frame index in the nonce each frame goes out
    /// with (see nonceForIndex). It comes from the transfer key, so only the
    /// two ends can trace a nonce back to a frame.
    ///
    /// It is the GCM tag of an empty message, under an IV that no frame can
    /// ever use: frame IVs all begin with the transfer's IV prefix and this
    /// one begins with the inverted prefix.
    public static func deriveNonceMask(key: SymmetricKey, ivPrefix: [UInt8]) throws -> [UInt8] {
        guard ivPrefix.count == IV_PREFIX_LEN else { throw CipherError.badIvPrefixLength }
        let reserved = ivPrefix.map { $0 ^ 0xff }
        let iv = reserved + [UInt8](repeating: 0, count: IV_LEN - IV_PREFIX_LEN)
        let tag = try sealRaw(key: key, iv: iv, aad: NONCE_MASK_LABEL, plaintext: [])
        return Array(tag.prefix(IV_LEN - IV_PREFIX_LEN))
    }

    public static func buildIv(_ ivPrefix: [UInt8], _ nonce: [UInt8]) throws -> [UInt8] {
        guard ivPrefix.count == IV_PREFIX_LEN, nonce.count == IV_LEN - IV_PREFIX_LEN else {
            throw CipherError.badIvParts
        }
        return ivPrefix + nonce
    }

    /// Ciphertext followed by the 16-byte tag, as it goes on the wire.
    public static func seal(key: SymmetricKey, iv: [UInt8], aad: [UInt8], plaintext: [UInt8]) throws -> [UInt8] {
        try sealRaw(key: key, iv: iv, aad: aad, plaintext: plaintext)
    }

    private static func sealRaw(key: SymmetricKey, iv: [UInt8], aad: [UInt8], plaintext: [UInt8]) throws -> [UInt8] {
        let nonce = try AES.GCM.Nonce(data: Data(iv))
        let box = try AES.GCM.seal(Data(plaintext), using: key, nonce: nonce, authenticating: Data(aad))
        // Built by hand rather than from `combined`, which is nil for an empty plaintext.
        return box.ciphertext.byteArray + box.tag.byteArray
    }

    /// Returns the plaintext, or nil when authentication fails.
    public static func open(key: SymmetricKey, iv: [UInt8], aad: [UInt8], ciphertext: [UInt8]) -> [UInt8]? {
        guard ciphertext.count >= TAG_LEN else { return nil }
        let tag = Array(ciphertext.suffix(TAG_LEN))
        let body = Array(ciphertext.dropLast(TAG_LEN))
        do {
            let nonce = try AES.GCM.Nonce(data: Data(iv))
            let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: Data(body), tag: Data(tag))
            return try AES.GCM.open(box, using: key, authenticating: Data(aad)).byteArray
        } catch {
            return nil
        }
    }
}

public enum CipherError: Error {
    case badIvPrefixLength
    case badIvParts
    case badKeyLength
}
