#if os(iOS)
import SwiftUI
import AxrTubeCore

/// Фраза, в которой звучащее слово лежит на яркой плашке, сказанное светлое, а будущее приглушено.
/// Начертание не меняется, поэтому строки не прыгают от слова к слову.
struct SpokenLineText: View, Equatable {
    let line: SpokenLine
    let isPast: Bool
    /// Звучащее слово; `nil` у всех фраз, кроме текущей.
    let word: Int?

    var body: some View {
        text
            .font(.system(.title3, design: .rounded, weight: .semibold))
            .lineSpacing(5)
            .multilineTextAlignment(.leading)
            .textRenderer(SpokenWordRenderer(plate: YTColor.accent))
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
    }

    private var text: Text {
        guard let word else {
            return Text(line.words.map(\.text).joined(separator: " "))
                .foregroundColor(isPast ? YTColor.secondaryText.opacity(0.55) : YTColor.secondaryText)
        }
        let said = line.words[..<word].map { $0.text + " " }.joined()
        let coming = line.words[(word + 1)...].map { " " + $0.text }.joined()
        let current = Text(line.words[word].text).foregroundColor(YTColor.chipSelectedText).customAttribute(SpokenNow())
        return Text("\(Text(said).foregroundColor(YTColor.primaryText))\(current)\(Text(coming).foregroundColor(YTColor.secondaryText))")
    }
}

/// Метка звучащего слова.
struct SpokenNow: TextAttribute {}

struct SpokenWordRenderer: TextRenderer {
    let plate: Color
    var displayPadding: EdgeInsets { EdgeInsets(top: 3, leading: 5, bottom: 3, trailing: 5) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line where run[SpokenNow.self] != nil {
                let bounds = run.typographicBounds.rect.insetBy(dx: -2.5, dy: -1)
                context.fill(Path(roundedRect: bounds, cornerRadius: 6, style: .continuous), with: .color(plate))
            }
            context.draw(line)
        }
    }
}
#endif
