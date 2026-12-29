import CodexBarCore
import Foundation
import Testing
@testable import CodexBar

struct OverviewSpendChartTests {
    private static func row(
        _ provider: UsageProvider,
        cost: Double?,
        models: [(String, Double)] = []) -> SpendDashboardModel.DailyProviderRow
    {
        SpendDashboardModel.DailyProviderRow(
            modelCosts: models.map { .init(modelName: $0.0, cost: $0.1) },
            sourceID: provider.rawValue,
            provider: provider,
            displayName: provider.rawValue,
            totalTokens: nil,
            requestCount: nil,
            totalCost: cost)
    }

    @Test(arguments: [false, true])
    func `higher effort is darker within every provider`(dark: Bool) {
        for provider in UsageProvider.allCases {
            let lightness = [ModelEffortTier.high, .standard, .fast].map {
                OverviewSpendPalette.oklch(OverviewSpendPalette.color(provider: provider, tier: $0, dark: dark))
                    .lightness
            }
            #expect(lightness[0] < lightness[1] && lightness[1] < lightness[2], "\(provider)")
        }
    }

    @Test(arguments: ModelEffortTier.allCases)
    func `Claude is muted on dark but stays in its brand hue`(tier: ModelEffortTier) {
        let brand = OverviewSpendPalette.oklch(ProviderDescriptorRegistry.descriptor(for: .claude).branding.color)
        let dark = OverviewSpendPalette.oklch(OverviewSpendPalette.color(provider: .claude, tier: tier, dark: true))
        let light = OverviewSpendPalette.oklch(OverviewSpendPalette.color(provider: .claude, tier: tier, dark: false))
        #expect(dark.chroma <= 0.095)
        #expect(dark.chroma > 0.05)
        #expect(abs(dark.hue - brand.hue) <= 10)
        #expect(light.chroma > dark.chroma)
    }

    @Test(arguments: [false, true])
    func `no provider renders as saturated orange`(dark: Bool) {
        for provider in UsageProvider.allCases {
            for tier in ModelEffortTier.allCases {
                let color = OverviewSpendPalette.oklch(OverviewSpendPalette.color(
                    provider: provider,
                    tier: tier,
                    dark: dark))
                let isOrangeHue = (40.0...75.0).contains(color.hue)
                #expect(!(isOrangeHue && color.chroma > 0.11), "\(provider) \(tier)")
            }
        }
    }

    @Test
    func `common providers get separate hues anchored to their brand`() {
        // A mono brand has no meaningful hue to compare.
        let hues = OverviewSpendPalette.anchoredProviders
            .map { OverviewSpendPalette.anchor(for: $0) }
            .filter { $0.chroma > 0.05 }
            .map(\.hue)
        let sorted = hues.sorted()
        for (lhs, rhs) in zip(sorted, sorted.dropFirst()) {
            #expect(rhs - lhs >= 5, "\(lhs) \(rhs)")
        }
        let claude = OverviewSpendPalette.oklch(ProviderDescriptorRegistry.descriptor(for: .claude).branding.color)
        #expect(abs(OverviewSpendPalette.anchor(for: .claude).hue - claude.hue) <= 10)
        let codex = OverviewSpendPalette.oklch(ProviderDescriptorRegistry.descriptor(for: .codex).branding.color)
        #expect(abs(OverviewSpendPalette.anchor(for: .codex).hue - codex.hue) <= 10)
    }

