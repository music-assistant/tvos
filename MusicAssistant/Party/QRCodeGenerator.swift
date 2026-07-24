import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// Generates QR code images locally with CoreImage — no external dependency.
///
/// The output has black modules on a white background, sized up with nearest-
/// neighbour scaling so the modules stay crisp at TV distance.
enum QRCodeGenerator {
    private static let context = CIContext()

    /// A scaled QR image encoding `string`, or nil if it cannot be generated.
    ///
    /// :param string: The payload to encode (e.g. the party join URL).
    /// :param scale: Pixel size of each QR module.
    static func image(from string: String, scale: CGFloat = 16) -> UIImage? {
        guard !string.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        // Medium error correction balances density against scan reliability.
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}
