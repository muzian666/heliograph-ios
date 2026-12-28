import AVFoundation
import Foundation
import HeliographCore

/// What the receive page says about the last thing that happened.
struct StatusLine: Equatable {
    let kind: CalloutKind
    let text: String
}

/**
 * The state of the receive page: the passphrase as typed, the camera, the status
 * line, the transfer in hand, and the items received on this visit.
 *
 * A transfer that has not arrived lives here and nowhere else: leaving the page
 * locks the receiver, which forgets its keys and its decrypted chunks, and until
 * then it counts as work that a wipe would destroy. What arrived is in the
 * staging area and stays.
 *
 * The camera is on only while there is something to receive: once everything
 * being received has arrived it is let go, and it stays off until the user
 * starts it again. A transfer that failed, or could not be kept, leaves it on,
 * because its codes have to be shown once more.
 */
@MainActor
@Observable
final class ReceiveModel {
    weak var app: AppModel?

    var passphraseText = "" {
        didSet {
            if passphraseText != oldValue {
                passphraseError = nil
                passphraseNote = nil
            }
            app?.idleReset()
        }
    }
    var passphraseRevealed = false
    var passphraseError: String?
    var passphraseNote: String?
    private(set) var hadPassphrase = false
    private var rejecting = false
    /// The passphrase in its canonical form: upper case, letters and digits only.
    var canonicalPassphrase: String { normalizePassphrase(passphraseText) }

    private(set) var scanning = false
    private(set) var openingCamera = false
    var cameraAvailable = CameraScanner.hasCamera
    var status: StatusLine?
    var progress: TransferSnapshot?
    /// Ids of the items received on this visit, newest first.
    var receivedHere: [String] = []
    private(set) var readingImages = false
    private(set) var onScreen = false

    private var scanner: CameraScanner?
    private var noticeAt: [ReceiverNotice: Date] = [:]

    private static let noticeKeys: [ReceiverNotice: String] = [
        .unsupportedVersion: "notice.unsupportedVersion",
        .unsupportedKdf: "notice.unsupportedKdf",
        .busy: "notice.busy",
        .derivationThrottled: "notice.derivationThrottled",
        .malformedFrame: "notice.malformedFrame",
    ]

    private static let failureKeys: [TransferFailure: String] = [
        .keyDerivationFailed: "receive.error.derivationFailed",
        .malformed: "receive.error.malformed",
        .inconsistent: "receive.error.inconsistent",
        .tooLarge: "receive.error.tooLarge",
        .sizeMismatch: "receive.error.sizeMismatch",
        .hashMismatch: "receive.error.hashMismatch",
    ]

    private static let skippedKeys: [String: String] = [
        "tooLarge": "receive.images.skipped.too-large",
        "unsupported": "receive.images.skipped.unsupported",
        "unreadable": "receive.images.skipped.unreadable",
    ]

    private static let noticeInterval: TimeInterval = 8
    /// How often the images of one choice are offered, as the camera would show them again.
    private static let imageAttempts = 3

    private func t(_ key: String, _ params: [String: CustomStringConvertible] = [:]) -> String {
        app?.t(key, params) ?? key
    }

    private func play(_ tone: SoundPlayer.Tone) {
        guard let app, app.settings.sound else { return }
        app.sound.play(tone)
    }

    // --- receiver events ------------------------------------------------------------

    /// Wires the page to a receiver. Called again after a wipe, with a fresh one.
    func attach(_ receiver: ReceiverSession) {
        receiver.onComplete = { [weak self] item in self?.onItem(item) }
        receiver.onProgress = { [weak self] _ in self?.refreshProgress() }
        receiver.onForget = { [weak self] _ in self?.refreshProgress() }
        receiver.onError = { [weak self] code in
            self?.play(.error)
            self?.status = StatusLine(kind: .danger, text: self?.t(Self.failureKeys[code] ?? "receive.error.generic") ?? "")
            self?.refreshProgress()
        }
        receiver.onNotice = { [weak self] code in self?.onNotice(code) }
        receiver.onPassphraseRequired = { [weak self] _ in
            guard let self else { return }
            self.passphraseNote = self.t(self.hadPassphrase ? "receive.pass.required.new" : "receive.pass.required.first")
        }
        receiver.onPassphraseRejected = { [weak self] transferId in self?.onPassphraseRejected(transferId) }
        receiver.onPassphraseAccepted = { [weak self] _ in self?.onPassphraseAccepted() }
    }

