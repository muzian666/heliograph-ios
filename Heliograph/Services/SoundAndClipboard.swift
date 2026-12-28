import AVFoundation
import Foundation
import UIKit

/**
 * Short synthesised tones, so no audio file has to be shipped, as on the page:
 * a rising two-note chime when something is received or a comparison succeeds,
 * a low buzz when one fails. The session is ambient, so the ring/silent switch
 * mutes it and the microphone is never touched.
 */
@MainActor
final class SoundPlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var configured = false
    private var lastPlayed = Date.distantPast

    init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: nil)
    }

    enum Tone {
        case success
        case error
    }

    func play(_ tone: Tone) {
        // Two events a moment apart are one event.
        guard Date().timeIntervalSince(lastPlayed) > 0.05 else { return }
        lastPlayed = Date()
        do {
            try configure()
            let format = engine.mainMixerNode.outputFormat(forBus: 0)
            let notes: [(frequency: Float, start: Double, duration: Double, peak: Float)]
            switch tone {
            case .success:
                notes = [(659.25, 0.01, 0.16, 0.07), (987.77, 0.14, 0.22, 0.07)]
            case .error:
                notes = [(196, 0.01, 0.28, 0.08), (185, 0.10, 0.28, 0.06)]
            }
            let total = notes.map { $0.start + $0.duration }.max()! + 0.05
            let frameCount = AVAudioFrameCount(total * format.sampleRate)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else { return }
            buffer.frameLength = frameCount
            let channels = Int(format.channelCount)
            for channel in 0..<channels {
                guard let samples = buffer.floatChannelData?[channel] else { continue }
                for note in notes {
                    let startFrame = AVAudioFrameCount(note.start * format.sampleRate)
                    let length = Int(note.duration * format.sampleRate)
                    for i in 0..<length {
                        let t = Double(i) / format.sampleRate
                        // A quick fade in and a longer fade out, so nothing clicks.
                        let attack = min(1, t / 0.015)
                        let release = max(0.0001, (note.duration - t) / note.duration)
                        let envelope = Float(attack * release * release)
                        samples[Int(startFrame) + i] += sinf(2 * .pi * note.frequency * Float(t)) * note.peak * envelope
                    }
                }
            }
            if !engine.isRunning { try engine.start() }
            player.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
            player.play()
        } catch {
            // Audio is a convenience; never let it break anything.
        }
    }

    private func configure() throws {
        guard !configured else { return }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try session.setActive(true)
        configured = true
    }
}

/// Clipboard access, only ever on an explicit user action.
enum Clipboard {
    @MainActor
    static func copy(_ text: String) -> Bool {
        UIPasteboard.general.items = []
        UIPasteboard.general.string = text
        return UIPasteboard.general.string == text
    }
}
