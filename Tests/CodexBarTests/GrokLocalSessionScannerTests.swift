import Foundation
import Testing
@testable import CodexBarCore

struct GrokLocalSessionScannerTests {
    @Test(arguments: [1, 7, 30])
    func `scan totals cover only the advertised local calendar days`(days: Int) throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("grok-window-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_787_079_600))
        let now = today.addingTimeInterval(12 * 3600)
        let outside = try #require(calendar.date(byAdding: .day, value: -days, to: today))
        let first = try #require(calendar.date(byAdding: .day, value: -(days - 1), to: today))
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: today))
        let dates = [
            outside.addingTimeInterval(18 * 3600),
            first.addingTimeInterval(3600),
            today.addingTimeInterval(2 * 3600),
            tomorrow.addingTimeInterval(3600),
        ]
        for (index, date) in dates.enumerated() {
            let session = home.appendingPathComponent("sessions/project/session-\(index)")
            try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
            try self.writeSignals(
                at: session.appendingPathComponent("signals.json"), tokens: 100, model: "example-model", date: date)
        }

        let summary = GrokLocalSessionScanner.summarize(env: ["GROK_HOME": home.path], lookbackDays: days, now: now)
        #expect(summary.sessionCount == 2)
        #expect(summary.totalTokens == 200)
        let snapshot = try #require(summary.toCostUsageTokenSnapshot(historyDays: days))
        #expect(snapshot.summary(forLastDays: days, calendar: calendar).totalTokens == snapshot.last30DaysTokens)
    }

    @Test
    func `daily buckets stay local and never invent dollars`() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("grok-session-scan-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let cwd = root.appendingPathComponent("sessions/%2Ftmp%2Fdemo", isDirectory: true)
        let first = cwd.appendingPathComponent("session-a", isDirectory: true)
        let second = cwd.appendingPathComponent("session-b", isDirectory: true)
        try FileManager.default.createDirectory(at: first, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)

        let calendar = Calendar.current
        let newer = Date(timeIntervalSince1970: 1_787_079_600)
        let older = try #require(calendar.date(byAdding: .day, value: -1, to: newer))
        try self.writeSignals(
            at: first.appendingPathComponent("signals.json"),
            tokens: 100,
            model: "grok-4.6",
            date: older)
        try self.writeSignals(
            at: second.appendingPathComponent("signals.json"),
            tokens: 250,
            model: "grok-4.6",
            date: newer)

        let summary = GrokLocalSessionScanner.summarize(
            env: ["GROK_HOME": root.path],
            lookbackDays: 7,
            now: newer)
        #expect(summary.sessionCount == 2)
        #expect(summary.totalTokens == 350)
        #expect(summary.daily.map(\.totalTokens) == [100, 250])
        #expect(summary.daily.map(\.sessionCount) == [1, 1])
        #expect(Set(summary.daily.map(\.date)).count == 2)

        let snapshot = try #require(summary.toCostUsageTokenSnapshot(historyDays: 7))
        #expect(snapshot.last30DaysTokens == 350)
        #expect(snapshot.last30DaysCostUSD == nil)
        #expect(snapshot.daily.allSatisfy { $0.costUSD == nil })
        #expect(snapshot.costProvenance == .unknown)
        #expect(snapshot.sessionTokens == 250)
    }

    @Test
    func `usage file turns count tokens the signals file has compacted away`() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("grok-usage-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let session = home.appendingPathComponent("sessions/project/session-a")
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        let now = Date(timeIntervalSince1970: 1_787_079_600)
        try self.writeSignals(
            at: session.appendingPathComponent("signals.json"),
            tokens: 100,
            model: "grok-fixture-primary",
            date: now)
        try self.writeUsage(
            in: session,
            turns: [(now, 4000, "grok-fixture-primary"), (now, 1000, "grok-fixture-secondary")],
            modified: now)

        let summary = GrokLocalSessionScanner.summarize(env: ["GROK_HOME": home.path], lookbackDays: 7, now: now)

        #expect(summary.sessionCount == 1)
        #expect(summary.totalTokens == 5000)
        #expect(summary.daily.map(\.sessionCount) == [1])
        #expect(Set(summary.models) == ["grok-fixture-primary", "grok-fixture-secondary"])
    }

    @Test
    func `usage file turns land on the day they ended and respect the window`() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("grok-days-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let session = home.appendingPathComponent("sessions/project/session-a")
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        let calendar = Calendar.current
        let now = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_787_079_600)).addingTimeInterval(12 * 3600)
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: now))
        let outside = try #require(calendar.date(byAdding: .day, value: -7, to: now))
        try self.writeUsage(
            in: session,
            turns: [
                (outside, 9000, "grok-fixture-secondary"),
                (yesterday, 300, "grok-fixture-primary"),
                (now, 200, "grok-fixture-primary"),
            ],
            modified: now)

        let summary = GrokLocalSessionScanner.summarize(env: ["GROK_HOME": home.path], lookbackDays: 7, now: now)

        #expect(summary.totalTokens == 500)
        #expect(summary.daily.map(\.totalTokens) == [300, 200])
        #expect(summary.daily.map(\.sessionCount) == [1, 1])
        #expect(summary.sessionCount == 1)
        #expect(summary.lastSessionAt.map { abs($0.timeIntervalSince(now)) < 1 } == true)
        #expect(!summary.models.contains("grok-fixture-secondary"))
        let snapshot = try #require(summary.toCostUsageTokenSnapshot(historyDays: 7))
        #expect(snapshot.daily.map(\.costUSD) == [1, 1])
        #expect(snapshot.last30DaysCostUSD == 2)
        #expect(snapshot.sessionCostUSD == 1)
    }

    @Test
    func `completed turns outside the window do not count a fresh signals snapshot again`() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("grok-window-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let session = home.appendingPathComponent("sessions/project/session-a")
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        let now = Date(timeIntervalSince1970: 1_787_079_600)
        let outside = try #require(Calendar.current.date(byAdding: .day, value: -7, to: now))
        try self.writeSignals(
            at: session.appendingPathComponent("signals.json"), tokens: 100, model: "grok-test", date: now)
        try self.writeUsage(in: session, turns: [(outside, 5000, "grok-test")], modified: now)

        let summary = GrokLocalSessionScanner.summarize(env: ["GROK_HOME": home.path], lookbackDays: 7, now: now)

        #expect(summary.totalTokens == 0)
        #expect(summary.sessionCount == 0)
        #expect(summary.daily.isEmpty)
    }

    @Test
    func `positive vendor ticks publish recorded dollars and provenance`() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("grok-cost-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let session = home.appendingPathComponent("sessions/project/session-a")
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        let now = Date(timeIntervalSince1970: 1_787_079_600)
        try self.writeUsage(in: session, turns: [(now, 200, "grok-fixture-primary")], modified: now)

        let summary = GrokLocalSessionScanner.summarize(env: ["GROK_HOME": home.path], lookbackDays: 7, now: now)
        let snapshot = try #require(summary.toCostUsageTokenSnapshot(historyDays: 7))

        #expect(snapshot.last30DaysTokens == 200)
        #expect(snapshot.sessionCostUSD == 1)
        #expect(snapshot.last30DaysCostUSD == 1)
        #expect(snapshot.meteredCostUSD == 1)
        #expect(snapshot.costProvenance == .vendorMetered)
        let day = try #require(snapshot.daily.first)
        #expect(day.costUSD == 1)
        #expect(day.pricedRequestCount == 1)
        #expect(day.unpricedRequestCount == 0)
        #expect(snapshot.historyCoverageIsEstablished)
    }

    @Test(arguments: [
        nil,
        "0",
        #""10000000000""#,
        "1.0",
        "1.5",
        "1e10",
        "-1",
        "null",
        "true",
        "false",
        #""NaN""#,
        #""Infinity""#,
        "[]",
        "{}",
        "1e100",
        "9223372036854775808",
        "18446744073709551616",
    ] as [String?])
    func `absent zero malformed and overflowing vendor ticks remain unpriced`(ticks: String?) throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("grok-unpriced-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let session = home.appendingPathComponent("sessions/project/session-a")
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        let now = Date(timeIntervalSince1970: 1_787_079_600)
        try self.writeUsageWithCosts(in: session, ticks: [ticks], date: now)

        let summary = GrokLocalSessionScanner.summarize(env: ["GROK_HOME": home.path], lookbackDays: 7, now: now)
        let snapshot = try #require(summary.toCostUsageTokenSnapshot(historyDays: 7))
        let day = try #require(snapshot.daily.first)

        #expect(snapshot.last30DaysTokens == 200)
        #expect(snapshot.sessionCostUSD == nil)
        #expect(snapshot.last30DaysCostUSD == nil)
        #expect(snapshot.meteredCostUSD == nil)
        #expect(snapshot.costProvenance == .unknown)
        #expect(day.costUSD == nil)
        #expect(day.pricedRequestCount == 0)
        #expect(day.unpricedRequestCount == 1)
        #expect(day.coverageCounts.priced == 0)
        #expect(day.coverageCounts.unpriced == 1)
        #expect(snapshot.historyCoverageIsEstablished)
        #expect(snapshot.historyLabel?.localizedCaseInsensitiveContains("partial") == true)
    }

    @Test(arguments: [nil, "-1", #""invalid""#] as [String?])
    func `valid ticks with missing or invalid tokens keep mixed history partial`(tokens: String?) throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("grok-invalid-tokens-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let session = home.appendingPathComponent("sessions/project/session-a")
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        let now = Date(timeIntervalSince1970: 1_787_079_600)
        let timestamp = ISO8601DateFormatter().string(from: now)
        let tokenField = tokens.map { ",\"totalTokens\":\($0)" } ?? ""
        let contents = """
        {"turns":[
          {"endedAt":"\(timestamp)","totalTokens":200,"costUsdTicks":10000000000},
          {"endedAt":"\(timestamp)"\(tokenField),"costUsdTicks":10000000000}
        ]}
        """
        let url = session.appendingPathComponent("usage.json")
        try contents.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: url.path)

        let summary = GrokLocalSessionScanner.summarize(env: ["GROK_HOME": home.path], lookbackDays: 7, now: now)
        let snapshot = try #require(summary.toCostUsageTokenSnapshot(historyDays: 7))
        let day = try #require(snapshot.daily.first)

        #expect(snapshot.last30DaysTokens == 200)
        #expect(snapshot.last30DaysCostUSD == 1)
        #expect(day.requestCount == 2)
        #expect(day.pricedRequestCount == 1)
        #expect(day.unpricedRequestCount == 1)
        #expect(snapshot.historyLabel == "Partial local history")
    }

    @Test
    func `tiny vendor ticks retain their decimal scale when aggregated`() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("grok-small-cost-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let session = home.appendingPathComponent("sessions/project/session-a")
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        let now = Date(timeIntervalSince1970: 1_787_079_600)
        try self.writeUsageWithCosts(in: session, ticks: ["1", "2"], date: now)

        let summary = GrokLocalSessionScanner.summarize(env: ["GROK_HOME": home.path], lookbackDays: 7, now: now)
        let snapshot = try #require(summary.toCostUsageTokenSnapshot(historyDays: 7))
        let total = try #require(snapshot.last30DaysCostUSD)
        #expect(abs(total - 0.0000000003) < 0.000000000000001)
        #expect(snapshot.daily.first?.pricedRequestCount == 2)
        #expect(snapshot.daily.first?.unpricedRequestCount == 0)
    }

    @Test
    func `valid ticks aggregate safely beyond the signed integer range`() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("grok-large-cost-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let session = home.appendingPathComponent("sessions/project/session-a")
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        let now = Date(timeIntervalSince1970: 1_787_079_600)
        try self.writeUsageWithCosts(in: session, ticks: ["9223372036854775807", "9223372036854775807"], date: now)

        let summary = GrokLocalSessionScanner.summarize(env: ["GROK_HOME": home.path], lookbackDays: 7, now: now)
        let snapshot = try #require(summary.toCostUsageTokenSnapshot(historyDays: 7))
        let total = try #require(snapshot.last30DaysCostUSD)
        #expect(abs(total - 1_844_674_407.3709551614) < 0.000001)
        #expect(snapshot.daily.first?.pricedRequestCount == 2)
        #expect(snapshot.daily.first?.unpricedRequestCount == 0)
    }

    @Test
    func `mixed vendor costs preserve a subtotal and mark daily coverage partial`() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("grok-partial-cost-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let session = home.appendingPathComponent("sessions/project/session-a")
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        let now = Date(timeIntervalSince1970: 1_787_079_600)
        try self.writeUsageWithCosts(in: session, ticks: ["10000000000", nil, "0"], date: now)

        let summary = GrokLocalSessionScanner.summarize(env: ["GROK_HOME": home.path], lookbackDays: 7, now: now)
        let snapshot = try #require(summary.toCostUsageTokenSnapshot(historyDays: 7))
        let day = try #require(snapshot.daily.first)
        #expect(snapshot.last30DaysCostUSD == 1)
        #expect(snapshot.sessionCostUSD == 1)
        #expect(snapshot.meteredCostUSD == 1)
        #expect(snapshot.costProvenance == .vendorMetered)
        #expect(day.costUSD == 1)
        #expect(day.pricedRequestCount == 1)
        #expect(day.unpricedRequestCount == 2)
        #expect(day.coverageCounts.priced == 1)
        #expect(day.coverageCounts.unpriced == 2)
        // The scan covered this history; per-turn counts and the label describe incomplete pricing.
        #expect(snapshot.historyCoverageIsEstablished)
        #expect(snapshot.historyLabel?.localizedCaseInsensitiveContains("partial") == true)
    }

    @Test
    func `unpriced usage days preserve window subtotal without borrowing a model estimate`() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("grok-unpriced-day-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let pricedSession = home.appendingPathComponent("sessions/project/session-priced")
        let unpricedSession = home.appendingPathComponent("sessions/project/session-unpriced")
        try FileManager.default.createDirectory(at: pricedSession, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: unpricedSession, withIntermediateDirectories: true)
        let now = Date(timeIntervalSince1970: 1_787_079_600)
        let yesterday = try #require(Calendar.current.date(byAdding: .day, value: -1, to: now))
        try self.writeUsageWithCosts(in: pricedSession, ticks: ["12500000000"], date: yesterday)
        try self.writeUsageWithCosts(in: unpricedSession, ticks: [nil, "0"], date: now)

        let summary = GrokLocalSessionScanner.summarize(env: ["GROK_HOME": home.path], lookbackDays: 7, now: now)
        let snapshot = try #require(summary.toCostUsageTokenSnapshot(historyDays: 7))
        let unpricedDay = try #require(snapshot.daily.last)

        #expect(snapshot.last30DaysTokens == 600)
        #expect(snapshot.last30DaysCostUSD == 1.25)
        #expect(snapshot.meteredCostUSD == 1.25)
        #expect(snapshot.sessionTokens == 400)
        #expect(snapshot.sessionCostUSD == nil)
        #expect(snapshot.daily.map(\.costUSD) == [1.25, nil])
        #expect(unpricedDay.requestCount == 2)
        #expect(unpricedDay.pricedRequestCount == 0)
        #expect(unpricedDay.unpricedRequestCount == 2)
        #expect(unpricedDay.modelBreakdowns == nil)
        #expect(snapshot.costProvenance == .vendorMetered)
        #expect(snapshot.historyLabel?.localizedCaseInsensitiveContains("partial") == true)
    }

    @Test
    func `nonfinite JSON number falls back to unpriced signals without inventing zero dollars`() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("grok-nonfinite-cost-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let session = home.appendingPathComponent("sessions/project/session-a")
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        let now = Date(timeIntervalSince1970: 1_787_079_600)
        try self.writeSignals(
            at: session.appendingPathComponent("signals.json"),
            tokens: 100,
            model: "grok-fixture-primary",
            date: now)
        // Bare NaN is invalid JSON, so the whole document is unreadable rather than a readable unpriced turn.
        try self.writeUsageWithCosts(in: session, ticks: ["NaN"], date: now)

        let summary = GrokLocalSessionScanner.summarize(env: ["GROK_HOME": home.path], lookbackDays: 7, now: now)
        let snapshot = try #require(summary.toCostUsageTokenSnapshot(historyDays: 7))

        #expect(summary.totalTokens == 100)
        #expect(snapshot.last30DaysCostUSD == nil)
        #expect(snapshot.sessionCostUSD == nil)
        #expect(snapshot.meteredCostUSD == nil)
        #expect(snapshot.daily.first?.unpricedRequestCount == 1)
        #expect(snapshot.costProvenance == .unknown)
        #expect(snapshot.historyLabel?.localizedCaseInsensitiveContains("partial") == true)
    }

    @Test
    func `signals only history beside recorded costs remains unpriced`() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("grok-signals-cost-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let pricedSession = home.appendingPathComponent("sessions/project/session-priced")
        let unpricedSession = home.appendingPathComponent("sessions/project/session-unpriced")
        try FileManager.default.createDirectory(at: pricedSession, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: unpricedSession, withIntermediateDirectories: true)
        let now = Date(timeIntervalSince1970: 1_787_079_600)
        let yesterday = try #require(Calendar.current.date(byAdding: .day, value: -1, to: now))
        try self.writeUsageWithCosts(in: pricedSession, ticks: ["10000000000"], date: yesterday)
        try self.writeSignals(
            at: unpricedSession.appendingPathComponent("signals.json"),
            tokens: 100,
            model: "grok-fixture-primary",
            date: now)

        let summary = GrokLocalSessionScanner.summarize(env: ["GROK_HOME": home.path], lookbackDays: 7, now: now)
        let snapshot = try #require(summary.toCostUsageTokenSnapshot(historyDays: 7))
        #expect(snapshot.last30DaysCostUSD == 1)
        #expect(snapshot.sessionCostUSD == nil)
        #expect(snapshot.last30DaysTokens == 300)
        #expect(snapshot.daily.map(\.costUSD) == [1, nil])
        #expect(snapshot.daily.map(\.pricedRequestCount) == [1, 0])
        #expect(snapshot.daily.last?.unpricedRequestCount == 1)
        // Signals leave pricing unknown without making the completed local scan itself incomplete.
        #expect(snapshot.historyCoverageIsEstablished)
        #expect(snapshot.historyLabel?.localizedCaseInsensitiveContains("partial") == true)
    }

    /// Raw literals keep malformed numeric types and out-of-range integers intact in the JSON fixture.
    private func writeUsageWithCosts(in session: URL, ticks: [String?], date: Date) throws {
        let timestamp = ISO8601DateFormatter().string(from: date)
        let records = ticks.map { ticks in
            let costField = ticks.map { ",\"costUsdTicks\":\($0)" } ?? ""
            return """
            {"endedAt":"\(timestamp)","totalTokens":200,"primaryModelId":"grok-fixture-primary"\(costField)}
            """
        }
        let contents = "{\"turns\":[\(records.joined(separator: ","))]}"
        let url = session.appendingPathComponent("usage.json")
        try contents.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    @Test(arguments: ["not json", #"{"session":{}}"#, #"{"turns":[]}"#, #"{"turns":[{"totalTokens":5}]}"#])
    func `unusable usage file falls back to the signals file`(contents: String) throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("grok-fallback-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let session = home.appendingPathComponent("sessions/project/session-a")
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        let now = Date(timeIntervalSince1970: 1_787_079_600)
        try self.writeSignals(
            at: session.appendingPathComponent("signals.json"),
            tokens: 100,
            model: "grok-fixture-primary",
            date: now)
        try contents.write(to: session.appendingPathComponent("usage.json"), atomically: true, encoding: .utf8)

        let summary = GrokLocalSessionScanner.summarize(env: ["GROK_HOME": home.path], lookbackDays: 7, now: now)

        #expect(summary.sessionCount == 1)
        #expect(summary.totalTokens == 100)
    }

    /// Mirrors a real grok CLI `usage.json`, including its microsecond `endedAt` format.
    private func writeUsage(in session: URL, turns: [(Date, Int, String)], modified: Date) throws {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'176+00:00'"
        let records: [[String: Any]] = turns.enumerated().map { index, turn in
            [
                "turnNumber": index + 1,
                "endedAt": formatter.string(from: turn.0),
                "totalTokens": turn.1,
                "costUsdTicks": 10_000_000_000,
                "primaryModelId": turn.2,
                "modelUsage": [turn.2: ["totalTokens": turn.1, "costUsdTicks": 10_000_000_000]],
            ]
        }
        let url = session.appendingPathComponent("usage.json")
        let data = try JSONSerialization.data(withJSONObject: ["sessionId": "session-a", "turns": records])
        try data.write(to: url)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
    }

    @Test
    func `idle days do not reuse yesterday as today`() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("grok-session-idle-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = root.appendingPathComponent("sessions/%2Ftmp%2Fdemo/session-a", isDirectory: true)
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        let calendar = Calendar.current
        let yesterday = Date(timeIntervalSince1970: 1_787_079_600)
        let today = try #require(calendar.date(byAdding: .day, value: 1, to: yesterday))
        try self.writeSignals(
            at: session.appendingPathComponent("signals.json"),
            tokens: 100,
            model: "grok-4.6",
            date: yesterday)
        let summary = GrokLocalSessionScanner.summarize(
            env: ["GROK_HOME": root.path],
            lookbackDays: 7,
            now: today)
        let snapshot = try #require(summary.toCostUsageTokenSnapshot(historyDays: 7))
        #expect(snapshot.last30DaysTokens == 100)
        #expect(snapshot.sessionTokens == nil)
    }

    @Test
    func `only session root signals contribute to local usage`() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("grok-layout-\(UUID())")
        defer { try? FileManager.default.removeItem(at: home) }
        let session = home.appendingPathComponent("sessions/project/session")
        let nested = session.appendingPathComponent("artifacts/nested-session")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let now = Date(timeIntervalSince1970: 1_787_079_600)
        try self.writeSignals(
            at: session.appendingPathComponent("signals.json"),
            tokens: 100,
            model: "example-model",
            date: now)
        try self.writeSignals(
            at: nested.appendingPathComponent("signals.json"),
            tokens: 900,
            model: "artifact-model",
            date: now)
        try Data("unrelated".utf8).write(to: home.appendingPathComponent("sessions/project/unrelated.txt"))

        let fileManager = GrokScanRecordingFileManager()
        let summary = GrokLocalSessionScanner.summarize(
            env: ["GROK_HOME": home.path], fileManager: fileManager, now: now)
        #expect(summary.sessionCount == 1)
        #expect(summary.totalTokens == 100)
        #expect(summary.lastSessionAt == now)
        #expect(summary.primaryModel == "example-model")
        #expect(summary.models == ["example-model"])
        #expect(summary.scannedAt == now)
        let day = try #require(GrokLocalSessionScanner.dayKey(for: now, calendar: .current))
        #expect(summary.daily == [GrokLocalDailyBucket(
            date: day, totalTokens: 100, sessionCount: 1, models: ["example-model"])])
        #expect(Set(fileManager.visitedNames) == ["project", "session", "unrelated.txt"])
    }

    @Test(arguments: ["missing", "empty", "unavailable"])
    func `empty homes do not publish a spend snapshot`(state: String) throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("grok-session-empty-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        if state != "missing" {
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent("sessions"), withIntermediateDirectories: true)
        }
        let fileManager = GrokScanRecordingFileManager()
        fileManager.refusesEnumeration = state == "unavailable"
        let now = Date(timeIntervalSince1970: 1_787_079_600)
        let summary = GrokLocalSessionScanner.summarize(
            env: ["GROK_HOME": root.path],
            fileManager: fileManager,
            lookbackDays: 7,
            now: now)
        #expect(summary.sessionCount == 0)
        #expect(summary.totalTokens == 0)
        #expect(summary.lastSessionAt == nil)
        #expect(summary.primaryModel == nil)
        #expect(summary.models.isEmpty)
        #expect(summary.daily.isEmpty)
        #expect(summary.scannedAt == now)
        #expect(summary.toCostUsageTokenSnapshot(historyDays: 7) == nil)
    }

    @Test
    func `local scan clock wins over a stale remote snapshot`() throws {
        let calendar = Calendar.current
        let staleRemoteTime = Date(timeIntervalSince1970: 1_787_079_600)
        let localScanTime = try #require(calendar.date(byAdding: .day, value: 1, to: staleRemoteTime))
        let localDay = try #require(GrokLocalSessionScanner.dayKey(for: localScanTime, calendar: calendar))
        let summary = GrokLocalSessionSummary(
            sessionCount: 1,
            totalTokens: 250,
            lastSessionAt: localScanTime,
            primaryModel: "grok-4.6",
            models: ["grok-4.6"],
            daily: [GrokLocalDailyBucket(
                date: localDay,
                totalTokens: 250,
                sessionCount: 1,
                models: ["grok-4.6"])],
            scannedAt: localScanTime)
        let remote = GrokUsageSnapshot(
            billing: nil,
            credentials: nil,
            localSummary: summary,
            cliVersion: nil,
            updatedAt: staleRemoteTime)

        let snapshot = try #require(remote.toUsageSnapshot().costUsage)
        #expect(snapshot.sessionTokens == 250)
        #expect(snapshot.updatedAt == localScanTime)
    }

    private func writeSignals(at url: URL, tokens: Int, model: String, date: Date) throws {
        let payload: [String: Any] = [
            "contextTokensUsed": tokens,
            "totalTokensBeforeCompaction": 0,
            "primaryModelId": model,
            "modelsUsed": [model],
        ]
        try JSONSerialization.data(withJSONObject: payload).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }
}