    /// Shows the transfer seen most recently, out of those still being received.
    func refreshProgress() {
        guard let app else { return }
        let pending = app.receiver.pending()
        app.viewDirty = !pending.isEmpty
        progress = pending.max { $0.lastSeenAt < $1.lastSeenAt }
    }

    private func onItem(_ item: ReceivedItem) {
        guard let app else {
            var leftover = item.bytes
            wipe(&leftover)
            return
        }
        let entry: StagedItem
        do {
            entry = try app.staging.add(
                kind: item.kind, name: item.name, bytes: item.bytes, sha256: item.sha256,
                fingerprint: item.fingerprint, legacyCheck: item.legacyCheck, verified: false, encrypted: item.encrypted
            )
        } catch {
            var leftover = item.bytes
            wipe(&leftover)
            status = StatusLine(kind: .danger, text: t("receive.stagingFull"))
            refreshProgress()
            return
        }
        receivedHere.insert(entry.id, at: 0)
        // What arrived without a passphrase could have been put there by anyone who
        // could show a code to the camera. The check code is the only thing that ties
        // it to the sending screen, so it is asked for; a text that can be shown at
        // once is asked for all the same.
        let isFile = entry.kind == .file
        // A text that can be shown at once is told so; a file, or a text when the setting asks for its check code first, is asked to compare.
        let shown = isFile || app.settings.checkTexts ? "" : ".open"
        let key = isFile
            ? (entry.encrypted ? "receive.done.encrypted.file" : "receive.done.plain.file")
            : (entry.encrypted ? "receive.done.encrypted.text\(shown)" : "receive.done.plain.text\(shown)")
        // With nothing left to receive the camera has done its work: it is let go
        // here, and stays off until the user starts it again.
        let cameraOff = releaseCamera()
        status = StatusLine(kind: entry.encrypted ? .ok : .warn, text: Self.arrival(t(key), cameraOff: cameraOff, cameraSentence: t("receive.camera.released")))
        play(.success)
        refreshProgress()
    }

    /// What the page says once something has arrived: that it has, and, when the camera went off with it, that too.
    static func arrival(_ arrived: String, cameraOff: Bool, cameraSentence: String) -> String {
        cameraOff ? "\(arrived) \(cameraSentence)" : arrived
    }

    /// Lets the camera go once nothing is left to receive, and says whether it was on. While another
    /// transfer is still on its way the codes keep being read: it is let go when the last of them has arrived.
    private func releaseCamera() -> Bool {
        guard let app, Self.letsCameraGo(cameraOn: scanner != nil, pending: app.receiver.pending().count) else { return false }
        stopScanning()
        return true
    }

    /// The camera is let go with an arrival only when it is on, and nothing else is being received.
    static func letsCameraGo(cameraOn: Bool, pending: Int) -> Bool {
        cameraOn && pending == 0
    }

    private func onNotice(_ code: ReceiverNotice) {
        guard let key = Self.noticeKeys[code] else { return }
        let now = Date()
        if let last = noticeAt[code], now.timeIntervalSince(last) < Self.noticeInterval { return }
        noticeAt[code] = now
        status = StatusLine(kind: .warn, text: t(key))
    }

    private func onPassphraseRejected(_ transferId: String) {
        guard let app else { return }
        rejecting = true
        // The first version of the page derived its key from the passphrase exactly as typed.
        let legacy = app.receiver.snapshot().contains { $0.id == transferId && $0.kdfId == .argon2idV1 }
        passphraseError = t(legacy ? "receive.pass.wrong.legacy" : "receive.pass.wrong")
        status = StatusLine(kind: .danger, text: t(legacy ? "receive.pass.wrong.legacy.status" : "receive.pass.wrong.status"))
        play(.error)
    }

    /// The frames that did not open were forged, not under another passphrase: the transfer is going on after all.
    private func onPassphraseAccepted() {
        guard rejecting else { return }
        rejecting = false
        passphraseError = nil
        if !canonicalPassphrase.isEmpty { passphraseNote = t("receive.pass.confirmed") }
        status = StatusLine(kind: .ok, text: t("receive.pass.recovered"))
    }

    // --- the passphrase ---------------------------------------------------------------

    /// Called with the committed passphrase, on the Done key or when the field loses focus.
    func commitPassphrase() {
        guard let app else { return }
        let value = canonicalPassphrase
        // The receiver acts on a committed value only, so a half-typed passphrase is never tried.
        // It is handed over as typed, which the first version derived its keys from.
        app.receiver.setPassphrase(value.isEmpty ? nil : passphraseText)
        passphraseError = nil
        rejecting = false
        if !value.isEmpty {
            hadPassphrase = true
            passphraseNote = t("receive.pass.confirmed")
        }
        app.idleReset()
    }

