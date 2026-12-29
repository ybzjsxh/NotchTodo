import SwiftUI

/// Single-line title that scrolls right-to-left when it is wider than the available
/// space. Shared by the notch header strips and list rows so long titles stay readable
/// without wrapping or truncating.
struct MarqueeText: View {
    let text: String
    var font: Font? = nil
    var height: CGFloat = 15
    var speed: CGFloat = 24

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var settings = AppSettings.shared
    @State private var textWidth: CGFloat = 0
    @State private var startDate = Date()

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let overflow = max(0, textWidth - width)
            let moving = overflow > 0.5 && !reduceMotion && settings.animationsEnabled
            ZStack(alignment: .leading) {
                if moving {
                    TimelineView(PeriodicTimelineSchedule(from: .now, by: 1.0 / 30.0)) { context in
                        Text(text)
                            .font(font)
                            .lineLimit(1)
                            .fixedSize()
                            .offset(x: offset(at: context.date, overflow: overflow))
                    }
                } else {
                    Text(text)
                        .font(font)
                        .lineLimit(1)
                        .frame(width: width, alignment: .leading)
                }
            }
            .frame(width: width, height: geometry.size.height, alignment: .leading)
            .clipped()
        }
        .frame(height: height)
        .background(alignment: .leading) {
            Text(text)
                .font(font)
                .lineLimit(1)
                .fixedSize()
                .hidden()
                .accessibilityHidden(true)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width in
                    textWidth = width
                }
        }
        .onChange(of: text) { startDate = Date() }
    }

    private func offset(at date: Date, overflow: CGFloat) -> CGFloat {
        let pause = 1.2
        let travel = max(1.8, Double(overflow / speed))
        let cycle = pause + travel + pause
        let elapsed = date.timeIntervalSince(startDate)
        let phase = elapsed.truncatingRemainder(dividingBy: cycle)
        if phase < pause { return 0 }
        if phase < pause + travel {
            return -CGFloat((phase - pause) * Double(speed))
        }
        return -overflow
    }
}