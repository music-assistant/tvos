import MusicAssistantKit
import SwiftUI

/// The multiple-choice options. Unrevealed they are neutral; revealed, the
/// right one is marked and every option lists who picked it, under its label
/// when the picks would crowd it.
struct QuizOptionsGrid: View {
    let suggestions: [QuizSuggestion]
    /// The correct option once revealed; nil while answering.
    var correctId: String?
    /// Who picked an option, shown once revealed.
    var pickers: (String) -> [String] = { _ in [] }

    var body: some View {
        let revealed = correctId != nil
        let layout = QuizOptionsLayout(count: suggestions.count, revealed: revealed)
        let stacked =
            revealed
            && Self.stacksPickers(pickerCounts: suggestions.map { pickers($0.suggestionId).count })
        LazyVGrid(
            columns: Array(
                repeating: GridItem(.flexible(), spacing: layout.spacing), count: layout.columns
            ),
            spacing: layout.spacing
        ) {
            ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, suggestion in
                tile(
                    index: index, label: suggestion.label,
                    tone: !revealed
                        ? .neutral : suggestion.suggestionId == correctId ? .correct : .wrong,
                    pickers: revealed ? pickers(suggestion.suggestionId) : [],
                    layout: layout, stacked: stacked
                )
            }
        }
    }

    /// Whether a revealed grid lists the pickers under each label, given how
    /// many players picked each option: when some option has more picks than fit
    /// beside its label, as long as there are few enough options for the extra row.
    static func stacksPickers(pickerCounts: [Int]) -> Bool {
        pickerCounts.count <= QuizOptionsLayout.maxRoomyOptions
            && pickerCounts.contains { $0 > maxPickersBeside }
    }

    // MARK: - Private

    private enum Tone { case neutral, correct, wrong }

    /// Avatars beyond this collapse into "+N", so a popular option keeps its label.
    private static let maxPickers = 4
    /// More picks than this go under the label, so it keeps room for one line.
    private static let maxPickersBeside = 2
    /// Space between the letter box and the label.
    private static let labelGap: CGFloat = 20

    private func tile(
        index: Int, label: String, tone: Tone, pickers: [String], layout: QuizOptionsLayout,
        stacked: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: Self.labelGap) {
                letterBox(index: index, tone: tone, side: layout.letterSide)
                Text(label)
                    .font(.system(size: layout.labelSize, weight: .semibold))
                    .foregroundStyle(.white.opacity(tone == .wrong ? 0.55 : 1))
                    .lineLimit(layout.labelLines)
                    .minimumScaleFactor(layout.labelMinimumScale)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !stacked, !pickers.isEmpty {
                    pickerStack(pickers, spacing: -14, side: layout.pickerSide)
                }
            }
            if stacked {
                // Every tile keeps the row, so the tiles stay the same height.
                pickerStack(pickers, spacing: 8, side: layout.pickerSide)
                    .frame(height: layout.pickerSide)
                    .padding(.leading, layout.letterSide + Self.labelGap)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, layout.verticalPadding)
        .frame(maxWidth: .infinity, minHeight: layout.minHeight)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(
                    tone == .correct
                        ? QuizPalette.correct.opacity(0.22)
                        : .white.opacity(tone == .wrong ? 0.04 : 0.1)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(tone == .correct ? QuizPalette.correct : .clear, lineWidth: 4)
        )
        .scaleEffect(tone == .correct ? 1.02 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(Self.letter(index)), \(label)"))
        .accessibilityValue(Self.spokenResult(correct: tone == .correct, pickers: pickers))
    }

    /// The reveal of an option for VoiceOver: whether it is right and who picked it.
    private static func spokenResult(correct: Bool, pickers: [String]) -> Text {
        let parts = [
            correct
                ? String(
                    localized: "Correct answer",
                    comment: "VoiceOver: read after the answer option of the quiz that is correct."
                )
                : nil,
            pickers.isEmpty
                ? nil
                : String(
                    localized: "Picked by \(quizNameList(pickers))",
                    comment: "VoiceOver: the people who chose this answer in the quiz. %@ stands for their names, e.g. \"Alice and Bob\"."
                ),
        ]
        return Text(verbatim: parts.compactMap { $0 }.joined(separator: ", "))
    }

    private func letterBox(index: Int, tone: Tone, side: CGFloat) -> some View {
        Group {
            if tone == .correct {
                Image(systemName: "checkmark").font(.system(size: side * 24 / 54, weight: .black))
            } else {
                Text(Self.letter(index)).font(.system(size: side * 26 / 54, weight: .heavy))
            }
        }
        .foregroundStyle(tone == .correct ? .white : .white.opacity(0.85))
        .frame(width: side, height: side)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(tone == .correct ? QuizPalette.correct : .white.opacity(0.12))
        )
    }

    /// The pickers' avatars; a negative `spacing` overlaps them.
    private func pickerStack(_ names: [String], spacing: CGFloat, side: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(names.prefix(Self.maxPickers), id: \.self) { name in
                QuizAvatar(name: name, size: side)
                    .overlay(Circle().strokeBorder(.black.opacity(0.55), lineWidth: 3))
            }
            if names.count > Self.maxPickers {
                Text("+\(names.count - Self.maxPickers)")
                    .font(.system(size: side * 18 / 46, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: side, height: side)
                    .background(Circle().fill(Color(white: 0.3)))
            }
        }
    }

    private static func letter(_ index: Int) -> String {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        return letters.indices.contains(index) ? String(letters[index]) : "\(index + 1)"
    }
}

