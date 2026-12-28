import Foundation
import HeliographCore

/// How a transfer is protected: no passphrase and nothing encrypted, until the operator chooses otherwise.
enum Protection: String, CaseIterable, Hashable, Sendable {
    case none
    case passphrase
}

enum IntervalOption: Int, CaseIterable, Hashable, Sendable {
    case ms100 = 100, ms150 = 150, ms250 = 250, ms400 = 400, ms700 = 700
}

enum AutoWipeOption: Int, CaseIterable, Hashable, Sendable {
    case minutes5 = 5, minutes15 = 15, minutes30 = 30, minutes60 = 60, never = 0
}

enum LanguageOption: CaseIterable, Hashable, Sendable {
    case system, zh, en
}

/**
 * Settings for this launch only. Nothing here is persisted: the app keeps no
 * defaults, no files of its own and no cache, so a relaunch returns to the
 * defaults, exactly as a reload does on the page.
 */
struct Settings: Equatable, Sendable {
    var autoWipeMinutes = 15
    var maskOnLeave = true
    var sound = true
    /// A file always waits for its check code; a text waits too only when this is on.
    var checkTexts = false
    var qrSize = DEFAULT_SIZE_PRESET
    var ecc = DEFAULT_ECC
    var intervalMs = 700
    var protection: Protection = .none
    /// Follows the device until the person picks a language.
    var language: LanguageOption = .system

    var interval: IntervalOption {
        get { IntervalOption(rawValue: intervalMs) ?? .ms700 }
        set { intervalMs = newValue.rawValue }
    }

    var autoWipe: AutoWipeOption {
        get { AutoWipeOption(rawValue: autoWipeMinutes) ?? .minutes15 }
        set { autoWipeMinutes = newValue.rawValue }
    }

    init() {}
}

/// Where the person is in the app. The root is always the start screen.
enum Route: Hashable {
    /// Compose a transfer, or forward a staged item by id.
    case send(forwardId: String?)
    /// Show the codes of a transfer.
    case sendStage
    /// Scan codes.
    case receive

    var isStage: Bool {
        if case .sendStage = self { return true }
        return false
    }
}
