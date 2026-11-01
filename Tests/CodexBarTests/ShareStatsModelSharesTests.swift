import CodexBarCore
import Foundation
import Testing
@testable import CodexBar

struct ShareStatsModelSharesTests {
    private static func payload(
        tokens: [Int?],
        hasPartialModels: Bool = false) -> ShareStatsPayload
    {
        ShareStatsPayload(
            days: 30,
            periodEnd: Date(timeIntervalSince1970: 1_793_000_000),
            providers: [ShareStatsProviderPayload(
                provider: .claude,
                providerName: "Claude",
                subscriptionName: "Max",
                currencyCode: "USD",
                totalTokens: 100,
                estimatedCost: 10,
                coveredDayCount: 30)],
            topModels: tokens.enumerated().map { index, tokens in
                ShareStatsModelPayload(
                    provider: .claude,
                    providerName: "Claude",
                    modelName: "Model \(index)",
                    currencyCode: "USD",
                    totalTokens: tokens,
                    estimatedCost: nil)
            },
            currencies: [ShareStatsCurrencyPayload(currencyCode: "USD", estimatedCost: 10, coveredDayCount: 30)],
            totalTokens: 100,
            hasPartialModels: hasPartialModels)
    }

    @Test
    func `shares divide by every ranked family including rows the card cannot show`() throws {
        let shares = ShareStatsModelShares.make(Self.payload(tokens: [50, 20, 10, 10, 5, 5]))

        #expect(shares == [0.5, 0.2, 0.1, 0.1, 0.05, 0.05])
        let shownShare = try #require(shares).prefix(4).reduce(0, +)
        #expect(abs(shownShare - 0.9) < 1e-9)
    }

    @Test
    func `partial rankings and missing counts withhold shares`() {
        #expect(ShareStatsModelShares.make(Self.payload(tokens: [50, 50], hasPartialModels: true)) == nil)
        #expect(ShareStatsModelShares.make(Self.payload(tokens: [50, nil])) == nil)
        #expect(ShareStatsModelShares.make(Self.payload(tokens: [0, 0])) == nil)
        #expect(ShareStatsModelShares.make(Self.payload(tokens: [])) == nil)
    }

    @Test @MainActor
    func `roll call names each plan once`() {
        func provider(_ name: String, plan: String?) -> ShareStatsProviderPayload {
            ShareStatsProviderPayload(
                provider: .claude,
                providerName: name,
                subscriptionName: plan,
                currencyCode: "USD",
                totalTokens: 1,
                estimatedCost: nil,
                coveredDayCount: 1)
        }
        #expect(ShareStatsCardView.rollCallName(provider("Claude", plan: "Max")) == "Claude Max")
        #expect(ShareStatsCardView.rollCallName(provider("Cursor", plan: "Cursor Pro")) == "Cursor Pro")
        #expect(ShareStatsCardView.rollCallName(provider("Codex", plan: nil)) == "Codex")
    }

    @Test
    func `share text keeps small shares visible`() {
        CodexBarLocalizationOverride.$appLanguage.withValue("en") {
            #expect(ShareStatsModelShares.text(0.47) == "47%")
            #expect(ShareStatsModelShares.text(0.004) == "0.4%")
        }
    }
}
