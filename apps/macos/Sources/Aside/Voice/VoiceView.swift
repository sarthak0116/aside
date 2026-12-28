import SwiftUI

/// Takes the place of the input while the user speaks: a microphone, the words so far, and the sound as it comes in.
struct VoiceView: View {
    @ObservedObject var voice: Voice
    let textSize: Double

    var body: some View {
        HStack(spacing: 8) {
            microphone.frame(width: 24)
            Text(voice.words.isEmpty ? "Listening…" : voice.words)
                .font(.system(size: textSize + 1))
                .foregroundStyle(Color(nsColor: voice.words.isEmpty ? .secondaryLabelColor : .textColor))
                .lineLimit(1)
                // The newest words matter most.
                .truncationMode(.head)
                .layoutPriority(1)
            WaveView(sound: voice.sound)
                .frame(minWidth: 110)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(voice.words.isEmpty ? "Listening" : voice.words)
    }

    /// Its halo grows with the voice.
    private var microphone: some View {
        TimelineView(.animation) { time in
            let level = voice.sound.level(at: time.date.timeIntervalSinceReferenceDate)
            Image(systemName: "mic.fill")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.red)
                .background {
                    Circle().fill(.red.opacity(0.22)).frame(width: 24, height: 24)
                        .scaleEffect(Motion.isReduced ? 1 : 0.85 + 0.5 * level)
                }
        }
    }
}

/// Bars that come in on the right with the voice and move to the left.
private struct WaveView: View {
    let sound: Sound
    /// Points for each second, and from one bar to the next.
    private static let speed = 80.0, pitch = 5.0, thickness = 2.5
    /// The sound comes in pieces of about a tenth of a second. Drawing it a little later hides that.
    private static let delay = 0.14

    var body: some View {
        TimelineView(.animation) { time in
            Canvas { canvas, size in
                let now = time.date.timeIntervalSinceReferenceDate
                let step = Self.pitch / Self.speed
                let newest = ((now - Self.delay) / step).rounded(.down)
                let loudness = Dictionary(sound.levels.suffix(400).map { (($0.time / step).rounded(.down), $0.level) }, uniquingKeysWith: max)
                for index in 0...Int(size.width / Self.pitch) + 1 {
                    let bar = newest - Double(index)
                    // With reduced motion, the bars stay in place and only their heights change.
                    let x = Motion.isReduced ? size.width - Double(index) * Self.pitch
                        : size.width - (now - Self.delay - bar * step) * Self.speed
                    let height = max(Self.thickness, (loudness[bar] ?? 0) * size.height)
                    let place = CGRect(x: x - Self.thickness, y: (size.height - height) / 2, width: Self.thickness, height: height)
                    canvas.fill(Path(roundedRect: place, cornerRadius: Self.thickness / 2), with: .color(Color(nsColor: .labelColor)))
                }
            }
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.35)], startPoint: .leading, endPoint: .trailing))
    }
}
