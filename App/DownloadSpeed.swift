import Foundation

/// How fast a model download is going and how long it has left.
struct DownloadSpeed: Equatable {
    let bytesPerSecond: Double
    let secondsLeft: TimeInterval?

    /// The speed in words, like "3.4 MB/s".
    var speedText: String {
        let bytes = ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .file)
        return "\(bytes)/s"
    }

    /// The time left in words, like "1 min 20 s left".
    var timeLeftText: String {
        guard let secondsLeft else { return "Estimating time…" }
        return Self.timeLeftText(secondsLeft)
    }

    /// One line for the download row: the speed and the time left.
    var summary: String {
        "\(speedText) · \(timeLeftText)"
    }

    /// A length of time in words, like "40 s left", "2 min left" or "1 h 5 min left".
    static func timeLeftText(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        if total < 5 { return "Almost done" }
        if total < 60 { return "\(total) s left" }
        let minutes = total / 60
        if minutes < 60 {
            let rest = total % 60
            return rest < 5 ? "\(minutes) min left" : "\(minutes) min \(rest) s left"
        }
        let hours = minutes / 60
        let restMinutes = minutes % 60
        return restMinutes < 5 ? "\(hours) h left" : "\(hours) h \(restMinutes) min left"
    }
}

/// Measures how fast a download runs and how long it has left from the bytes written
/// so far. The speed is smoothed, so the time left does not jump on every report.
struct DownloadSpeedometer: Equatable {
    /// The least time between two reports used for a new measurement.
    static let minimumInterval: TimeInterval = 0.5
    /// How far each new measurement moves the smoothed speed, from 0 to 1.
    static let smoothing: Double = 0.3

    private var lastTime: Date?
    private var lastBytes: Int64 = 0
    private var smoothed: Double?

    /// Records the bytes written so far and returns the speed and time left, or nil
    /// until there is enough time between two reports to measure one.
    mutating func update(written: Int64, expected: Int64, at now: Date) -> DownloadSpeed? {
        guard let previousTime = lastTime else {
            lastTime = now
            lastBytes = written
            return nil
        }
        let elapsed = now.timeIntervalSince(previousTime)
        if elapsed >= Self.minimumInterval, written > lastBytes {
            let instant = Double(written - lastBytes) / elapsed
            if let smoothed {
                self.smoothed = smoothed + (instant - smoothed) * Self.smoothing
            } else {
                self.smoothed = instant
            }
            lastTime = now
            lastBytes = written
        }
        guard let rate = smoothed, rate > 0 else { return nil }
        let remaining = max(0, expected - written)
        return DownloadSpeed(bytesPerSecond: rate, secondsLeft: Double(remaining) / rate)
    }

    /// Forgets the measurements so a new download or a new part starts fresh.
    mutating func reset() {
        lastTime = nil
        lastBytes = 0
        smoothed = nil
    }
}
