/**
 * QR code matrix from frame text. Pure Swift, written from ISO/IEC 18004.
 *
 * Frame text is Base45, which is exactly the QR "alphanumeric mode" alphabet,
 * so the encoder is told to use that mode: 5.5 bits per byte instead of 8. The
 * system's own generator (CoreImage) only encodes bytes, which would make the
 * same frame a visibly larger code, so this is the one piece of the QR path
 * that is not Apple's. It is checked two ways in the tests: against the
 * capacity table the web page verified for all 160 combinations of version
 * and error-correction level, and by decoding the result with Apple's Vision.
 *
 * Decoding, on the other hand, is entirely the system's: Vision never sees a
 * code this encoder made until it reads it off a camera or a picture.
 */

import CoreGraphics
import Foundation

public struct QRMatrix: Sendable, Hashable {
    public let version: Int
    public let ecc: ECCLevel
    /// Modules per side, without the quiet zone: 4 * version + 17.
    public let size: Int
    /// Row-major, one byte per module: 1 = dark, 0 = light.
    public let modules: [UInt8]
    /// The mask pattern that was chosen, 0 to 7.
    public let mask: Int
    /// Which modules are function patterns and format/version information, never data.
    let isFunction: [Bool]

    public func isDark(row: Int, col: Int) -> Bool {
        modules[row * size + col] == 1
    }

    /**
     * Rasterises the code with every module on whole pixels: a module that
     * straddles pixels blurs into grey on the camera side and costs
     * error-correction capacity. `quiet` is the quiet zone in modules (the
     * standard asks for four), painted white so the margin travels with the
     * image rather than depending on what is behind it.
     */
    public func render(pixelsPerModule: Int, quiet: Int = 4) -> CGImage {
        precondition(pixelsPerModule >= 1 && quiet >= 0)
        let total = (size + quiet * 2) * pixelsPerModule
        var pixels = [UInt8](repeating: 255, count: total * total)
        for row in 0..<size {
            let y0 = (row + quiet) * pixelsPerModule
            for col in 0..<size where modules[row * size + col] == 1 {
                let x0 = (col + quiet) * pixelsPerModule
                for y in y0..<(y0 + pixelsPerModule) {
                    let start = y * total + x0
                    for i in 0..<pixelsPerModule { pixels[start + i] = 0 }
                }
            }
        }
        let data = Data(pixels) as CFData
        guard let provider = CGDataProvider(data: data),
              let image = CGImage(
                width: total,
                height: total,
                bitsPerComponent: 8,
                bitsPerPixel: 8,
                bytesPerRow: total,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: CGColorRenderingIntent.defaultIntent
              ) else {
            preconditionFailure("could not create the QR image")
        }
        return image
    }

    /// Device pixels per module when the code is shown in a square of `availablePixels` device pixels.
    public static func pixelsPerModule(modules: Int, availablePixels: CGFloat) -> Int {
        max(1, Int((availablePixels / CGFloat(modules + 8)).rounded(.down)))
    }
}

public enum QREncodeError: Error, Equatable {
    case emptyText
    case characterNotSupported
    case overflow
    case badVersion
}

enum QRTables {
    /// Error-correction codewords per block, by level then version (index 0 unused).
    static let ECC_CODEWORDS_PER_BLOCK: [[Int]] = [
        [-1, 7, 10, 15, 20, 26, 18, 20, 24, 30, 18, 20, 24, 26, 30, 22, 24, 28, 30, 28, 28, 28, 28, 30, 30, 26, 28, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30],
        [-1, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26, 30, 22, 22, 24, 24, 28, 28, 26, 26, 26, 26, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28],
        [-1, 13, 22, 18, 26, 18, 24, 18, 22, 20, 24, 28, 26, 24, 20, 30, 24, 28, 28, 26, 30, 28, 30, 30, 30, 30, 28, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30],
        [-1, 17, 28, 22, 16, 22, 28, 26, 26, 24, 28, 24, 28, 22, 24, 24, 30, 28, 28, 26, 28, 30, 24, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30],
    ]

