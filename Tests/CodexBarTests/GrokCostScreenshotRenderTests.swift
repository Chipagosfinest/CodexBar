import AppKit
import SwiftUI
import XCTest
@testable import CodexBar
@testable import CodexBarCore

/// Offline proof using the production scanner and views, skipped unless an output directory is supplied.
@MainActor
final class GrokCostScreenshotRenderTests: XCTestCase {
    func test_recordedSpendLabelsStayVisibleWithPartialUsage() throws {
        let hint = UsageFormatter.costEstimateHint(provider: .grok)
        XCTAssertEqual(hint, "Grok CLI recorded spend · not a bill")
        XCTAssertEqual(UsageMenuCardView.Model.tokenUsageHint(provider: .grok), hint)
        let chartHint = try XCTUnwrap(CostHistoryChartMenuView.costDisclaimer(provider: .grok, incompleteCount: 1))
        XCTAssertTrue(chartHint.hasPrefix(hint))
        XCTAssertTrue(try chartHint.contains(XCTUnwrap(UsageFormatter.incompleteUsageNote(1))))
        XCTAssertTrue(GrokProviderDescriptor.descriptor.cli.supportsCostCommand)
    }

    func test_mixedCoverageChartAmountsAreLowerBounds() {
        let mixed = Self.entry(priced: 1, unpriced: 1)
        let complete = Self.entry(priced: 2, unpriced: 0)
        let mixedLabels = CostHistoryChartMenuView._costLabelsForTesting(
            provider: .grok, daily: [mixed], totalCostUSD: 1, selectedDateKey: mixed.date)
        XCTAssertTrue(mixedLabels.selectedDay.contains("≥ $1.00"))
        XCTAssertTrue(mixedLabels.window.contains("≥ $1.00"))

        let completeLabels = CostHistoryChartMenuView._costLabelsForTesting(
            provider: .grok, daily: [complete], totalCostUSD: 1, selectedDateKey: complete.date)
        XCTAssertFalse(completeLabels.selectedDay.contains("≥"))
        XCTAssertFalse(completeLabels.window.contains("≥"))
        let unpricedDay = Self.entry(priced: 0, unpriced: 1, cost: nil, date: "2026-11-30")
        let windowLabels = CostHistoryChartMenuView._costLabelsForTesting(
            provider: .grok, daily: [unpricedDay, complete], totalCostUSD: 1, selectedDateKey: complete.date)
        XCTAssertFalse(windowLabels.selectedDay.contains("≥"))
        XCTAssertTrue(windowLabels.window.contains("≥ $1.00"))
        XCTAssertNotEqual(
            CostHistoryChartMenuView.renderFingerprint(from: Self.snapshot([mixed]), provider: .grok),
            CostHistoryChartMenuView.renderFingerprint(from: Self.snapshot([complete]), provider: .grok))
    }

    func test_renderSyntheticRecordedSpend() throws {
        guard let path = ProcessInfo.processInfo.environment["CODEXBAR_GROK_COST_PROOF_DIR"] else {
            throw XCTSkip("Set CODEXBAR_GROK_COST_PROOF_DIR for synthetic Grok recorded-spend proof")
        }
        let output = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let now = Calendar.current.startOfDay(for: Date()).addingTimeInterval(12 * 3600)
        try CodexBarLocalizationOverride.$appLanguage.withValue("en") {
            for stage in ["before", "after", "mixed"] {
                let home = output.appendingPathComponent("\(stage)-grok-home", isDirectory: true)
                let priced = stage != "before"
                try Self.writeUsage(home: home, priced: priced, mixed: stage == "mixed", now: now)
                let summary = GrokLocalSessionScanner.summarize(env: ["GROK_HOME": home.path], now: now)
                let snapshot = try XCTUnwrap(summary.toCostUsageTokenSnapshot(historyDays: 30))
                XCTAssertEqual(snapshot.last30DaysCostUSD, priced ? 1 : nil)
                let card = try Self.model(snapshot, now: now)
                let cost = try XCTUnwrap(card.tokenUsage)
                XCTAssertTrue(try XCTUnwrap(cost.hintLine).contains("not a bill"))
                if priced {
                    XCTAssertTrue(cost.sessionLine.contains("$1.00"))
                    XCTAssertTrue(try XCTUnwrap(cost.meteredLine).hasPrefix("Grok CLI Recorded spend:"))
                    XCTAssertFalse(try XCTUnwrap(cost.meteredLine).contains("Cursor"))
                }
                if stage == "mixed" {
                    let day = try XCTUnwrap(snapshot.daily.first)
                    XCTAssertEqual(day.pricedRequestCount, 1)
                    XCTAssertEqual(day.unpricedRequestCount, 1)
                    let labels = CostHistoryChartMenuView._costLabelsForTesting(
                        provider: .grok, daily: snapshot.daily, totalCostUSD: 1, selectedDateKey: day.date)
                    XCTAssertTrue(labels.selectedDay.contains("≥ $1.00"))
                    XCTAssertTrue(labels.window.contains("≥ $1.00"))
                    let chart = AnyView(CostHistoryChartMenuView(
                        provider: .grok,
                        daily: snapshot.daily,
                        totalCostUSD: snapshot.last30DaysCostUSD,
                        historyCoverageIsEstablished: snapshot.historyCoverageIsEstablished,
                        hidePersonalInfo: true,
                        width: 420)
                        .frame(width: 420))
                    try Self.writePNG(chart, to: output.appendingPathComponent("mixed-chart.png"))
                }
                let menu = AnyView(UsageMenuCardView(model: card, width: 380)
                    .padding(12))
                try Self.writePNG(menu, to: output.appendingPathComponent("\(stage)-menu.png"))

                let dashboard = SpendDashboardModel.build(
                    inputs: [.init(provider: .grok, displayName: "Grok", snapshot: snapshot)],
                    requestedDays: 30,
                    now: now,
                    calendar: .current)
                let group = try XCTUnwrap(dashboard.groups.first)
                XCTAssertEqual(group.totalCost, priced ? 1 : nil)
                let spend = AnyView(SpendDashboardCurrencySection(
                    group: group, requestedDays: 30, hidePersonalInfo: true)
                    .padding(24)
                    .frame(width: 820))
                try Self.writePNG(spend, to: output.appendingPathComponent("\(stage)-spend.png"))
            }
        }
    }

