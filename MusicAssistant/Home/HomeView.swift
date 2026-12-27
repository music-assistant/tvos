import MusicAssistantKit
import SwiftUI

/// Screens pushed on top of home.
enum HomeRoute: Hashable {
    case search
    case settings
    case privacyPolicy
}

/// The resting screen with a saved server: search, the players (each opens Now
/// Playing), the Party and Music Quiz tiles when the server has them, and settings.
struct HomeView: View {
    @Environment(AppState.self) private var appState
    @State private var focusedItem: HomeModel.Item?
    @State private var backdrop: UIImage?
    @State private var backdropURL: URL?
    @FocusState private var focus: Focus?

    private enum Focus: Hashable {
        case item(HomeModel.Item)
        case search
        case settings
        case retry
    }

    var body: some View {
        NavigationStack(path: path) {
            Group {
                if let home = appState.home, let server = appState.configuredServer {
                    content(home: home, server: server)
                }
            }
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .search:
                    if let home = appState.home, let server = appState.configuredServer {
                        SearchView(search: home.search, origin: server.origin)
                    }
                case .settings: SettingsView(path: path)
                case .privacyPolicy: PrivacyPolicyView()
                }
            }
        }
    }

    /// What a server's name adds to the app's name, shown under the title: the
    /// hostname of the default "Music Assistant (<hostname>)", nothing for a bare
    /// "Music Assistant", any other name as it is.
    static func serverSubtitle(for name: String) -> String? {
        let appName = "Music Assistant"
        guard name != appName else { return nil }
        let defaultPrefix = "\(appName) ("
        guard name.hasPrefix(defaultPrefix), name.hasSuffix(")") else { return name }
        return String(name.dropFirst(defaultPrefix.count).dropLast())
    }

    // MARK: - Layout

    private var path: Binding<[HomeRoute]> {
        Binding(
            get: { appState.home?.path ?? [] },
            set: { appState.home?.path = $0 }
        )
    }

    private func content(home: HomeModel, server: ConfiguredServer) -> some View {
        let entries = home.playerEntries
        return VStack(alignment: .leading, spacing: 0) {
            header(home: home, server: server)
                .focusSection()
                .padding(.bottom, 28)
            playersSection(home: home, server: server, entries: entries)
            if showsTiles(home) {
                tilesSection(home: home)
                    .padding(.top, 28)
            }
            Spacer(minLength: 20)
            castHint
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, DashboardMetrics.horizontalInset)
        .padding(.vertical, 24)
        .dashboardBackground { HomeBackdrop(artwork: backdrop) }
        .defaultFocus($focus, initialFocus(home: home))
        .onChange(of: home.players.hasSnapshot) { _, hasSnapshot in
            // The players arrive after the first focus landed on settings.
            if hasSnapshot, focus == nil || focus == .settings,
                let preferred = home.preferredFocus
            {
                focus = .item(preferred)
            }
        }
        .onChange(of: focus) { _, newFocus in
            if case .item(let item) = newFocus { focusedItem = item }
        }
        .task(id: backdropArtworkURL(home: home, entries: entries, origin: server.origin)) {
            await loadBackdrop(home: home, entries: entries, origin: server.origin)
        }
    }

    /// The item home prefers; the problem panel's button while that hides the players.
    private func initialFocus(home: HomeModel) -> Focus {
        guard let preferred = home.preferredFocus else { return .settings }
        switch home.connection {
        case .unreachable, .signInFailed: return .retry
        case .connecting, .connected, .reconnecting: return .item(preferred)
        }
    }

    private func header(home: HomeModel, server: ConfiguredServer) -> some View {
        HStack(alignment: .center, spacing: 28) {
            Image(systemName: "hifispeaker.2.fill")
                .font(.system(size: 44, weight: .regular))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 84, height: 84)
                .background(.white.opacity(0.1), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Music Assistant")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(.white.opacity(0.95))
                    .accessibilityAddTraits(.isHeader)
                if let subtitle = Self.serverSubtitle(for: server.name) {
                    Label(subtitle, systemImage: "server.rack")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                        .accessibilityLabel(
                            Text(
                                "Server: \(subtitle)",
                                comment: "VoiceOver: %@ is the name of the server."
                            )
                        )
                }
            }
            if home.connection == .reconnecting {
                HStack(spacing: 12) {
                    ProgressView()
                        .scaleEffect(0.7)
                    Text(
                        "Reconnecting",
                        comment: "Shown while the app restores a lost connection to the server."
                    )
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                }
                .padding(.leading, 14)
                .padding(.trailing, 22)
                .padding(.vertical, 6)
                .background(.white.opacity(0.1), in: Capsule())
                .padding(.leading, 12)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Reconnecting"))
            }
            Spacer(minLength: 40)
            if appState.canControlPlayers {
                searchBar
                Spacer(minLength: 40)
            }
            Button {
                home.path.append(.settings)
            } label: {
                Label("Settings", systemImage: "gearshape.fill")
                    .font(.system(size: 26, weight: .semibold))
            }
            .focused($focus, equals: .settings)
        }
    }

    /// A button that looks like a search field.
    private var searchBar: some View {
        Button {
            appState.openSearch()
        } label: {
            Label {
                Text(
                    "Search",
                    comment: "Button that looks like a search field, at the top of the home screen. It opens the screen to search for music."
                )
                .frame(maxWidth: .infinity, alignment: .leading)
            } icon: {
                Image(systemName: "magnifyingglass")
            }
            .font(.system(size: 26, weight: .semibold))
            .frame(maxWidth: 600)
        }
        .focused($focus, equals: .search)
        .accessibilityHint(
            Text(
                "Find music and play it",
                comment: "VoiceOver: what the Search button on the home screen is for."
            )
        )
    }

    // MARK: - Players

    @ViewBuilder
    private func playersSection(
        home: HomeModel, server: ConfiguredServer, entries: [PlayerListEntry]
    ) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionTitle("Players")
            switch home.connection {
            case .unreachable:
                problemPanel(
                    systemImage: "wifi.exclamationmark",
                    title: "Can’t reach \(server.name)",
                    detail: "Check that the server is running. The Apple TV keeps trying."
                )
            case .signInFailed:
                problemPanel(
                    systemImage: "person.crop.circle.badge.exclamationmark",
                    title: "Can’t sign in to \(server.name)",
                    detail: "The server refused the sign-in. Try again, or sign out in Settings."
                )
            case .connecting where !home.players.hasSnapshot:
                messagePanel(
                    progress: true, title: "Connecting to \(server.name)…", detail: nil
                )
            default:
                if entries.isEmpty {
                    messagePanel(
                        progress: false,
                        title: "No players yet",
                        detail: "Players you add in Music Assistant show up here."
                    )
                } else {
                    playerShelf(entries: entries, origin: server.origin)
                }
            }
        }
    }

    private func playerShelf(entries: [PlayerListEntry], origin: URL) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 44) {
                ForEach(entries) { entry in
                    Button {
                        appState.openPlayer(entry.playerId)
                    } label: {
                        PlayerCard(
                            entry: entry, origin: origin, artworkLoader: appState.artworkLoader
                        )
                    }
                    .buttonStyle(.card)
                    .focused($focus, equals: .item(.player(entry.playerId)))
                    .accessibilityLabel(Text(verbatim: entry.accessibilityName))
                    .accessibilityValue(Text(verbatim: entry.accessibilityStatus))
                }
            }
            .padding(.vertical, 18)
        }
        .scrollClipDisabled()
        .focusSection()
    }

    /// Why home shows no players, with a button to start the home session afresh.
    private func problemPanel(
        systemImage: String, title: LocalizedStringKey, detail: LocalizedStringKey
    ) -> some View {
        HStack(alignment: .center, spacing: 36) {
            Image(systemName: systemImage)
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(.orange.opacity(0.85))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                Text(detail)
                    .font(.system(size: 26))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 20)
            Button("Try Again") {
                appState.retryHome()
            }
            .focused($focus, equals: .retry)
        }
        .padding(.horizontal, 44)
        .padding(.vertical, 36)
        .frame(maxWidth: 1400, alignment: .leading)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 28))
        .focusSection()
    }

    private func messagePanel(
        progress: Bool, title: LocalizedStringKey, detail: LocalizedStringKey?
    ) -> some View {
        HStack(spacing: 28) {
            Group {
                if progress {
                    ProgressView()
                } else {
                    Image(systemName: "hifispeaker")
                        .font(.system(size: 52, weight: .light))
                        .foregroundStyle(.white.opacity(0.4))
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                if let detail {
                    Text(detail)
                        .font(.system(size: 26))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
        }
        .padding(.horizontal, 44)
        .padding(.vertical, 44)
        .frame(maxWidth: 1400, alignment: .leading)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 28))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Party and Music Quiz

    private func showsTiles(_ home: HomeModel) -> Bool {
        switch home.connection {
        case .unreachable, .signInFailed: false
        case .connecting, .connected, .reconnecting: home.hasParty || home.hasMusicQuiz
        }
    }

    private func tilesSection(home: HomeModel) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionTitle("With friends")
            HStack(spacing: 44) {
                if home.hasParty {
                    tile(
                        .party, title: "Party", systemImage: "party.popper.fill",
                        detail: "Guests add songs from their phones", tint: .pink,
                        action: appState.openParty
                    )
                }
                if home.hasMusicQuiz {
                    tile(
                        .musicQuiz, title: "Music Quiz", systemImage: "music.mic",
                        detail: "Show the quiz on the big screen", tint: .teal,
                        action: appState.openMusicQuiz
                    )
                }
            }
            .padding(.vertical, 18)
            .focusSection()
        }
    }

    private func tile(
        _ item: HomeModel.Item, title: LocalizedStringKey, systemImage: String,
        detail: LocalizedStringKey, tint: Color, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 28) {
                Image(systemName: systemImage)
                    .font(.system(size: 44, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 84, height: 84)
                    .background(tint.gradient, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.system(size: 32, weight: .bold))
                    Text(detail)
                        .font(.system(size: 22))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 32)
            .frame(width: 600, height: 130, alignment: .leading)
        }
        .buttonStyle(.card)
        .focused($focus, equals: .item(item))
        .accessibilityLabel(Text(title))
        .accessibilityHint(Text(detail))
    }

    // MARK: - Shared pieces

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.system(size: 30, weight: .semibold))
            .foregroundStyle(.white.opacity(0.7))
            .accessibilityAddTraits(.isHeader)
    }

    private var castHint: some View {
        HStack(spacing: 14) {
            Image(systemName: "airplay.video")
                .accessibilityHidden(true)
            Text(
                "This Apple TV also shows dashboards you cast from Music Assistant.",
                comment: "A dashboard is a full-screen display. To cast it is to send it to the TV from Music Assistant on another device."
            )
        }
        .font(.system(size: 24))
        .foregroundStyle(.white.opacity(0.4))
    }

    // MARK: - Backdrop

    /// The backdrop follows the focused player's artwork, falling back to the
    /// player focus starts on.
    private func backdropArtworkURL(
        home: HomeModel, entries: [PlayerListEntry], origin: URL
    ) -> URL? {
        let item = focusedItem ?? home.preferredFocus
        guard case .player(let id) = item,
            let entry = entries.first(where: { $0.playerId == id }),
            entry.playbackState != .idle
        else { return backdropURL }
        return entry.artworkURL(origin: origin, size: 256)
    }

    private func loadBackdrop(home: HomeModel, entries: [PlayerListEntry], origin: URL) async {
        let url = backdropArtworkURL(home: home, entries: entries, origin: origin)
        guard url != backdropURL else { return }
        backdropURL = url
        guard let url else {
            backdrop = nil
            return
        }
        let image = await appState.artworkLoader.image(for: url)
        if !Task.isCancelled, backdropURL == url, let image {
            backdrop = image
        }
    }
}

