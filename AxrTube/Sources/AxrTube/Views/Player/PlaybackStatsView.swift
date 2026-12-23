#if os(iOS)
import SwiftUI

/// Окно «Статистика», включается в настройках плеера.
struct PlaybackStatsView: View {
    let rows: [PlaybackStat]

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 5) {
            ForEach(rows) { row in
                GridRow {
                    Text(row.id).foregroundStyle(.white.opacity(0.6))
                    Text(row.value).foregroundStyle(.white).lineLimit(1).truncationMode(.middle)
                }
            }
        }
        .font(.caption.monospaced())
        .padding(12)
        .background(.black.opacity(0.72), in: .rect(cornerRadius: 10))
        .padding(.horizontal, 20)
        .padding(.top, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }
}
#endif
