import CodexBarCore
import Testing
@testable import CodexBar

struct ModelDataColorTests {
    @Test
    func `claude codex and gemini each get their own hue`() {
        for dark in [false, true] {
            let hues = [UsageProvider.claude, .codex, .gemini].map { ModelDataColor.provider($0, dark: dark) }
            #expect(Set(hues.map { "\($0.red),\($0.green),\($0.blue)" }).count == 3)
            #expect(!hues.contains(ModelDataColor.ink(dark: dark)))
        }
    }

    @Test
    func `providers beyond the three hues draw in ink`() {
        for provider in [UsageProvider.cursor, .copilot, .openrouter] {
            #expect(!ModelDataColor.hasHue(provider))
            #expect(ModelDataColor.provider(provider, dark: false) == ModelDataColor.ink(dark: false))
            #expect(ModelDataColor.provider(provider, dark: true) == ModelDataColor.ink(dark: true))
        }
    }

    @Test
    func `dark steps differ from light steps`() {
        for provider in [UsageProvider.claude, .codex, .gemini, .cursor] {
            #expect(ModelDataColor.provider(provider, dark: false) != ModelDataColor.provider(provider, dark: true))
        }
    }

    @Test
    func `legend names ink providers together in row order`() {
        let models = [
            Self.row(.claude, "Claude", "claude-opus-4-1"),
            Self.row(.cursor, "Cursor", "gemini-2.5-pro"),
            Self.row(.codex, "Codex", "gpt-5-codex"),
            Self.row(.claude, "Claude", "claude-sonnet-4-5"),
            Self.row(.copilot, "Copilot", "gpt-5"),
        ]
        let items = SpendModelRankingRows.legendItems(models, dark: false)
        #expect(items.map(\.names) == [["Claude"], ["Cursor", "Copilot"], ["Codex"]])
        #expect(items[1].color == ModelDataColor.ink(dark: false))
    }

    private static func row(
        _ provider: UsageProvider,
        _ name: String,
        _ model: String) -> SpendDashboardModel.ModelRow
    {
        SpendDashboardModel.ModelRow(
            rank: 1, provider: provider, providerName: name, modelName: model, totalTokens: 1, totalCost: 1)
    }
}
