#if DEBUG
import UIKit

/// Deterministic abstract album covers for the screen gallery: the same seed
/// always yields the same cover, at any size.
enum GalleryCover {
    /// JPEG data of the cover for `seed`, `side` pixels square.
    static func jpegData(seed: String, side: Int) -> Data {
        image(seed: seed, side: side).jpegData(compressionQuality: 0.9) ?? Data()
    }

    /// The cover for `seed`, `side` pixels square.
    static func image(seed: String, side: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: side, height: side), format: format
        )
        return renderer.image { context in
            let cg = context.cgContext
            // Draw on a fixed 1024-point canvas so every size shows the same cover.
            cg.scaleBy(x: CGFloat(side) / canvas, y: CGFloat(side) / canvas)
            var rng = SeededGenerator(seed: seed)
            let palette = palettes[Int.random(in: 0..<palettes.count, using: &rng)]
            let background = color(palette[0])
            let accents = palette.dropFirst().shuffled(using: &rng).map(color)
            cg.setFillColor(background)
            cg.fill(CGRect(x: 0, y: 0, width: canvas, height: canvas))
            switch Int.random(in: 0..<5, using: &rng) {
            case 0: drawOrbs(cg, accents: accents, background: background, rng: &rng)
            case 1: drawStripes(cg, accents: accents, background: background, rng: &rng)
            case 2: drawGrid(cg, accents: accents, background: background, rng: &rng)
            case 3: drawWaves(cg, accents: accents, rng: &rng)
            default: drawRings(cg, accents: accents, background: background, rng: &rng)
            }
            drawVignette(cg)
        }
    }

    // MARK: - Private

    private static let canvas: CGFloat = 1024

    /// Background first, then accents.
    private static let palettes: [[UInt32]] = [
        [0x2B1B4A, 0xE85D75, 0xF6A55A, 0xF9E0AE, 0x6C4AB6],
        [0x0B2545, 0x13315C, 0x8DA9C4, 0xEEF4ED, 0xF4A259],
        [0x1B3B2F, 0x2F6B4F, 0xA3C9A8, 0xF2E8CF, 0xD96C4F],
        [0x120E2E, 0xFF2E88, 0x00E5FF, 0xFFE45E, 0x7A5CFF],
        [0xF1E3D3, 0xC8553D, 0x2D3047, 0xF28F3B, 0x588B8B],
        [0x0D1B2A, 0x415A77, 0x778DA9, 0xE0E1DD, 0xC9A227],
        [0xFFF4E0, 0xFFB627, 0xFF6F59, 0x254441, 0x43AA8B],
        [0x2E0F2F, 0x8E1F5A, 0xE0479E, 0xF7B2D9, 0xFFD166],
    ]

    /// Soft overlapping discs over a diagonal gradient.
    private static func drawOrbs(
        _ cg: CGContext, accents: [CGColor], background: CGColor,
        rng: inout SeededGenerator
    ) {
        linearGradient(cg, from: background, to: accents[0].copy(alpha: 0.85) ?? background)
        for index in 0..<Int.random(in: 4...7, using: &rng) {
            let radius = CGFloat.random(in: 110...420, using: &rng)
            let center = CGPoint(
                x: CGFloat.random(in: 80...944, using: &rng),
                y: CGFloat.random(in: 80...944, using: &rng)
            )
            let color = accents[(index + 1) % accents.count]
            if Bool.random(using: &rng) {
                cg.setFillColor(color.copy(alpha: CGFloat.random(in: 0.6...0.95, using: &rng))!)
                cg.fillEllipse(in: CGRect(
                    x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2
                ))
            } else {
                radialGlow(cg, center: center, radius: radius * 1.4, color: color)
            }
        }
        cg.setStrokeColor(accents[accents.count - 1].copy(alpha: 0.8)!)
        cg.setLineWidth(CGFloat.random(in: 10...26, using: &rng))
        let ring = CGFloat.random(in: 220...380, using: &rng)
        cg.strokeEllipse(in: CGRect(x: 512 - ring, y: 512 - ring, width: ring * 2, height: ring * 2))
    }

    /// Rotated colour bands with a sun cut out of them.
    private static func drawStripes(
        _ cg: CGContext, accents: [CGColor], background: CGColor,
        rng: inout SeededGenerator
    ) {
        let width = CGFloat.random(in: 70...150, using: &rng)
        cg.saveGState()
        cg.translateBy(x: 512, y: 512)
        cg.rotate(by: CGFloat.random(in: -0.9...0.9, using: &rng))
        var index = 0
        for x in stride(from: -1100 as CGFloat, to: 1100, by: width) {
            cg.setFillColor(index % 3 == 2 ? background : accents[index % accents.count])
            cg.fill(CGRect(x: x, y: -1100, width: width + 1, height: 2200))
            index += 1
        }
        cg.restoreGState()
        let radius = CGFloat.random(in: 200...320, using: &rng)
        let center = CGPoint(
            x: CGFloat.random(in: 300...724, using: &rng), y: CGFloat.random(in: 300...724, using: &rng)
        )
        cg.setFillColor(background)
        cg.fillEllipse(in: CGRect(
            x: center.x - radius - 24, y: center.y - radius - 24,
            width: (radius + 24) * 2, height: (radius + 24) * 2
        ))
        cg.setFillColor(accents[0])
        cg.fillEllipse(in: CGRect(
            x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2
        ))
    }

    /// A Bauhaus-style grid of quarter circles, half circles and triangles.
    private static func drawGrid(
        _ cg: CGContext, accents: [CGColor], background: CGColor,
        rng: inout SeededGenerator
    ) {
        let count = Int.random(in: 2...4, using: &rng)
        let cell = canvas / CGFloat(count)
        let colors = [background] + accents
        for row in 0..<count {
            for column in 0..<count {
                let rect = CGRect(
                    x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell
                )
                let fill = colors.randomElement(using: &rng)!
                var shape = colors.randomElement(using: &rng)!
                if shape == fill { shape = accents[(row + column) % accents.count] }
                cg.setFillColor(fill)
                cg.fill(rect.insetBy(dx: -0.5, dy: -0.5))
                cg.setFillColor(shape)
                cg.saveGState()
                cg.clip(to: rect)
                switch Int.random(in: 0..<4, using: &rng) {
                case 0:
                    let corner = CGPoint(
                        x: Bool.random(using: &rng) ? rect.minX : rect.maxX,
                        y: Bool.random(using: &rng) ? rect.minY : rect.maxY
                    )
                    cg.fillEllipse(in: CGRect(
                        x: corner.x - cell, y: corner.y - cell, width: cell * 2, height: cell * 2
                    ))
                case 1:
                    // A half disc standing on the top or bottom edge.
                    let edge = Bool.random(using: &rng) ? rect.minY : rect.maxY
                    cg.fillEllipse(in: CGRect(
                        x: rect.minX, y: edge - cell / 2, width: cell, height: cell
                    ))
                case 2:
                    cg.fillEllipse(in: rect.insetBy(dx: cell * 0.14, dy: cell * 0.14))
                default:
                    cg.move(to: CGPoint(x: rect.minX, y: rect.maxY))
                    cg.addLine(to: CGPoint(x: Bool.random(using: &rng) ? rect.minX : rect.maxX, y: rect.minY))
                    cg.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                    cg.closePath()
                    cg.fillPath()
                }
                cg.restoreGState()
            }
        }
    }

    /// Layered hills under a low sun.
    private static func drawWaves(
        _ cg: CGContext, accents: [CGColor], rng: inout SeededGenerator
    ) {
        let sun = CGFloat.random(in: 150...260, using: &rng)
        let sunCenter = CGPoint(
            x: CGFloat.random(in: 260...764, using: &rng), y: CGFloat.random(in: 220...380, using: &rng)
        )
        radialGlow(cg, center: sunCenter, radius: sun * 2.2, color: accents[0])
        cg.setFillColor(accents[0])
        cg.fillEllipse(in: CGRect(
            x: sunCenter.x - sun, y: sunCenter.y - sun, width: sun * 2, height: sun * 2
        ))
        let layers = Int.random(in: 4...6, using: &rng)
        for layer in 0..<layers {
            let base = 400 + CGFloat(layer) * (600 / CGFloat(layers))
            let amplitude = CGFloat.random(in: 25...90, using: &rng)
            let frequency = CGFloat.random(in: 1...2.6, using: &rng)
            let phase = CGFloat.random(in: 0...(2 * .pi), using: &rng)
            cg.move(to: CGPoint(x: 0, y: canvas))
            for x in stride(from: 0 as CGFloat, through: canvas, by: 8) {
                let y = base + amplitude * sin(frequency * 2 * .pi * x / canvas + phase)
                cg.addLine(to: CGPoint(x: x, y: y))
            }
            cg.addLine(to: CGPoint(x: canvas, y: canvas))
            cg.closePath()
            cg.setFillColor(accents[(layer + 1) % accents.count])
            cg.fillPath()
        }
    }

    /// Concentric rings around an off-centre point.
    private static func drawRings(
        _ cg: CGContext, accents: [CGColor], background: CGColor,
        rng: inout SeededGenerator
    ) {
        let center = CGPoint(
            x: CGFloat.random(in: 250...774, using: &rng), y: CGFloat.random(in: 250...774, using: &rng)
        )
        let step = CGFloat.random(in: 48...96, using: &rng)
        let colors = [background] + accents
        var index = 0
        for radius in stride(from: 1500 as CGFloat, to: step / 2, by: -step) {
            cg.setFillColor(colors[index % colors.count])
            cg.fillEllipse(in: CGRect(
                x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2
            ))
            index += 1
        }
    }

    private static func drawVignette(_ cg: CGContext) {
        let colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.35).cgColor]
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
            locations: [0.55, 1]
        ) else { return }
        cg.drawRadialGradient(
            gradient, startCenter: CGPoint(x: 512, y: 512), startRadius: 0,
            endCenter: CGPoint(x: 512, y: 512), endRadius: 724, options: []
        )
    }

    private static func linearGradient(_ cg: CGContext, from start: CGColor, to end: CGColor) {
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [start, end] as CFArray,
            locations: [0, 1]
        ) else { return }
        cg.drawLinearGradient(
            gradient, start: .zero, end: CGPoint(x: canvas, y: canvas), options: []
        )
    }

    private static func radialGlow(_ cg: CGContext, center: CGPoint, radius: CGFloat, color: CGColor) {
        let colors = [color.copy(alpha: 0.9) ?? color, color.copy(alpha: 0) ?? color]
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
            locations: [0, 1]
        ) else { return }
        cg.drawRadialGradient(
            gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius,
            options: []
        )
    }

    private static func color(_ hex: UInt32) -> CGColor {
        CGColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1
        )
    }
}

/// SplitMix64 seeded by the FNV-1a hash of a string: a stable random sequence
/// per seed (Swift's own hashing is randomized per process).
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: String) {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in seed.utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
        }
        state = hash
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
#endif
