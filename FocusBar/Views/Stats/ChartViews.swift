import SwiftUI
import Charts

struct FocusByHourChart: View {
    let data: [(hour: Int, count: Int)]
    @State private var selectedHour: Int?

    static func shortHourLabel(_ hour: Int) -> String {
        switch hour {
        case 0: return "12a"
        case 12: return "12p"
        case 1..<12: return "\(hour)a"
        default: return "\(hour - 12)p"
        }
    }

    static func fullHourLabel(_ hour: Int) -> String {
        switch hour {
        case 0: return "12 AM"
        case 12: return "12 PM"
        case 1..<12: return "\(hour) AM"
        default: return "\(hour - 12) PM"
        }
    }

    private var selectedDataPoint: (hour: Int, count: Int)? {
        guard let selectedHour else { return nil }
        return data.first(where: { $0.hour == selectedHour })
    }

    var body: some View {
        Chart {
            ForEach(data, id: \.hour) { item in
                BarMark(
                    x: .value("Hour", item.hour),
                    y: .value("Sessions", item.count),
                    width: .fixed(12)
                )
                .foregroundStyle(
                    selectedHour == nil || selectedHour == item.hour
                        ? AnyShapeStyle(FocusBarTheme.focusAccent.gradient)
                        : AnyShapeStyle(FocusBarTheme.focusAccent.opacity(0.35))
                )
                .cornerRadius(4)
            }

            if let match = selectedDataPoint {
                RuleMark(x: .value("Selected", match.hour))
                    .foregroundStyle(Color.primary.opacity(0.18))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .annotation(
                        position: .top,
                        spacing: 6,
                        overflowResolution: .init(x: .fit(to: .chart), y: .disabled)
                    ) {
                        Text("\(Self.fullHourLabel(match.hour)) · \(match.count) \(match.count == 1 ? "session" : "sessions")")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.regularMaterial, in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
                    }
            }
        }
        .chartXSelection(value: $selectedHour)
        .chartXScale(domain: -0.5...23.5)
        .chartXAxis {
            AxisMarks(values: [0, 6, 12, 18, 23]) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                    .foregroundStyle(Color.primary.opacity(0.08))
                AxisValueLabel {
                    if let hour = value.as(Int.self) {
                        Text(Self.shortHourLabel(hour))
                            .font(.caption2)
                            .monospacedDigit()
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) {
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                    .foregroundStyle(Color.primary.opacity(0.08))
                AxisValueLabel()
                    .font(.caption2)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Focus by hour chart with \(data.count) hours of data")
    }
}

struct TaskBreakdownChart: View {
    let data: [(title: String, minutes: Int)]

    var body: some View {
        Chart(data.prefix(8), id: \.title) { item in
            BarMark(
                x: .value("Minutes", item.minutes),
                y: .value("Task", item.title),
                height: .fixed(18)
            )
            .foregroundStyle(FocusBarTheme.longBreakAccent.gradient)
            .cornerRadius(4)
            .annotation(position: .trailing, spacing: 6) {
                Text("\(item.minutes)m")
                    .font(.caption2.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .chartXAxis {
            AxisMarks {
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                    .foregroundStyle(Color.primary.opacity(0.08))
                AxisValueLabel()
                    .font(.caption2)
            }
        }
        .chartYAxis {
            AxisMarks {
                AxisValueLabel()
                    .font(.caption)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Task breakdown chart showing \(min(data.count, 8)) tasks")
    }
}

struct FocusHeatmapChart: View {
    let weeks: [HeatmapWeekColumn]
    @State private var hoveredDay: HeatmapDayCell?

    private static let weekdayLabels: [Int: String] = [
        0: "Mon",
        2: "Wed",
        4: "Fri",
        6: "Sun"
    ]

    private var totalSessions: Int {
        weeks.reduce(0) { total, week in
            total + week.days.reduce(0) { $0 + ($1.isFuture ? 0 : $1.count) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Color.clear
                    .frame(width: 26, height: 14)

                HStack(spacing: 4) {
                    ForEach(weeks) { week in
                        let isLastColumn = week.id == weeks.count - 1
                        Color.clear
                            .frame(maxWidth: .infinity)
                            .frame(height: 14)
                            .overlay(alignment: isLastColumn ? .trailing : .leading) {
                                if let monthLabel = week.monthLabel {
                                    Text(monthLabel)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                            }
                    }
                }
            }

            HStack(alignment: .top, spacing: 6) {
                VStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { rowIdx in
                        Text(Self.weekdayLabels[rowIdx] ?? "")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, alignment: .leading)
                            .frame(maxHeight: .infinity)
                    }
                }

                HStack(spacing: 4) {
                    ForEach(weeks) { week in
                        VStack(spacing: 4) {
                            ForEach(week.days) { day in
                                heatmapCell(for: day)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }

            HStack(spacing: 8) {
                if let hoveredDay {
                    let unit = hoveredDay.count == 1 ? "session" : "sessions"
                    Text("\(hoveredDay.date.formatted(date: .abbreviated, time: .omitted)) · \(hoveredDay.count) \(unit)")
                        .font(.caption2.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                } else {
                    Text("\(totalSessions) focus \(totalSessions == 1 ? "session" : "sessions") in the last \(weeks.count) weeks")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                HStack(spacing: 4) {
                    Text("Less")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    ForEach([0, 1, 3, 5], id: \.self) { sampleCount in
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(cellColor(for: sampleCount, isFuture: false))
                            .frame(width: 10, height: 10)
                    }

                    Text("More")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 2)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Activity heatmap showing \(totalSessions) focus sessions over the last \(weeks.count) weeks")
    }

    @ViewBuilder
    private func heatmapCell(for day: HeatmapDayCell) -> some View {
        let isHovered = !day.isFuture && hoveredDay?.id == day.id
        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
            .fill(cellColor(for: day.count, isFuture: day.isFuture))
            .aspectRatio(1, contentMode: .fit)
            .overlay(
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .strokeBorder(Color.primary.opacity(isHovered ? 0.45 : 0), lineWidth: 1)
            )
            .onHover { hovering in
                guard !day.isFuture else { return }
                if hovering {
                    hoveredDay = day
                } else if hoveredDay?.id == day.id {
                    hoveredDay = nil
                }
            }
            .help(
                day.isFuture
                    ? ""
                    : "\(day.date.formatted(date: .abbreviated, time: .omitted)): \(day.count) \(day.count == 1 ? "session" : "sessions")"
            )
    }

    private func cellColor(for count: Int, isFuture: Bool) -> Color {
        if isFuture {
            return Color.primary.opacity(0.025)
        }
        switch count {
        case 0: return Color.primary.opacity(0.07)
        case 1...2: return FocusBarTheme.focusAccent.opacity(0.38)
        case 3...4: return FocusBarTheme.focusAccent.opacity(0.68)
        default: return FocusBarTheme.focusAccent
        }
    }
}