    /// Number of blocks the data is split into, by level then version (index 0 unused).
    static let NUM_ERROR_CORRECTION_BLOCKS: [[Int]] = [
        [-1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 4, 4, 4, 4, 4, 6, 6, 6, 6, 7, 8, 8, 9, 9, 10, 12, 12, 12, 13, 14, 15, 16, 17, 18, 19, 19, 20, 21, 22, 24, 25],
        [-1, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10, 10, 11, 13, 14, 16, 17, 17, 18, 20, 21, 23, 25, 26, 28, 29, 31, 33, 35, 37, 38, 40, 43, 45, 47, 49],
        [-1, 1, 1, 2, 2, 4, 4, 6, 6, 8, 8, 8, 10, 12, 16, 12, 17, 16, 18, 21, 20, 23, 23, 25, 27, 29, 34, 34, 35, 38, 40, 43, 45, 48, 51, 53, 56, 59, 62, 65, 68],
        [-1, 1, 1, 2, 4, 4, 4, 5, 6, 8, 8, 11, 11, 16, 16, 18, 16, 19, 21, 25, 25, 25, 34, 30, 32, 35, 37, 40, 42, 45, 48, 51, 54, 57, 60, 63, 66, 70, 74, 77, 81],
    ]

    static let PENALTY_N1 = 3
    static let PENALTY_N2 = 3
    static let PENALTY_N3 = 40
    static let PENALTY_N4 = 10

    /// Number of modules available for codewords (data and error correction), before rounding down to bytes.
    static func rawDataModules(version: Int) -> Int {
        precondition((1...40).contains(version))
        var result = (16 * version + 128) * version + 64
        if version >= 2 {
            let numAlign = version / 7 + 2
            result -= (25 * numAlign - 10) * numAlign - 55
            if version >= 7 { result -= 36 }
        }
        return result
    }

    static func totalCodewords(version: Int) -> Int {
        rawDataModules(version: version) / 8
    }

    static func eccCodewordsPerBlock(version: Int, ecc: ECCLevel) -> Int {
        ECC_CODEWORDS_PER_BLOCK[ECCLevel.allCases.firstIndex(of: ecc)!][version]
    }

    static func errorCorrectionBlocks(version: Int, ecc: ECCLevel) -> Int {
        NUM_ERROR_CORRECTION_BLOCKS[ECCLevel.allCases.firstIndex(of: ecc)!][version]
    }

    static func dataCodewords(version: Int, ecc: ECCLevel) -> Int {
        totalCodewords(version: version) - eccCodewordsPerBlock(version: version, ecc: ecc) * errorCorrectionBlocks(version: version, ecc: ecc)
    }

    /// Ascending positions of the alignment patterns, used on both axes.
    static func alignmentPatternPositions(version: Int) -> [Int] {
        if version == 1 { return [] }
        let numAlign = version / 7 + 2
        let step = (version * 8 + numAlign * 3 + 5) / (numAlign * 4 - 4) * 2
        var result = [6]
        var pos = version * 4 + 10
        while result.count < numAlign {
            result.insert(pos, at: 1)
            pos -= step
        }
        return result
    }

    // --- Reed-Solomon over GF(2^8) with the primitive polynomial 0x11D ---

    /// The product of two field elements, by Russian peasant multiplication.
    static func rsMultiply(_ x: UInt8, _ y: UInt8) -> UInt8 {
        var z = Int(0)
        for i in (0...7).reversed() {
            z = (z << 1) ^ ((z >> 7) * 0x11D)
            z ^= (Int(y >> i) & 1) * Int(x)
        }
        return UInt8(z)
    }

    /// The generator polynomial of the given degree, highest power first, the leading 1 dropped.
    static func rsDivisor(_ degree: Int) -> [UInt8] {
        var result = [UInt8](repeating: 0, count: degree - 1) + [1]
        var root: UInt8 = 1
        for _ in 0..<degree {
            for j in 0..<result.count {
                result[j] = rsMultiply(result[j], root)
                if j + 1 < result.count { result[j] ^= result[j + 1] }
            }
            root = rsMultiply(root, 0x02)
        }
        return result
    }

    /// The remainder of the data polynomial over the divisor: the error-correction codewords.
    static func rsRemainder(_ data: [UInt8], _ divisor: [UInt8]) -> [UInt8] {
        var result = [UInt8](repeating: 0, count: divisor.count)
        for byte in data {
            let factor = byte ^ result.removeFirst()
            result.append(0)
            for i in 0..<divisor.count { result[i] ^= rsMultiply(divisor[i], factor) }
        }
        return result
    }
}

