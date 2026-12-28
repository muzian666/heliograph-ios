import Foundation

/// The one bit the app remembers across launches: whether the first-run introduction has been dismissed.
/// No content, draft, passphrase or setting is ever written here.
enum OnboardingFlag {
    static let key = "heliograph.onboarding.seen.v1"

    static var hasSeen: Bool {
        UserDefaults.standard.bool(forKey: key)
    }

    static func markSeen() {
        UserDefaults.standard.set(true, forKey: key)
    }

    static func reset() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}
