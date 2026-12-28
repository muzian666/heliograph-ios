/**
 * Shared passphrase ("口令"): normalisation, generation and strength estimate.
 *
 * The passphrase is the only secret in the system. Everything else in a QR
 * code is public, so an attacker who photographs the screen is limited to
 * guessing passphrases offline against Argon2id. The interface warns about a
 * passphrase that would not survive that, and asks for confirmation before
 * sending under one, but it does not refuse it: the operator decides. The
 * default is a freshly generated one-time code for every transfer, so a
 * captured frame is worthless for any other transfer.
 *
 * The strength estimate is a heuristic. It cannot recognise a dictionary word
 * or a name, so the interface always offers the random generator.
 */

import Foundation

/// Below this many letters and digits, and under this estimated entropy, the
/// interface asks for confirmation before a transfer starts.
public let PASS_MIN_LENGTH = 8
public let PASS_MIN_BITS = 48.0

/// 31 symbols that are hard to misread or mistype: no 0, 1, I, L, O.
let GENERATED_ALPHABET = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
let GENERATED_ALPHABET_BYTES = Set(GENERATED_ALPHABET.map { Array(String($0).utf8)[0] })
let GENERATED_GROUPS = 4
let GENERATED_GROUP_LENGTH = 4
// Rejection sampling keeps each symbol equally likely.
let GENERATED_REJECT_FROM = 256 - (256 % GENERATED_ALPHABET.count)

/// What the interface says about a passphrase, as something it can translate.
public enum PassphraseIssue: Equatable {
    /// A passphrase needs at least one letter or digit; spaces and symbols are ignored.
    case symbolsOnly
    case empty
    /// Under `min` letters or digits.
    case short(min: Int)
    case common
    /// About `bits` of entropy estimated.
    case weak(bits: Int)
}

public struct PassphraseStrength: Equatable {
    public let bits: Double
    /// 0 to 4, for the meter.
    public let score: Int
    /// A key of the string table: "pass.label.0" ... "pass.label.4".
    public let label: String
    public let acceptable: Bool
    public let issue: PassphraseIssue?
}

/// The whitespace JavaScript's `trim` and `\s` act on lives in Bytes.swift (`jsWhitespace`).

/**
 * Canonical form used on both ends before UTF-8 encoding: NFKC, upper case,
 * then every character that is not a letter or a digit is dropped. So a
 * one-time code can be typed in either case, with or without its dashes, and
 * the full-width letters and digits a Chinese IME can produce match too.
 *
 * Case and symbols therefore carry no secrecy: a passphrase has exactly one
 * canonical form, and its strength is estimated on that.
 */
public func normalizePassphrase(_ input: String) -> String {
    let upper = input.precomposedStringWithCompatibilityMapping.uppercased()
    var out = ""
    out.reserveCapacity(upper.utf8.count)
    for scalar in upper.unicodeScalars {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .decimalNumber, .letterNumber, .otherNumber:
            out.unicodeScalars.append(scalar)
        default:
            break
        }
    }
    return out
}

/// The form the first version of the protocol derived its keys from: NFKC and trim, nothing else.
public func normalizePassphraseLegacy(_ input: String) -> String {
    jsTrim(input.precomposedStringWithCompatibilityMapping)
}

/// A fresh one-time code in the form XXXX-XXXX-XXXX-XXXX (about 79 bits).
public func generatePassphrase() -> String {
    var out = ""
    for group in 0..<GENERATED_GROUPS {
        if group > 0 { out.append("-") }
        for _ in 0..<GENERATED_GROUP_LENGTH {
            var byte: UInt8
            repeat {
                byte = randomBytes(1)[0]
            } while byte >= UInt8(GENERATED_REJECT_FROM)
            out.append(GENERATED_ALPHABET[Int(byte) % GENERATED_ALPHABET.count])
        }
    }
    return out
}

/// Whether a passphrase has the shape of a generated one-time code: four groups of
/// four symbols, with at most one dash between the groups, as the web page's pattern has it.
public func isGeneratedPassphrase(_ passphrase: String) -> Bool {
    let bytes = Array(passphrase.utf8)
    var i = 0
    for group in 0..<GENERATED_GROUPS {
        for _ in 0..<GENERATED_GROUP_LENGTH {
            guard i < bytes.count, GENERATED_ALPHABET_BYTES.contains(bytes[i]) else { return false }
            i += 1
        }
        if group < GENERATED_GROUPS - 1, i < bytes.count, bytes[i] == UInt8(ascii: "-") { i += 1 }
    }
    return i == bytes.count
}

/// Effective length after discounting trivially predictable structure.
func discountedLength(_ passphrase: String) -> Int {
    let cps = Array(passphrase.unicodeScalars.map { $0.value })
    var discount = 0

    // Runs of the same character, such as "aaaa", carry far less than one symbol each.
    var run = 1
    for i in 1...cps.count {
        if i < cps.count, cps[i] == cps[i - 1] {
            run += 1
        } else {
            if run >= 3 { discount += run - 2 }
            run = 1
        }
    }

    // Ascending or descending runs such as "1234" or "dcba".
    for dir: Int32 in [1, -1] {
        run = 1
        for i in 1...cps.count {
            let continues = i < cps.count && Int32(cps[i]) - Int32(cps[i - 1]) == dir
            if continues {
                run += 1
            } else {
                if run >= 4 { discount += run - 2 }
                run = 1
            }
        }
    }

    // The whole string being one block repeated, such as "abcabcabc".
    if !cps.isEmpty {
        var period = 1
        while period * 2 <= cps.count {
            if cps.count % period == 0 {
                var repeats = true
                var i = period
                while i < cps.count, repeats {
                    repeats = cps[i] == cps[i % period]
                    i += 1
                }
                if repeats { discount = max(discount, cps.count - period - 1) }
            }
            period += 1
        }
    }

    return max(1, cps.count - discount)
}

