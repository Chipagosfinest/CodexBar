import CodexBarCore
import Foundation
import Testing
@testable import CodexBar

struct ShareStatsProviderModelsTests {
    @Test
    func `provider order puts known dollars first then token only usage`() throws {
        let providers: [SpendDashboardModel.ProviderRow] = [
            Self.provider(.grok, tokens: 9000, cost: nil),
            Self.provider(.cursor, tokens: 200, cost: 2),
            Self.provider(.claude, tokens: 100, cost: 9),
            Self.provider(.codex, tokens: 500, cost: 2),
            Self.provider(.gemini, tokens: 1000, cost: nil),
        ]
        let payload = try #require(ShareStatsBuilder.make(model: Self.dashboard(providers: providers)))

        #expect(payload.providers.map(\.provider) == [.claude, .codex, .cursor, .grok, .gemini])
        #expect(ShareStatsFormatting.text(payload).contains("+1 more"))
        #expect(!ShareStatsFormatting.text(payload).contains("Gemini:"))
    }

    @Test
    func `specific model variants merge before token ordering and keep provider denominator`() throws {
        let payload = try #require(ShareStatsBuilder.make(model: Self.dashboard(
            providers: [Self.provider(.claude, tokens: 1000, cost: 10)],
            models: [
                Self.model(.claude, "claude-sonnet-4-6-latest", tokens: 250, cost: 2),
                Self.model(.claude, "anthropic/claude-opus-4-7-20251101-high", tokens: 400, cost: 5),
                Self.model(.claude, "claude-sonnet-4-6", tokens: 300, cost: nil),
            ])))
        let provider = try #require(payload.providers.first)

        #expect(provider.models.map(\.modelName) == ["Sonnet 4.6", "Opus 4.7"])
        #expect(provider.models.map(\.totalTokens) == [550, 400])
        #expect(provider.models.first?.estimatedCost == nil)
        #expect(provider.models.last?.estimatedCost == 5)
        #expect(ShareStatsFormatting.modelShare(provider.models[0], providerTokens: provider.totalTokens) == 0.55)
        #expect(ShareStatsFormatting.text(payload).contains("  Sonnet 4.6 · 55% · 550 tokens"))
        #expect(ShareStatsFormatting.text(payload).contains("  Opus 4.7 · 40% · ~$5.00"))
    }

    @Test
    func `overflow keeps two named models plus an all known dollar rollup`() throws {
        let payload = try #require(ShareStatsBuilder.make(model: Self.dashboard(
            providers: [Self.provider(.codex, tokens: 1000, cost: 10)],
            models: [
                Self.model(.codex, "o4-mini", tokens: 50, cost: 1),
                Self.model(.codex, "gpt-5.4", tokens: 500, cost: 5),
                Self.model(.codex, "o3", tokens: 100, cost: 1),
                Self.model(.codex, "gpt-4o", tokens: 300, cost: 3),
            ])))
        let rows = try #require(payload.providers.first?.models)
        let other = try #require(rows.last)

        #expect(rows.count == 3)
        #expect(rows.prefix(2).map(\.modelName) == ["GPT-5.4", "GPT-4o"])
        #expect(other.otherModelCount == 2)
        #expect(other.totalTokens == 150)
        #expect(other.estimatedCost == 2)
        #expect(ShareStatsFormatting.text(payload).contains("  Other models (2) · 15% · ~$2.00"))
    }

    @Test
    func `unknown and unsafe identifiers roll up without making model history partial`() throws {
        let payload = try #require(ShareStatsBuilder.make(model: Self.dashboard(
            providers: [Self.provider(.codex, tokens: 1000, cost: 10)],
            models: [
                Self.model(.codex, "gpt-4o", tokens: 600, cost: 6),
                Self.model(.codex, "unrecognized-fixture-model", tokens: 100, cost: 1),
                Self.model(.codex, "person@example.test", tokens: 100, cost: nil),
                Self.model(.codex, "gpt-acme-private-model-v2", tokens: 200, cost: 2),
            ])))
        let rows = try #require(payload.providers.first?.models)
        let other = try #require(rows.last)
        let text = ShareStatsFormatting.text(payload)

        #expect(!payload.hasPartialModels)
        #expect(payload.topModels.map(\.modelName) == ["GPT-4o"])
        #expect(rows.count == 2)
        #expect(other.otherModelCount == 3)
        #expect(other.totalTokens == 400)
        #expect(other.estimatedCost == nil)
        #expect(text.contains("  Other models (3) · 40% · 400 tokens"))
        #expect(!text.contains("person@"))
        #expect(!text.contains("acme"))
        #expect(!text.contains("unrecognized"))
        #expect(!text.contains("PARTIAL"))
        #expect(!text.contains("Model detail unavailable"))
    }

    @Test
    func `duplicate redacted identifiers count once while retaining every usage row`() throws {
        let payload = try #require(ShareStatsBuilder.make(model: Self.dashboard(
            providers: [Self.provider(.codex, tokens: 1000, cost: 10)],
            models: [
                Self.model(.codex, "gpt-4o", tokens: 700, cost: 7),
                Self.model(.codex, "unknown-fixture-model", tokens: 100, cost: 1),
                Self.model(.codex, "unknown-fixture-model", tokens: 200, cost: nil),
            ])))
        let rows = try #require(payload.providers.first?.models)
        let other = try #require(rows.last)

        #expect(rows.count == 2)
        #expect(other.otherModelCount == 1)
        #expect(other.totalTokens == 300)
        #expect(other.estimatedCost == nil)
        #expect(!payload.hasPartialModels)
        #expect(ShareStatsFormatting.text(payload).contains("  Other models (1) · 30% · 300 tokens"))
    }

    @Test(arguments: ["incomplete", "selected-day"])
    func `unavailable full window model detail preserves its provider`(scenario: String) throws {
        let payload = try #require(ShareStatsBuilder.make(model: Self.dashboard(
            providers: [Self.provider(.codex, tokens: 1000, cost: 10)],
            models: [Self.model(.codex, "gpt-4o", tokens: 1000, cost: 10)],
            incompleteProviders: scenario == "incomplete" ? [.codex] : [],
            selectedDay: scenario == "selected-day" ? Self.date : nil)))
        let provider = try #require(payload.providers.first)
        let text = ShareStatsFormatting.text(payload)

        #expect(payload.providers.count == 1)
        #expect(provider.totalTokens == 1000)
        #expect(provider.estimatedCost == 10)
        #expect(provider.models.isEmpty)
        #expect(payload.topModels.isEmpty)
        #expect(payload.hasPartialModels)
        #expect(text.contains("Codex: ~$10.00 (1K tokens)\n  Model detail unavailable"))
        #expect(!text.contains("PARTIAL"))
    }

    @Test(arguments: [nil, 0] as [Int?])
    func `model rows need a usable provider token denominator`(providerTokens: Int?) throws {
        let payload = try #require(ShareStatsBuilder.make(model: Self.dashboard(
            providers: [Self.provider(.codex, tokens: providerTokens, cost: 1)],
            models: [Self.model(.codex, "gpt-4o", tokens: 100, cost: 1)])))
        let provider = try #require(payload.providers.first)
        let text = ShareStatsFormatting.text(payload)

        #expect(provider.totalTokens == providerTokens)
        #expect(provider.estimatedCost == 1)
        #expect(provider.models.isEmpty)
        #expect(text.contains("  Model detail unavailable"))
        #expect(!text.contains(" · 0% · "))
    }

    @Test
    func `three recognized models remain individually visible`() throws {
        let payload = try #require(ShareStatsBuilder.make(model: Self.dashboard(
            providers: [Self.provider(.codex, tokens: 1000, cost: 10)],
            models: [
                Self.model(.codex, "gpt-4o-mini", tokens: 200, cost: 2),
                Self.model(.codex, "gpt-4o", tokens: 500, cost: 5),
                Self.model(.codex, "o3", tokens: 300, cost: 3),
            ])))
        let rows = try #require(payload.providers.first?.models)

        #expect(rows.map(\.modelName) == ["GPT-4o", "o3", "GPT-4o Mini"])
        #expect(rows.allSatisfy { $0.otherModelCount == 0 })
        #expect(!ShareStatsFormatting.text(payload).contains("Other models"))
    }

    @Test
    func `token only provider copied text keeps coverage explicit units and unavailable detail`() throws {
        let payload = try #require(ShareStatsBuilder.make(model: Self.dashboard(
            providers: [Self.provider(.grok, tokens: 5_900_000, cost: nil, coveredDays: 18)])))
        let provider = try #require(payload.providers.first)
        let text = ShareStatsFormatting.text(payload)

        #expect(provider.models.isEmpty)
        #expect(ShareStatsFormatting.providerTotal(provider, days: 30) == "5.9M tokens · no dollar data · 18/30d")
        #expect(text.contains("Top providers:\nGrok: 5.9M tokens · no dollar data · 18/30 days"))
        #expect(text.contains("\n  Model detail unavailable\n"))
        #expect(!text.contains("Spend unavailable"))
        #expect(!ShareStatsFormatting.providerTotal(provider, days: SpendDashboardSource.scanDays).contains("18/"))
    }

    @Test
    func `token only model rows retain provider shares and explicit units`() throws {
        let payload = try #require(ShareStatsBuilder.make(model: Self.dashboard(
            providers: [Self.provider(.grok, tokens: 1000, cost: nil)],
            models: [Self.model(.grok, "grok-4-fast", tokens: 1000, cost: nil)])))
        let provider = try #require(payload.providers.first)
        let model = try #require(provider.models.first)

        #expect(model.modelName == "Grok 4 Fast")
        #expect(model.estimatedCost == nil)
        #expect(ShareStatsFormatting.modelValue(model, currencyCode: "USD") == "1K tokens")
        #expect(ShareStatsFormatting.text(payload).contains("  Grok 4 Fast · 100% · 1K tokens"))
    }

    @Test
    func `known spend uses tilde while full provider coverage stays quiet`() throws {
        let payload = try #require(ShareStatsBuilder.make(model: Self.dashboard(
            providers: [Self.provider(.codex, tokens: 1000, cost: 12.5)],
            models: [Self.model(.codex, "gpt-4o", tokens: 1000, cost: 12.5)])))
        let provider = try #require(payload.providers.first)
        let text = ShareStatsFormatting.text(payload)

        #expect(ShareStatsFormatting.providerTotal(provider, days: 30) == "~$12.50 (1K tokens)")
        #expect(text.contains("USD: ~$12.50 estimated"))
        #expect(text.contains("Codex: ~$12.50 (1K tokens)\n  GPT-4o · 100% · ~$12.50"))
        #expect(!text.contains("Top models"))
        #expect(!text.contains("PARTIAL"))
        #expect(ShareStatsFormatting.shareText(0.004) == "0.4%")
    }

    @Test(arguments: [
        ("claude-opus-4-7-20251101-high", "Claude Opus 4.7"),
        ("claude-sonnet-4-6@20260401", "Claude Sonnet 4.6"),
        ("openai/gpt-5.5-codex-xhigh", "GPT-5.5 Codex"),
        ("x-ai/grok-4-7-latest", "Grok 4.7"),
        ("google/gemini-4-neon-2026-09-01", "Gemini 4 Neon"),
        ("composer-2.5", "Composer 2.5"),
    ])
    func `specific model labels strip dates and execution suffixes`(scenario: (String, String)) {
        #expect(ShareStatsSanitizer.modelName(scenario.0) == scenario.1)
    }

    @Test(arguments: [
        ("qwen/qwen-2.5-72b-instruct", "Qwen 2.5 72b Instruct"),
        ("deepseek/deepseek-v3.2", "DeepSeek V3.2"),
        ("deepseek/deepseek-v4-flash", "DeepSeek V4 Flash"),
        ("minimax/minimax-m2.5", "MiniMax M2.5"),
        ("moonshotai/kimi-k2.5", "Kimi K2.5"),
    ])
    func `public model families retain compound version tokens`(scenario: (String, String)) {
        #expect(ShareStatsSanitizer.modelName(scenario.0) == scenario.1)
    }

    @Test(arguments: [
        "/Users/alice/gpt-4o", "home/gpt-4o", "private/gpt-4o", "C:\\models\\gpt-4o",
        "person@example.test", "https://example.test/gpt-4o",
        "550e8400-e29b-41d4-a716-446655440000", "abcdefabcdefabcdefabcdef",
        "acme/gpt-4o", "gpt-4o-secret-client", "claude-sonnet-4-private-project",
    ])
    func `specific labels retain privacy rejection`(raw: String) {
        #expect(ShareStatsSanitizer.modelName(raw) == nil)
    }

    private static let date = Date(timeIntervalSince1970: 1_783_382_400)

    private static func provider(
        _ provider: ProviderInstanceID,
        tokens: Int?,
        cost: Double?,
        coveredDays: Int = 30) -> SpendDashboardModel.ProviderRow
    {
        .init(
            id: provider.rawValue,
            rank: 1,
            provider: provider,
            displayName: provider.rawValue.capitalized,
            totalTokens: tokens,
            totalCost: cost,
            coveredDayCount: coveredDays)
    }

    private static func model(
        _ provider: ProviderInstanceID,
        _ name: String,
        tokens: Int,
        cost: Double?) -> SpendDashboardModel.ModelRow
    {
        .init(
            rank: 1,
            provider: provider,
            providerName: provider.rawValue.capitalized,
            modelName: name,
            totalTokens: tokens,
            totalCost: cost)
    }

    private static func dashboard(
        providers: [SpendDashboardModel.ProviderRow],
        models: [SpendDashboardModel.ModelRow] = [],
        incompleteProviders: Set<ProviderInstanceID> = [],
        selectedDay: Date? = nil) -> SpendDashboardModel
    {
        let totalCost = providers.compactMap(\.totalCost).reduce(0, +)
        return SpendDashboardModel(requestedDays: 30, groups: [.init(
            currencyCode: "USD",
            providers: providers,
            models: models,
            dailyPoints: [],
            totalTokens: providers.compactMap(\.totalTokens).reduce(0, +),
            totalCost: totalCost,
            coveredDayCount: 30,
            chartDomain: Self.date...Self.date,
            modelHistoryCompleteness: incompleteProviders.isEmpty ? .complete : .incomplete,
            incompleteModelProviders: incompleteProviders,
            selectedDay: selectedDay)])
    }
}
