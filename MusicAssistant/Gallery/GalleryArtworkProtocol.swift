#if DEBUG
import Foundation

/// Serves generated cover art to the artwork loader in a gallery scene, so URL
/// building, fetching, caching and rendering all run the real code without a
/// server. Every request gets a cover seeded by its URL path, at the `size` the
/// URL asks for.
final class GalleryArtworkProtocol: URLProtocol {
    /// Protocol classes for the app's artwork loader: this stub in a gallery
    /// scene, none otherwise.
    static var protocolClasses: [AnyClass] {
        GalleryScene.launched == nil ? [] : [GalleryArtworkProtocol.self]
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url,
            let response = HTTPURLResponse(
                url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "image/jpeg"]
            )
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let size = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "size" })?.value.flatMap(Int.init)
        let side = min(max(size ?? 1024, 64), 1024)
        let data = GalleryCover.jpegData(seed: (url.host ?? "") + url.path, side: side)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
#endif