public enum QREncoder {
    /// The 45 characters of alphanumeric mode with their values.
    static let ALPHANUMERIC_VALUES: [UInt8: Int] = {
        var table = [UInt8: Int](minimumCapacity: 45)
        let alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:".utf8)
        for (i, c) in alphabet.enumerated() { table[c] = i }
        return table
    }()

    /**
     * Encodes `text` in alphanumeric mode at an error-correction level, in the
     * smallest version from `minVersion` up that holds it. Throws `overflow`
     * when no version does, and `characterNotSupported` for anything outside
     * the 45-character alphabet.
     */
    public static func encode(_ text: String, ecc: ECCLevel, minVersion: Int = 1) throws -> QRMatrix {
        guard (1...40).contains(minVersion) else { throw QREncodeError.badVersion }
        let bytes = Array(text.utf8)
        guard !bytes.isEmpty else { throw QREncodeError.emptyText }
        var values = [Int]()
        values.reserveCapacity(bytes.count)
        for byte in bytes {
            guard let value = ALPHANUMERIC_VALUES[byte] else { throw QREncodeError.characterNotSupported }
            values.append(value)
        }

        // The version: the smallest that holds the text in this mode and level.
        var version = minVersion
        var dataCapacityBits = 0
        var neededBits = 0
        while true {
            dataCapacityBits = QRTables.dataCodewords(version: version, ecc: ecc) * 8
            neededBits = 4 + charCountBits(version: version) + (values.count / 2) * 11 + (values.count % 2) * 6
            if neededBits <= dataCapacityBits || version == 40 { break }
            version += 1
        }
        guard neededBits <= dataCapacityBits else { throw QREncodeError.overflow }

        // --- the bit stream: mode, character count, the text, terminator, padding ---
        var bits = [Bool]()
        bits.reserveCapacity(dataCapacityBits)
        func append(_ value: Int, _ length: Int) {
            for i in (0..<length).reversed() { bits.append((value >> i) & 1 == 1) }
        }
        append(0b0010, 4) // alphanumeric mode (0001 numeric, 0010 alphanumeric, 0100 byte)
        append(values.count, charCountBits(version: version))
        var i = 0
        while i + 1 < values.count {
            append(values[i] * 45 + values[i + 1], 11)
            i += 2
        }
        if i < values.count { append(values[i], 6) }
        append(0, min(4, dataCapacityBits - bits.count)) // terminator
        if bits.count % 8 != 0 { append(0, 8 - bits.count % 8) }
        var padByte: UInt8 = 0xEC
        while bits.count < dataCapacityBits {
            append(Int(padByte), 8)
            padByte = padByte == 0xEC ? 0x11 : 0xEC
        }
        var codewords = [UInt8]()
        codewords.reserveCapacity(bits.count / 8)
        for i in stride(from: 0, to: bits.count, by: 8) {
            var byte = 0
            for j in 0..<8 { byte = byte << 1 | (bits[i + j] ? 1 : 0) }
            codewords.append(UInt8(byte))
        }

        // --- error correction, block by block, then interleaving ---
        let numBlocks = QRTables.errorCorrectionBlocks(version: version, ecc: ecc)
        let eccLen = QRTables.eccCodewordsPerBlock(version: version, ecc: ecc)
        let rawCodewords = QRTables.totalCodewords(version: version)
        let numShortBlocks = numBlocks - rawCodewords % numBlocks
        let shortBlockLen = rawCodewords / numBlocks
        let shortDataLen = shortBlockLen - eccLen
        let divisor = QRTables.rsDivisor(eccLen)
        var blocks = [[UInt8]]()
        blocks.reserveCapacity(numBlocks)
        var offset = 0
        for index in 0..<numBlocks {
            let dataLen = shortDataLen + (index < numShortBlocks ? 0 : 1)
            let data = Array(codewords[offset..<(offset + dataLen)])
            offset += dataLen
            let ecc = QRTables.rsRemainder(data, divisor)
            // A short block gets a placeholder where the long blocks have one more data codeword.
            blocks.append(index < numShortBlocks ? data + [0] + ecc : data + ecc)
        }
        var all = [UInt8]()
        all.reserveCapacity(rawCodewords)
        for i in 0..<(shortBlockLen + 1) {
            for (j, block) in blocks.enumerated() where i < block.count {
                if i == shortDataLen && j < numShortBlocks { continue } // the placeholder
                all.append(block[i])
            }
        }
        precondition(all.count == rawCodewords)

        return try draw(version: version, ecc: ecc, codewords: all)
    }

