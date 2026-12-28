import Foundation
import ImageIO
import SwiftUI

/// A decoded animated GIF ready for frame-accurate playback natively in SwiftUI.
struct DecodedGIF {
    let frames: [CGImage]
    let cumulativeTimes: [TimeInterval]
    let totalDuration: TimeInterval
    let width: Int
    let height: Int

    func frame(at elapsed: TimeInterval) -> CGImage {
        guard frames.count > 1, totalDuration > 0 else { return frames[0] }
        let position = elapsed.truncatingRemainder(dividingBy: totalDuration)
        let normalized = position < 0 ? position + totalDuration : position
        for (index, endTime) in cumulativeTimes.enumerated() where normalized < endTime {
            return frames[index]
        }
        return frames[frames.count - 1]
    }
}

/// Loads bundled GIF resources using ImageIO (no third-party libraries, no web views).
enum GIFLoader {
    static func load(named name: String, bundle: Bundle = .main) -> DecodedGIF? {
        let url = bundle.url(forResource: name, withExtension: "gif")
            ?? bundle.url(forResource: name, withExtension: "gif", subdirectory: "Onboarding")
        guard let url,
              let data = try? Data(contentsOf: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }

        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }

        var frames: [CGImage] = []
        var cumulativeTimes: [TimeInterval] = []
        frames.reserveCapacity(count)
        cumulativeTimes.reserveCapacity(count)

        var elapsed: TimeInterval = 0
        for index in 0..<count {
            guard let cgImage = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            let delay = frameDelay(from: source, at: index)
            elapsed += delay
            frames.append(cgImage)
            cumulativeTimes.append(elapsed)
        }

        guard let first = frames.first else { return nil }
        return DecodedGIF(
            frames: frames,
            cumulativeTimes: cumulativeTimes,
            totalDuration: elapsed,
            width: first.width,
            height: first.height
        )
    }

    private static func frameDelay(from source: CGImageSource, at index: Int) -> TimeInterval {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let gifDict = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any] else {
            return 0.1
        }
        let raw = (gifDict[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
            ?? (gifDict[kCGImagePropertyGIFDelayTime] as? Double)
            ?? 0.1
        // Match standard browser/ImageIO floor so zero-delay frames never spin.
        return raw < 0.02 ? 0.1 : raw
    }
}

/// Renders a looping animated GIF natively via TimelineView, pausing cleanly when inactive
/// or when Reduce Motion is enabled.
struct AnimatedGIFView: View {
    let resourceName: String
    var isActive: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var decoded: DecodedGIF?
    @State private var startDate = Date()

    var body: some View {
        Group {
            if let decoded {
                if reduceMotion || !isActive {
                    let index = reduceMotion ? min(decoded.frames.count / 2, decoded.frames.count - 1) : 0
                    gifImage(decoded.frames[index])
                } else {
                    TimelineView(.animation(minimumInterval: 0.04, paused: false)) { context in
                        let elapsed = context.date.timeIntervalSince(startDate)
                        gifImage(decoded.frame(at: elapsed))
                    }
                }
            } else {
                Rectangle()
                    .fill(Color(hex: 0x0B141C))
            }
        }
        .accessibilityHidden(true)
        .task(id: resourceName) {
            decoded = GIFLoader.load(named: resourceName)
            startDate = Date()
        }
        .onChange(of: isActive) { _, active in
            if active {
                startDate = Date()
            }
        }
    }

    private func gifImage(_ image: CGImage) -> some View {
        Image(decorative: image, scale: 2.0, orientation: .up)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
    }
}
