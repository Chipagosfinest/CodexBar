import CodexBarCore
import Foundation
import Testing
@testable import CodexBar

struct ShareStatsRecordedSpendTests {
    @Test
    func `Grok recorded dollars survive missing model detail once with partial disclosure`() throws {
        let dashboard = Self.dashboard(
            providers: [Self.provider(.grok, tokens: Self.grokTokens, cost: Self.recordedUSD, partial: true)],
            incompleteProviders: [.grok])
        let payload = try #require(ShareStatsBuilder.make(model: dashboard))
        let grok = try #require(payload.providers.first)
        let text = ShareStatsFormatting.text(payload)

        #expect(payload.providers.count == 1)
        #expect(payload.totalTokens == Self.grokTokens)
        #expect(grok.totalTokens == Self.grokTokens)
        #expect(grok.estimatedCost == Self.recordedUSD)
        #expect(payload.currencies.first?.estimatedCost == Self.recordedUSD)
        #expect(grok.models.isEmpty)
        #expect(text.contains("Grok CLI recorded spend (not a bill)"))
        #expect(text.contains("Partial recorded spend"))
        #expect(text.contains("Model detail unavailable"))
    }

    @Test
    func `token only Grok history does not claim recorded dollars`() throws {
        let payload = try #require(ShareStatsBuilder.make(model: Self.dashboard(
            providers: [Self.provider(.grok, tokens: Self.grokTokens, cost: nil)],
            incompleteProviders: [.grok])))
        let text = ShareStatsFormatting.text(payload)

        #expect(payload.providers.first?.estimatedCost == nil)
        #expect(payload.providers.first?.totalTokens == Self.grokTokens)
        #expect(!text.contains("Grok CLI recorded spend"))
        #expect(!text.contains("Partial recorded spend"))
        #expect(text.contains("no dollar data"))
    }

    @Test
    @MainActor
    func `proven pool keeps distinct source dollars once and maxes only its overlapping model tokens`() throws {
        // Hypothetical per-model Grok detail exercises the overlap contract. The current scanner
        // cannot attribute per-turn dollars to individual models and does not emit these rows.
        let dashboard = Self.dashboard(
            providers: [
                Self.provider(.cursor, tokens: 4_000_000, cost: 20),
                Self.provider(.grok, tokens: Self.grokTokens, cost: Self.recordedUSD),
                Self.provider(.claude, tokens: 2_000_000, cost: 3),
            ],
            models: [
                Self.model(.cursor, tokens: 4_000_000, cost: 20),
                Self.model(.grok, tokens: Self.grokTokens, cost: Self.recordedUSD),
                Self.model(.claude, tokens: 2_000_000, cost: 3),
            ])
        let snapshot = UsageSnapshot(
            primary: nil, secondary: nil, cursorHasUnifiedWeeklyPool: true, updatedAt: Self.date)
        let proof = ShareStatsPayloadFactory.sharedPoolGroupIDs(model: dashboard, cursorSnapshot: snapshot)
        let payload = try #require(ShareStatsBuilder.make(model: dashboard, sharedPoolGroupIDs: proof))
        let pool = try #require(payload.providers.first { $0.isSharedPool })
        let claude = try #require(payload.providers.first { $0.provider == .claude })

        #expect(proof.count == 2)
        #expect(payload.providers.count == 2)
        #expect(payload.providers.first?.isSharedPool == true)
        #expect(pool.totalTokens == Self.grokTokens)
        #expect(pool.estimatedCost == 20 + Self.recordedUSD)
        #expect(payload.totalTokens == Self.grokTokens + 2_000_000)
        #expect(payload.currencies.first?.estimatedCost == 23 + Self.recordedUSD)
        #expect(pool.models.count == 1)
        #expect(pool.models.first?.totalTokens == Self.grokTokens)
        #expect(pool.models.first?.estimatedCost == 20 + Self.recordedUSD)
        #expect(pool.models.first?.usedMaxNotSum == true)
        #expect(claude.models.first?.totalTokens == 2_000_000)
        #expect(claude.estimatedCost == 3)
        #expect(!claude.isSharedPool)
        #expect(ShareStatsFormatting.text(payload).contains("Grok CLI recorded spend (not a bill)"))
    }

    @Test
    @MainActor
    func `recorded Grok subtotal joins proven pool without inventing model allocation`() throws {
        let dashboard = Self.dashboard(
            providers: [
                Self.provider(.cursor, tokens: 4_000_000, cost: 20),
                Self.provider(.grok, tokens: Self.grokTokens, cost: Self.recordedUSD, partial: true),
            ],
            models: [Self.model(.cursor, tokens: 4_000_000, cost: 20)],
            incompleteProviders: [.grok])
        let snapshot = UsageSnapshot(
            primary: nil, secondary: nil, cursorHasUnifiedWeeklyPool: true, updatedAt: Self.date)
        let proof = ShareStatsPayloadFactory.sharedPoolGroupIDs(model: dashboard, cursorSnapshot: snapshot)
        let payload = try #require(ShareStatsBuilder.make(model: dashboard, sharedPoolGroupIDs: proof))
        let pool = try #require(payload.providers.first)
        let cursorModel = try #require(pool.models.first { $0.modelName == "GPT-4o" })
        let unattributed = try #require(pool.models.first { $0.hasUnattributedModels })
        let text = ShareStatsFormatting.text(payload)

        #expect(payload.providers.count == 1)
        #expect(pool.isSharedPool)
        #expect(pool.totalTokens == Self.grokTokens + 4_000_000)
        #expect(pool.estimatedCost == 20 + Self.recordedUSD)
        #expect(payload.currencies.first?.estimatedCost == 20 + Self.recordedUSD)
        #expect(cursorModel.totalTokens == 4_000_000)
        #expect(cursorModel.estimatedCost == 20)
        #expect(unattributed.totalTokens == Self.grokTokens)
        #expect(unattributed.estimatedCost == Self.recordedUSD)
        #expect(pool.models.allSatisfy { !$0.modelName.hasPrefix("Grok ") })
        #expect(text.contains("Grok CLI recorded spend (not a bill)"))
        #expect(text.contains("Partial recorded spend"))
    }

    private static let date = Date(timeIntervalSince1970: 1_783_382_400)
    private static let grokTokens = 5_895_243
    private static let recordedUSD = 7.19798

    private static func provider(
        _ provider: ProviderInstanceID,
        tokens: Int,
        cost: Double?,
        partial: Bool = false) -> SpendDashboardModel.ProviderRow
    {
        .init(
            id: provider.rawValue,
            rank: 1,
            provider: provider,
            displayName: provider.rawValue.capitalized,
            totalTokens: tokens,
            totalCost: cost,
            coveredDayCount: 30,
            costIsLowerBound: partial)
    }

    private static func model(
        _ provider: ProviderInstanceID,
        tokens: Int,
        cost: Double) -> SpendDashboardModel.ModelRow
    {
        .init(
            rank: 1,
            provider: provider,
            providerName: provider.rawValue.capitalized,
            modelName: "gpt-4o",
            totalTokens: tokens,
            totalCost: cost)
    }

    private static func dashboard(
        providers: [SpendDashboardModel.ProviderRow],
        models: [SpendDashboardModel.ModelRow] = [],
        incompleteProviders: Set<ProviderInstanceID> = []) -> SpendDashboardModel
    {
        .init(requestedDays: 30, groups: [.init(
            currencyCode: "USD",
            providers: providers,
            models: models,
            dailyPoints: [],
            totalTokens: providers.compactMap(\.totalTokens).reduce(0, +),
            totalCost: providers.compactMap(\.totalCost).reduce(0, +),
            coveredDayCount: 30,
            chartDomain: self.date...self.date,
            modelHistoryCompleteness: incompleteProviders.isEmpty ? .complete : .incomplete,
            incompleteModelProviders: incompleteProviders)])
    }
}
