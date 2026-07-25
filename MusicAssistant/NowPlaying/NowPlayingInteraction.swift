import MusicAssistantKit
import SwiftUI

/// Pure mapping from a Siri Remote input to a Now Playing overlay transition and
/// an optional transport intent. Kept free of view state and the focus engine so
/// the interaction rules can be unit-tested deterministically.
///
/// Ambient (no overlay) is where remote gestures are interpreted: a downward
/// swipe reveals the player picker, an upward swipe or select reveals the
/// transport bar, and horizontal swipes skip tracks. Once an overlay is showing
/// it owns its own focus navigation, so the ambient mapping goes inert — this is
/// what keeps horizontal swipes from hijacking picker/transport button focus.
enum NowPlayingInteraction {
    /// The transient layer sitting above the ambient Now Playing display.
    enum Overlay: Equatable {
        case none
        case transport
        case picker
    }

    /// Result of a remote input: the overlay to show afterwards and a transport
    /// action to dispatch, if any.
    struct Outcome: Equatable {
        var overlay: Overlay
        var action: TransportAction?
    }

    /// Resolve a directional swipe against the current overlay and capabilities.
    ///
    /// :param direction: The system move direction from `onMoveCommand`.
    /// :param overlay: The overlay currently shown.
    /// :param controls: The displayed player's transport capabilities.
    /// :param canPickPlayers: Whether more than one player is switchable (a
    ///   single-player guest session has nothing to pick, so the picker hides).
    static func onMove(
        _ direction: MoveCommandDirection,
        overlay: Overlay,
        controls: TransportCapabilities,
        canPickPlayers: Bool
    ) -> Outcome {
        // Only ambient interprets gestures; a live overlay owns its own focus.
        guard overlay == .none else { return Outcome(overlay: overlay, action: nil) }
        switch direction {
        case .down:
            return Outcome(overlay: canPickPlayers ? .picker : .none, action: nil)
        case .up:
            return Outcome(overlay: controls.any ? .transport : .none, action: nil)
        case .left:
            return Outcome(overlay: .none, action: controls.canPrevious ? .previous : nil)
        case .right:
            return Outcome(overlay: .none, action: controls.canNext ? .next : nil)
        @unknown default:
            return Outcome(overlay: .none, action: nil)
        }
    }

    /// Resolve the dedicated Play/Pause remote button. It dispatches the center
    /// control's action — play/pause, or Stop while a live stream is playing —
    /// whenever a center control exists, and surfaces the transport bar for
    /// visual confirmation, except while the picker is open, which keeps focus.
    ///
    /// :param overlay: The overlay currently shown.
    /// :param controls: The displayed player's transport capabilities.
    /// :param playbackState: The current effective playback state, which decides
    ///   whether the button pauses or stops a live stream.
    static func onPlayPause(
        overlay: Overlay, controls: TransportCapabilities, playbackState: PlaybackState
    ) -> Outcome {
        guard let center = controls.centerControl(playbackState: playbackState) else {
            return Outcome(overlay: overlay, action: nil)
        }
        let resolved: Overlay = overlay == .picker ? .picker : .transport
        return Outcome(overlay: resolved, action: center.action)
    }

    /// Resolve a select/click on the ambient surface: reveal the transport bar
    /// when there is anything to control, otherwise stay put.
    ///
    /// :param controls: The displayed player's transport capabilities.
    static func onSelect(controls: TransportCapabilities) -> Outcome {
        Outcome(overlay: controls.any ? .transport : .none, action: nil)
    }
}