/// How the options grid fits 2 to 12 options on the screen: its columns, and
/// how large the tiles and labels are.
struct QuizOptionsLayout {
    /// More options than this get smaller labels; at the reveal, one line each.
    static let maxRoomyOptions = 4
    /// While answering, more options than this take a third row.
    static let maxTwoRowOptions = 8
    /// At the reveal, more rows than this leave a full-size answer above them too little room.
    static let maxRevealRows = 4

    let columns: Int
    let labelSize: CGFloat
    /// The most lines a label takes before it is cut short.
    let labelLines: Int
    /// How far a label may shrink to fit before it is cut short.
    let labelMinimumScale: CGFloat
    let verticalPadding: CGFloat
    let minHeight: CGFloat
    let spacing: CGFloat
    let letterSide: CGFloat
    let pickerSide: CGFloat
    /// Whether the reveal shows its answer smaller, to leave the options room.
    let compactsHero: Bool

    init(count: Int, revealed: Bool) {
        let roomy = count <= Self.maxRoomyOptions
        let density: Density
        if revealed {
            columns = 2
            density = roomy ? .compact : .dense
            labelLines = roomy ? 2 : 1
            compactsHero = (count + 1) / 2 > Self.maxRevealRows
        } else {
            // Two rows so the hero above keeps its room; three once two would squeeze the labels.
            let rows = count > Self.maxTwoRowOptions ? 3 : 2
            columns = max(2, (count + rows - 1) / rows)
            density = roomy ? .roomy : rows == 2 ? .compact : .dense
            labelLines = 2
            compactsHero = false
        }
        // One-line labels are cut short at full size: shrunk ones look uneven side by side.
        labelMinimumScale = labelLines == 1 ? 1 : 0.7
        switch density {
        case .roomy: (labelSize, verticalPadding, minHeight, spacing) = (36, 20, 100, 20)
        case .compact: (labelSize, verticalPadding, minHeight, spacing) = (30, 14, 84, 20)
        case .dense: (labelSize, verticalPadding, minHeight, spacing) = (26, 8, 56, 10)
        }
        (letterSide, pickerSide) = density == .dense ? (40, 40) : (54, 46)
    }

    private enum Density { case roomy, compact, dense }
}

