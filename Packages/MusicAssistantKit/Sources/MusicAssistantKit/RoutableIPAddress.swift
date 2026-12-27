import Foundation
import Network

/// An IPv4 or IPv6 address that identifies a device on the network, so never a
/// loopback or link-local one. Two spellings of the same address are equal.
public struct RoutableIPAddress: Hashable, Sendable {
    /// The address in network byte order: 4 bytes for IPv4, 16 for IPv6.
    private let bytes: Data

    /// Nil when `string` is not an IP address or a loopback or link-local one.
    public init?(_ string: String) {
        if let address = IPv4Address(string) {
            self.init(address)
        } else if let address = IPv6Address(string) {
            self.init(address)
        } else {
            return nil
        }
    }

    /// The addresses this device has right now, on all its network interfaces.
    public static func ofThisDevice() -> Set<RoutableIPAddress> {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        return Set(
            sequence(first: first, next: { $0?.pointee.ifa_next })
                .compactMap { $0?.pointee.ifa_addr.flatMap(Self.init(socketAddress:)) }
        )
    }

    // MARK: - Private

    private init?(socketAddress: UnsafeMutablePointer<sockaddr>) {
        let raw = UnsafeRawPointer(socketAddress)
        switch Int32(socketAddress.pointee.sa_family) {
        case AF_INET:
            let bytes = withUnsafeBytes(of: raw.loadUnaligned(as: sockaddr_in.self).sin_addr) {
                Data($0)
            }
            guard let address = IPv4Address(bytes) else { return nil }
            self.init(address)
        case AF_INET6:
            let bytes = withUnsafeBytes(of: raw.loadUnaligned(as: sockaddr_in6.self).sin6_addr) {
                Data($0)
            }
            guard let address = IPv6Address(bytes) else { return nil }
            self.init(address)
        default:
            return nil
        }
    }

    private init?(_ address: any IPAddress) {
        guard !address.isLoopback, !address.isLinkLocal else { return nil }
        bytes = address.rawValue
    }
}
