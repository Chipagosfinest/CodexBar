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

        let usage = UsageSnapshot(primary: nil, secondary: nil, costUsage: snapshot, updatedAt: now)
        let history = try #require(CLIRenderer.liveHistoryLine(provider: .grok, snapshot: usage, useColor: false))
        #expect(history.contains("Grok CLI recorded spend · not a bill"))
        #expect(history.contains("Partial local history"))
    }
}