/// The title with its hidden letters as blanks; letters pop in as hints uncover them.
struct QuizTitleMask: View {
    let mask: [String?]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let cell = cellSize
        QuizFlowLayout(spacing: cell.width * 0.9, lineSpacing: cell.height * 0.3) {
            ForEach(Array(words.enumerated()), id: \.offset) { _, word in
                HStack(spacing: cell.width * 0.12) {
                    ForEach(word, id: \.index) { letter in
                        cellView(letter.character, size: cell)
                    }
                }
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.45), value: mask)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text(
                "Title",
                comment: "VoiceOver: the title of the song that people have to guess in the quiz."
            )
        )
        .accessibilityValue(Text(verbatim: spokenMask))
    }

    // MARK: - Private

    private struct Letter {
        let index: Int
        let character: String?
    }

    /// The mask split into words, so a title only wraps between words.
    private var words: [[Letter]] {
        var words: [[Letter]] = []
        var current: [Letter] = []
        for (index, character) in mask.enumerated() {
            if character == " " {
                if !current.isEmpty { words.append(current) }
                current = []
            } else {
                current.append(Letter(index: index, character: character))
            }
        }
        if !current.isEmpty { words.append(current) }
        return words
    }

    /// The title as VoiceOver reads it: the shown letters, "blank" for a hidden one.
    private var spokenMask: String {
        let blank = String(localized: "blank", comment: "VoiceOver: a hidden letter of a title")
        return words.map { word in
            word.map { $0.character ?? blank }.joined(separator: " ")
        }
        .joined(separator: ", ")
    }

    /// Smaller cells for longer titles, so the server's longest still fits.
    private var cellSize: CGSize {
        switch mask.count {
        case ...18: CGSize(width: 64, height: 92)
        case ...32: CGSize(width: 52, height: 76)
        default: CGSize(width: 40, height: 60)
        }
    }

    private func cellView(_ character: String?, size: CGSize) -> some View {
        ZStack(alignment: .bottom) {
            if let character {
                Text(character)
                    .font(.system(size: size.height * 0.62, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, size.height * 0.1)
                    .transition(.scale(scale: 1.6).combined(with: .opacity))
            }
            Capsule()
                .fill(character == nil ? .white.opacity(0.35) : QuizPalette.accent)
                .frame(height: 5)
        }
        .frame(width: size.width, height: size.height)
    }
}

/// Hint progress for a title reveal: a bar and how strict the spelling is.
struct QuizHintStatus: View {
    let revealed: Int
    let total: Int
    let allowedTypos: Int?

    var body: some View {
        VStack(spacing: 14) {
            ProgressView(value: Double(revealed), total: Double(max(total, 1)))
                .tint(QuizPalette.accent)
                .frame(width: 760)
                .accessibilityHidden(true)
            HStack(spacing: 12) {
                Text(
                    "\(revealed) of \(total) hints revealed",
                    comment: "%1$lld is how many hints (letters of the song title) are shown so far. %#@hints@ stands for the total with its noun, e.g. \"5 hints\", and must be kept as it is."
                )
                Text("·")
                    .accessibilityHidden(true)
                typoText
            }
            .font(.system(size: 26, weight: .medium))
            .foregroundStyle(.white.opacity(0.65))
        }
        .accessibilityElement(children: .combine)
    }

    private var typoText: Text {
        switch allowedTypos ?? 0 {
        case 0: Text("Exact spelling required")
        case let count:
            Text(
                "Up to \(count) typos allowed",
                comment: "How exactly the song title must be typed in the quiz. %lld is the number of typing mistakes that are still accepted."
            )
        }
    }
}