private final class GrokScanRecordingFileManager: FileManager, @unchecked Sendable {
    var visitedNames: [String] = []
    var refusesEnumeration = false

    /// The public Swift overlay delegates to this overridable Foundation entry point.
    override func __enumerator(
        at url: URL,
        includingPropertiesForKeys keys: [URLResourceKey]?,
        options mask: FileManager.DirectoryEnumerationOptions = [],
        errorHandler handler: ((URL, Error) -> Bool)? = nil) -> FileManager.DirectoryEnumerator?
    {
        guard !self.refusesEnumeration, let enumerator = super.__enumerator(
            at: url, includingPropertiesForKeys: keys, options: mask, errorHandler: handler)
        else { return nil }
        return GrokScanRecordingEnumerator(base: enumerator) { self.visitedNames.append($0.lastPathComponent) }
    }
}

private final class GrokScanRecordingEnumerator: FileManager.DirectoryEnumerator {
    let base: FileManager.DirectoryEnumerator
    let record: (URL) -> Void

    init(base: FileManager.DirectoryEnumerator, record: @escaping (URL) -> Void) {
        self.base = base
        self.record = record
    }

    override var level: Int {
        self.base.level
    }

    override func nextObject() -> Any? {
        let object = self.base.nextObject()
        if let url = object as? URL { self.record(url) }
        return object
    }

    override func skipDescendants() {
        self.base.skipDescendants()
    }
}
