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

    /// The origins to try for a typed server address, preferred first; empty when
    /// the input is not an address.
    ///
    /// An address with `http://` or `https://` yields only that origin. Without a
    /// scheme it yields an https origin first, then an http one: `host` becomes
    /// `https://host` and `http://host:8095` (the default Music Assistant port),
    /// `host:port` becomes `https://host:port` and `http://host:port`.
    public static func manualEntryCandidates(_ raw: String) -> [URL] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmed.lowercased()
        if lowered.hasPrefix("http://") || lowered.hasPrefix("https://") {
            return origin(from: trimmed).map { [$0] } ?? []
        }
        guard let https = origin(from: "https://" + trimmed),
            var http = URLComponents(url: https, resolvingAgainstBaseURL: false)
        else { return [] }
        http.scheme = "http"
        if http.port == nil {
            http.port = 8095
        }
        return [https, http.url].compactMap { $0 }
    }

    /// The scheme, host and port of a URL string, or nil without a host.
    private static func origin(from string: String) -> URL? {
        guard var components = URLComponents(string: string),
            let host = components.host, !host.isEmpty
        else { return nil }
        components.scheme = components.scheme?.lowercased()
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
    /// Show a fixed candidate list without browsing (screen gallery).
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
