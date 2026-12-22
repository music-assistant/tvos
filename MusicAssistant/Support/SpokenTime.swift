import Foundation

/// A length of time as VoiceOver says it, e.g. "1 minute, 5 seconds".
func spokenDuration(_ seconds: Double) -> String {
    Duration.seconds(max(0, seconds.rounded(.down)))
        .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
}

/// A playback position as VoiceOver says it: the elapsed time of the length, or
/// only the elapsed time when the length is unknown.
func spokenPosition(_ elapsed: Double, of duration: Double?) -> String {
    guard let duration, duration > 0 else { return spokenDuration(elapsed) }
    return String(
        localized: "\(spokenDuration(elapsed)) of \(spokenDuration(duration))",
        comment: "VoiceOver: playback position, e.g. \"1 minute of 3 minutes, 20 seconds\""
    )
}