    // --- drawing the symbol ---------------------------------------------------

    private static func getBit(_ value: Int, _ i: Int) -> Bool {
        (value >> i) & 1 == 1
    }

    private static func draw(version: Int, ecc: ECCLevel, codewords: [UInt8]) throws -> QRMatrix {
        let size = version * 4 + 17
        var modules = [UInt8](repeating: 0, count: size * size)
        var isFunction = [Bool](repeating: false, count: size * size)

        func setFunctionModule(_ x: Int, _ y: Int, _ dark: Bool) {
            modules[y * size + x] = dark ? 1 : 0
            isFunction[y * size + x] = true
        }

        // Timing patterns: alternating modules along row 6 and column 6.
        for i in 0..<size {
            setFunctionModule(6, i, i % 2 == 0)
            setFunctionModule(i, 6, i % 2 == 0)
        }

        // Finder patterns with their separators, centred in three corners.
        func drawFinderPattern(_ x: Int, _ y: Int) {
            for dy in -4...4 {
                for dx in -4...4 {
                    let dist = max(abs(dx), abs(dy))
                    let xx = x + dx
                    let yy = y + dy
                    if (0..<size).contains(xx), (0..<size).contains(yy) {
                        setFunctionModule(xx, yy, dist != 2 && dist != 4)
                    }
                }
            }
        }
        drawFinderPattern(3, 3)
        drawFinderPattern(size - 4, 3)
        drawFinderPattern(3, size - 4)

        // Alignment patterns on the grid, except in the three finder corners.
        let align = QRTables.alignmentPatternPositions(version: version)
        for (i, x) in align.enumerated() {
            for (j, y) in align.enumerated() {
                let finderCorner = (i == 0 && j == 0) || (i == 0 && j == align.count - 1) || (i == align.count - 1 && j == 0)
                if finderCorner { continue }
                for dy in -2...2 {
                    for dx in -2...2 {
                        setFunctionModule(x + dx, y + dy, max(abs(dx), abs(dy)) != 1)
                    }
                }
            }
        }

        // The format information: 2 bits of level, 3 of mask, 10 of BCH check, under a fixed mask of its own.
        func drawFormatBits(_ mask: Int) {
            let data = ecc.formatBits << 3 | mask
            var rem = data
            for _ in 0..<10 { rem = (rem << 1) ^ ((rem >> 9) * 0x537) }
            let bits = (data << 10 | rem) ^ 0x5412
            for i in 0...5 { setFunctionModule(8, i, getBit(bits, i)) }
            setFunctionModule(8, 7, getBit(bits, 6))
            setFunctionModule(8, 8, getBit(bits, 7))
            setFunctionModule(7, 8, getBit(bits, 8))
            for i in 9..<15 { setFunctionModule(14 - i, 8, getBit(bits, i)) }
            for i in 0..<8 { setFunctionModule(size - 1 - i, 8, getBit(bits, i)) }
            for i in 8..<15 { setFunctionModule(8, size - 15 + i, getBit(bits, i)) }
            setFunctionModule(8, size - 8, true) // the dark module, always
        }
        drawFormatBits(0) // reserves the places; drawn for real once the mask is chosen

        // The version information, twice, from version 7 up.
        if version >= 7 {
            var rem = version
            for _ in 0..<12 { rem = (rem << 1) ^ ((rem >> 11) * 0x1F25) }
            let bits = version << 12 | rem
            for i in 0..<18 {
                let a = size - 11 + i % 3
                let b = i / 3
                setFunctionModule(a, b, getBit(bits, i))
                setFunctionModule(b, a, getBit(bits, i))
            }
        }

        // The codewords, in the zigzag that climbs two columns at a time from the bottom right.
        var bitIndex = 0
        var right = size - 1
        while right >= 1 {
            if right == 6 { right = 5 }
            for vert in 0..<size {
                for j in 0..<2 {
                    let x = right - j
                    let upward = ((right + 1) & 2) == 0
                    let y = upward ? size - 1 - vert : vert
                    if !isFunction[y * size + x], bitIndex < codewords.count * 8 {
                        modules[y * size + x] = getBit(Int(codewords[bitIndex >> 3]), 7 - (bitIndex & 7)) ? 1 : 0
                        bitIndex += 1
                    }
                }
            }
            right -= 2
        }
        precondition(bitIndex == codewords.count * 8)

        // --- the mask: try all eight, keep the one with the lowest penalty ---
        func applyMask(_ mask: Int) {
            for y in 0..<size {
                for x in 0..<size where !isFunction[y * size + x] {
                    let invert: Bool
                    switch mask {
                    case 0: invert = (x + y) % 2 == 0
                    case 1: invert = y % 2 == 0
                    case 2: invert = x % 3 == 0
                    case 3: invert = (x + y) % 3 == 0
                    case 4: invert = (x / 3 + y / 2) % 2 == 0
                    case 5: invert = x * y % 2 + x * y % 3 == 0
                    case 6: invert = (x * y % 2 + x * y % 3) % 2 == 0
                    default: invert = ((x + y) % 2 + x * y % 3) % 2 == 0
                    }
                    if invert { modules[y * size + x] ^= 1 }
                }
            }
        }

        var bestMask = 0
        var bestScore = Int.max
        for mask in 0..<8 {
            applyMask(mask)
            drawFormatBits(mask)
            let score = penaltyScore(modules: modules, size: size)
            if score < bestScore {
                bestScore = score
                bestMask = mask
            }
            applyMask(mask) // undoes it
        }
        applyMask(bestMask)
        drawFormatBits(bestMask)
        return QRMatrix(version: version, ecc: ecc, size: size, modules: modules, mask: bestMask, isFunction: isFunction)
    }

