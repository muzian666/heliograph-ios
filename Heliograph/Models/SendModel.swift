import CryptoKit
import Foundation
import HeliographCore

/**
 * Compose a transfer: choose the content, decide how it is protected, pick the
 * QR settings, and start. Also used to forward an item from the staging area.
 *
 * A transfer is protected by a passphrase, or not at all. No passphrase is the
 * default: nothing is encrypted, no one has to type anything on the receiving
 * side, and anyone who photographs the codes can read them.
 *
 * Starting a transfer takes a moment, the key derivation above all, and a file
 * takes a moment to read. During that moment the form is locked and the page
 * counts as busy. Leaving the page meanwhile cancels the lot: a transfer that
 * completes late is thrown away, not shown.
 */
@MainActor
@Observable
final class SendModel {
    enum Mode: Hashable {
        case text
        case file
    }

    /// What the form works out for the current content: the frames it will take.
    struct Summary: Equatable {
        let frames: Int
        let chunk: Int
        let modules: Int
        let ecc: ECCLevel
        let round: String
    }

    weak var app: AppModel?
    /// The staged item being forwarded, if any.
    let relayId: String?
    var mode: Mode
    var text = "" {
        didSet {
            guard text != oldValue else { return }
            // Typing alone must be enough to count the draft as work and to light the start button.
            app?.idleReset()
            refresh()
        }
    }
    var picked: PickedFile?
    var pickedIssue: String?
    private(set) var reading = false
    var protection: Protection
    var passphraseText = "" {
        didSet {
            guard passphraseText != oldValue else { return }
            app?.idleReset()
            refresh()
        }
    }
    var passphraseRevealed = false
    private(set) var preparing = false
    /// Why the content cannot be sent, in words, or nil.
    var issue: String?
    var summary: Summary?
    var canStart = false
    /// The weak passphrase is allowed once confirmed; this is what is being confirmed.
    var weakConfirmationBits: Int?

    private var alive = true
    private var readToken = 0
    private var holds: [() -> Void] = []

    var isRelay: Bool { relayId != nil }

    init(app: AppModel, relayId: String?) {
        self.app = app
        self.relayId = relayId
        if let relayId, let item = app.staging.get(relayId) {
            mode = item.kind == .file ? .file : .text
            app.staging.pin(relayId)
        } else {
            mode = .text
        }
        protection = app.settings.protection
        // A fresh one-time passphrase for every transfer, unless one was chosen to be left out.
        if protection == .passphrase, relayId == nil {
            passphraseText = generatePassphrase()
        }
        #if DEBUG
        if relayId == nil, CommandLine.arguments.contains("--uitest-compose-demo") {
            mode = .text
            protection = .passphrase
            passphraseText = generatePassphrase()
            text = """
            # Air-Gapped Release Manifest
            package = core-gateway-2.4.1.tar.zst
            target  = enclave-prod-03.internal
            sha256  = 8f4e2b9c71a0d3f56e82c91b4a70d2e69c18a5f3b204d7e1c6a938f0b5d21e47
            signer  = ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIK9xR7vP2mQ8nL4wZ6tB3yF1cH5jD0sA
            policy  = offline-verified-only · memory-volatile
            """
        }
        #endif
        refresh()
    }

    private func t(_ key: String, _ params: [String: CustomStringConvertible] = [:]) -> String {
        app?.t(key, params) ?? key
    }

    /// The relayed item as it is stored now, or nil once it has been deleted or cleared elsewhere.
    var relayItem: StagedItem? {
        relayId.flatMap { app?.staging.get($0) }
    }

    var strength: PassphraseStrength { estimateStrength(passphraseText) }

    /// The canonical passphrase: empty when nothing is left of the input.
    var canonicalPassphrase: String { normalizePassphrase(passphraseText) }

    private struct Content {
        let kind: ContentKind
        let name: String
        let bytes: [UInt8]
    }

    private func currentContent() -> Content? {
        if let item = relayItem {
            return Content(kind: item.kind, name: item.name, bytes: item.bytes)
        }
        if relayId != nil { return nil }
        switch mode {
        case .file:
            guard let picked else { return nil }
            return Content(kind: .file, name: picked.name, bytes: picked.bytes)
        case .text:
            guard !text.isEmpty else { return nil }
            return Content(kind: .text, name: "", bytes: StrictUTF8.encode(text))
        }
    }