    private static func writeUsage(home: URL, priced: Bool, mixed: Bool, now: Date) throws {
        let session = home.appendingPathComponent("sessions/%2Fsynthetic/session", isDirectory: true)
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        var turn: [String: Any] = [
            "endedAt": ISO8601DateFormatter().string(from: now.addingTimeInterval(-60)),
            "totalTokens": 10000,
            "primaryModelId": "fixture-model",
        ]
        if priced { turn["costUsdTicks"] = 10_000_000_000 }
        var turns = [turn]
        if mixed {
            var unpriced = turn
            unpriced.removeValue(forKey: "costUsdTicks")
            turns.append(unpriced)
        }
        let usage = session.appendingPathComponent("usage.json")
        try JSONSerialization.data(withJSONObject: ["turns": turns], options: [.prettyPrinted, .sortedKeys])
            .write(to: usage, options: .atomic)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: usage.path)
    }

    private static func writePNG(_ view: AnyView, to url: URL) throws {
        let hosting = NSHostingView(rootView: VStack(alignment: .leading, spacing: 8) {
            Text("Synthetic Grok CLI fixture · no account data")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            view
        }
        .padding(8)
        .environment(\.locale, Locale(identifier: "en_US_POSIX"))
        .environment(\.colorScheme, .light)
        .environment(\.displayScale, 2)
        .background(Color(nsColor: .windowBackgroundColor)))
        hosting.appearance = NSAppearance(named: .aqua)
        try XCTUnwrap(MenuLayoutScreenshotRenderTests.pngDataWithWindow(hosting: hosting))
            .write(to: url, options: .atomic)
    }

    private static func entry(
        priced: Int,
        unpriced: Int,
        cost: Double? = 1,
        date: String = "2026-12-01") -> CostUsageDailyReport.Entry
    {
        CostUsageDailyReport.Entry(
            date: date,
            inputTokens: nil,
            outputTokens: nil,
            totalTokens: 20000,
            requestCount: 2,
            costUSD: cost,
            modelsUsed: ["fixture-model"],
            modelBreakdowns: nil,
            unpricedRequestCount: unpriced,
            pricedRequestCount: priced)
    }

    private static func snapshot(_ daily: [CostUsageDailyReport.Entry]) -> CostUsageTokenSnapshot {
        CostUsageTokenSnapshot(
            sessionTokens: 20000,
            sessionCostUSD: 1,
            last30DaysTokens: 20000,
            last30DaysCostUSD: 1,
            costProvenance: .vendorMetered,
            daily: daily,
            updatedAt: Date(timeIntervalSince1970: 1_796_140_800))
    }

    private static func model(_ tokens: CostUsageTokenSnapshot, now: Date) throws -> UsageMenuCardView.Model {
        let usage = UsageSnapshot(primary: nil, secondary: nil, costUsage: tokens, updatedAt: now)
        return try UsageMenuCardView.Model.make(.init(
            provider: .grok,
            metadata: XCTUnwrap(ProviderDefaults.metadata[.grok]),
            snapshot: usage,
            credits: nil,
            creditsError: nil,
            dashboardError: nil,
            tokenSnapshot: tokens,
            tokenError: nil,
            account: AccountInfo(email: nil, plan: "Synthetic local logs"),
            isRefreshing: false,
            lastError: nil,
            usageBarsShowUsed: true,
            resetTimeDisplayStyle: .absolute,
            tokenCostUsageEnabled: true,
            costSummaryInlineEnabled: true,
            showOptionalCreditsAndExtraUsage: true,
            hidePersonalInfo: true,
            usesLiveSubtitle: false,
            now: now))
    }
}
