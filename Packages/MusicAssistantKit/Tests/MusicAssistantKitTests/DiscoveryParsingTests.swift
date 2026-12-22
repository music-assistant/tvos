import Foundation
import Testing

@testable import MusicAssistantKit

@Suite("Discovery parsing")
struct DiscoveryParsingTests {
    @Test("TXT records from _mass._tcp become server candidates")
    func txtCandidate() {
        let txt = [
            "server_id": "3aeb2810c1b34a52",
            "server_version": "2.14.0",
            "schema_version": "38",
            "name": "Music Assistant",
            "internal_url": "http://192.168.1.10:8095",
            "base_url": "http://192.168.1.10:8095",
        ]
        let candidate = DiscoveryParsing.candidate(fromTXT: txt)
        #expect(candidate?.serverId == "3aeb2810c1b34a52")
        #expect(candidate?.name == "Music Assistant")
        #expect(candidate?.url?.absoluteString == "http://192.168.1.10:8095")
    }

    @Test("a bare host is tried over https first, then over http on port 8095")
    func manualEntryBareHost() {
        #expect(
            DiscoveryParsing.manualEntryCandidates("  music.example.com ").map(\.absoluteString)
                == ["https://music.example.com", "http://music.example.com:8095"]
        )
        #expect(
            DiscoveryParsing.manualEntryCandidates("192.168.1.10").map(\.absoluteString)
                == ["https://192.168.1.10", "http://192.168.1.10:8095"]
        )
    }

    @Test("a host with a port is tried over https first, then over http, on that port")
    func manualEntryHostAndPort() {
        #expect(
            DiscoveryParsing.manualEntryCandidates("myserver.local:1234").map(\.absoluteString)
                == ["https://myserver.local:1234", "http://myserver.local:1234"]
        )
    }

    @Test("an address with a scheme is only tried as given, without its path")
    func manualEntryWithScheme() {
        #expect(
            DiscoveryParsing.manualEntryCandidates("https://ma.example.com").map(\.absoluteString)
                == ["https://ma.example.com"]
        )
        #expect(
            DiscoveryParsing.manualEntryCandidates("HTTP://10.0.0.5:8095/some/path?x=1")
                .map(\.absoluteString) == ["http://10.0.0.5:8095"]
        )
    }

    @Test("input that is not an address has no candidates")
    func manualEntryInvalid() {
        #expect(DiscoveryParsing.manualEntryCandidates("").isEmpty)
        #expect(DiscoveryParsing.manualEntryCandidates("   ").isEmpty)
        #expect(DiscoveryParsing.manualEntryCandidates("https://").isEmpty)
        #expect(DiscoveryParsing.manualEntryCandidates("host:port").isEmpty)
    }
}
