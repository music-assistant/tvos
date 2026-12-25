import SwiftUI

/// Settings: the server, the signed-in account, sign out and about.
struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @Binding var path: [HomeRoute]

    @State private var confirmingSignOut = false

    var body: some View {
        HStack(alignment: .top, spacing: 100) {
            VStack(spacing: 30) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 150, weight: .light))
                    .foregroundStyle(.white.opacity(0.35))
                    .accessibilityHidden(true)
                Text("Settings")
                    .font(.system(size: 52, weight: .bold))
                    .foregroundStyle(.white.opacity(0.9))
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // VoiceOver reads the title first, then the sections column.
            .accessibilitySortPriority(1)
            sections
                .frame(width: 1000)
                .accessibilityElement(children: .contain)
        }
        .dashboardContentPadding()
        .dashboardBackground { Color.black }
        #if DEBUG
        .task {
            // A dialog only presents once the screen is on display.
            guard GalleryScene.launched == .settingsSignOut else { return }
            try? await Task.sleep(for: .seconds(1))
            confirmingSignOut = true
        }
        #endif
        .confirmationDialog(
            "Sign out of \(serverName)?",
            isPresented: $confirmingSignOut,
            titleVisibility: .visible
        ) {
            Button("Sign Out", role: .destructive) {
                appState.signOut()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This Apple TV forgets the server and your sign-in. You can then sign in again or choose another server.")
        }
    }

    private var serverName: String {
        appState.configuredServer?.name ?? "Music Assistant"
    }

    private var sections: some View {
        VStack(alignment: .leading, spacing: 44) {
            section("Server") {
                SettingsInfoRow(title: "Name", value: serverName)
                SettingsInfoRow(
                    title: "Address",
                    value: appState.configuredServer?.origin.absoluteString ?? "—"
                )
            }
            section("Account") {
                SettingsInfoRow(title: "Signed in as", value: appState.home?.userName ?? "—")
                Button {
                    confirmingSignOut = true
                } label: {
                    Text("Sign Out", comment: "Button that signs out of the server.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(SettingsRowButtonStyle())
                Text("To use another server, sign out and choose it on the next screen.")
                    .font(.system(size: 22))
                    .foregroundStyle(.white.opacity(0.45))
                    .padding(.horizontal, 28)
            }
            section("About") {
                SettingsInfoRow(title: "Version", value: Self.appVersion)
                Button {
                    path.append(.privacyPolicy)
                } label: {
                    HStack {
                        Text("Privacy Policy")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 24, weight: .semibold))
                            .opacity(0.5)
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(SettingsRowButtonStyle())
            }
        }
        .frame(maxHeight: .infinity, alignment: .center)
    }

    private func section<Content: View>(
        _ title: LocalizedStringKey, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 24, weight: .semibold))
                .textCase(.uppercase)
                .tracking(2)
                .foregroundStyle(.white.opacity(0.45))
                .padding(.horizontal, 28)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    /// "0.1.0 (1)": the marketing version and the build number.
    private static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }
}

/// Where to read the privacy policy, as a QR code and its address (a TV has
/// no browser).
struct PrivacyPolicyView: View {
    static let policyURL = "https://github.com/music-assistant/tvos/blob/main/docs/PRIVACY-POLICY.md"

    var body: some View {
        HStack(spacing: 100) {
            if let qr = QRCodeGenerator.image(from: Self.policyURL) {
                Image(uiImage: qr)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 420, height: 420)
                    .padding(28)
                    .background(.white, in: RoundedRectangle(cornerRadius: 28))
                    .accessibilityLabel(
                        Text(
                            "QR code that opens the privacy policy",
                            comment: "VoiceOver: describes the QR code on the screen."
                        )
                    )
            }
            VStack(alignment: .leading, spacing: 28) {
                Text("Privacy Policy")
                    .font(.system(size: 52, weight: .bold))
                    .foregroundStyle(.white.opacity(0.95))
                    .accessibilityAddTraits(.isHeader)
                Text("The app talks only to your own Music Assistant server. Scan the code with your phone to read the full privacy policy, or open this address:")
                    .font(.system(size: 30))
                    .foregroundStyle(.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
                Text(Self.policyURL)
                    .font(.system(size: 26, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 900, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dashboardContentPadding()
        .dashboardBackground { Color.black }
    }
}

/// A read-only settings line: a title and its value.
private struct SettingsInfoRow: View {
    let title: LocalizedStringKey
    let value: String

    var body: some View {
        HStack(spacing: 30) {
            Text(title)
                .foregroundStyle(.white.opacity(0.85))
            Spacer(minLength: 20)
            Text(value)
                .foregroundStyle(.white.opacity(0.5))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .font(.system(size: 29, weight: .medium))
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

/// A full-width settings row that lifts to a light platter under focus.
private struct SettingsRowButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 29, weight: .semibold))
            .foregroundStyle(isFocused ? Color.black : .white.opacity(0.88))
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(isFocused ? Color.white : .white.opacity(0.1))
            )
            .scaleEffect(isFocused ? 1.03 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(
                reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8),
                value: isFocused
            )
    }
}