/// The shared timeline, oldest left; at the reveal the new entry stands out.
/// A timeline too long for the strip shows the part around the new entry, or
/// its oldest part while answering, with faded edges where it is cut off.
struct QuizTimelineStrip: View {
    let entries: [QuizTimelineEntry]
    var highlightedId: String?

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                Text(
                    "Older",
                    comment: "Above the timeline in the quiz, before an arrow to the right: older songs."
                )
                Image(systemName: "arrow.right")
                Text(
                    "Newer",
                    comment: "Above the timeline in the quiz, after an arrow to the right: newer songs."
                )
            }
            .quizCaption(size: 18)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                Text(
                    "Timeline, from older to newer",
                    comment: "VoiceOver: heading of the timeline in the quiz, which shows songs in the order of their release years."
                )
            )
            GeometryReader { geometry in
                let layout = QuizTimelineLayout(
                    count: entries.count, width: geometry.size.width,
                    highlightedIndex: entries.firstIndex { $0.entryId == highlightedId }
                )
                HStack(spacing: QuizTimelineLayout.spacing) {
                    ForEach(entries) { entry in
                        card(
                            entry, width: layout.cardWidth,
                            highlighted: entry.entryId == highlightedId
                        )
                    }
                }
                .fixedSize()
                .offset(x: layout.offset)
                .frame(width: geometry.size.width, alignment: .leading)
                .mask { fadeMask(leading: layout.cutsLeading, trailing: layout.cutsTrailing) }
            }
            .frame(height: 150)
        }
    }

    // MARK: - Private

    /// Below this card width the card drops to a smaller year and a one-line title.
    private static let compactWidth: CGFloat = 140

    private func card(_ entry: QuizTimelineEntry, width: CGFloat, highlighted: Bool) -> some View {
        let compact = width < Self.compactWidth
        return HStack(spacing: 12) {
            if width >= 210 {
                QuizArtwork(path: entry.imageUrl, side: 64, cornerRadius: 12)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.releaseYear.map { String($0) } ?? "—")
                    .font(.system(size: compact ? 26 : 34, weight: .heavy).monospacedDigit())
                    .foregroundStyle(highlighted ? QuizPalette.accent : .white)
                Text(entry.title ?? "")
                    .font(.system(size: compact ? 18 : 20, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(compact ? 1 : 2)
                Text(entry.artist ?? "")
                    .font(.system(size: 17))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(compact ? 10 : 14)
        .frame(width: width, height: 136, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(highlighted ? QuizPalette.accent.opacity(0.2) : QuizPalette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(highlighted ? QuizPalette.accent : .clear, lineWidth: 3)
        )
        .shadow(color: highlighted ? QuizPalette.accent.opacity(0.5) : .clear, radius: 18)
        .accessibilityElement(children: .combine)
        .accessibilityValue(
            highlighted
                ? Text(
                    "This round's song",
                    comment: "VoiceOver: read after the song on the timeline that this round of the quiz was about."
                )
                : Text(verbatim: "")
        )
    }

    /// Opaque over the strip, fading out at a cut edge; reaches past the top, the
    /// bottom and an edge that is not cut, so the highlighted card's glow is not
    /// clipped.
    private func fadeMask(leading: Bool, trailing: Bool) -> some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: leading ? 80 : 0)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: trailing ? 80 : 0)
        }
        .padding(.vertical, -40)
        .padding(.leading, leading ? 0 : -30)
        .padding(.trailing, trailing ? 0 : -30)
    }
}

/// Where the timeline strip puts its cards: all of them, centred, when they fit
/// at `minCardWidth`; otherwise a row that runs past the strip, shifted so the
/// highlighted card sits as close to the middle as the row's ends allow.
struct QuizTimelineLayout {
    static let spacing: CGFloat = 12
    static let minCardWidth: CGFloat = 96
    static let maxCardWidth: CGFloat = 250

    let cardWidth: CGFloat
    /// Horizontal position of the row's first card within the strip.
    let offset: CGFloat
    /// Whether older entries are cut off on the left.
    let cutsLeading: Bool
    /// Whether newer entries are cut off on the right.
    let cutsTrailing: Bool

    init(count: Int, width: CGFloat, highlightedIndex: Int?) {
        let slots = CGFloat(max(count, 1))
        let fitted = (width - Self.spacing * (slots - 1)) / slots
        let card = min(Self.maxCardWidth, max(Self.minCardWidth, fitted))
        let rowWidth = card * slots + Self.spacing * (slots - 1)
        cardWidth = card
        guard rowWidth > width else {
            offset = (width - rowWidth) / 2
            cutsLeading = false
            cutsTrailing = false
            return
        }
        let centred = highlightedIndex.map {
            width / 2 - (CGFloat($0) * (card + Self.spacing) + card / 2)
        }
        let shift = min(0, max(width - rowWidth, centred ?? 0))
        offset = shift
        cutsLeading = shift < 0
        cutsTrailing = shift + rowWidth > width
    }
}

/// Lays its children out in rows, wrapping to the next row when one is full;
/// every row is centred.
struct QuizFlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height =
            rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.midX - row.width / 2
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    // MARK: - Private

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if needed > width, !row.indices.isEmpty {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}
