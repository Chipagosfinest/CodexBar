import CodexBarCore
import Foundation
import Testing
@testable import CodexBar

@MainActor
struct SpendDashboardSummaryTests {
    @Test
    func `mixed metered sources keep Cursor dollars out of the recorded spend label`() throws {
        let group = try Self.group(inputs: [
            Self.input(provider: .grok, cost: 3, meteredCost: 3),
            Self.input(provider: .cursor, cost: 10, meteredCost: 8),
        ])

        #expect(group.meteredCost == 11)
        #expect(group.meteredProviders == [.grok, .cursor])
        #expect(Self.summary(group).meteredSpendTitle == "Metered + recorded")
        #expect(UsageFormatter.costEstimateHint(provider: .grok).contains("not a bill"))
    }

    @Test
    func `Grok alone keeps the recorded spend label`() throws {
        let group = try Self.group(inputs: [Self.input(provider: .grok, cost: 3, meteredCost: 3)])

        #expect(group.meteredCost == 3)
        #expect(group.meteredProviders == [.grok])
        #expect(Self.summary(group).meteredSpendTitle == "Recorded spend")
    }

    @Test
    func `nonmetered estimates do not change a Grok only recorded subtotal label`() throws {
        let group = try Self.group(inputs: [
            Self.input(provider: .grok, cost: 3, meteredCost: 3),
            Self.input(provider: .claude, cost: 5, meteredCost: nil),
        ])

        #expect(group.totalCost == 8)
        #expect(group.meteredCost == 3)
        #expect(group.meteredProviders == [.grok])
        #expect(Self.summary(group).meteredSpendTitle == "Recorded spend")
    }

    @Test
    func `Cursor alone keeps the plan metered label`() throws {
        let group = try Self.group(inputs: [Self.input(provider: .cursor, cost: 10, meteredCost: 8)])

        #expect(group.meteredCost == 8)
        #expect(group.meteredProviders == [.cursor])
        #expect(Self.summary(group).meteredSpendTitle == "Plan metered")
    }

    @Test
    func `metered label follows only sources included in the requested snapshot window`() throws {
        let group = try Self.group(inputs: [
            Self.input(provider: .grok, cost: 3, meteredCost: 3, historyDays: 7),
            Self.input(provider: .cursor, cost: 10, meteredCost: 8, historyDays: 30),
        ], requestedDays: 7)

        #expect(group.providers.count == 2)
        #expect(group.meteredCost == 3)
        #expect(group.meteredProviders == [.grok])
        #expect(Self.summary(group).meteredSpendTitle == "Recorded spend")
    }

    @Test
    func `Grok dollars outside the metered window do not relabel Cursor metered spend`() throws {
        let group = try Self.group(inputs: [
            Self.input(provider: .grok, cost: 3, meteredCost: 3, historyDays: 30),
            Self.input(provider: .cursor, cost: 10, meteredCost: 8, historyDays: 7),
        ], requestedDays: 7)

        #expect(group.totalCost == 13)
        #expect(group.meteredCost == 8)
        #expect(group.meteredProviders == [.cursor])
        #expect(Self.summary(group).meteredSpendTitle == "Plan metered")
    }

    @Test
    func `selected day excludes snapshot metered amounts and their sources`() throws {
        let group = try Self.group(inputs: [
            Self.input(provider: .grok, cost: 3, meteredCost: 3),
            Self.input(provider: .cursor, cost: 10, meteredCost: 8),
        ], selectedDay: Self.now)

        #expect(group.totalCost == 13)
        #expect(group.meteredCost == nil)
        #expect(group.meteredProviders.isEmpty)
    }

    private static func summary(_ group: SpendDashboardModel.CurrencyGroup) -> SpendDashboardSummary {
        SpendDashboardSummary(group: group, onClearSelectedDay: nil)
    }

    private static func group(
        inputs: [SpendDashboardModel.ProviderInput],
        requestedDays: Int = 30,
        selectedDay: Date? = nil) throws -> SpendDashboardModel.CurrencyGroup
    {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return try #require(SpendDashboardModel.build(
            inputs: inputs,
            requestedDays: requestedDays,
            now: self.now,
            calendar: calendar,
            selectedDay: selectedDay).groups.first)
    }

    private static func input(
        provider: UsageProvider,
        cost: Double,
        meteredCost: Double?,
        historyDays: Int = 30) -> SpendDashboardModel.ProviderInput
    {
        SpendDashboardModel.ProviderInput(
            provider: provider,
            displayName: provider.rawValue,
            snapshot: CostUsageTokenSnapshot(
                sessionTokens: nil,
                sessionCostUSD: nil,
                last30DaysTokens: 10,
                last30DaysCostUSD: cost,
                historyDays: historyDays,
                meteredCostUSD: meteredCost,
                costProvenance: provider == .grok ? .vendorMetered : .mixed,
                daily: [.init(
                    date: "2026-07-16",
                    inputTokens: nil,
                    outputTokens: nil,
                    totalTokens: 10,
                    costUSD: cost,
                    modelsUsed: nil,
                    modelBreakdowns: nil)],
                updatedAt: self.now))
    }

    private static let now = Date(timeIntervalSince1970: 1_784_179_200)
}