/// The background of home and the screens to find music: near black with the
/// blurred artwork, when there is any.
struct HomeBackdrop: View {
    var artwork: UIImage?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.black
            // Without artwork a faint brand-blue glow keeps the screen from going flat.
            RadialGradient(
                colors: [Color(red: 0.09, green: 0.36, blue: 0.6).opacity(0.35), .clear],
                center: .topLeading, startRadius: 0, endRadius: 1500
            )
            if let artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: 90)
                    .opacity(0.4)
                    .transition(.opacity)
            }
            LinearGradient(
                colors: [.black.opacity(0.35), .black.opacity(0.75)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 1.0), value: artwork)
    }
}

/// A player on the home screen: artwork of what it plays, its name, state,
/// the title and artist, and whether it is this device.
struct PlayerCard: View {
    let entry: PlayerListEntry
    let origin: URL
    let artworkLoader: ArtworkLoader

    static let width: CGFloat = 270

    @State private var artwork: UIImage?

    private var isActive: Bool { entry.isActive }
    private var artworkURL: URL? {
        isActive ? entry.artworkURL(origin: origin, size: 512) : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            artworkView
                .frame(width: Self.width, height: Self.width)
                .overlay(alignment: .topLeading) { thisDeviceBadge }
                .overlay(alignment: .bottomLeading) { stateBadge.padding(14) }
                .clipped()
            VStack(alignment: .leading, spacing: 4) {
                PlayerNameLabel(entry: entry)
                    .font(.system(size: 27, weight: .semibold))
                    .lineLimit(1)
                titleLine
                    .font(.system(size: 22))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(isActive ? (entry.artist ?? " ") : " ")
                    .font(.system(size: 22))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(width: Self.width, alignment: .leading)
        }
        .frame(width: Self.width)
        .task(id: artworkURL) {
            await loadArtwork()
        }
    }

