import SwiftUI

/// One line of text that scrolls sideways when it does not fit, like the web's
/// MarqueeText. Lines inside the same `marqueeGroup` scroll in step. With Reduce
/// Motion on, the text stands still: it wraps up to `stillLineLimit` lines,
/// shrinks to fit and is cut short after that. VoiceOver reads the plain text.
struct MarqueeText: View {
    let text: String
    let stillLineLimit: Int

    @Environment(\.marqueeClock) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0

    init(_ text: String, stillLineLimit: Int = 1) {
        self.text = text
        self.stillLineLimit = stillLineLimit
    }

    var body: some View {
        if reduceMotion {
            Text(text)
                .lineLimit(stillLineLimit)
                .minimumScaleFactor(stillLineLimit > 1 ? 0.6 : 1)
        } else {
            let overflow = max(0, textWidth - boxWidth)
            TimelineView(.animation(paused: overflow == 0)) { context in
                Text(text)
                    .lineLimit(1)
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
                        textWidth = $0
                    }
                    .offset(
                        x: MarqueeTiming.offset(
                            elapsed: context.date.timeIntervalSince(clock.start),
                            overflow: overflow,
                            longestOverflow: clock.longestOverflow
                        )
                    )
            }
            // minWidth 0 keeps the box at the offered width while the text inside is wider.
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { boxWidth = $0 }
            .clipped()
            .preference(key: MarqueeOverflowKey.self, value: overflow)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: text))
            .accessibilityAddTraits(.isStaticText)
        }
    }
}

extension View {
    /// Scroll the `MarqueeText` lines inside in step: they start together and
    /// return together once the widest has scrolled. A new `id` (a new track)
    /// starts them over.
    func marqueeGroup(id: some Equatable) -> some View {
        modifier(MarqueeGroup(id: id))
    }
}

/// Timing of a marquee line, matching the web's MarqueeText: a pause at the
/// start, a scroll at constant speed, a pause at the end, then an eased return.
enum MarqueeTiming {
    /// Points per second: the web's 30 px/s on a 1280-wide cast screen, at 1920 wide.
    static let speed: Double = 45
    static let startDelay: Double = 2
    static let endDelay: Double = 4
    static let returnDuration: Double = 1

    /// Horizontal offset (zero or negative) of a line that is `overflow` points too
    /// wide, `elapsed` seconds after its group started, in a group whose widest
    /// line is `longestOverflow` points too wide.
    static func offset(elapsed: Double, overflow: Double, longestOverflow: Double) -> Double {
        guard overflow > 0 else { return 0 }
        let scrollEnd = startDelay + max(longestOverflow, overflow) / speed
        let cycle = scrollEnd + endDelay + returnDuration
        let time = max(0, elapsed).truncatingRemainder(dividingBy: cycle)
        if time < startDelay {
            return 0
        }
        if time < scrollEnd + endDelay {
            return -min(overflow, (time - startDelay) * speed)
        }
        let progress = (time - scrollEnd - endDelay) / returnDuration
        let eased = progress * progress * (3 - 2 * progress)
        return -overflow * (1 - eased)
    }
}

/// When the lines of a marquee group started and how far its widest line scrolls.
struct MarqueeClock: Equatable {
    var start: Date
    var longestOverflow: CGFloat
}

extension EnvironmentValues {
    var marqueeClock: MarqueeClock {
        get { self[MarqueeClockKey.self] }
        set { self[MarqueeClockKey.self] = newValue }
    }
}

private struct MarqueeGroup<ID: Equatable>: ViewModifier {
    let id: ID

    @State private var start = Date()
    @State private var longestOverflow: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .environment(\.marqueeClock, MarqueeClock(start: start, longestOverflow: longestOverflow))
            .onPreferenceChange(MarqueeOverflowKey.self) { longestOverflow = $0 }
            .onChange(of: id) {
                start = Date()
            }
    }
}

private struct MarqueeClockKey: EnvironmentKey {
    static let defaultValue = MarqueeClock(start: .distantPast, longestOverflow: 0)
}

private struct MarqueeOverflowKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
