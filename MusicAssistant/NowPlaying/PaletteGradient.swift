import SwiftUI
import MusicAssistantKit

/// The colours of the Now Playing background drawn from the artwork palette,
/// the same as the web's Now Playing dashboard: a vertical gradient from the
/// base colour lightened by a quarter at the top to darkened by a quarter at the bottom.
struct PaletteGradient: Equatable {
    let top: RGBColor
    let bottom: RGBColor

    init(base: RGBColor) {
        top = Self.adjustingLightness(of: base, by: 0.25)
        bottom = Self.adjustingLightness(of: base, by: -0.25)
    }

    // MARK: - Private

    /// `color` with `ratio` of its HSL lightness added: the `lighten` (positive)
    /// and `darken` (negative) of the web's `color` package. The steps follow its
    /// arithmetic (`color-convert`, lightness in percent) so the rounding matches too.
    private static func adjustingLightness(of color: RGBColor, by ratio: Double) -> RGBColor {
        let red = Double(color.red) / 255
        let green = Double(color.green) / 255
        let blue = Double(color.blue) / 255
        let maximum = max(red, green, blue)
        let minimum = min(red, green, blue)
        let delta = maximum - minimum
        var hueDegrees: Double
        if maximum == minimum {
            hueDegrees = 0
        } else if maximum == red {
            hueDegrees = (green - blue) / delta
        } else if maximum == green {
            hueDegrees = 2 + (blue - red) / delta
        } else {
            hueDegrees = 4 + (red - green) / delta
        }
        hueDegrees = min(hueDegrees * 60, 360)
        if hueDegrees < 0 { hueDegrees += 360 }
        // The package normalises every hue it stores, which can move its last bit.
        hueDegrees = (hueDegrees.truncatingRemainder(dividingBy: 360) + 360)
            .truncatingRemainder(dividingBy: 360)
        let lightness = (minimum + maximum) / 2
        let saturation: Double
        if maximum == minimum {
            saturation = 0
        } else if lightness <= 0.5 {
            saturation = delta / (maximum + minimum)
        } else {
            saturation = delta / (2 - maximum - minimum)
        }
        var lightnessPercent = lightness * 100
        lightnessPercent += lightnessPercent * ratio

        let hue = hueDegrees / 360
        let s = saturation * 100 / 100
        let l = lightnessPercent / 100
        guard s != 0 else {
            let value = channel(l * 255)
            return RGBColor(red: value, green: value, blue: value)
        }
        let upper = l < 0.5 ? l * (1 + s) : l + s - l * s
        let lower = 2 * l - upper
        func component(_ offset: Double) -> Int {
            var position = hue + offset
            if position < 0 { position += 1 }
            if position > 1 { position -= 1 }
            let value: Double
            if 6 * position < 1 {
                value = lower + (upper - lower) * 6 * position
            } else if 2 * position < 1 {
                value = upper
            } else if 3 * position < 2 {
                value = lower + (upper - lower) * (2.0 / 3 - position) * 6
            } else {
                value = lower
            }
            return channel(value * 255)
        }
        return RGBColor(red: component(1.0 / 3), green: component(0), blue: component(-1.0 / 3))
    }

    /// A channel value clamped into 0...255 and rounded half up, as the web does.
    private static func channel(_ value: Double) -> Int {
        Int(min(max(value, 0), 255).rounded())
    }
}

/// Draws a `PaletteGradient`; a change of colours animates from the old colours to the new.
struct PaletteGradientView: View, Animatable {
    private var top: Color.Resolved
    private var bottom: Color.Resolved

    init(_ gradient: PaletteGradient) {
        top = Self.resolved(gradient.top)
        bottom = Self.resolved(gradient.bottom)
    }

    nonisolated var animatableData: AnimatablePair<
        Color.Resolved.AnimatableData, Color.Resolved.AnimatableData
    > {
        get { AnimatablePair(top.animatableData, bottom.animatableData) }
        set {
            top.animatableData = newValue.first
            bottom.animatableData = newValue.second
        }
    }

    var body: some View {
        LinearGradient(colors: [Color(top), Color(bottom)], startPoint: .top, endPoint: .bottom)
    }

    // MARK: - Private

    private static func resolved(_ color: RGBColor) -> Color.Resolved {
        Color.Resolved(
            colorSpace: .sRGB, red: Float(color.red) / 255, green: Float(color.green) / 255,
            blue: Float(color.blue) / 255
        )
    }
}
