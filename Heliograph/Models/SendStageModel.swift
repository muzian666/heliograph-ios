import CoreGraphics
import Foundation
import HeliographCore
import UIKit

/**
 * The sending stage: a full-screen QR code that cycles through the frames of a
 * transfer until the user ends it. The channel is one-way, so the sender cannot
 * know when the receiver is done; the receiver confirms on its own screen and
 * the operator stops the loop here.
 *
 * The frame interval, the QR size and the error-correction level can be
 * changed while the codes are shown, for a receiver that struggles. The
 * interval takes effect at once. A size or a level changes what a frame can
 * carry, so the frames are made anew: under a fresh salt, since the same key
 * must never number its frames twice, which makes them another transfer to the
 * receiver, one that has to be scanned from its first frame.
 */
@MainActor
@Observable
final class SendStageModel {
    let app: AppModel
    /// The transfer as it is being shown. Replaced when the QR size or the error-correction level is changed.
    private(set) var session: SenderSession
    /// The content, in a copy the transfer owns: nothing else wipes it, and every new set of frames is made from it.
    private var content: [UInt8]
    /// Shown as it was typed, with its dashes if it has any: the receiver may type it either way.
    let passphraseText: String?
    let pinId: String?
    let encrypted: Bool

    private(set) var index = 0
    private(set) var round = 1
    private(set) var paused = false
    private(set) var matrix: QRMatrix?
    var passphraseRevealed = false
    var hashRevealed = false
    private(set) var replanning = false
    var sizeId: String
    var ecc: ECCLevel
    var intervalMs: Int
    /// Device pixels per module the screen can give the code.
    private(set) var pixelsPerModule = 0
    /// What the view measured, in device pixels.
    private var availableDevicePixels: CGFloat = 0
    private(set) var image: CGImage?
    private(set) var running = true

    private var loop: Task<Void, Never>?
    private var replanToken = 0

    /// The identity is the same for every set of frames: the name and the check code.
    var title: String {
        session.kind == .file ? (session.name.isEmpty ? app.t("kind.unnamed") : session.name) : app.t("kind.text")
    }

    var checkCodeDisplay: String {
        let parts = fingerprintParts(session.checkHex, CHECK_CODE_CHARS)
        return "\(parts.head) ···· \(parts.tail)"
    }

    var fullHash: String { formatHash(session.checkHex) }

    var counterText: String {
        session.frameCount == 1
            ? app.t("stage.counter.single")
            : app.t("stage.counter.multi", ["index": index + 1, "count": session.frameCount, "round": round])
    }

    /// Fewer than two device pixels per module cannot be filmed reliably.
    var tooDense: Bool {
        guard let matrix else { return false }
        return pixelsPerModule < 2
    }

    init(app: AppModel, session: SenderSession, passphraseText: String?, pinId: String?, content: [UInt8]) {
        self.app = app
        self.session = session
        self.passphraseText = passphraseText
        self.pinId = pinId
        self.content = content
        encrypted = session.encrypted
        sizeId = presetByVersion(session.capacity.version)?.id ?? app.settings.qrSize
        ecc = session.capacity.ecc
        intervalMs = app.settings.intervalMs
        if let pinId { app.staging.pin(pinId) }
    }

    /// Shows the first frame and starts cycling.
    func start() {
        Task { [weak self] in
            guard let self else { return }
            do {
                try await show(0)
                schedule()
            } catch {
                fail()
            }
        }
    }

    /// The view tells how much room the screen leaves for the code, in device pixels.
    func fit(availableDevicePixels: CGFloat) {
        self.availableDevicePixels = availableDevicePixels
        render()
    }

    private func show(_ frameIndex: Int) async throws {
        let target = session
        let nextMatrix = try QREncoder.encode(try target.frameText(index: frameIndex), ecc: target.capacity.ecc)
        // The transfer was ended, or its frames were remade while this one was being built.
        guard running, target === session else { return }
        matrix = nextMatrix
        index = frameIndex
        render()
    }

