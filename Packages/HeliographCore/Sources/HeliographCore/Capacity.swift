/**
 * How much a single QR code can carry, and how a transfer is split into frames.
 *
 * Frame text is Base45, so the encoder uses QR "alphanumeric mode". Its
 * capacity is derived from the number of data codewords of a version and
 * error-correction level; the table below is the one the web page verifies
 * against its own encoder for all 160 combinations, and the tests here verify
 * the same way against this encoder and against Apple's decoder.
 */

public enum ECCLevel: String, CaseIterable, Hashable, Sendable {
    case L, M, Q, H

    /// The two bits of the format information that name the level.
    public var formatBits: Int {
        switch self {
        case .L: return 1
        case .M: return 0
        case .Q: return 3
        case .H: return 2
        }
    }
}

public let MAX_QR_VERSION = 40
/// One index and one count field, both 16-bit.
public let MAX_FRAMES = 65535
/// The manifest must always leave this much room for its lead chunk.
public let MIN_CHUNK_BYTES = 64

/// Data codewords per QR version (index 1-40) and error-correction level (L, M, Q, H).
public let DATA_CODEWORDS: [[Int]?] = [
    nil,
    [19, 16, 13, 9], [34, 28, 22, 16], [55, 44, 34, 26], [80, 64, 48, 36], [108, 86, 62, 46],
    [136, 108, 76, 60], [156, 124, 88, 66], [194, 154, 110, 86], [232, 182, 132, 100], [274, 216, 154, 122],
    [324, 254, 180, 140], [370, 290, 206, 158], [428, 334, 244, 180], [461, 365, 261, 197], [523, 415, 295, 223],
    [589, 453, 325, 253], [647, 507, 367, 283], [721, 563, 397, 313], [795, 627, 445, 341], [861, 669, 485, 385],
    [932, 714, 512, 406], [1006, 782, 568, 442], [1094, 860, 614, 464], [1174, 914, 664, 514], [1276, 1000, 718, 538],
    [1370, 1062, 754, 596], [1468, 1128, 808, 628], [1531, 1193, 871, 661], [1631, 1267, 911, 701], [1735, 1373, 985, 745],
    [1843, 1455, 1033, 793], [1955, 1541, 1115, 845], [2071, 1631, 1171, 901], [2191, 1725, 1231, 961], [2306, 1812, 1286, 986],
    [2434, 1914, 1354, 1054], [2566, 1992, 1426, 1096], [2702, 2102, 1502, 1142], [2812, 2216, 1582, 1222], [2956, 2334, 1666, 1276],
]

public struct SizePreset: Hashable, Sendable {
    public let id: String
    public let version: Int
}

/// The sizes offered in the interface; their display words live in the string table (`opt.size.*`).
public let SIZE_PRESETS: [SizePreset] = [
    SizePreset(id: "xs", version: 10),
    SizePreset(id: "s", version: 15),
    SizePreset(id: "m", version: 20),
    SizePreset(id: "l", version: 26),
    SizePreset(id: "xl", version: 40),
]

/**
 * What a transfer starts with. Chosen for a camera that is not sharp: a
 * smaller code has fewer, larger modules, and the highest error-correction
 * level puts up with blur, glare and a bad angle. Both cost capacity, which
 * the frame interval pays for in time rather than in failed reads.
 */
public let DEFAULT_SIZE_PRESET = "s"
public let DEFAULT_ECC: ECCLevel = .H

/// Bits of the character-count field in alphanumeric mode.
public func charCountBits(version: Int) -> Int {
    version <= 9 ? 9 : version <= 26 ? 11 : 13
}

/// Characters of QR alphanumeric mode that fit in a version at an ECC level.
public func alphanumericChars(version: Int, ecc: ECCLevel) throws -> Int {
    guard (1...MAX_QR_VERSION).contains(version), let row = DATA_CODEWORDS[version] else {
        throw CapacityError.badQRParameters
    }
    let bits = row[ECCLevel.allCases.firstIndex(of: ecc)!] * 8 - 4 - charCountBits(version: version)
    return (bits / 11) * 2 + (bits % 11 >= 6 ? 1 : 0)
}

public struct FrameCapacity: Hashable, Sendable {
    public let version: Int
    public let ecc: ECCLevel
    public let encrypted: Bool
    public let modules: Int
    public let chars: Int
    public let frameBytes: Int
    public let plaintextBytes: Int
    /// Largest chunk a data frame can carry.
    public let chunkBytes: Int
}

/**
 * What one frame can carry for a QR version and error-correction level.
 * An encrypted frame ends with its 16-byte authentication tag; an unencrypted
 * one does not, so the same code carries that much more for it.
 */
public func frameCapacity(version: Int, ecc: ECCLevel, encrypted: Bool = true) throws -> FrameCapacity {
    let chars = try alphanumericChars(version: version, ecc: ecc)
    let frameBytes = base45MaxBytes(chars)
    let plaintextBytes = frameBytes - HEADER_LEN - (encrypted ? TAG_LEN : 0)
    guard plaintextBytes >= MIN_PLAINTEXT_LEN else { throw CapacityError.capacityTooSmall }
    return FrameCapacity(
        version: version,
        ecc: ecc,
        encrypted: encrypted,
        modules: version * 4 + 17,
        chars: chars,
        frameBytes: frameBytes,
        plaintextBytes: plaintextBytes,
        chunkBytes: plaintextBytes - PLAINTEXT_HEADER_LEN - 2
    )
}

public func presetById(_ id: String) -> SizePreset {
    SIZE_PRESETS.first { $0.id == id } ?? SIZE_PRESETS.first { $0.id == DEFAULT_SIZE_PRESET }!
}

public func presetByVersion(_ version: Int) -> SizePreset? {
    SIZE_PRESETS.first { $0.version == version }
}

public enum CapacityError: Error, Equatable {
    case frameTooSmall
    case tooLarge
    case badContentSize
    case badQRParameters
    case capacityTooSmall
}

/**
 * Splits `size` bytes into frames for a capacity and a name length.
 * Chunk 0 travels inside the manifest frame.
 */
public func planTransfer(size: Int, capacity: FrameCapacity, nameByteLength: Int) throws -> (count: Int, chunkSize: Int) {
    guard size > 0 else { throw CapacityError.badContentSize }
    let leadRoom = capacity.plaintextBytes - manifestPlaintextLength(nameByteLength, 0)
    guard leadRoom >= MIN_CHUNK_BYTES else { throw CapacityError.frameTooSmall }
    let chunkSize = min(size, leadRoom)
    let count = size <= chunkSize ? 1 : 1 + (size - chunkSize + chunkSize - 1) / chunkSize
    guard count <= MAX_FRAMES else { throw CapacityError.tooLarge }
    return (count, chunkSize)
}
