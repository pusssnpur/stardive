import AVFoundation
import SonioxSpeech

/// Both recognizers share this input path so an audio route change rebuilds either tap.
final class MicCapture {
    static let outputSampleRate: Double = 16_000

    enum Output {
        case native((AVAudioPCMBuffer) -> Void)
        case pcm16(@Sendable (Data) -> Void)
        case meterOnly
    }

    private(set) var engine: AVAudioEngine?
    private let lock = NSLock()
    private var buffers = 0
    private var latestLevel: Float = 0

    /// Monotonic across tap replacements, so the monitor can detect a stalled replacement.
    var stats: (buffers: Int, level: Float) {
        lock.lock(); defer { lock.unlock() }
        return (buffers, latestLevel)
    }

    func start(_ output: Output = .meterOnly, echoCancellation: Bool = false) throws {
        guard engine == nil else { return }
        let session = AVAudioSession.sharedInstance()
        // Mixing keeps other apps' audio playing while we listen. Talk mode turns on voice
        // processing instead, so the microphone cancels the assistant's own voice while it speaks.
        let mode: AVAudioSession.Mode = echoCancellation ? .voiceChat : .default
        let options: AVAudioSession.CategoryOptions = echoCancellation ? [.defaultToSpeaker] : [.mixWithOthers, .defaultToSpeaker]
        try session.setCategory(.playAndRecord, mode: mode, options: options)
        try session.setActive(true)

        if echoCancellation {
            do {
                try begin(output: output, voiceProcessing: true)
                return
            } catch {
                // Voice processing is not available on this route; listen without it.
            }
        }
        do {
            try begin(output: output, voiceProcessing: false)
        } catch {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw error
        }
    }

    private func begin(output: Output, voiceProcessing: Bool) throws {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        if voiceProcessing {
            try input.setVoiceProcessingEnabled(true)
        }
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              format.commonFormat == .pcmFormatFloat32, !format.isInterleaved else {
            throw MicError.noInput
        }
        let tap = Tap(output: output, sampleRate: format.sampleRate)
        let size: AVAudioFrameCount = if case .native = output { 1024 } else { 2048 }
        input.installTap(onBus: 0, bufferSize: size, format: format) { [weak self] buffer, _ in
            guard let self, let level = tap.receive(buffer) else { return }
            self.lock.withLock {
                self.buffers += 1
                self.latestLevel = level
            }
        }
        engine.prepare()
        try engine.start()
        self.engine = engine
    }

    func stop() {
        guard let engine else { return }
        self.engine = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private enum MicError: LocalizedError {
        case noInput
        var errorDescription: String? { "No usable microphone input is available." }
    }

    // One tap owns one converter; only its serial audio callback touches the filter history.
    final class Tap: @unchecked Sendable {
        let output: Output
        var converter: PCM16Converter?

        init(output: Output, sampleRate: Double) {
            self.output = output
            if case .pcm16 = output {
                converter = PCM16Converter(inputSampleRate: sampleRate, outputSampleRate: MicCapture.outputSampleRate)
            }
        }

        func receive(_ buffer: AVAudioPCMBuffer) -> Float? {
            let count = Int(buffer.frameLength)
            guard count > 0, let channel = buffer.floatChannelData?[0] else { return nil }
            let samples = UnsafeBufferPointer(start: channel, count: count)
            var sum: Float = 0
            for sample in samples { sum += sample * sample }
            switch output {
            case .pcm16(let send):
                if let data = converter?.convert(samples) { send(data) }
            case .native(let send):
                if let copy = Self.copy(of: buffer) { send(copy) }
            case .meterOnly: break
            }
            return min(1, (sum / Float(count)).squareRoot() * 8)
        }

        // The tap reuses its buffer after the callback, so the speech request gets its own copy.
        private static func copy(of buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
            guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else { return nil }
            copy.frameLength = buffer.frameLength
            guard let source = buffer.floatChannelData, let target = copy.floatChannelData else { return nil }
            let count = Int(buffer.frameLength)
            for channel in 0..<Int(buffer.format.channelCount) {
                target[channel].update(from: source[channel], count: count)
            }
            return copy
        }
    }
}