    /// The four penalty rules of the standard, which the mask choice minimises.
    static func penaltyScore(modules: [UInt8], size: Int) -> Int {
        var result = 0
        var history = [Int](repeating: 0, count: 7)

        func addHistory(_ runLength: Int, _ history: inout [Int]) {
            // The first run is taken to follow a light run of a whole line, as if the quiet zone were a run.
            var length = runLength
            if history[0] == 0 { length += size }
            history.removeLast()
            history.insert(length, at: 0)
        }
        func countPatterns(_ history: [Int]) -> Int {
            let n = history[1]
            let core = n > 0 && history[2] == n && history[3] == n * 3 && history[4] == n && history[5] == n
            return (core && history[0] >= n * 4 && history[6] >= n ? 1 : 0) + (core && history[6] >= n * 4 && history[0] >= n ? 1 : 0)
        }
        func terminateAndCount(_ runColor: Bool, _ runLength: Int, _ history: inout [Int]) -> Int {
            var length = runLength
            if runColor {
                addHistory(length, &history)
                length = 0
            }
            length += size
            addHistory(length, &history)
            return countPatterns(history)
        }

        // Runs of one colour in every row and every column, with the finder-like patterns.
        for axis in 0..<2 {
            for line in 0..<size {
                var runColor = false
                var runLength = 0
                history = [Int](repeating: 0, count: 7)
                for i in 0..<size {
                    let dark = (axis == 0 ? modules[line * size + i] : modules[i * size + line]) == 1
                    if dark == runColor {
                        runLength += 1
                        if runLength == 5 { result += QRTables.PENALTY_N1 } else if runLength > 5 { result += 1 }
                    } else {
                        addHistory(runLength, &history)
                        if !runColor { result += countPatterns(history) * QRTables.PENALTY_N3 }
                        runColor = dark
                        runLength = 1
                    }
                }
                result += terminateAndCount(runColor, runLength, &history) * QRTables.PENALTY_N3
            }
        }

        // 2x2 blocks of one colour.
        for y in 0..<(size - 1) {
            for x in 0..<(size - 1) {
                let color = modules[y * size + x]
                if color == modules[y * size + x + 1], color == modules[(y + 1) * size + x], color == modules[(y + 1) * size + x + 1] {
                    result += QRTables.PENALTY_N2
                }
            }
        }

        // Balance of dark and light modules.
        let dark = modules.reduce(0) { $0 + Int($1) }
        let total = size * size
        let k = Int((Double(abs(dark * 20 - total * 10)) / Double(total)).rounded(.up)) - 1
        result += k * QRTables.PENALTY_N4
        return result
    }
}