func estimateBits(_ passphrase: String) -> Double {
    let length = discountedLength(passphrase)
    // A one-time code has 16 symbols without any structure. A string of 16
    // symbols from the same alphabet that does have structure ("AAAA...", or
    // one block repeated) is something a person typed, and is rated as such.
    if isGeneratedPassphrase(passphrase), length == GENERATED_GROUPS * GENERATED_GROUP_LENGTH {
        return Double(length) * log2(Double(GENERATED_ALPHABET.count))
    }
    // The canonical form has no lower case and no symbols, and neither can add
    // secrecy to a passphrase that ignores them.
    var pool = 0
    var hasUpper = false
    var hasDigit = false
    var hasOther = false
    for byte in passphrase.utf8 {
        switch byte {
        case 0x41...0x5A: hasUpper = true
        case 0x30...0x39: hasDigit = true
        case 0x61...0x7A: break
        default: hasOther = true
        }
    }
    if hasUpper { pool += 26 }
    if hasDigit { pool += 10 }
    if hasOther { pool += 33 }
    return Double(length) * log2(Double(max(pool, 2)))
}

/**
 * Deny-list of the most commonly chosen passphrases. These are values the
 * application WARNS about; none of them is a credential for anything.
 */
let COMMON_PASSPHRASES: Set<String> = [
    "123456", "password", "12345678", "qwerty", "123456789", "12345", "1234", "111111", "1234567", "dragon",
    "123123", "baseball", "abc123", "football", "monkey", "letmein", "696969", "shadow", "master", "666666",
    "qwertyuiop", "123321", "mustang", "1234567890", "michael", "654321", "superman", "1qaz2wsx", "7777777", "121212",
    "000000", "qazwsx", "123qwe", "killer", "trustno1", "jordan", "jennifer", "zxcvbnm", "asdfgh", "hunter",
    "buster", "soccer", "harley", "batman", "andrew", "tigger", "sunshine", "iloveyou", "2000", "charlie",
    "robert", "thomas", "hockey", "ranger", "daniel", "starwars", "112233", "george", "computer", "michelle",
    "jessica", "pepper", "1111", "zxcvbn", "555555", "11111111", "131313", "freedom", "777777", "maggie",
    "159753", "aaaaaa", "ginger", "princess", "joshua", "cheese", "amanda", "summer", "love", "ashley",
    "6969", "nicole", "chelsea", "matthew", "access", "yankees", "987654321", "dallas", "austin", "thunder",
    "taylor", "matrix", "welcome", "admin", "login", "passw0rd", "password1", "secret", "changeme", "letmein1",
    "qwerty123", "welcome1", "1q2w3e4r", "zaq12wsx", "abcd1234", "abcdef", "123abc", "123123123", "9876543210", "password123",
    "pass123", "pass1234", "qwerty12345", "admin123", "root123", "test123", "a123456", "aa123456", "123456a", "qq123456",
    "abc123456", "123456abc", "a123456789", "qwe123", "1qazxsw2", "1q2w3e", "123456789a", "12345678a", "aa123456789", "5201314",
    "1314520", "woaini1314", "woaini520", "7758521", "110120", "119110", "123698745", "147258369", "159357", "753951",
    "135790", "246810", "11223344", "a1234567", "q123456", "123123123321", "123321123", "520520", "5211314", "iloveyou1",
    "forever", "loveyou", "babygirl", "princess1", "beautiful", "flower", "flowers", "hottie", "loveme", "angel1",
]

func isCommon(_ passphrase: String) -> Bool {
    COMMON_PASSPHRASES.contains(passphrase.lowercased())
}

let STRENGTH_LABELS = ["pass.label.0", "pass.label.1", "pass.label.2", "pass.label.3", "pass.label.4"]

/**
 * Estimates the strength of a passphrase, typed in any form.
 * `issue` is what the interface shows when the passphrase is weak; the
 * transfer then only waits for the operator's confirmation.
 */
public func estimateStrength(_ input: String) -> PassphraseStrength {
    let passphrase = normalizePassphrase(input)
    guard !passphrase.isEmpty else {
        return PassphraseStrength(
            bits: 0,
            score: 0,
            label: STRENGTH_LABELS[0],
            acceptable: false,
            issue: jsTrim(input).isEmpty ? .empty : .symbolsOnly
        )
    }
    let bits = estimateBits(passphrase)
    let score = bits < 36 ? 1 : bits < 60 ? 2 : bits < 75 ? 3 : 4
    var issue: PassphraseIssue?
    if passphrase.unicodeScalars.count < PASS_MIN_LENGTH {
        issue = .short(min: PASS_MIN_LENGTH)
    } else if isCommon(passphrase) {
        issue = .common
    } else if bits < PASS_MIN_BITS {
        issue = .weak(bits: Int(bits.rounded()))
    }
    return PassphraseStrength(bits: bits, score: score, label: STRENGTH_LABELS[score], acceptable: issue == nil, issue: issue)
}