    /// Works out the frames for the current content, or why it cannot be sent.
    func refresh() {
        guard let app, alive else { return }
        guard let content = currentContent() else {
            issue = nil
            summary = nil
            canStart = false
            app.viewDirty = false
            return
        }
        let textBytes = content.bytes.count
        if textBytes > MAX_PLAINTEXT_BYTES {
            issue = t("send.issue.contentTooBig", ["max": formatBytes(MAX_PLAINTEXT_BYTES)])
            summary = nil
        } else if content.kind == .text, textBytes > Self.maxTextBytes {
            issue = t("send.issue.textTooLong", ["max": formatBytes(Self.maxTextBytes)])
            summary = nil
        } else {
            let encrypted = protection == .passphrase
            let preset = presetById(app.settings.qrSize)
            // Without a tag to carry, each frame has that much more room.
            let capacity = try? frameCapacity(version: preset.version, ecc: app.settings.ecc, encrypted: encrypted)
            if let capacity {
                let maxNameBytes = capacity.plaintextBytes - manifestPlaintextLength(0, 0) - MIN_CHUNK_BYTES
                let nameBytes = content.kind == .file ? encodeName(content.name, maxBytes: maxNameBytes) : []
                if let plan = try? planTransfer(size: textBytes, capacity: capacity, nameByteLength: nameBytes.count) {
                    summary = Summary(
                        frames: plan.count,
                        chunk: plan.chunkSize,
                        modules: capacity.modules,
                        ecc: capacity.ecc,
                        round: formatDuration(plan.count * app.settings.intervalMs) { key, params in self.t(key, params) }
                    )
                    issue = mode == .file ? pickedIssue : nil
                } else {
                    summary = nil
                    issue = t("send.issue.frameTooSmall")
                }
            } else {
                summary = nil
                issue = t("send.issue.frameTooSmall")
            }
        }
        // Without a passphrase there is nothing to wait for. With one, a weak passphrase does
        // not block the transfer either: it only asks for confirmation.
        canStart = !preparing && !reading && summary != nil && (protection == .none || !canonicalPassphrase.isEmpty)
        app.viewDirty = !isRelay && alive && !((mode == .text && text.isEmpty) || (mode == .file && picked == nil))
    }

    static let maxTextBytes = 256 * 1024

    func setMode(_ next: Mode) {
        guard !isRelay, !preparing, !reading, next != mode else { return }
        mode = next
        refresh()
    }

    func setProtection(_ next: Protection) {
        guard !preparing, next != protection else { return }
        protection = next
        app?.settings.protection = next
        if next == .passphrase, relayId == nil, canonicalPassphrase.isEmpty {
            passphraseText = generatePassphrase()
        }
        if next == .none { passphraseRevealed = false }
        refresh()
    }

    func generate() {
        passphraseText = generatePassphrase()
        passphraseRevealed = true
        refresh()
    }

    /// Reads a file into memory. The page is held while it is read, and a read that is no
    /// longer the latest, or that ends after the page was left, is wiped and never shown.
    func pickFile(_ url: URL) async {
        guard alive, let app, !preparing else { return }
        readToken += 1
        let token = readToken
        if var previous = picked {
            wipe(&previous.bytes)
            picked = nil
        }
        let release = app.hold()
        reading = true
        refresh()
        var bytes: [UInt8]? = nil
        var file: PickedFile? = nil
        var failure: PickedFileError? = nil
        do {
            let read = try await PickedFile.read(url, maxBytes: MAX_PLAINTEXT_BYTES)
            file = read
            bytes = read.bytes
        } catch let error as PickedFileError {
            failure = error
        } catch {
            failure = .unreadable
        }
        if token != readToken || !alive {
            if var b = bytes { wipe(&b) }
            reading = false
            release()
            return
        }
        if let file {
            picked = file
            pickedIssue = nil
        } else if case .tooLarge(let size)? = failure {
            pickedIssue = t("send.file.tooBig", ["size": formatBytes(size), "max": formatBytes(MAX_PLAINTEXT_BYTES)])
        } else {
            pickedIssue = t("send.file.unreadable")
        }
        reading = false
        release()
        refresh()
    }