    /// The title of what plays. A player that plays without one leaves it to the state badge.
    private var titleLine: Text {
        if isActive { return Text(verbatim: entry.title ?? "") }
        switch entry.playbackState {
        case .playing, .paused: return Text(verbatim: " ")
        case .idle, .unknown:
            return Text(
                "Not playing",
                comment: "State of a speaker or other audio device: it is not playing any music."
            )
        }
    }

    @ViewBuilder
    private var artworkView: some View {
        if let artwork, isActive {
            Image(uiImage: artwork)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                LinearGradient(
                    colors: [.white.opacity(0.12), .white.opacity(0.04)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: "hifispeaker.fill")
                    .font(.system(size: 84, weight: .light))
                    .foregroundStyle(.white.opacity(0.28))
            }
        }
    }

    @ViewBuilder
    private var thisDeviceBadge: some View {
        if entry.isThisDevice {
            ThisDeviceLabel(entry: entry)
                .lineLimit(1)
                .modifier(ArtworkBadge())
                .padding(14)
        }
    }

    @ViewBuilder
    private var stateBadge: some View {
        switch entry.playbackState {
        case .playing, .paused:
            let playing = entry.playbackState == .playing
            Label(
                playing ? "Playing" : "Paused",
                systemImage: playing ? "waveform" : "pause.fill"
            )
            .modifier(ArtworkBadge())
        case .idle, .unknown:
            EmptyView()
        }
    }

    private func loadArtwork() async {
        guard let url = artworkURL else {
            artwork = nil
            return
        }
        let image = await artworkLoader.image(for: url)
        if !Task.isCancelled {
            artwork = image
        }
    }
}

/// Dark capsule that keeps a small label readable on any artwork.
struct ArtworkBadge: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(.black.opacity(0.55), in: Capsule())
    }
}
