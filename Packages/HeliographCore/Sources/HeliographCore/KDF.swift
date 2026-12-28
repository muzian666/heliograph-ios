/**
 * Key derivation: Argon2id (RFC 9106) over the shared passphrase.
 *
 * The KDF is what stands between a captured QR code and an offline guessing
 * attack, so it is memory-hard and deliberately expensive: 64 MiB, 3 passes.
 * It runs once per transfer on each side, never per frame. The parameters are
 * fixed by the KDF id in the frame header so both ends agree, and so is the
 * form the passphrase is in before it is derived.
 */

import CryptoKit
import Foundation

public let ARGON2_MEMORY_KIB = 65536
public let ARGON2_ITERATIONS = 3
public let ARGON2_PARALLELISM = 1
public let ARGON2_VERSION: UInt32 = 0x13
public let KEY_LEN = 32

/// Minimum Argon2 salt length required by RFC 9106.
public let MIN_SALT_LEN = 8

public enum KDFError: Error, Equatable {
    case saltTooShort
    case unknownKdfId
    case badKeyLength
    case derivationFailed
}

/// The Argon2id parameters of the protocol, as the interface describes them.
public struct Argon2Params: Equatable, Sendable {
    public let m = ARGON2_MEMORY_KIB
    public let t = ARGON2_ITERATIONS
    public let p = ARGON2_PARALLELISM
    public let dkLen = KEY_LEN
    public let version = ARGON2_VERSION
}

public let ARGON2_PARAMS = Argon2Params()

/// Derives 32 key bytes from a password and a transfer salt. The caller owns the result and must wipe it.
/// Expensive (64 MiB of memory, a fraction of a second): call it off the main actor.
public func deriveKeyBytes(password: [UInt8], salt: [UInt8]) throws -> [UInt8] {
    guard salt.count >= MIN_SALT_LEN else { throw KDFError.saltTooShort }
    do {
        return try argon2id(password: password, salt: salt, memoryKiB: ARGON2_PARAMS.m, iterations: ARGON2_PARAMS.t, parallelism: ARGON2_PARAMS.p, tagLength: ARGON2_PARAMS.dkLen)
    } catch {
        throw KDFError.derivationFailed
    }
}

/**
 * The passphrase, typed in any form, as the UTF-8 bytes that a frame's KDF id
 * derives from. Returns nil when nothing is left of it, which is the case for
 * an input made of symbols only.
 */
public func passwordBytes(_ passphrase: String?, kdfId: KdfId = .current) throws -> [UInt8]? {
    // An unencrypted frame derives no key, so there are no bytes to derive one from.
    guard kdfId.isEncrypted else { throw KDFError.unknownKdfId }
    guard let passphrase else { return nil }
    let form = kdfId == .argon2idV1 ? normalizePassphraseLegacy(passphrase) : normalizePassphrase(passphrase)
    guard !form.isEmpty else { return nil }
    return StrictUTF8.encode(form)
}

/// Imports raw key bytes as an AES-256-GCM key. The raw bytes are zeroed whatever happens.
public func importAesKey(_ rawKey: inout [UInt8], usage: KeyUsage) throws -> SymmetricKey {
    guard rawKey.count == KEY_LEN else { throw KDFError.badKeyLength }
    defer { wipe(&rawKey) }
    return SymmetricKey(data: Data(rawKey))
}

public enum KeyUsage {
    case encrypt
    case decrypt
}
