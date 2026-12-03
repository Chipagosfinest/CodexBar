import Foundation
import Testing
@testable import CodexBarCLI
@testable import CodexBarCore

struct GrokCostCLITests {
    @Test
    func `local Grok cost command publishes recorded dollars and coverage without credentials`() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("grok-cli-cost-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let session = home.appendingPathComponent("sessions/project/session")
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        let now = Date()
        let timestamp = ISO8601DateFormatter().string(from: now)
        let turns: [[String: Any]] = [
            ["endedAt": timestamp, "totalTokens": 200, "costUsdTicks": 10_000_000_000],
            ["endedAt": timestamp, "totalTokens": 100],
        ]
        try JSONSerialization.data(withJSONObject: ["turns": turns])
            .write(to: session.appendingPathComponent("usage.json"))
        let snapshot = try await CostUsageFetcher().loadTokenSnapshot(
            provider: .grok,
            environment: ["GROK_HOME": home.path],
            now: now,
            allowPricingRefresh: false)
        let text = CodexBarCLI.renderCostText(provider: .grok, snapshot: snapshot, useColor: false)
        #expect(text.contains("Grok CLI recorded spend (not a bill)"))
        #expect(text.contains("$1.00"))
        #expect(text.contains("Partial recorded spend: 1 recorded request had no price."))
        #expect(!text.contains("API-rate estimate"))
        #expect(!text.contains("Cursor-metered"))
        let payload = CodexBarCLI.makeCostPayload(provider: .grok, snapshot: snapshot, error: nil)
        #expect(payload.provenance == CostProvenance.vendorMetered.rawValue)
        #expect(payload.meteredCostUSD == 1)
        #expect(payload.coverage?.priced == 1)
        #expect(payload.coverage?.unpriced == 1)
        let json = try Self.jsonObject(payload)
        #expect(json["costLabel"] as? String == "Grok CLI recorded spend (not a bill)")
        #expect(json["costCoverageLabel"] as? String == "Partial recorded spend")

        let usage = UsageSnapshot(primary: nil, secondary: nil, costUsage: snapshot, updatedAt: now)
        let history = try #require(CLIRenderer.liveHistoryLine(provider: .grok, snapshot: usage, useColor: false))
        #expect(history.contains("Grok CLI recorded spend (not a bill)"))
        #expect(history.contains("Partial recorded spend"))
        #expect(history.contains("Partial local history"))
    }

    @Test(arguments: [true, false])
    func `Grok cost labels remain explicit while unpriced usage history stays token only`(
        allTurnsPriced: Bool) throws
    {
        let now = Date()
        let date = try #require(GrokLocalSessionScanner.dayKey(for: now, calendar: .current))
        let cost: Double? = allTurnsPriced ? 2 : nil
        let snapshot = CostUsageTokenSnapshot(
            sessionTokens: 300,
            sessionCostUSD: cost,
            last30DaysTokens: 300,
            last30DaysCostUSD: cost,
            historyCoverageIsEstablished: true,
            historyLabel: allTurnsPriced ? nil : "Partial local history",
            meteredCostUSD: cost,
            costProvenance: allTurnsPriced ? .vendorMetered : .unknown,
            daily: [.init(
                date: date,
                inputTokens: nil,
                outputTokens: nil,
                totalTokens: 300,
                requestCount: 2,
                costUSD: cost,
                modelsUsed: nil,
                modelBreakdowns: nil,
                unpricedRequestCount: allTurnsPriced ? 0 : 2,
                pricedRequestCount: allTurnsPriced ? 2 : 0)],
            updatedAt: now)

        let text = CodexBarCLI.renderCostText(provider: .grok, snapshot: snapshot, useColor: false)
        #expect(text.contains("Grok CLI recorded spend (not a bill)"))
        #expect(text.contains("Partial recorded spend") == !allTurnsPriced)
        #expect(!text.contains("Partial estimate"))
        #expect(!text.contains("API-rate estimate"))
        #expect(!text.contains("invoice"))
        #expect(!text.contains("$0.00"))
        let payload = CodexBarCLI.makeCostPayload(provider: .grok, snapshot: snapshot, error: nil)
        let json = try Self.jsonObject(payload)
        #expect(json["costLabel"] as? String == "Grok CLI recorded spend (not a bill)")
        #expect(json["costCoverageLabel"] as? String == (allTurnsPriced ? nil : "Partial recorded spend"))
        #expect(payload.coverage?.priced == (allTurnsPriced ? 2 : 0))
        #expect(payload.coverage?.unpriced == (allTurnsPriced ? 0 : 2))
        #expect(payload.coverage?.estimated == 0)
        #expect(payload.last30DaysCostUSD == cost)

        let usage = UsageSnapshot(primary: nil, secondary: nil, costUsage: snapshot, updatedAt: now)
        let history = try #require(CLIRenderer.liveHistoryLine(provider: .grok, snapshot: usage, useColor: false))
        #expect(history.contains("Grok CLI recorded spend (not a bill)") == allTurnsPriced)
        #expect(!history.contains("Partial recorded spend"))
        if !allTurnsPriced {
            #expect(history == "Partial local history: 300 tokens")
        }

        let other = try Self.jsonObject(CodexBarCLI.makeCostPayload(provider: .codex, snapshot: snapshot, error: nil))
        #expect(other["costLabel"] == nil)
        #expect(other["costCoverageLabel"] == nil)
    }

    private static func jsonObject(_ payload: CostPayload) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(payload)) as? [String: Any])
    }
}
