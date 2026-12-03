import Foundation

/// One local-calendar day of Grok session-token activity.
public struct GrokLocalDailyBucket: Sendable, Equatable {
    public let date: String
    public let totalTokens: Int
    public let sessionCount: Int
    public let models: [String]
    public let costUSD: Double?
    public let pricedRequestCount: Int
    public let unpricedRequestCount: Int

    public init(
        date: String,
        totalTokens: Int,
        sessionCount: Int,
        models: [String],
        costUSD: Double? = nil,
        pricedRequestCount: Int = 0,
        unpricedRequestCount: Int? = nil)
    {
        self.date = date
        self.totalTokens = totalTokens
        self.sessionCount = sessionCount
        self.models = models
        self.costUSD = costUSD
        self.pricedRequestCount = pricedRequestCount
        self.unpricedRequestCount = unpricedRequestCount ?? sessionCount
    }
}

/// Aggregated stats from local `~/.grok/sessions/<encoded_cwd>/<session_id>/` usage files.
/// Used as a local fallback view when the JSON-RPC billing call is unavailable.
public struct GrokLocalSessionSummary: Sendable {
    public let sessionCount: Int
    public let totalTokens: Int
    public let lastSessionAt: Date?
    public let primaryModel: String?
    public let models: [String]
    public let daily: [GrokLocalDailyBucket]
    public let scannedAt: Date

    public init(
        sessionCount: Int,
        totalTokens: Int,
        lastSessionAt: Date?,
        primaryModel: String?,
        models: [String],
        daily: [GrokLocalDailyBucket] = [],
        scannedAt: Date = .init())
    {
        self.sessionCount = sessionCount
        self.totalTokens = totalTokens
        self.lastSessionAt = lastSessionAt
        self.primaryModel = primaryModel
        self.models = models
        self.daily = daily
        self.scannedAt = scannedAt
    }

    /// Only positive vendor-recorded ticks supply dollars; quota credits never establish a price.
    public func toCostUsageTokenSnapshot(historyDays: Int) -> CostUsageTokenSnapshot? {
        let entries = self.daily.map { bucket in
            CostUsageDailyReport.Entry(
                date: bucket.date,
                inputTokens: nil,
                outputTokens: nil,
                totalTokens: bucket.totalTokens,
                requestCount: bucket.pricedRequestCount + bucket.unpricedRequestCount,
                costUSD: bucket.costUSD,
                modelsUsed: bucket.models.isEmpty ? nil : bucket.models,
                modelBreakdowns: nil,
                unpricedRequestCount: bucket.unpricedRequestCount,
                pricedRequestCount: bucket.pricedRequestCount)
        }
        guard !entries.isEmpty else { return nil }
        let todayKey = GrokLocalSessionScanner.dayKey(for: self.scannedAt, calendar: .current)
        let today = todayKey.flatMap { key in self.daily.first { $0.date == key } }
        let cost = Self.recordedCostTotal(self.daily.compactMap(\.costUSD))
        let hasUnpriced = self.daily.contains { $0.unpricedRequestCount > 0 }
        return CostUsageTokenSnapshot(
            sessionTokens: today?.totalTokens,
            sessionCostUSD: today?.costUSD,
            last30DaysTokens: self.totalTokens,
            last30DaysCostUSD: cost,
            historyDays: historyDays,
            // The scan completed; unpriced counts and the label describe cost coverage separately.
            historyCoverageIsEstablished: true,
            historyLabel: hasUnpriced ? "Partial local history" : nil,
            meteredCostUSD: cost,
            costProvenance: cost != nil ? .vendorMetered : .unknown,
            daily: entries,
            updatedAt: self.scannedAt)
    }

    package static func recordedCostTotal(_ costs: [Double]) -> Double? {
        guard !costs.isEmpty else { return nil }
        var total = Decimal.zero
        for cost in costs {
            var amount = Decimal(cost)
            var sum = Decimal.zero
            guard NSDecimalAdd(&sum, &total, &amount, .plain) == .noError else { return nil }
            total = sum
        }
        return NSDecimalNumber(decimal: total).doubleValue
    }
}

public enum GrokLocalSessionScanner {
    public static let defaultLookbackDays = 30

