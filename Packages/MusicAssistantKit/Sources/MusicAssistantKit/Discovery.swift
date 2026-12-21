import Foundation
import Network

/// A Music Assistant server candidate found via Bonjour or manual entry.
public struct DiscoveredServer: Identifiable, Sendable, Equatable, Hashable {
    public let serverId: String?
    public let name: String
    public let url: URL?

    public var id: String { serverId ?? url?.absoluteString ?? name }

    public init(serverId: String?, name: String, url: URL?) {
        self.serverId = serverId
        self.name = name
        self.url = url
    }
}

/// Pure helpers shared by the browser and the manual-entry path.
public enum DiscoveryParsing {
    /// The MA server registers `_mass._tcp` with its ServerInfo as TXT properties
    /// (server discovery controller, `_register_mass_service`).
    public static let bonjourServiceType = "_mass._tcp"

    /// Build a candidate from a Bonjour TXT record dictionary.
    public static func candidate(fromTXT txt: [String: String]) -> DiscoveredServer? {
        let serverId = txt["server_id"]
        let urlString = txt["internal_url"] ?? txt["base_url"]
        let url = urlString.flatMap(URL.init(string:))
        let name = txt["name"] ?? url?.host ?? serverId
        guard serverId != nil || url != nil else { return nil }
        return DiscoveredServer(serverId: serverId, name: name ?? "Music Assistant", url: url)
    }

    /// Normalize manual host input ("host", "host:port", full URL) to an origin URL.
    public static func normalizeManualEntry(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let hadScheme =
            trimmed.lowercased().hasPrefix("http://")
            || trimmed.lowercased().hasPrefix("https://")
        let withScheme = hadScheme ? trimmed : "http://" + trimmed
        guard var components = URLComponents(string: withScheme),
            let host = components.host, !host.isEmpty
        else { return nil }
        if components.port == nil, !hadScheme {
            // bare host input: assume the default Music Assistant webserver port
            components.port = 8095
        }
        components.path = ""
        components.query = nil
        components.fragment = nil
        return components.url
    }
}

/// Browses `_mass._tcp` on the local network and publishes candidates.
@MainActor
@Observable
public final class ServerDiscovery {
    public private(set) var servers: [DiscoveredServer] = []
    public private(set) var isBrowsing = false

    @ObservationIgnored private var browser: NWBrowser?

    /// Create an inactive browser; call `start()` to begin browsing.
    public init() {}

    /// Start browsing the local network (idempotent while browsing).
    public func start() {
        guard browser == nil else { return }
        isBrowsing = true
        let descriptor = NWBrowser.Descriptor.bonjourWithTXTRecord(
            type: DiscoveryParsing.bonjourServiceType, domain: nil
        )
        let parameters = NWParameters()
        parameters.includePeerToPeer = false
        let browser = NWBrowser(for: descriptor, using: parameters)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let candidates = Self.candidates(from: results)
            Task { @MainActor [weak self] in
                self?.servers = candidates
            }
        }
        browser.stateUpdateHandler = { [weak self] state in
            Task { @MainActor [weak self] in
                switch state {
                case .failed, .cancelled:
                    self?.isBrowsing = false
                default:
                    break
                }
            }
        }
        browser.start(queue: .global(qos: .utility))
        self.browser = browser
    }

    /// Stop browsing and release the underlying browser.
    public func stop() {
        browser?.cancel()
        browser = nil
        isBrowsing = false
    }

    #if DEBUG
    /// Show a fixed candidate list without browsing (screen gallery, previews).
    public func showCandidates(_ servers: [DiscoveredServer]) {
        self.servers = servers
    }
    #endif

    private nonisolated static func candidates(
        from results: Set<NWBrowser.Result>
    ) -> [DiscoveredServer] {
        var seen: Set<String> = []
        var candidates: [DiscoveredServer] = []
        for result in results {
            guard case .bonjour(let txtRecord) = result.metadata else { continue }
            let txt = txtRecord.dictionary
            guard let candidate = DiscoveryParsing.candidate(fromTXT: txt) else { continue }
            if seen.insert(candidate.id).inserted {
                candidates.append(candidate)
            }
        }
        return candidates.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
