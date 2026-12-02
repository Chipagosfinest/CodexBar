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

    @Test(arguments: [false, true])
    func `mixed currencies rank all providers by tokens before the four provider cut`(reversed: Bool) throws {
        let dollars = Self.group(
            currencyCode: "USD",
            providers: [
                Self.provider(.claude, tokens: 5000, cost: 900),
                Self.provider(.codex, tokens: 4000, cost: 800),
                Self.provider(.cursor, tokens: 3000, cost: 700),
                Self.provider(.grok, tokens: 2000, cost: nil),
            ])
        let yen = Self.group(
            currencyCode: "JPY",
            providers: [Self.provider(.gemini, tokens: 1000, cost: 1000)])
        let groups = reversed ? [yen, dollars] : [dollars, yen]
        let payload = try #require(ShareStatsBuilder.make(model: .init(requestedDays: 30, groups: groups)))

        #expect(payload.providers.map(\.provider) == [.claude, .codex, .cursor, .grok, .gemini])
        #expect(payload.providers.map(\.currencyCode) == ["USD", "USD", "USD", "USD", "JPY"])
        #expect(ShareStatsFormatting.text(payload).contains("Claude: ~$900.00"))
        #expect(!ShareStatsFormatting.text(payload).contains("Gemini:"))
        #expect(ShareStatsFormatting.text(payload).contains("+1 more"))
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
    func `Fable retains its second place ahead of Sonnet in a model rollup`() throws {
        let payload = try #require(ShareStatsBuilder.make(model: Self.dashboard(
            providers: [Self.provider(.claude, tokens: 1_786_328_839, cost: 883.70150003)],
            models: [
                Self.model(.claude, "claude-sonnet-4-5", tokens: 10_528_877, cost: 10),
                Self.model(.claude, "claude-opus-5-5", tokens: 1_000_000_000, cost: 800),
                Self.model(.claude, "claude-fable-5-2", tokens: 10_560_301, cost: 15),
                Self.model(.claude, "claude-haiku-4-5", tokens: 100, cost: 1),
            ])))
        let rows = try #require(payload.providers.first?.models)

        #expect(rows.prefix(2).map(\.modelName) == ["Opus 5.5", "Fable 5.2"])
        #expect(rows.prefix(2).map(\.totalTokens) == [1_000_000_000, 10_560_301])
        #expect(rows.last?.otherModelCount == 2)
        #expect(rows.last?.totalTokens == 10_528_977)
        #expect(payload.topModels.prefix(3).map(\.modelName) == [
            "Claude Opus 5.5",
            "Claude Fable 5.2",
            "Claude Sonnet 4.5",
        ])
        #expect(ShareStatsFormatting.text(payload).contains("  Fable 5.2 · "))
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
        #expect(provider.unpricedTokens == 5_900_000)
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
        #expect(ShareStatsFormatting.modelValue(model, currencyCode: "USD") == "1K tokens · no price")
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
        ("openai/gpt-5.3-codex-xhigh", "GPT-5.3 Codex"),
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
        ("mistralai/mistral-large-2411", "Mistral Large 2411"),
        ("mistral-small-2506", "Mistral Small 2506"),
    ])
    func `public model families retain compound version tokens`(scenario: (String, String)) {
        #expect(ShareStatsSanitizer.modelName(scenario.0) == scenario.1)
    }

    @Test
    func `every bundled pricing model has a public share label`() throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let pricingURL = repository.appendingPathComponent(
            "Sources/CodexBarCore/Vendored/CostUsage/CostUsagePricing.swift")
        let source = try String(contentsOf: pricingURL, encoding: .utf8)
        let pattern = try NSRegularExpression(pattern: #"(?m)^\s*"([^"\n]+)"\s*:"#)
        let modelIDs = Set(pattern.matches(in: source, range: NSRange(source.startIndex..., in: source))
            .compactMap { match in Range(match.range(at: 1), in: source).map { String(source[$0]) } })

        #expect(modelIDs.count >= 50)
        #expect(modelIDs.contains("claude-fable-5"))
        #expect(modelIDs.contains("gpt-6.2-astra"))
        for modelID in modelIDs.sorted() {
            #expect(ShareStatsSanitizer.modelName(modelID) != nil, "Bundled pricing model: \(modelID)")
        }
    }

    @Test(arguments: [
        ("claude-fable-5", "Claude Fable 5"),
        ("claude-fable-5-1", "Claude Fable 5.1"),
        ("claude-fable-5-2", "Claude Fable 5.2"),
        ("claude-mythos-5", "Claude Mythos 5"),
        ("claude-mythos-5-1", "Claude Mythos 5.1"),
        ("claude-mythos-5-2", "Claude Mythos 5.2"),
        ("gpt-5.6-sol", "GPT-5.6 Sol"),
        ("gpt-5.6-terra", "GPT-5.6 Terra"),
        ("gpt-5.6-luna", "GPT-5.6 Luna"),
        ("gpt-5.6-cyber", "GPT-5.6 Cyber"),
        ("gpt-6.2-astra", "GPT-6.2 Astra"),
        ("gpt-5.1-codex-max", "GPT-5.1 Codex Max"),
        ("gpt-5.3-codex-spark", "GPT-5.3 Codex Spark"),
        ("gpt-5.5-cyber", "GPT-5.5 Cyber"),
        ("gemini-4-carbon", "Gemini 4 Carbon"),
        ("gemini-4-hydrogen", "Gemini 4 Hydrogen"),
        ("gemini-4-argon", "Gemini 4 Argon"),
        ("composer-2-fast", "Composer 2 Fast"),
        ("composer-2.5-fast", "Composer 2.5 Fast"),
    ])
    func `catalog families retain specific public variant labels`(scenario: (String, String)) {
        #expect(ShareStatsSanitizer.modelName(scenario.0) == scenario.1)
    }

    @Test(arguments: [
        "/Users/alice/gpt-4o", "home/gpt-4o", "private/gpt-4o", "C:\\models\\gpt-4o",
        "person@example.test", "https://example.test/gpt-4o",
        "550e8400-e29b-41d4-a716-446655440000", "abcdefabcdefabcdefabcdef",
        "acme/gpt-4o", "gpt-4o-secret-client", "claude-sonnet-4-private-project",
        "gpt-2125551234", "composer-192.168.1.10", "claude-sonnet-4-123-45-6789",
        "gpt-5.1.2", "composer-2.5.1", "gemini-4-1234", "claude-fable-5-1234",
        "deepseek-v2125551234", "minimax-m2125551234", "kimi-k2125551234",
        "qwen-2.5-2125551234b", "gpt-6-astra-private-client", "composer-2-fast-private-client",
        "gemini-4-carbon-private-client", "claude-mythos-5-private-client",
        "mistral-large-2125551234", "mistral-small-2506-private-client", "mistral-large-9999",
    ])
    func `specific labels retain privacy rejection`(raw: String) {
        #expect(ShareStatsSanitizer.modelName(raw) == nil)
    }

    @Test
    func `explicit shared pool uses maximum overlapping tokens and additive dollars`() throws {
        let dashboard = Self.dashboard(
            providers: [
                Self.provider(.grok, tokens: 700, cost: 7),
                Self.provider(.cursor, tokens: 600, cost: 6),
            ],
            models: [
                Self.model(.grok, "gpt-4o", tokens: 600, cost: 6),
                Self.model(.grok, "grok-4-fast", tokens: 100, cost: 1),
                Self.model(.cursor, "openai/gpt-4o", tokens: 400, cost: 4),
                Self.model(.cursor, "gpt-4o-mini", tokens: 200, cost: 2),
            ])
        let payload = try #require(ShareStatsBuilder.make(
            model: dashboard,
            sharedPoolGroupIDs: [.grok: "proven-pool", .cursor: "proven-pool"]))
        let provider = try #require(payload.providers.first)
        let overlap = try #require(provider.models.first { $0.modelName == "GPT-4o" })
        let text = ShareStatsFormatting.text(payload)

        #expect(payload.providers.count == 1)
        #expect(provider.provider == .grok)
        #expect(provider.isSharedPool)
        #expect(provider.partnerProviderNames == ["Cursor"])
        #expect(provider.sharedPoolGroupID == "proven-pool")
        #expect(provider.totalTokens == 900)
        #expect(provider.estimatedCost == 13)
        #expect(payload.totalTokens == 900)
        #expect(payload.currencies.first?.estimatedCost == 13)
        #expect(provider.tokensUsedMaxNotSum)
        #expect(overlap.totalTokens == 600)
        #expect(overlap.estimatedCost == 10)
        #expect(overlap.usedMaxNotSum)
        #expect(provider.models.map(\.totalTokens) == [600, 200, 100])
        #expect(ShareStatsFormatting.providerSummary(count: payload.providers.count) == "1 provider")
        #expect(ShareStatsFormatting.providerTotal(provider, days: 30) == "~$13.00 (~900 tokens)")
        #expect(ShareStatsFormatting.modelValue(overlap, currencyCode: "USD") == "~$10.00")
        #expect(text.contains("Grok + Cursor · shared pool: ~$13.00 (~900 tokens)"))
        #expect(!text.contains("~~"))
    }

    @Test
    func `matching public models without pool proof stay in separate provider blocks`() throws {
        let dashboard = Self.dashboard(
            providers: [
                Self.provider(.grok, tokens: 600, cost: nil),
                Self.provider(.cursor, tokens: 400, cost: nil),
            ],
            models: [
                Self.model(.grok, "gpt-4o", tokens: 600, cost: nil),
                Self.model(.cursor, "openai/gpt-4o", tokens: 400, cost: nil),
            ])
        let payload = try #require(ShareStatsBuilder.make(model: dashboard))
        let text = ShareStatsFormatting.text(payload)

        #expect(payload.providers.count == 2)
        #expect(payload.providers.map(\.models).map { $0.map(\.modelName) } == [["GPT-4o"], ["GPT-4o"]])
        #expect(payload.providers.map(\.totalTokens) == [600, 400])
        #expect(payload.providers.allSatisfy { !$0.isSharedPool && !$0.tokensUsedMaxNotSum })
        #expect(ShareStatsFormatting.providerSummary(count: payload.providers.count) == "2 providers")
        #expect(!text.contains("shared pool"))
        #expect(text.contains("Grok: 600 tokens · no dollar data"))
        #expect(text.contains("Cursor: 400 tokens · no dollar data"))
        #expect(text.components(separatedBy: "  GPT-4o · 100% · ").count == 3)
    }

    @Test
    func `one pool member never claims a shared block`() throws {
        let payload = try #require(ShareStatsBuilder.make(
            model: Self.dashboard(
                providers: [Self.provider(.cursor, tokens: 400, cost: nil)],
                models: [Self.model(.cursor, "gpt-4o", tokens: 400, cost: nil)]),
            sharedPoolGroupIDs: [.cursor: "proven-pool"]))
        let provider = try #require(payload.providers.first)

        #expect(payload.providers.count == 1)
        #expect(!provider.isSharedPool)
        #expect(provider.partnerProviderNames.isEmpty)
        #expect(!ShareStatsFormatting.text(payload).contains("shared pool"))
    }

    @Test
    func `pool group identity never combines different native currencies`() throws {
        let payload = try #require(ShareStatsBuilder.make(
            model: .init(requestedDays: 30, groups: [
                Self.group(currencyCode: "USD", providers: [Self.provider(.grok, tokens: 600, cost: 6)]),
                Self.group(currencyCode: "GBP", providers: [Self.provider(.cursor, tokens: 400, cost: 4)]),
            ]),
            sharedPoolGroupIDs: [.grok: "proven-pool", .cursor: "proven-pool"]))

        #expect(payload.providers.count == 2)
        #expect(payload.providers.allSatisfy { !$0.isSharedPool })
        #expect(payload.totalTokens == 1000)
        #expect(payload.currencies.map(\.estimatedCost) == [6, 4])
        #expect(!ShareStatsFormatting.text(payload).contains("shared pool"))
    }

    @Test
    func `shared token only overlap receives a single uncertainty tilde`() throws {
        let payload = try #require(ShareStatsBuilder.make(
            model: Self.dashboard(
                providers: [
                    Self.provider(.grok, tokens: 600, cost: nil),
                    Self.provider(.cursor, tokens: 400, cost: nil),
                ],
                models: [
                    Self.model(.grok, "grok-4-fast", tokens: 600, cost: nil),
                    Self.model(.cursor, "x-ai/grok-4-fast", tokens: 400, cost: nil),
                ]),
            sharedPoolGroupIDs: [.grok: "proven-pool", .cursor: "proven-pool"]))
        let provider = try #require(payload.providers.first)
        let model = try #require(provider.models.first)

        #expect(provider.totalTokens == 600)
        #expect(provider.estimatedCost == nil)
        #expect(model.usedMaxNotSum)
        #expect(ShareStatsFormatting.modelValue(model, currencyCode: "USD") == "~600 tokens · no price")
        #expect(ShareStatsFormatting.providerTotal(provider, days: 30) == "~600 tokens · no dollar data")
        #expect(ShareStatsFormatting.text(payload).contains("  Grok 4 Fast · 100% · ~600 tokens · no price"))
    }

    @Test
    func `production shaped Grok without model rows keeps pool unpriced tokens and Cursor detail`() throws {
        let payload = try #require(ShareStatsBuilder.make(
            model: Self.dashboard(
                providers: [
                    Self.provider(.grok, tokens: 6_000_000, cost: nil),
                    Self.provider(.cursor, tokens: 10_000_000, cost: 50),
                ],
                models: [Self.model(.cursor, "gpt-4o", tokens: 10_000_000, cost: 50)],
                incompleteProviders: [.grok]),
            sharedPoolGroupIDs: [.grok: "proven-pool", .cursor: "proven-pool"]))
        let provider = try #require(payload.providers.first)
        let text = ShareStatsFormatting.text(payload)

        #expect(payload.providers.count == 1)
        #expect(provider.isSharedPool)
        #expect(provider.totalTokens == 16_000_000)
        #expect(provider.estimatedCost == 50)
        #expect(provider.unpricedTokens == 6_000_000)
        #expect(provider.tokensUsedMaxNotSum)
        #expect(provider.unpricedTokensUsedMaxNotSum)
        #expect(provider.models.contains { $0.modelName == "GPT-4o" && $0.totalTokens == 10_000_000 })
        #expect(ShareStatsFormatting.providerTotal(provider, days: 30) == "~$50.00 known + ~6M unpriced tokens")
        #expect(text.contains("known +"))
        #expect(!text.contains("~$50.00 (16M tokens)"))
        #expect(!text.contains("~~"))
    }

    @Test
    func `known Grok unpriced tokens survive when both pool members lack model detail`() throws {
        let payload = try #require(ShareStatsBuilder.make(
            model: Self.dashboard(
                providers: [
                    Self.provider(.grok, tokens: 6_000_000, cost: nil),
                    Self.provider(.cursor, tokens: 10_000_000, cost: 50),
                ],
                incompleteProviders: [.grok, .cursor]),
            sharedPoolGroupIDs: [.grok: "proven-pool", .cursor: "proven-pool"]))
        let provider = try #require(payload.providers.first)
        let text = ShareStatsFormatting.text(payload)

        #expect(provider.isSharedPool)
        #expect(provider.totalTokens == 16_000_000)
        #expect(provider.estimatedCost == 50)
        #expect(provider.unpricedTokens == 6_000_000)
        #expect(provider.tokensUsedMaxNotSum)
        #expect(provider.unpricedTokensUsedMaxNotSum)
        #expect(payload.hasPartialTokens)
        #expect(ShareStatsFormatting.providerTotal(provider, days: 30) == "~$50.00 known + ~6M unpriced tokens")
        #expect(text.contains("~16M tracked tokens"))
        #expect(!text.contains("~$50.00 (16M tokens)"))
        #expect(!text.contains("~$50.00 (~16M tokens)"))
    }

    @Test
    func `overflowed shared token denominator suppresses model shares`() throws {
        let group = SpendDashboardModel.CurrencyGroup(
            currencyCode: "USD",
            providers: [
                Self.provider(.grok, tokens: Int.max, cost: 1),
                Self.provider(.cursor, tokens: Int.max, cost: 1),
            ],
            models: [
                Self.model(.grok, "gpt-4o", tokens: Int.max, cost: 1),
                Self.model(.cursor, "openai/gpt-4o", tokens: Int.max, cost: 1),
            ],
            dailyPoints: [],
            totalTokens: nil,
            totalCost: 2,
            coveredDayCount: 30,
            chartDomain: Self.date...Self.date,
            modelHistoryCompleteness: .complete)
        let payload = try #require(ShareStatsBuilder.make(
            model: .init(requestedDays: 30, groups: [group]),
            sharedPoolGroupIDs: [.grok: "proven-pool", .cursor: "proven-pool"]))
        let provider = try #require(payload.providers.first)
        let text = ShareStatsFormatting.text(payload)

        #expect(provider.isSharedPool)
        #expect(provider.totalTokens == nil)
        #expect(provider.models.isEmpty)
        #expect(text.contains("Model detail unavailable"))
        #expect(!text.contains(" · 0% · "))
    }

    @Test
    func `known spend header names only the unpriced token subset including hidden models`() throws {
        let payload = try #require(ShareStatsBuilder.make(model: Self.dashboard(
            providers: [Self.provider(.codex, tokens: 1000, cost: 12.5, coveredDays: 18)],
            models: [
                Self.model(.codex, "gpt-4o", tokens: 600, cost: 12.5),
                Self.model(.codex, "gpt-4o-mini", tokens: 350, cost: 0),
                Self.model(.codex, "private-fixture-model", tokens: 50, cost: nil),
            ])))
        let provider = try #require(payload.providers.first)
        let text = ShareStatsFormatting.text(payload)

        #expect(provider.unpricedTokens == 50)
        #expect(ShareStatsFormatting.providerTotal(provider, days: 30) == "~$12.50 known + 50 unpriced tokens · 18/30d")
        #expect(text.contains("Codex: ~$12.50 known + 50 unpriced tokens · 18/30 days"))
        #expect(!text.contains("private-fixture"))
        #expect(text.contains(" · 50 tokens · no price"))
    }

    @Test(arguments: ["selected-day", "incomplete", "ambiguous-account"])
    func `unpriced header subset requires full window attributable model detail`(scenario: String) throws {
        let row = Self.provider(.codex, tokens: 1000, cost: 10)
        let payload = try #require(ShareStatsBuilder.make(model: Self.dashboard(
            providers: scenario == "ambiguous-account" ? [row, row] : [row],
            models: [Self.model(.codex, "gpt-4o", tokens: 50, cost: nil)],
            incompleteProviders: scenario == "incomplete" ? [.codex] : [],
            selectedDay: scenario == "selected-day" ? Self.date : nil)))

        #expect(payload.providers.allSatisfy { $0.unpricedTokens == nil && $0.models.isEmpty })
        #expect(!ShareStatsFormatting.text(payload).contains("unpriced tokens"))
        #expect(ShareStatsFormatting.text(payload).contains("Model detail unavailable"))
    }

    @Test(arguments: [false, true])
    func `coherent provider token detail is independent of group token completeness`(
        tokenAttributionComplete: Bool) throws
    {
        let group = SpendDashboardModel.CurrencyGroup(
            currencyCode: "USD",
            providers: [Self.provider(.antigravity, tokens: 1000, cost: 12)],
            models: [
                Self.model(.antigravity, "gpt-4o", tokens: 600, cost: 12),
                Self.model(.antigravity, "gemini-2.5-flash", tokens: 400, cost: nil),
            ],
            dailyPoints: [],
            totalTokens: 1000,
            totalCost: 12,
            coveredDayCount: 30,
            chartDomain: Self.date...Self.date,
            modelHistoryCompleteness: .incomplete,
            modelTokenAttributionCompleteness: tokenAttributionComplete ? .complete : .incomplete,
            incompleteModelProviders: [.antigravity])
        let payload = try #require(ShareStatsBuilder.make(model: .init(requestedDays: 30, groups: [group])))
        let provider = try #require(payload.providers.first)
        let text = ShareStatsFormatting.text(payload)

        #expect(provider.models.map(\.modelName) == ["GPT-4o", "Gemini 2.5 Flash"])
        #expect(provider.unpricedTokens == 400)
        #expect(ShareStatsFormatting.providerTotal(provider, days: 30) == "~$12.00 known + 400 unpriced tokens")
        #expect(text.contains("  Gemini 2.5 Flash · 40% · 400 tokens · no price"))
    }

    @Test
    func `mixed price variants preserve their exact unpriced subset`() throws {
        let payload = try #require(ShareStatsBuilder.make(model: Self.dashboard(
            providers: [Self.provider(.codex, tokens: 300, cost: 1)],
            models: [
                Self.model(.codex, "gpt-4o", tokens: 100, cost: 1),
                Self.model(.codex, "openai/gpt-4o", tokens: 200, cost: nil),
            ])))
        let provider = try #require(payload.providers.first)

        #expect(provider.models.count == 1)
        #expect(provider.models.first?.totalTokens == 300)
        #expect(provider.unpricedTokens == 200)
        #expect(ShareStatsFormatting.providerTotal(provider, days: 30) == "~$1.00 known + 200 unpriced tokens")
        let mixedModel = try #require(provider.models.first)
        #expect(!ShareStatsFormatting.modelValue(mixedModel, currencyCode: "USD").contains("no price"))
    }

    @Test
    func `mixed rollup does not label its priced tokens as having no price`() throws {
        let payload = try #require(ShareStatsBuilder.make(model: Self.dashboard(
            providers: [Self.provider(.codex, tokens: 1000, cost: 100)],
            models: [
                Self.model(.codex, "gpt-4o", tokens: 500, cost: 10),
                Self.model(.codex, "gpt-4o-mini", tokens: 300, cost: 5),
                Self.model(.codex, "o3", tokens: 100, cost: 85),
                Self.model(.codex, "o4-mini", tokens: 100, cost: nil),
            ])))
        let provider = try #require(payload.providers.first)
        let rollup = try #require(provider.models.last)

        #expect(rollup.otherModelCount == 2)
        #expect(rollup.totalTokens == 200)
        #expect(rollup.effectiveUnpricedTokens == 100)
        #expect(provider.unpricedTokens == 100)
        #expect(ShareStatsFormatting.providerTotal(provider, days: 30) == "~$100.00 known + 100 unpriced tokens")
        #expect(!ShareStatsFormatting.modelValue(rollup, currencyCode: "USD").contains("no price"))
        #expect(!ShareStatsFormatting.text(payload).contains("200 tokens · no price"))
    }

    @Test
    func `priced and unpriced shared model overlap keeps known dollars without a no price claim`() throws {
        let payload = try #require(ShareStatsBuilder.make(
            model: Self.dashboard(
                providers: [
                    Self.provider(.grok, tokens: 600, cost: nil),
                    Self.provider(.cursor, tokens: 400, cost: 10),
                ],
                models: [
                    Self.model(.grok, "grok-4-fast", tokens: 600, cost: nil),
                    Self.model(.cursor, "x-ai/grok-4-fast", tokens: 400, cost: 10),
                ]),
            sharedPoolGroupIDs: [.grok: "proven-pool", .cursor: "proven-pool"]))
        let provider = try #require(payload.providers.first)
        let overlap = try #require(provider.models.first)

        #expect(provider.totalTokens == 600)
        #expect(provider.estimatedCost == 10)
        #expect(payload.currencies.first?.estimatedCost == 10)
        #expect(provider.unpricedTokens == 600)
        #expect(overlap.effectiveUnpricedTokens == 600)
        #expect(ShareStatsFormatting.providerTotal(provider, days: 30) == "~$10.00 known + ~600 unpriced tokens")
        #expect(ShareStatsFormatting.modelValue(overlap, currencyCode: "USD") == "~600 tokens")
        #expect(!ShareStatsFormatting.text(payload).contains("600 tokens · no price"))
    }

    @Test
    func `shared overlap with known spend marks unpriced header uncertainty`() throws {
        let payload = try #require(ShareStatsBuilder.make(
            model: Self.dashboard(
                providers: [
                    Self.provider(.grok, tokens: 700, cost: 1),
                    Self.provider(.cursor, tokens: 400, cost: nil),
                ],
                models: [
                    Self.model(.grok, "grok-4-fast", tokens: 600, cost: nil),
                    Self.model(.grok, "gpt-4o", tokens: 100, cost: 1),
                    Self.model(.cursor, "x-ai/grok-4-fast", tokens: 400, cost: nil),
                ]),
            sharedPoolGroupIDs: [.grok: "proven-pool", .cursor: "proven-pool"]))
        let provider = try #require(payload.providers.first)

        #expect(provider.unpricedTokens == 600)
        #expect(provider.totalTokens == 700)
        #expect(ShareStatsFormatting.providerTotal(provider, days: 30) == "~$1.00 known + ~600 unpriced tokens")
    }

    @Test
    func `copied provider headlines and attribution footnote describe the rendered hierarchy`() throws {
        let payload = try #require(ShareStatsBuilder.make(model: Self.dashboard(
            providers: [Self.provider(.grok, tokens: 1000, cost: nil)],
            models: [Self.model(.grok, "grok-4-fast", tokens: 1000, cost: nil)])))
        let text = ShareStatsFormatting.text(payload)
        let lines = text.components(separatedBy: "\n")
        let footnote = "Same model through another provider is listed under that provider."

        #expect(lines.first == "My AI providers · last 30 days")
        #expect(!text.lowercased().contains("subscription"))
        #expect(lines.dropLast().last == footnote)
        #expect(lines.last?.hasPrefix("Generated locally by CodexBar · Data through ") == true)
        #expect(text.contains("  Grok 4 Fast · 100% · 1K tokens · no price"))
        #expect(payload.modelRankingDetail == "MODELS BY % OF PROVIDER TOKENS")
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

    private static func group(
        currencyCode: String,
        providers: [SpendDashboardModel.ProviderRow]) -> SpendDashboardModel.CurrencyGroup
    {
        .init(
            currencyCode: currencyCode,
            providers: providers,
            models: [],
            dailyPoints: [],
            totalTokens: providers.compactMap(\.totalTokens).reduce(0, +),
            totalCost: providers.compactMap(\.totalCost).reduce(0, +),
            coveredDayCount: 30,
            chartDomain: self.date...self.date,
            modelHistoryCompleteness: .complete)
    }
}