    /// Walk `~/.grok/sessions/<encoded_cwd>/<session_id>/` and aggregate stats. `usage.json` records every turn, so
    /// it is preferred; `signals.json` only keeps a session-level figure and drops most tokens after compaction.
    public static func summarize(
        env: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default,
        lookbackDays: Int = defaultLookbackDays,
        now: Date = .init()) -> GrokLocalSessionSummary
    {
        let root = GrokCredentialsStore.grokHomeURL(env: env, fileManager: fileManager)
            .appendingPathComponent("sessions", isDirectory: true)
        let rootEnum = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles])

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let lookbackCutoff = calendar.date(byAdding: .day, value: -(max(1, lookbackDays) - 1), to: today) ?? today
        let lookbackEnd = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        var sessionCount = 0
        var totalTokens = 0
        var lastSessionAt: Date?
        var modelCounts: [String: Int] = [:]
        var dailyTokens: [String: Int] = [:]
        var dailySessions: [String: Int] = [:]
        var dailyModels: [String: [String: Int]] = [:]
        var dailyCosts: [String: RecordedCost] = [:]

        while let rootEnum, let sessionURL = rootEnum.nextObject() as? URL {
            guard rootEnum.level == 2 else { continue }
            // Session artifacts can be large; only the session's own usage files describe its usage.
            rootEnum.skipDescendants()
            guard (try? sessionURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            if let turns = Self.usageTurns(in: sessionURL, notBefore: lookbackCutoff) {
                let turnsInWindow = turns.filter { $0.endedAt >= lookbackCutoff && $0.endedAt < lookbackEnd }
                guard !turnsInWindow.isEmpty else { continue }
                sessionCount += 1
                var sessionDays = Set<String>()
                for turn in turnsInWindow {
                    totalTokens += turn.totalTokens
                    if turn.endedAt > (lastSessionAt ?? Date.distantPast) {
                        lastSessionAt = turn.endedAt
                    }
                    for model in turn.models {
                        modelCounts[model, default: 0] += 1
                    }
                    guard let day = Self.dayKey(for: turn.endedAt, calendar: calendar) else { continue }
                    dailyTokens[day, default: 0] += turn.totalTokens
                    dailyCosts[day, default: RecordedCost()].add(turn.costUsdTicks)
                    sessionDays.insert(day)
                    for model in turn.models {
                        dailyModels[day, default: [:]][model, default: 0] += 1
                    }
                }
                for day in sessionDays {
                    dailySessions[day, default: 0] += 1
                }
                continue
            }

            let url = sessionURL.appendingPathComponent("signals.json")
            let attrs = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            let mtime = attrs?.contentModificationDate ?? Date.distantPast
            guard mtime >= lookbackCutoff, mtime < lookbackEnd,
                  let data = try? Data(contentsOf: url),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { continue }

            sessionCount += 1
            let beforeCompaction = (json["totalTokensBeforeCompaction"] as? Int) ?? 0
            let contextUsed = (json["contextTokensUsed"] as? Int) ?? 0
            let sessionTokens = beforeCompaction + contextUsed
            totalTokens += sessionTokens

            if mtime > (lastSessionAt ?? Date.distantPast) {
                lastSessionAt = mtime
            }

            var sessionModels: [String] = []
            if let primary = (json["primaryModelId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !primary.isEmpty
            {
                modelCounts[primary, default: 0] += 1
                sessionModels.append(primary)
            }
            if let models = json["modelsUsed"] as? [String] {
                for model in models {
                    let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        modelCounts[trimmed, default: 0] += 1
                        sessionModels.append(trimmed)
                    }
                }
            }

            if let day = Self.dayKey(for: mtime, calendar: calendar) {
                dailyTokens[day, default: 0] += sessionTokens
                dailySessions[day, default: 0] += 1
                // Signals have no per-turn prices. Retain an unpriced observation, not a completed-turn claim.
                dailyCosts[day, default: RecordedCost()].add(nil)
                for model in sessionModels {
                    dailyModels[day, default: [:]][model, default: 0] += 1
                }
            }
        }

        let sortedModels = modelCounts.sorted { $0.value > $1.value }.map(\.key)
        let daily = dailyTokens.keys.sorted().map { day in
            let models = (dailyModels[day] ?? [:]).sorted { $0.value > $1.value }.map(\.key)
            return GrokLocalDailyBucket(
                date: day,
                totalTokens: dailyTokens[day] ?? 0,
                sessionCount: dailySessions[day] ?? 0,
                models: models,
                costUSD: dailyCosts[day]?.costUSD,
                pricedRequestCount: dailyCosts[day]?.priced ?? 0,
                unpricedRequestCount: dailyCosts[day]?.unpriced ?? 0)
        }
        return GrokLocalSessionSummary(
            sessionCount: sessionCount,
            totalTokens: totalTokens,
            lastSessionAt: lastSessionAt,
            primaryModel: sortedModels.first,
            models: sortedModels,
            daily: daily,
            scannedAt: now)
    }

    private struct UsageTurn {
        let endedAt: Date
        let totalTokens: Int
        let models: [String]
        let costUsdTicks: Int64?
    }

    private struct RecordedCost {
        var ticks = Decimal.zero
        var priced = 0
        var unpriced = 0

        mutating func add(_ value: Int64?) {
            guard let value else {
                self.unpriced += 1
                return
            }
            var amount = Decimal(value)
            var sum = Decimal.zero
            guard NSDecimalAdd(&sum, &self.ticks, &amount, .plain) == .noError else {
                self.unpriced += 1
                return
            }
            self.ticks = sum
            self.priced += 1
        }

        var costUSD: Double? {
            guard self.priced > 0 else { return nil }
            var ticks = self.ticks
            var scale = Decimal(10_000_000_000 as Int64)
            var dollars = Decimal.zero
            guard NSDecimalDivide(&dollars, &ticks, &scale, .plain) == .noError else { return nil }
            return NSDecimalNumber(decimal: dollars).doubleValue
        }
    }

    private static func positiveTicks(_ value: Any?) -> Int64? {
        guard let number = value as? NSNumber,
              // JSON booleans and floating-point representations are not integer ticks.
              ["q", "Q", "i", "I", "s", "S", "l", "L"].contains(String(cString: number.objCType)),
              let ticks = Int64(number.stringValue), ticks > 0
        else { return nil }
        return ticks
    }

    /// Returns nil when `usage.json` is missing, too old for the window, or holds no readable turn.
    private static func usageTurns(in session: URL, notBefore cutoff: Date) -> [UsageTurn]? {
        let url = session.appendingPathComponent("usage.json")
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        guard let modified, modified >= cutoff,
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let records = json["turns"] as? [[String: Any]]
        else { return nil }
        let turns = records.compactMap { record -> UsageTurn? in
            guard let timestamp = record["endedAt"] as? String,
                  let endedAt = CostUsageScanner.dateFromTimestamp(timestamp)
            else { return nil }
            let totalTokens = (record["totalTokens"] as? Int).flatMap { $0 >= 0 ? $0 : nil }
            let usageModels = (record["modelUsage"] as? [String: Any]).map { Array($0.keys) } ?? []
            let primary = (record["primaryModelId"] as? String).map { [$0] } ?? []
            let models = (usageModels.isEmpty ? primary : usageModels)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            return UsageTurn(
                endedAt: endedAt,
                totalTokens: totalTokens ?? 0,
                models: models,
                // Keep malformed token rows visible as unpriced coverage instead of silently dropping dollars.
                costUsdTicks: totalTokens == nil ? nil : Self.positiveTicks(record["costUsdTicks"]))
        }
        return turns.isEmpty ? nil : turns
    }

    public static func summarizeOffMainThread(
        env: [String: String],
        lookbackDays: Int = defaultLookbackDays,
        now: Date = .init()) async throws -> GrokLocalSessionSummary
    {
        try await CostUsageScanExecutor.run { checkCancellation in
            try checkCancellation()
            let summary = Self.summarize(env: env, lookbackDays: lookbackDays, now: now)
            try checkCancellation()
            return summary
        }
    }

    package static func dayKey(for date: Date, calendar: Calendar) -> String? {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = components.year, let month = components.month, let day = components.day else {
            return nil
        }
        return CostUsageLocalDay.key(year: year, month: month, day: day)
    }
}
