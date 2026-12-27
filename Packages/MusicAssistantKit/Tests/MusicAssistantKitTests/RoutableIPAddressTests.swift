import Foundation
import Testing

@testable import MusicAssistantKit

@Suite("Recognising this device by its address")
struct RoutableIPAddressTests {
    private func player(_ identifiers: String) throws -> Player {
        let json = WireFixtures.playerJSON(identifiers: identifiers)
        return try JSONDecoder().decode(Player.self, from: Data(json.utf8))
    }

    private func addresses(_ strings: String...) -> Set<RoutableIPAddress> {
        Set(strings.compactMap(RoutableIPAddress.init))
    }

    @Test("spellings of one address are equal, other addresses are not")
    func spellings() throws {
        let address = try #require(RoutableIPAddress("2001:db8::a:31"))
        #expect(address == RoutableIPAddress("2001:0DB8:0000:0000:0000:0000:000A:0031"))
        #expect(address != RoutableIPAddress("2001:db8::a:32"))
        #expect(RoutableIPAddress("192.0.2.31") != RoutableIPAddress("192.0.2.32"))
    }

    @Test(
        "loopback, link-local and malformed addresses are none",
        arguments: [
            "127.0.0.1", "::1", "169.254.10.20", "fe80::1c2b:3a4d:5e6f:7081", "", "living-room.local",
        ]
    )
    func unusable(address: String) {
        #expect(RoutableIPAddress(address) == nil)
    }

    @Test("an AirPlay player is recognised at any address of the device")
    func airPlayPlayer() throws {
        let device = addresses("192.0.2.31", "2001:db8::31")
        for address in ["192.0.2.31", "2001:DB8:0:0:0:0:0:31"] {
            let player = try player(WireFixtures.airplayIdentifiersJSON(ipAddress: address))
            #expect(player.isAirPlayPlayer(at: device))
        }
        let elsewhere = try player(WireFixtures.airplayIdentifiersJSON(ipAddress: "192.0.2.32"))
        #expect(!elsewhere.isAirPlayPlayer(at: device))
    }

    @Test(
        "a player without both identifiers is not recognised",
        arguments: [
            #"{"ip_address":"192.0.2.31","uuid":"4d1f0c52"}"#, #"{"airplay_id":"ap1234567890ab"}"#,
        ]
    )
    func missingIdentifier(identifiers: String) throws {
        #expect(!(try player(identifiers)).isAirPlayPlayer(at: addresses("192.0.2.31")))
    }

    @Test("a player on a loopback or link-local address is never recognised")
    func unusableAddresses() throws {
        for address in ["127.0.0.1", "169.254.10.20", "fe80::1"] {
            let player = try player(WireFixtures.airplayIdentifiersJSON(ipAddress: address))
            #expect(!player.isAirPlayPlayer(at: addresses("192.0.2.31", address)))
        }
    }

    @Test("this device's own addresses match those the system resolves for its interfaces")
    func ofThisDevice() {
        #expect(RoutableIPAddress.ofThisDevice() == Self.numericHostAddresses())
    }

    /// The routable addresses of the network interfaces, read as text with `getnameinfo`.
    private static func numericHostAddresses() -> Set<RoutableIPAddress> {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        var result: Set<RoutableIPAddress> = []
        var next = first
        while let interface = next {
            next = interface.pointee.ifa_next
            guard let address = interface.pointee.ifa_addr,
                [AF_INET, AF_INET6].contains(Int32(address.pointee.sa_family))
            else { continue }
            var host = [UInt8](repeating: 0, count: Int(NI_MAXHOST))
            let status = host.withUnsafeMutableBytes {
                getnameinfo(
                    address, socklen_t(address.pointee.sa_len),
                    $0.baseAddress?.assumingMemoryBound(to: CChar.self), socklen_t($0.count),
                    nil, 0, NI_NUMERICHOST
                )
            }
            guard status == 0 else { continue }
            let text = String(decoding: host.prefix { $0 != 0 }, as: UTF8.self)
            if let routable = RoutableIPAddress(text) { result.insert(routable) }
        }
        return result
    }
}