    @Test
    func `color follows the provider and never its rank`() {
        let first = OverviewDailySpend.legend(rows: [
            Self.row(.claude, cost: 10),
            Self.row(.codex, cost: 5),
        ])
        let second = OverviewDailySpend.legend(rows: [Self.row(.codex, cost: 5)])
        #expect(first.map(\.provider) == [.claude, .codex])
        #expect(second.map(\.provider) == [.codex])
        #expect(
            OverviewSpendPalette.color(provider: .codex, tier: .high, dark: true)
                == OverviewSpendPalette.color(provider: .codex, tier: .high, dark: true))
    }

    @Test
    func `segments stack by provider then effort and sum to the day`() {
        let legend = [
            OverviewDailySpend.LegendEntry(provider: .claude, name: "Claude", share: 0.7),
            OverviewDailySpend.LegendEntry(provider: .codex, name: "Codex", share: 0.3),
        ]
        let segments = OverviewDailySpend.segments(
            rows: [
                Self.row(.codex, cost: 3, models: [("gpt-5-codex-mini", 1), ("gpt-5.1-codex-max", 2)]),
                Self.row(.claude, cost: 7, models: [
                    ("claude-haiku-4-5", 1),
                    ("claude-opus-4-5", 4),
                    ("claude-sonnet-4-5", 2),
                ]),
            ],
            legend: legend)
        #expect(segments.map(\.provider) == [.claude, .claude, .claude, .codex, .codex])
        #expect(segments.map(\.tier) == [.high, .standard, .fast, .high, .fast])
        #expect(segments.map(\.cost).reduce(0, +) == 10)
    }

    @Test
    func `cost without model detail stays visible at the standard tier`() {
        let legend = [OverviewDailySpend.LegendEntry(provider: .cursor, name: "Cursor", share: 1)]
        let noDetail = OverviewDailySpend.segments(rows: [Self.row(.cursor, cost: 5)], legend: legend)
        #expect(noDetail == [.init(provider: .cursor, tier: .standard, cost: 5)])

        let partial = OverviewDailySpend.segments(
            rows: [Self.row(.cursor, cost: 5, models: [("cursor-small", 2)])],
            legend: legend)
        #expect(partial == [
            .init(provider: .cursor, tier: .standard, cost: 3),
            .init(provider: .cursor, tier: .fast, cost: 2),
        ])
    }

    @Test
    func `model costs above the provider total never overdraw the day`() {
        let legend = [OverviewDailySpend.LegendEntry(provider: .codex, name: "Codex", share: 1)]
        let segments = OverviewDailySpend.segments(
            rows: [Self.row(.codex, cost: 2, models: [("gpt-5.1-codex-max", 3), ("gpt-5-codex-mini", 1)])],
            legend: legend)
        #expect(abs(segments.map(\.cost).reduce(0, +) - 2) < 0.000_001)
    }

    @Test
    func `a thin tier folds into the largest tier and readable shades stay`() {
        let segments: [OverviewDailySpend.Segment] = [
            .init(provider: .claude, tier: .high, cost: 50),
            .init(provider: .claude, tier: .standard, cost: 29),
            .init(provider: .claude, tier: .fast, cost: 1),
            .init(provider: .kimi, tier: .high, cost: 1),
            .init(provider: .kimi, tier: .fast, cost: 1),
            .init(provider: nil, tier: .standard, cost: 18),
        ]
        let merged = OverviewDailySpend.mergingThinTiers(segments, barHeight: 50, minimumTierHeight: 2.5)
        #expect(merged == [
            .init(provider: .claude, tier: .high, cost: 51),
            .init(provider: .claude, tier: .standard, cost: 29),
            .init(provider: .kimi, tier: .standard, cost: 2),
            .init(provider: nil, tier: .standard, cost: 18),
        ])
    }

    @Test
    func `an unknown provider cost draws nothing`() {
        let legend = [OverviewDailySpend.LegendEntry(provider: .codex, name: "Codex", share: 1)]
        #expect(OverviewDailySpend.segments(rows: [Self.row(.codex, cost: nil)], legend: legend).isEmpty)
    }

    @Test
    func `eight providers all show and a ninth folds the tail into other`() {
        let providers: [UsageProvider] = [
            .claude, .codex, .cursor, .gemini, .copilot, .factory, .windsurf, .kimi, .grok,
        ]
        let rows = providers.enumerated().map { Self.row($0.element, cost: Double(20 - $0.offset)) }
        let eight = OverviewDailySpend.legend(rows: Array(rows.prefix(8)))
        #expect(eight.count == 8)
        #expect(eight.allSatisfy { $0.provider != nil })

        let nine = OverviewDailySpend.legend(rows: rows)
        #expect(nine.count == 8)
        #expect(nine.last?.provider == nil)
        #expect(abs(nine.map(\.share).reduce(0, +) - 1) < 0.000_001)

        let segments = OverviewDailySpend.segments(rows: rows, legend: nine)
        #expect(segments.last?.provider == nil)
        #expect(segments.map(\.cost).reduce(0, +) == rows.compactMap(\.totalCost).reduce(0, +))
    }

    @Test
    func `providers without spend stay out of the legend`() {
        let legend = OverviewDailySpend.legend(rows: [Self.row(.claude, cost: 4), Self.row(.copilot, cost: 0)])
        #expect(legend.map(\.provider) == [.claude])
    }

    @Test
    func `legend shares switch to the hovered day`() {
        let legend = [
            OverviewDailySpend.LegendEntry(provider: .claude, name: "Claude", share: 0.9),
            OverviewDailySpend.LegendEntry(provider: .codex, name: "Codex", share: 0.1),
        ]
        let daily = OverviewDailySpend(
            points: [MenuUsageBarPoint(id: "d", value: 4)],
            todayText: "Today",
            stacks: ["d": [
                .init(provider: .claude, tier: .high, cost: 1),
                .init(provider: .codex, tier: .high, cost: 3),
            ]],
            legend: legend)
        #expect(daily.share(of: legend[1], pointID: nil) == 0.1)
        #expect(daily.share(of: legend[1], pointID: "d") == 0.75)
        #expect(daily.share(of: legend[1], pointID: "missing") == 0)
    }

    @Test
    func `daily rows carry model costs through the dashboard build`() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let now = Date()
        let snapshot = CostUsageTokenSnapshot(
            sessionTokens: nil,
            sessionCostUSD: nil,
            last30DaysTokens: 30,
            last30DaysCostUSD: 3,
            daily: [CostUsageDailyReport.Entry(
                date: formatter.string(from: now),
                inputTokens: 15,
                outputTokens: 15,
                totalTokens: 30,
                costUSD: 3,
                modelsUsed: ["claude-opus-4-5", "claude-haiku-4-5"],
                modelBreakdowns: [
                    .init(modelName: "claude-opus-4-5", costUSD: 2, totalTokens: 20),
                    .init(modelName: "claude-haiku-4-5", costUSD: 1, totalTokens: 10),
                ])],
            updatedAt: now)
        let model = SpendDashboardModel.build(
            inputs: [.init(provider: .claude, displayName: "Claude", snapshot: snapshot)],
            requestedDays: 30,
            reportingPeriod: .rolling(days: 30),
            now: now,
            calendar: .current,
            preferredCurrencyCode: "USD")
        let rows = model.groups.first?.dailySummaries.flatMap(\.providers).flatMap(\.modelCosts) ?? []
        #expect(rows.map(\.modelName) == ["claude-opus-4-5", "claude-haiku-4-5"])
        #expect(rows.map(\.cost) == [2, 1])
    }
}
