import CodexBarCore
import Testing
@testable import CodexBar

struct ModelEffortTierTests {
    @Test(arguments: [
        ("claude-opus-4-1", ModelEffortTier.high),
        ("anthropic.claude-opus-4-1", .high),
        ("gpt-5.1-codex-max", .high),
        ("gpt-5-pro", .high),
        ("gemini-2.5-pro", .high),
        ("o3", .high),
        ("o1", .high),
        ("claude-sonnet-4-5", .standard),
        ("gpt-5", .standard),
        ("gpt-5-codex", .standard),
        ("deepseek-chat", .standard),
        ("claude-haiku-4-5", .fast),
        ("gpt-5-mini", .fast),
        ("gpt-5-codex-mini", .fast),
        ("o4-mini", .fast),
        ("o4-mini-high", .fast),
        ("gemini-2.5-flash-lite", .fast),
        ("cursor-small", .fast),
    ])
    func `classifies public model ids`(name: String, tier: ModelEffortTier) {
        #expect(ModelEffortTier.classify(name) == tier)
    }

    @Test
    func `words match whole tokens only`() {
        // "o3" inside a longer token, "pro" inside "prompt", and "max" inside "maximal" are not tier words.
        #expect(ModelEffortTier.classify("go3-chat") == .standard)
        #expect(ModelEffortTier.classify("prompt-guard") == .standard)
        #expect(ModelEffortTier.classify("maximal-v1") == .standard)
    }

    @Test
    func `steps get lighter from high to fast on light and darker on dark`() {
        func luminance(_ color: ProviderColor) -> Double {
            0.2126 * color.red + 0.7152 * color.green + 0.0722 * color.blue
        }
        let light = ModelEffortTier.allCases.map { luminance($0.color(dark: false)) }
        let dark = ModelEffortTier.allCases.map { luminance($0.color(dark: true)) }
        #expect(light == light.sorted())
        #expect(dark == dark.sorted(by: >))
    }

    @Test
    func `share card family sums tier tokens`() {
        let mix = ShareStatsBuilder.combinedTierTokens([[.high: 400], [.standard: 300], [.high: 100], [:]])
        #expect(mix == [.high: 500, .standard: 300])
        #expect(ShareStatsBuilder.combinedTierTokens([[.fast: Int.max], [.fast: 1], [.high: 2]]) == [.high: 2])
    }

    @Test
    func `share bar segments run deep to light`() {
        let segments = ShareStatsTierSegments.make([.fast: 100, .high: 300, .standard: 0])
        #expect(segments.map(\.tier) == [.high, .fast])
        #expect(segments.map(\.fraction) == [0.75, 0.25])
        #expect(ShareStatsTierSegments.make([:]).isEmpty)
    }

    @Test
    func `legends list only tiers on screen`() {
        #expect(SpendModelRankingRows.legendTiers(["claude-haiku-4-5", "claude-opus-4-1"]) == [.high, .fast])
        let model = ShareStatsModelPayload(
            provider: .claude,
            providerName: "Claude",
            modelName: "Claude",
            currencyCode: "USD",
            totalTokens: 10,
            estimatedCost: nil,
            tierTokens: [.standard: 10, .fast: 0])
        #expect(ShareStatsCardView.legendTiers([model]) == [.standard])
    }
}