    func clearPassphrase() {
        passphraseText = ""
        passphraseRevealed = false
        commitPassphrase()
    }

    func maskPassphrase() {
        passphraseRevealed = false
    }

    // --- scanning ----------------------------------------------------------------------

    func enter() {
        onScreen = true
        refreshProgress()
    }

    func ingest(_ texts: [String]) async {
        guard let app else { return }
        for text in texts {
            guard onScreen else { return }
            await app.receiver.ingestText(text)
        }
    }

    func startScanning() async {
        guard scanner == nil, onScreen, let app else { return }
        openingCamera = true
        status = nil
        let started = CameraScanner()
        do {
            try await started.start { [weak self] event in
                guard case .texts(let texts) = event else { return }
                // The camera queue goes on at once; the frames are read on the main actor.
                Task { @MainActor [weak self] in await self?.ingest(texts) }
            }
            // The page was left while the camera was still starting: it must not stay on.
            guard onScreen, scanner == nil else {
                started.stop()
                return
            }
            scanner = started
            scanning = true
            app.setBusy(true)
        } catch let error as CameraError {
            play(.error)
            status = StatusLine(kind: .danger, text: t(cameraErrorKey(error)))
        } catch {
            play(.error)
            status = StatusLine(kind: .danger, text: t("receive.camera.failed"))
        }
        openingCamera = false
    }

    private func cameraErrorKey(_ error: CameraError) -> String {
        switch error {
        case .notAllowed: "camera.not-allowed"
        case .notFound: "camera.not-found"
        case .notReadable: "camera.not-readable"
        case .unavailable: "camera.unsupported"
        case .failed: "receive.camera.failed"
        }
    }

    /// The running camera, for its preview.
    var activeScanner: CameraScanner? { scanner }

    func stopScanning() {
        scanner?.stop()
        scanner = nil
        scanning = false
        openingCamera = false
        app?.setBusy(false)
    }

    // --- pictures ------------------------------------------------------------------------

    func readImages(_ images: [(name: String, data: Data)]) async {
        guard let app, !readingImages, onScreen else { return }
        readingImages = true
        status = nil
        defer { readingImages = false }
        let result = await Task.detached(priority: .userInitiated) { ImageReader.read(images) }.value
        // Each image is offered a few times, as the camera would show it again, so a wrong
        // passphrase on a single frame still reaches the rejection threshold.
        for _ in 0..<Self.imageAttempts {
            for text in result.texts {
                guard onScreen else { return }
                await app.receiver.ingestText(text)
            }
        }
        reportImages(result)
    }

    private func reportImages(_ result: ImageReadResult) {
        var parts: [String] = []
        if result.ignored > 0 { parts.append(t("receive.images.ignored", ["n": result.ignored])) }
        if result.skippedTooLarge > 0 { parts.append(t("receive.images.skipped.too-large", ["n": result.skippedTooLarge])) }
        if result.skippedUnsupported > 0 { parts.append(t("receive.images.skipped.unsupported", ["n": result.skippedUnsupported])) }
        if result.skippedUnreadable > 0 { parts.append(t("receive.images.skipped.unreadable", ["n": result.skippedUnreadable])) }
        if !parts.isEmpty {
            status = StatusLine(kind: .warn, text: parts.joined(separator: " "))
        } else if result.texts.isEmpty {
            status = StatusLine(kind: .warn, text: t("receive.noImages"))
        }
    }

    // --- leaving -------------------------------------------------------------------------

    /// Leaving the page ends every transfer that has not arrived: its keys and its decrypted
    /// chunks go with it, and so does the passphrase. What arrived is in the staging area and stays.
    func leave() {
        onScreen = false
        stopScanning()
        guard let app else { return }
        passphraseText = ""
        passphraseRevealed = false
        passphraseError = nil
        passphraseNote = nil
        let pending = app.receiver.pending().count
        app.receiver.lock()
        rejecting = false
        hadPassphrase = false
        refreshProgress()
        if pending > 0 {
            app.toast(t(pending == 1 ? "receive.left.pending.one" : "receive.left.pending", ["n": pending]), .warn)
        }
    }

    /// After a wipe the page says so itself; there is nothing to add.
    func resetForWipe() {
        onScreen = false
        stopScanning()
        passphraseText = ""
        passphraseRevealed = false
        passphraseError = nil
        passphraseNote = nil
        rejecting = false
        hadPassphrase = false
        receivedHere = []
        progress = nil
        status = nil
    }
}
