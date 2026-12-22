import Foundation
import MusicAssistantKit

/// Resolves artwork URLs from media metadata against the server origin.
public enum ImageURLBuilder {
    /// Sizes accepted by the server imageproxy; anything else is rounded up.
    public static let allowedProxySizes = [80, 160, 256, 512, 1024]

    /// Round a requested size up to the next proxy-accepted size.
    public static func normalizeProxySize(_ size: Int) -> Int {
        guard size > 0 else { return 0 }
        for allowed in allowedProxySizes where size <= allowed {
            return allowed
        }
        return allowedProxySizes[allowedProxySizes.count - 1]
    }

    /// URL for a MediaItemImage: the opaque imageproxy form when a proxy id is
    /// present, a direct URL for remotely accessible images, a server-relative
    /// path resolved against the origin otherwise.
    public static func url(for image: MediaItemImage, origin: URL, size: Int) -> URL? {
        if let proxyId = image.proxyId, !proxyId.isEmpty {
            var components = URLComponents(
                url: origin.appendingPathComponent("imageproxy/\(proxyId)"),
                resolvingAgainstBaseURL: false
            )
            let normalized = normalizeProxySize(size)
            if normalized > 0 {
                components?.queryItems = [URLQueryItem(name: "size", value: String(normalized))]
            }
            return components?.url
        }
        return url(forRawPath: image.path, origin: origin, remotelyAccessible: image.remotelyAccessible)
    }

    /// URL for a raw image path/URL string (PlayerMedia.image_url, stream metadata).
    public static func url(
        forRawPath path: String, origin: URL, remotelyAccessible: Bool = true
    ) -> URL? {
        guard !path.isEmpty else { return nil }
        if path.hasPrefix("http://") || path.hasPrefix("https://") {
            // The server names its imageproxy by its own address, which need not be
            // the one this device reaches it at.
            if let proxied = imageProxyURL(from: path, origin: origin) {
                return proxied
            }
            guard remotelyAccessible || isSameOrigin(URL(string: path), as: origin) else {
                return nil
            }
            return URL(string: path)
        }
        if path.hasPrefix("/") {
            return URL(string: path, relativeTo: origin)?.absoluteURL
        }
        return nil
    }

    /// Whether a URL points at the server origin (scheme+host+port match);
    /// only such requests may carry the Authorization header.
    public static func isSameOrigin(_ url: URL?, as origin: URL) -> Bool {
        guard let url else { return false }
        guard let scheme = url.scheme?.lowercased(),
            let originScheme = origin.scheme?.lowercased(),
            scheme == originScheme
        else { return false }
        guard let host = url.host?.lowercased(), let originHost = origin.host?.lowercased(),
            host == originHost
        else { return false }
        let defaultPort = scheme == "https" ? 443 : 80
        return (url.port ?? defaultPort) == (origin.port ?? defaultPort)
    }

    /// Best artwork URL for the current playback context.
    /// Priority: live stream metadata image, then the queue item's own image,
    /// then the media item's images (album fallback included), then the
    /// player's reported image URL.
    public static func artworkURL(
        item: QueueItem?, playerMedia: PlayerMedia?, origin: URL, size: Int = 1024
    ) -> URL? {
        if let streamImage = item?.streamdetails?.streamMetadata?.imageURL,
            let url = url(forRawPath: streamImage, origin: origin)
        {
            return url
        }
        if let image = item?.image, let url = url(for: image, origin: origin, size: size) {
            return url
        }
        if let image = item?.mediaItem?.bestImage,
            let url = url(for: image, origin: origin, size: size)
        {
            return url
        }
        if let mediaImage = playerMedia?.imageURL,
            let url = url(forRawPath: mediaImage, origin: origin)
        {
            return url
        }
        return nil
    }

    /// The server's imageproxy URL in `absolute`, moved to `origin`; nil for any other URL.
    private static func imageProxyURL(from absolute: String, origin: URL) -> URL? {
        guard let source = URLComponents(string: absolute),
            source.path.hasPrefix("/imageproxy/"),
            var moved = URLComponents(url: origin, resolvingAgainstBaseURL: false)
        else { return nil }
        moved.percentEncodedPath = source.percentEncodedPath
        moved.percentEncodedQuery = source.percentEncodedQuery
        return moved.url
    }
}
