import AppKit
import CodexBarCore
import SwiftUI

extension StatusItemController {
    /// One bar per day of the range, across providers. Single currency only: spend cannot be summed across them.
    func overviewDailySpend(model: SpendDashboardModel) -> OverviewDailySpend? {
        guard model.groups.count == 1, let group = model.groups.first, !group.dailySummaries.isEmpty else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = group.timeZone
        let summaries = Dictionary(
            group.dailySummaries.map { (calendar.startOfDay(for: $0.day), $0) },
            uniquingKeysWith: { first, _ in first })
        let last = max(
            calendar.startOfDay(for: group.chartDomain.upperBound),
            summaries.keys.max() ?? group.chartDomain.upperBound)
        guard let first = calendar.date(byAdding: .day, value: 1 - model.requestedDays, to: last) else { return nil }
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        formatter.timeZone = group.timeZone
        let inRange = summaries.filter { $0.key >= first && $0.key <= last }.values
        let legend = OverviewDailySpend.legend(rows: inRange.flatMap(\.providers))
        var points: [MenuUsageBarPoint] = []
        var stacks: [String: [OverviewDailySpend.Segment]] = [:]
        var day = first
        while day <= last {
            let cost = summaries[day]?.totalCost
            let valueText = cost.map { UsageFormatter.currencyString($0, currencyCode: group.currencyCode) }
            let summary = "\(formatter.string(from: day)): \(valueText ?? L("Unknown"))"
            let id = "\(day.timeIntervalSince1970)"
            let rows = summaries[day]?.providers ?? []
            stacks[id] = OverviewDailySpend.segments(rows: rows, legend: legend)
            let breakdown = rows.filter { ($0.totalCost ?? 0) > 0 }.compactMap { row in
                row.totalCost
                    .map { "\(row.displayName) \(UsageFormatter.currencyString($0, currencyCode: group.currencyCode))" }
            }
            points.append(MenuUsageBarPoint(
                id: id,
                value: cost,
                hoverSummary: summary,
                accessibilityValue: ([summary] + breakdown).joined(separator: ", ")))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        let today = summaries[calendar.startOfDay(for: Date())]?.totalCost
        let todayCost = today.map { UsageFormatter.currencyString($0, currencyCode: group.currencyCode) } ?? "—"
        return OverviewDailySpend(
            points: points,
            todayText: "\(L("Today")) \(todayCost)",
            stacks: stacks,
            legend: legend)
    }
}
