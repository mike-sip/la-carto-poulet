import AVFoundation
import Observation

/// How crunchy a bite sounds, from 0 to 100. A game, not a measure.
struct Crunch: Equatable {
    let score: Int

    var word: String {
        switch score {
        case ..<20: "Éponge"
        case ..<40: "Croûte timide"
        case ..<60: "Ça craque"
        case ..<80: "Croustillant"
        case ..<95: "Fracas"
        default: "Séisme"
        }
    }

    var gesture: CocotteNode.Gesture { score < 20 ? .grimace : score < 60 ? .talk : .cheer }

    var line: String {
        switch score {
        case ..<20: "J'ai rien entendu. C'était du poulet, ou de la purée ?"
        case ..<60: "Ça craque un peu. Retourne à la friteuse deux minutes."
        case ..<95: "Oh, joli ! Mes voisines ont sursauté."
        default: "Alerte séisme ! Je mets mon casque."
        }
    }

    /// A crunch is a series of sharp, high-pitched bursts that stand out of the room's own noise:
    /// the score grows with how many there are and how far they stand out.
    init(samples: [Float], sampleRate: Double) {
        let frame = Int(sampleRate / 100)  // 10 ms
        guard frame > 0, samples.count >= frame * 20 else { score = 0; return }
        var levels: [Double] = []
        for start in stride(from: 2, through: samples.count - frame, by: frame) {
            var energy = 0.0
            for i in start..<start + frame {
                let edge = Double(samples[i] - 2 * samples[i - 1] + samples[i - 2])  // keeps the highs, drops voices and rumble
                energy += edge * edge
            }
            levels.append(10 * log10(energy / Double(frame) + 1e-12))
        }
        let floor = max(levels.sorted()[levels.count / 5], -60)  // in dead silence, a tap across the room must not win
        let bursts = levels.indices.filter { i in
            levels[i] > floor + 10 && levels[i] >= levels[max(i - 1, 0)] && levels[i] > levels[min(i + 1, levels.count - 1)]
        }.map { levels[$0] - floor }
        guard bursts.count >= 3 else { score = 0; return }
        let loudest = bursts.sorted(by: >).prefix(10)
        let strength = min((loudest.reduce(0, +) / Double(loudest.count) - 10) / 30, 1)
        score = Int((strength * 60 + min(Double(bursts.count) / 30, 1) * 40).rounded())
    }

    init(score: Int) { self.score = score }

    /// The comment of a rating with this score, replacing an earlier one.
    func added(to comment: String) -> String {
        let old = comment.replacing(/\s*Croustimètre : \d+\/100\./, with: "")
        return (old.isEmpty ? "" : old + " ") + "Croustimètre : \(score)/100."
    }
}

@Observable @MainActor final class CrunchMeter {
    enum State: Equatable { case idle, listening, done(Crunch), denied, failed }

    private(set) var state = State.idle
    static let seconds = 5.0
    private let engine = AVAudioEngine()

    /// Filled on the audio thread, read once the microphone is off.
    private final class Tape: @unchecked Sendable {
        private let lock = NSLock()
        private var samples: [Float] = []
        func add(_ buffer: AVAudioPCMBuffer) {
            guard let channel = buffer.floatChannelData?[0] else { return }
            lock.withLock { samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))) }
        }
        func take() -> [Float] { lock.withLock { samples } }
    }

    /// Listens for 5 seconds. The sound lives in memory, and only until the score is known.
    func listen() async {
        guard state != .listening else { return }
        guard await AVAudioApplication.requestRecordPermission() else { return state = .denied }
        guard state != .listening else { return }  // a double tap: two taps on one microphone would crash
        let session = AVAudioSession.sharedInstance(), tape = Tape()
        defer {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
        do {
            try session.setCategory(.record, mode: .measurement)  // no automatic gain, or every bite would sound the same
            try session.setActive(true)
            let format = engine.inputNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { return state = .failed }  // no microphone
            Self.record(engine.inputNode, format: format, on: tape)
            try engine.start()
            state = .listening
            try await Task.sleep(for: .seconds(Self.seconds))
            let samples = tape.take()
            // A phone call can cut the microphone off.
            guard Double(samples.count) > format.sampleRate * Self.seconds / 2 else { return state = .failed }
            state = .done(await Task.detached { Crunch(samples: samples, sampleRate: format.sampleRate) }.value)
        } catch is CancellationError {
            state = .idle
        } catch {
            state = .failed
        }
    }

    /// Outside the main actor: the block runs on the audio thread.
    private nonisolated static func record(_ node: AVAudioNode, format: AVAudioFormat, on tape: Tape) {
        node.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in tape.add(buffer) }
    }
}
