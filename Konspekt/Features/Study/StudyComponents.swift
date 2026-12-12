import SwiftUI

extension CardLevel {
    var color: Color {
        switch self {
        case .new: AppStyle.slate
        case .learning: AppStyle.amber
        case .young: AppStyle.blue
        case .mature: AppStyle.green
        }
    }
}

extension StudyGrade {
    var color: Color {
        switch self {
        case .again: AppStyle.solidCoral
        case .hard: AppStyle.solidAmber
        case .good: AppStyle.solidGreen
        case .easy: AppStyle.solidBlue
        }
    }
}

/// Полоса состава набора: новые, изучаемые, молодые и выученные карточки.
struct SegmentedProgressBar: View {
    let stats: DeckStats
    var height: CGFloat = 6

    private var segments: [(count: Int, color: Color)] {
        [
            (stats.newCount, CardLevel.new.color),
            (stats.learningCount, CardLevel.learning.color),
            (stats.youngCount, CardLevel.young.color),
            (stats.matureCount, CardLevel.mature.color)
        ]
    }

    var body: some View {
        GeometryReader { proxy in
            let visible = segments.filter { $0.count > 0 }
            let gap: CGFloat = visible.count > 1 ? 2 : 0
            let available = max(0, proxy.size.width - gap * CGFloat(max(0, visible.count - 1)))
            HStack(spacing: gap) {
                ForEach(visible.indices, id: \.self) { index in
                    Capsule()
                        .fill(visible[index].color)
                        .frame(width: available * CGFloat(visible[index].count) / CGFloat(max(1, stats.total)))
                }
            }
        }
        .frame(height: height)
        .background(Capsule().fill(AppStyle.pale))
        .accessibilityHidden(true)
    }
}

struct ProgressRing: View {
    let progress: Double
    var color: Color = AppStyle.blue
    var size: CGFloat = 54
    var lineWidth: CGFloat = 5
    var showsPercent = true

    var body: some View {
        ZStack {
            Circle().stroke(AppStyle.pale, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if showsPercent {
                Text(StudyFormat.percent(progress))
                    .font(.system(size: size * 0.22, weight: .bold))
                    .foregroundStyle(AppStyle.ink)
                    .monospacedDigit()
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("Освоено \(StudyFormat.percent(progress))")
    }
}

struct LevelBadge: View {
    let level: CardLevel

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(level.color).frame(width: 6, height: 6)
            Text(level.title).font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(level.color)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(level.color.opacity(0.11), in: Capsule())
    }
}

/// Три штриха — насколько далеко карточка продвинулась в изучении.
struct LevelTrack: View {
    let level: CardLevel

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(Double(index) < level.progressFraction * 3 ? level.color : AppStyle.border)
                    .frame(width: 14, height: 4)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Прогресс: \(level.title)")
    }
}

struct CountLegend: View {
    let count: Int
    let title: String
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text("\(count)").font(.system(size: 11, weight: .bold)).foregroundStyle(AppStyle.ink)
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(AppStyle.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .accessibilityElement(children: .combine)
    }
}

struct StudyStatTile: View {
    let value: String
    let title: String
    var color: Color = AppStyle.ink

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(color)
                .monospacedDigit()
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(AppStyle.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