    /// Draws the code to fill the room the view has told of, with every module on whole device pixels.
    private func render() {
        guard let matrix else { return }
        if !paused {
            let available = availableDevicePixels > 0 ? availableDevicePixels : fallbackDevicePixels
            let ppm = QRMatrix.pixelsPerModule(modules: matrix.size, availablePixels: available)
            if ppm != pixelsPerModule { pixelsPerModule = ppm }
        }
        image = matrix.render(pixelsPerModule: max(1, pixelsPerModule))
    }

    /// Before the view has measured itself: a code of about 320 points on a 3x screen.
    private var fallbackDevicePixels: CGFloat { 3 * 320 }

    private func schedule() {
        loop?.cancel()
        guard running, !paused else { return }
        let interval = intervalMs
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval) * 1_000_000)
                guard !Task.isCancelled, let self, self.running, !self.paused else { return }
                await self.tick()
            }
        }
    }

    private func tick() async {
        let next = (index + 1) % session.frameCount
        if next == 0 { round += 1 }
        do {
            try await show(next)
        } catch {
            fail()
        }
    }

    func setInterval(_ ms: Int) {
        intervalMs = ms
        app.settings.intervalMs = ms
        schedule()
    }

    func setPaused(_ next: Bool) {
        guard running, paused != next, session.frameCount > 1 else { return }
        paused = next
        loop?.cancel()
        if paused {
            // Show the current frame still, so that the receiver can go on reading it.
            image = matrix.map { $0.render(pixelsPerModule: max(1, pixelsPerModule)) }
        } else {
            // Resume on the frame the receiver was last shown, so none is skipped.
            Task { [weak self] in
                guard let self else { return }
                try? await show(index)
                schedule()
            }
        }
    }

    func togglePause() { setPaused(!paused) }

    /// Makes the frames anew for a QR size and an error-correction level. The old codes keep cycling until the new ones are ready.
    func replan(sizeId: String, ecc: ECCLevel) {
        guard running, !replanning else { return }
        let version = presetById(sizeId).version
        if version == session.capacity.version, ecc == session.capacity.ecc { return }
        replanToken += 1
        let token = replanToken
        let kind = session.kind
        let name = session.name
        let passphrase = encrypted ? passphraseText : nil
        self.sizeId = sizeId
        self.ecc = ecc
        replanning = true
        Task { [weak self] in
            guard let self else { return }
            // A new salt, and with it a new key: frame numbers start again, and may never do so under the old one.
            let next = try? await SenderSession.create(SenderInput(
                kind: kind, name: name, bytes: content, passphrase: passphrase, version: version, ecc: ecc,
                allowWeakPassphrase: true, allowUnencrypted: !encrypted
            ))
            // Ended, or changed again, while the new codes were being made: these are not the ones to show.
            guard running, token == replanToken else {
                next?.dispose()
                return
            }
            replanning = false
            guard let next else {
                // What worked before is what the screen goes back to.
                self.sizeId = presetByVersion(self.session.capacity.version)?.id ?? self.sizeId
                self.ecc = self.session.capacity.ecc
                self.app.toast(self.app.t("stage.fail.toast"), .danger)
                return
            }
            loop?.cancel()
            session.dispose()
            session = next
            // What worked for this receiver is what the next transfer starts with.
            self.app.settings.qrSize = self.sizeId
            self.app.settings.ecc = self.ecc
            matrix = nil
            round = 1
            paused = false
            do {
                try await show(0)
                schedule()
            } catch {
                fail()
            }
        }
    }

    func mask() {
        passphraseRevealed = false
    }

    /// The codes can no longer be shown: stop, rather than freeze on a stale frame.
    private func fail() {
        guard running else { return }
        running = false
        loop?.cancel()
        image = nil
        app.toast(app.t("stage.fail.toast"), .danger)
    }

    func stop() {
        guard running else { return }
        app.endStage()
    }

    func dispose() {
        running = false
        loop?.cancel()
        image = nil
        matrix = nil
        session.dispose()
        wipe(&content)
        if let pinId { app.staging.unpin(pinId) }
    }
}
