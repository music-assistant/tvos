import SwiftUI

/// Shared chrome for the fullscreen TV dashboards (Now Playing, Party, Quiz).
///
/// tvOS renders into an overscanned frame whose outer margin a physical TV may
/// clip. SwiftUI's safe area already maps to the title-safe region, so the rule
/// these helpers enforce is: let the blurred-artwork background bleed edge to
/// edge behind the overscan, but keep every piece of foreground content inside
/// the title-safe area.
enum DashboardMetrics {
    /// Extra inset applied inside the tvOS safe area so foreground content sits
    /// comfortably within the title-safe region rather than hard against it.
    static let horizontalInset: CGFloat = 80
    static let verticalInset: CGFloat = 56
}

extension View {
    /// Place a full-bleed dashboard background behind this (foreground) content.
    ///
    /// The background ignores the safe area so it fills the screen behind the
    /// overscan, while this content keeps whatever safe-area insets it was given.
    /// VoiceOver skips the backdrop.
    ///
    /// :param background: The backdrop to render edge to edge.
    func dashboardBackground<Background: View>(
        @ViewBuilder _ background: () -> Background
    ) -> some View {
        self.background {
            background().ignoresSafeArea().accessibilityHidden(true)
        }
    }

    /// Inset foreground dashboard content within the tvOS title-safe area.
    func dashboardContentPadding() -> some View {
        self
            .padding(.horizontal, DashboardMetrics.horizontalInset)
            .padding(.vertical, DashboardMetrics.verticalInset)
    }
}