    /// Starts the transfer: a weak passphrase asks for confirmation first.
    func start() {
        guard alive, let app, !preparing, !reading, canStart else { return }
        if protection == .passphrase, !strength.acceptable {
            let bits = Int(strength.bits.rounded())
            weakConfirmationBits = bits
            app.confirmation = Confirmation(
                title: t("send.weak.title"),
                message: t("send.weak.message", ["bits": bits]),
                confirmLabel: t("send.weak.confirm"),
                danger: true
            ) { [weak self] in self?.createSession() }
            return
        }
        createSession()
    }

    private func createSession() {
        guard alive, let app, let content = currentContent() else { return }
        // Everything the transfer is built from is taken down now, before the first wait:
        // the passphrase as typed, the QR settings, the content.
        let encrypted = protection == .passphrase
        let code = passphraseText
        let passphrase = encrypted ? code : nil
        let version = presetById(app.settings.qrSize).version
        let ecc = app.settings.ecc
        weakConfirmationBits = nil
        preparing = true
        let release = app.hold()
        refresh()
        // The session gets a copy of its own: nothing on this page can wipe it from under the
        // transfer, not even this page going away.
        let bytes = content.bytes
        Task { [weak self] in
            guard let self else {
                return
            }
            do {
                let session = try await SenderSession.create(SenderInput(
                    kind: content.kind, name: content.name, bytes: bytes, passphrase: passphrase,
                    version: version, ecc: ecc, allowWeakPassphrase: true, allowUnencrypted: !encrypted
                ))
                guard alive else {
                    session.dispose()
                    return
                }
                preparing = false
                release()
                app.openStage(SendStageModel(app: app, session: session, passphraseText: encrypted ? code : nil, pinId: relayId, content: bytes))
            } catch {
                guard alive else { return }
                preparing = false
                release()
                issue = t("send.fail.reason", ["reason": error.localizedDescription])
                app.toast(t("send.fail.toast"), .danger)
                refresh()
            }
        }
    }

    func unmount() {
        alive = false
        readToken += 1
        if var file = picked {
            // A transfer that has started works from a copy of its own; these bytes are this page's.
            wipe(&file.bytes)
            picked = nil
        }
        if let relayId { app?.staging.unpin(relayId) }
        text = ""
        app?.viewDirty = false
    }
}

// --- formatting as the page does it ---------------------------------------------------

func formatBytes(_ n: Int) -> String {
    let units = ["B", "KB", "MB", "GB"]
    var value = Double(n)
    var unit = 0
    while value >= 1024, unit < units.count - 1 {
        value /= 1024
        unit += 1
    }
    if unit == 0 { return "\(n) B" }
    let text: String
    if value >= 100 {
        text = String(format: "%.0f", value)
    } else if value >= 10 {
        text = String(format: "%.1f", value)
    } else {
        text = String(format: "%.2f", value)
    }
    return "\(text) \(units[unit])"
}

func formatDuration(_ ms: Int, _ t: (String, [String: CustomStringConvertible]) -> String) -> String {
    let total = max(1, Int((Double(ms) / 1000).rounded(.up)))
    if total < 60 { return t("dur.s", ["n": total]) }
    let minutes = total / 60
    if minutes < 60 {
        return total % 60 != 0 ? t("dur.ms", ["m": minutes, "s": total % 60]) : t("dur.m", ["m": minutes])
    }
    return t("dur.h", ["h": minutes / 60, "m": minutes % 60])
}

/// The first and last `count` hex characters, uppercase, for a person to compare.
func fingerprintParts(_ hex: String, _ count: Int) -> (head: String, tail: String) {
    let upper = hex.uppercased()
    return (String(upper.prefix(count)), String(upper.suffix(count)))
}

/// Uppercase hex in groups of eight for display.
func formatHash(_ hex: String) -> String {
    hex.uppercased().chunked(8).joined(separator: " ")
}

extension String {
    func chunked(_ size: Int) -> [String] {
        var groups: [String] = []
        var current = ""
        for ch in self {
            current.append(ch)
            if current.count == size {
                groups.append(current)
                current = ""
            }
        }
        if !current.isEmpty { groups.append(current) }
        return groups
    }
}
