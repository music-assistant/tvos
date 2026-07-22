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

    @Test("manual entry normalizes host and port")
    func manualEntry() {
        #expect(
            DiscoveryParsing.normalizeManualEntry("192.168.1.10")?.absoluteString
                == "http://192.168.1.10:8095"
        )
        #expect(
            DiscoveryParsing.normalizeManualEntry("myserver.local:1234")?.absoluteString
                == "http://myserver.local:1234"
        )
        #expect(
            DiscoveryParsing.normalizeManualEntry("https://ma.example.com")?.absoluteString
                == "https://ma.example.com"
        )
        #expect(
            DiscoveryParsing.normalizeManualEntry("http://10.0.0.5:8095/some/path")?
                .absoluteString == "http://10.0.0.5:8095"
        )
        #expect(DiscoveryParsing.normalizeManualEntry("   ") == nil)
        #expect(DiscoveryParsing.normalizeManualEntry("") == nil)
    }
}
