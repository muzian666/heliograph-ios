import Foundation
import HeliographCore
import SwiftUI
import UIKit

struct ToastMessage: Equatable, Identifiable {
    enum Kind {
        case info, ok, warn, danger
    }

    let id = UUID()
    let text: String
    let kind: Kind
    let duration: TimeInterval
}

/// A dialog with one way out and one way forward.
struct Confirmation: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let confirmLabel: String
    let danger: Bool
    let action: () -> Void
}

enum WipeReason {
    case manual
    case idle
}

/**
 * The application shell: navigation, the staging area, the receiver session (which
 * keeps what has arrived and forgets what has not once the receive page is left),
 * and the guards that destroy everything on idle, on request, or when the person
 * leaves the app.
 *
 * The app keeps no state anywhere but in the fields of this object, and nothing
 * of it is ever written to storage.
 */
@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    var settings = Settings()
    let staging = StagingStore()
    /// Changes every time the staging area does, so that views that list it redraw.
    private(set) var stagingRevision = 0

    /// How many items the staging area holds. Through this, never `staging.count()` alone: a view
    /// that reads it redraws when the area changes, as the area itself is not observed.
    var stagedCount: Int {
        _ = stagingRevision
        return staging.count()
    }
    private(set) var receiver = ReceiverSession()
    let receive = ReceiveModel()

    var path: [Route] = []
    var showSplash = true
    var showOnboarding = false
    var showSettings = false
    var showStaging = false
    var toast: ToastMessage?
    var confirmation: Confirmation?
    /// The current page holds content that would be lost on a wipe: a draft.
    var viewDirty = false
    /// The transfer being shown on the stage.
    var stage: SendStageModel?

    private(set) var busy = false
    private var holds = 0
    private var masks: [UUID: () -> Void] = [:]
    /// The clock the idle time is measured on; a test moves it.
    var now: () -> Date = Date.init
    private var lastActivity = Date()
    private var idleWarned = false
    private var toastTask: Task<Void, Never>?
    let sound = SoundPlayer()

    private init() {
        receive.app = self
        receive.attach(receiver)
        staging.subscribe { [weak self] in self?.stagingRevision += 1 }
        TempFiles.clean()
        #if DEBUG
        // Two received items for the interface tests. A release build has no way to put anything here.
        if CommandLine.arguments.contains("--uitest-seed") { seedForUITests() }
        if CommandLine.arguments.contains("--uitest-seed-appstore") { seedForAppStore() }
        if CommandLine.arguments.contains("--uitest-reset-onboarding") {
            OnboardingFlag.reset()
        }
        let skipSplash = CommandLine.arguments.contains("--uitest-skip-splash")
        let skipOnboarding = CommandLine.arguments.contains("--uitest-skip-onboarding")
        #else
        let skipSplash = false
        let skipOnboarding = false
        #endif
        showSplash = !skipSplash
        showOnboarding = !skipOnboarding && !OnboardingFlag.hasSeen
    }

    #if DEBUG
    private func seedForUITests() {
        let text = StrictUTF8.encode("seeded text for the interface test")
        var file = [UInt8]()
        for _ in 0..<5 { file.append(contentsOf: StrictUTF8.encode("a small seeded file\n")) }
        let fileName = encodeName("notes.bin", maxBytes: 255)
        _ = try? staging.add(
            kind: .text, name: "", bytes: text, sha256: Hex.encode(Cipher.sha256(text)),
            fingerprint: (try? checkCodeHex(CheckCodeFields(kind: .text, nameBytes: [], size: UInt64(text.count), contentHash: Cipher.sha256(text)))) ?? "",
            encrypted: true
        )
        _ = try? staging.add(
            kind: .file, name: "notes.bin", bytes: file, sha256: Hex.encode(Cipher.sha256(file)),
            fingerprint: (try? checkCodeHex(CheckCodeFields(kind: .file, nameBytes: fileName, size: UInt64(file.count), contentHash: Cipher.sha256(file)))) ?? "",
            encrypted: true
        )
    }

    private func seedForAppStore() {
        let text = StrictUTF8.encode("ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIK9xR7vP2mQ8nL4wZ6tB3yF1cH5jD0sA bastion@airgap.local")
        var file = [UInt8]()
        file.reserveCapacity(18_840)
        for index in 0..<18_840 {
            file.append(UInt8((index * 37 + 13) & 0xFF))
        }
        let fileName = encodeName("release-bundle.tar.gz", maxBytes: 255)
        let textHash = Cipher.sha256(text)
        let fileHash = Cipher.sha256(file)
        _ = try? staging.add(
            kind: .text, name: "", bytes: text, sha256: Hex.encode(textHash),
            fingerprint: (try? checkCodeHex(CheckCodeFields(kind: .text, nameBytes: [], size: UInt64(text.count), contentHash: textHash))) ?? "",
            encrypted: true
        )
        if let fileItem = try? staging.add(
            kind: .file, name: "release-bundle.tar.gz", bytes: file, sha256: Hex.encode(fileHash),
            fingerprint: (try? checkCodeHex(CheckCodeFields(kind: .file, nameBytes: fileName, size: UInt64(file.count), contentHash: fileHash))) ?? "",
            encrypted: true
        ) {
            staging.markVerified(fileItem.id)
        }
    }
    #endif

    // --- words ---------------------------------------------------------------------------

    var language: Language {
        switch settings.language {
        case .zh: return .zh
        case .en: return .en
        case .system: return Language.detect()
        }
    }

    func t(_ key: String, _ params: [String: CustomStringConvertible] = [:]) -> String {
        Strings.get(key, language: language, params)
    }

    // --- navigation ------------------------------------------------------------------------

    func push(_ route: Route) {
        path.append(route)
    }

    func goHome() {
        path.removeAll()
    }

    func dismissSplash() {
        guard showSplash else { return }
        withAnimation(.easeOut(duration: 0.28)) {
            showSplash = false
        }
    }

    func completeOnboarding() {
        OnboardingFlag.markSeen()
        idleReset()
        withAnimation(.easeInOut(duration: 0.28)) {
            showOnboarding = false
        }
    }

    func openOnboarding() {
        showSettings = false
        showStaging = false
        idleReset()
        withAnimation(.easeInOut(duration: 0.28)) {
            showOnboarding = true
        }
    }

    /// Re-enters the send page with a received item, to relay it on to another device.
    func forward(_ id: String) {
        showStaging = false
        push(.send(forwardId: id))
    }

    func openStage(_ model: SendStageModel) {
        stage = model
        viewDirty = true
        setBusy(true)
        push(.sendStage)
    }

    func endStage() {
        stage?.dispose()
        stage = nil
        // The codes and the copy of the content they were made from are gone: there is no draft any more.
        viewDirty = false
        setBusy(false)
        path.removeAll()
        idleReset()
        toast(t("stage.done.toast"), .ok)
    }

    // --- guards -------------------------------------------------------------------------------

    /// A page that runs a transfer or a scan holds the app for as long as it lasts. The idle time is
    /// counted afresh when it ends too: a scan or a transfer can outlast the idle time with nobody
    /// touching the app, and what has just arrived is not to be wiped for having taken long to arrive.
    func setBusy(_ value: Bool) {
        busy = value
        idleReset()
    }

    /// Holds the app for work in flight: a file being read, the codes of a transfer being prepared.
    /// The idle wipe waits, a wipe is offered, and a page is not rebuilt under it. Returns what lets go.
    func hold() -> () -> Void {
        holds += 1
        idleReset()
        return { [weak self] in self?.holds -= 1 }
    }

    var isBusy: Bool { busy || holds > 0 }

    /// Content that took work to produce and that a wipe would lose: staged items, a draft,
    /// and every transfer that has not arrived yet, wherever it is in the app.
    func hasWork() -> Bool {
        staging.count() > 0 || viewDirty || !receiver.pending().isEmpty
    }

    /// Everything a wipe would destroy: the work above, plus a typed passphrase.
    func hasContent() -> Bool {
        hasWork() || !receive.canonicalPassphrase.isEmpty
    }

    func idleReset() {
        lastActivity = now()
        idleWarned = false
    }

    /// Called every few seconds; does nothing while a transfer or a scan runs.
    func checkIdle() {
        let limit = settings.autoWipeMinutes * 60
        guard limit > 0, !isBusy, hasContent() else { return }
        let idle = now().timeIntervalSince(lastActivity)
        if idle >= Double(limit) {
            wipe(.idle)
            return
        }
        if Double(limit) - idle <= 60, !idleWarned {
            idleWarned = true
            toast(t("app.idleWarn"), .warn, duration: 8)
        }
    }

    /// Registers a callback that re-hides sensitive content; returns what removes it.
    func addMask(_ callback: @escaping () -> Void) -> () -> Void {
        let id = UUID()
        masks[id] = callback
        return { [weak self] in self?.masks[id] = nil }
    }

    /// Leaving the foreground hides again whatever was showing.
    func maskAll() {
        guard settings.maskOnLeave else { return }
        for callback in Array(masks.values) { callback() }
        stage?.mask()
    }

    // --- destroying everything ----------------------------------------------------------------

    func requestWipe() {
        guard hasContent() || isBusy else {
            toast(t("app.wipe.nothing"), .info)
            return
        }
        confirmation = Confirmation(title: t("app.wipe.title"), message: t("app.wipe.message"), confirmLabel: t("app.wipe.confirm"), danger: true) { [weak self] in
            self?.wipe(.manual)
        }
    }

    /// Confirmation for emptying the staging area only.
    func requestClearStaging() {
        let count = staging.count()
        guard count > 0 else { return }
        confirmation = Confirmation(
            title: t("app.clearStaging.title"),
            message: t("app.clearStaging.message", ["count": count]),
            confirmLabel: t("app.clearStaging.confirm"),
            danger: true
        ) { [weak self] in
            self?.staging.clear()
        }
    }

    func wipe(_ reason: WipeReason) {
        destroy()
        path.removeAll()
        showSettings = false
        showStaging = false
        if OnboardingFlag.hasSeen {
            showOnboarding = false
        }
        idleReset()
        switch reason {
        case .idle: toast(t("app.wipe.idle"), .warn)
        case .manual: toast(t("app.wipe.done"), .ok)
        }
    }

    private func destroy() {
        confirmation = nil
        stage?.dispose()
        stage = nil
        busy = false
        holds = 0
        receive.resetForWipe()
        staging.clear()
        receiver.dispose()
        receiver = ReceiverSession()
        receive.attach(receiver)
        viewDirty = false
        masks.removeAll()
        TempFiles.clean()
    }

    // --- toasts ------------------------------------------------------------------------------------

    func toast(_ text: String, _ kind: ToastMessage.Kind = .info, duration: TimeInterval = 3.5) {
        toastTask?.cancel()
        toast = ToastMessage(text: text, kind: kind, duration: duration)
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }
}
