import Foundation
import MusicAssistantKit
import UIKit

/// Downloads and caches artwork. Requests to the connected server origin carry
/// the session's Authorization header; anything else is fetched plain.
public actor ArtworkLoader {
    private let memoryCache = NSCache<NSURL, UIImage>()
    private let session: URLSession
    private var inflight: [URL: Task<UIImage?, Never>] = [:]
    private var serverOrigin: URL?
    private var bearerToken: String?

    /// Create a loader; `protocolClasses` handle requests before the system's
    /// own URL protocols (a stub can serve artwork without a network).
    public init(protocolClasses: [AnyClass] = []) {
        let configuration = URLSessionConfiguration.default
        configuration.protocolClasses = protocolClasses + (configuration.protocolClasses ?? [])
        configuration.urlCache = URLCache(
            memoryCapacity: 8 * 1024 * 1024,
            diskCapacity: 128 * 1024 * 1024
        )
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.timeoutIntervalForRequest = 15
        self.session = URLSession(configuration: configuration)
        memoryCache.countLimit = 40
    }

    /// Configure the origin/token pair for the active server session.
    public func configure(origin: URL?, bearerToken: String?) {
        self.serverOrigin = origin
        self.bearerToken = bearerToken
    }

    /// Fetch an image; returns nil on any failure (caller shows a placeholder).
    public func image(for url: URL) async -> UIImage? {
        if let cached = memoryCache.object(forKey: url as NSURL) {
            return cached
        }
        if let existing = inflight[url] {
            return await existing.value
        }
        let request = makeRequest(for: url)
        let task = Task<UIImage?, Never> { [session] in
            guard let (data, response) = try? await session.data(for: request) else {
                return nil
            }
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                return nil
            }
            return UIImage(data: data)
        }
        inflight[url] = task
        let image = await task.value
        inflight[url] = nil
        if let image {
            memoryCache.setObject(image, forKey: url as NSURL)
        }
        return image
    }

    private func makeRequest(for url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        if let serverOrigin, let bearerToken,
            ImageURLBuilder.isSameOrigin(url, as: serverOrigin)
        {
            request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        }
        return request
    }
}
