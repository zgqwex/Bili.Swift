import Foundation

/// Only used before starting a new stream, never for manual play/pause.
enum StartupBuffer {
    static let target = 1.25

    static func ready(buffered: Double, position: Double, duration: Double, fullyCached: Bool) -> Bool {
        // Some demuxers stop reporting a buffer once the entire file is cached.
        if fullyCached { return true }
        let remaining = duration > position ? duration - position : .infinity
        return buffered.isFinite && buffered > 0 && buffered >= min(target, remaining - 0.05)
    }
}
