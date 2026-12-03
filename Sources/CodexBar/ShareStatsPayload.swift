import CodexBarCore
import Foundation

struct ShareStatsProviderPayload: Sendable, Equatable {
    let provider: ProviderInstanceID
    let providerName: String
    let subscriptionName: String?
    let currencyCode: String
    let totalTokens: Int?
    let estimatedCost: Double?
    let coveredDayCount: Int
    let models: [ShareStatsProviderModelPayload]
    let sharedPoolGroupID: String?
    let partnerProviderNames: [String]
    let unpricedTokens: Int?
    let tokensUsedMaxNotSum: Bool
    let unpricedTokensUsedMaxNotSum: Bool
    let grokRecordedCost: Double?
    let grokRecordedCostIsPartial: Bool

    var isSharedPool: Bool {
        self.sharedPoolGroupID != nil && !self.partnerProviderNames.isEmpty
    }

    var displayTitle: String {
        self.partnerProviderNames.reduce(self.providerName) { L("%@ + %@", $0, $1) }
    }

    init(
        provider: ProviderInstanceID,
        providerName: String,
        subscriptionName: String?,
        currencyCode: String,
        totalTokens: Int?,
        estimatedCost: Double?,
        coveredDayCount: Int,
        models: [ShareStatsProviderModelPayload] = [],
        sharedPoolGroupID: String? = nil,
        partnerProviderNames: [String] = [],
        unpricedTokens: Int? = nil,
        tokensUsedMaxNotSum: Bool = false,
        unpricedTokensUsedMaxNotSum: Bool = false,
        grokRecordedCost: Double? = nil,
        grokRecordedCostIsPartial: Bool = false)
    {
        self.provider = provider
        self.providerName = providerName
        self.subscriptionName = subscriptionName
        self.currencyCode = currencyCode
        self.totalTokens = totalTokens
        self.estimatedCost = estimatedCost
        self.coveredDayCount = coveredDayCount
        self.models = models
        self.sharedPoolGroupID = sharedPoolGroupID
        self.partnerProviderNames = partnerProviderNames
        self.unpricedTokens = unpricedTokens
        self.tokensUsedMaxNotSum = tokensUsedMaxNotSum
        self.unpricedTokensUsedMaxNotSum = unpricedTokensUsedMaxNotSum
        self.grokRecordedCost = grokRecordedCost
        self.grokRecordedCostIsPartial = grokRecordedCostIsPartial
    }
}

struct ShareStatsProviderModelPayload: Sendable, Equatable {
    let modelName: String
    let totalTokens: Int
    let estimatedCost: Double?
    var otherModelCount: Int = 0
    var usedMaxNotSum: Bool = false
    var unpricedTokens: Int?
    var hasUnattributedModels: Bool = false
    var hasKnownCost: Bool = false

    var effectiveUnpricedTokens: Int {
        self.unpricedTokens ?? (self.estimatedCost == nil ? self.totalTokens : 0)
    }
}

struct ShareStatsModelPayload: Sendable, Equatable {
    let provider: ProviderInstanceID
    let providerName: String
    let modelName: String
    let currencyCode: String
    let totalTokens: Int?
    let estimatedCost: Double?
}

private struct ShareStatsModelFamilyKey: Hashable {
    let provider: ProviderInstanceID
    let providerName: String
    let modelName: String
    let currencyCode: String
}

struct ShareStatsCurrencyPayload: Sendable, Equatable, Identifiable {
    let currencyCode: String
    let estimatedCost: Double?
    let coveredDayCount: Int
    let isPartial: Bool
    let grokRecordedCost: Double?
    let grokRecordedCostIsPartial: Bool

    init(
        currencyCode: String,
        estimatedCost: Double?,
        coveredDayCount: Int,
        isPartial: Bool = false,
        grokRecordedCost: Double? = nil,
        grokRecordedCostIsPartial: Bool = false)
    {
        self.currencyCode = currencyCode
        self.estimatedCost = estimatedCost
        self.coveredDayCount = coveredDayCount
        self.isPartial = isPartial
        self.grokRecordedCost = grokRecordedCost
        self.grokRecordedCostIsPartial = grokRecordedCostIsPartial
    }

    var id: String {
        self.currencyCode
    }
}

struct ShareStatsPayload: Sendable, Equatable {
    let days: Int
    let periodEnd: Date
    let periodEndTimeZone: TimeZone
    let providers: [ShareStatsProviderPayload]
    let topModels: [ShareStatsModelPayload]
    let currencies: [ShareStatsCurrencyPayload]
    let totalTokens: Int?
    let hasPartialTokens: Bool
    let hasPartialModels: Bool

    init(
        days: Int,
        periodEnd: Date,
        providers: [ShareStatsProviderPayload],
        topModels: [ShareStatsModelPayload],
        currencies: [ShareStatsCurrencyPayload],
        totalTokens: Int?,
        hasPartialTokens: Bool = false,
        hasPartialModels: Bool = false,
        periodEndTimeZone: TimeZone = .current)
    {
        self.days = days
        self.periodEnd = periodEnd
        self.periodEndTimeZone = periodEndTimeZone
        self.providers = providers
        self.topModels = topModels
        self.currencies = currencies
        self.totalTokens = totalTokens
        self.hasPartialTokens = hasPartialTokens
        self.hasPartialModels = hasPartialModels
    }

    var modelRankingDetail: String {
        L("MODELS BY % OF PROVIDER TOKENS")
    }

    var hasShareableData: Bool {
        !self.providers.isEmpty && self.providers.contains { provider in
            provider.totalTokens != nil || provider.estimatedCost != nil
        }
    }
}

struct ShareStatsSubscriptionName: Sendable, Equatable {
    let displayName: String

    private init(displayName: String) {
        self.displayName = displayName
    }

    /// Converts plan-bearing provider identity into a closed, non-identifying share-card value.
    static func from(snapshot: UsageSnapshot?, provider: UsageProvider) -> Self? {
        guard let identity = snapshot?.identity(for: provider.instanceID),
              let rawName = identity.loginMethod,
              !Self.matchesAccountIdentity(rawName, identity: identity)
        else { return nil }

        let key = rawName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let labels = ProviderDescriptorRegistry.descriptor(for: provider).metadata.sharePlanLabels
        guard !key.isEmpty, let displayName = labels[key] else { return nil }
        return Self(displayName: displayName)
    }

    static func first(from snapshots: [UsageSnapshot?], provider: UsageProvider) -> Self? {
        snapshots.lazy.compactMap { Self.from(snapshot: $0, provider: provider) }.first
    }

    private static func matchesAccountIdentity(_ rawName: String, identity: ProviderIdentitySnapshot) -> Bool {
        let candidate = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        return [identity.accountEmail, identity.accountOrganization]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .contains { $0.localizedCaseInsensitiveCompare(candidate) == .orderedSame }
    }
}

enum ShareStatsSanitizer {
    static func providerName(_ rawValue: String) -> String? {
        guard !rawValue.contains("/"), !rawValue.contains("\\"), !rawValue.contains(":") else { return nil }
        return self.safeLabel(rawValue, maximumLength: 72, maximumWords: 8, requireModelShape: false)
    }

    static func modelName(_ rawValue: String) -> String? {
        // Only a terminal public date suffix may contain @; emails still fail the whole-input guard.
        let dateless = rawValue.replacingOccurrences(
            of: #"@\d{8}$"#, with: "", options: .regularExpression)
        guard let value = self.safeLabel(
            dateless, maximumLength: 72, maximumWords: 3, requireModelShape: true)
        else { return nil }
        let normalized = value.lowercased()
        guard !normalized.contains("://"), !normalized.contains("\\") else { return nil }
        let components = normalized.split(separator: "/", omittingEmptySubsequences: false)
        let gateways: Set = [
            "anthropic", "openai", "x-ai", "xai", "google", "bedrock", "openrouter", "vertexai",
            "deepseek", "meta-llama", "meta", "qwen", "mistralai", "amazon", "minimax", "z-ai", "moonshotai",
            "cohere", "perplexity", "microsoft", "cursor",
        ]
        let model: String
        switch components.count {
        case 1: model = normalized
        case 2 where gateways.contains(String(components[0])) && !components[1].isEmpty:
            model = String(components[1])
        default: return nil
        }
        let regionalPrefixes = ["us.", "eu.", "apac.", "global."]
        var name = regionalPrefixes.first { model.hasPrefix($0) }.map {
            String(model.dropFirst($0.count))
        } ?? model
        // Repeatedly remove only known transport decorations, never arbitrary trailing text.
        let suffix = #"(?:-\d{8}|-\d{4}-\d{2}-\d{2}|:free|:online|:nitro|-v\d+:\d+|-latest|-low|-medium|-high|-xhigh)$"#
        while let range = name.range(of: suffix, options: .regularExpression) {
            name.removeSubrange(range)
        }
        if name.hasPrefix("anthropic.") { name.removeFirst("anthropic.".count) }
        if name.hasPrefix("google.") { name.removeFirst("google.".count) }
        if name.hasPrefix("meta.") { name.removeFirst("meta.".count) }
        return self.publicModelName(name)
    }

    private static func publicModelName(_ name: String) -> String? {
        // A public family prefix alone is insufficient: custom suffixes can contain private project names.
        // These public releases also occur in the bundled Mistral parser fixtures and use YYMM IDs.
        let datedReleases = [
            "mistral-large-2411": "Mistral Large 2411",
            "mistral-small-2506": "Mistral Small 2506",
        ]
        if let label = datedReleases[name] { return label }
        // Dates have already been removed. Public versions have at most major/minor components;
        // bound digit runs even inside compound tokens (v3, m2.5, 72b) to exclude private identifiers.
        guard name.range(of: #"[0-9]{4,}"#, options: .regularExpression) == nil,
              name.range(
                  of: #"(?<![a-z0-9])[0-9]+(?:[.-][0-9]+){2}(?![a-z0-9])"#,
                  options: .regularExpression) == nil
        else { return nil }
        let version = #"[0-9]{1,3}(?:[.-][0-9]{1,3})?"#
        let claudeFamilies = "(?:opus|sonnet|haiku|fable|mythos)"
        if name.range(of: "^claude-" + claudeFamilies + "-" + version + "$", options: .regularExpression) != nil {
            let parts = name.split(separator: "-")
            return "Claude " + parts[1].capitalized + " " + parts.dropFirst(2).joined(separator: ".")
        }
        if name.range(of: "^claude-" + version + "-" + claudeFamilies + "$", options: .regularExpression) != nil {
            let parts = name.split(separator: "-")
            return "Claude " + parts.last!.capitalized + " " + parts.dropFirst().dropLast().joined(separator: ".")
        }
        let dottedVersion = #"[0-9]{1,3}(?:\.[0-9]{1,3})?"#
        let gptVariants = "(?:codex|mini|nano|turbo|chat|pro|preview|max|spark|sol|terra|luna|cyber|astra)"
        if name.range(
            of: "^(?:gpt|chatgpt)-" + dottedVersion + "(?:o)?(?:-" + gptVariants + ")*$",
            options: .regularExpression) != nil
        {
            let parts = name.split(separator: "-").dropFirst()
            return "GPT-" + parts.enumerated().map { $0.offset == 0 ? String($0.element) : $0.element.capitalized }
                .joined(separator: " ")
        }
        if name.range(of: #"^o[134](?:-(?:mini|pro|preview))*$"#, options: .regularExpression) != nil { return name }
        let families: [(prefix: String, label: String, variants: String)] = [
            ("gemini-", "Gemini", "pro|flash|lite|neon|carbon|hydrogen|argon|preview|exp"),
            ("grok-", "Grok", "fast|code|mini|beta|reasoning|non|vision"),
            ("composer-", "Composer", "fast"),
            ("codex-", "Codex", "mini|preview"),
            ("amazon.nova-", "Amazon Nova", "lite|pro|micro|premier"),
            ("nova-", "Amazon Nova", "lite|pro|micro|premier"),
            ("deepseek-", "DeepSeek", "chat|reasoner|r1|v" + dottedVersion + "|distill|lite|flash"),
            ("llama-", "Llama", "instruct|scout|maverick|vision|b|e"),
            ("llama", "Llama", "instruct|scout|maverick|vision|b|e"),
            ("qwen-", "Qwen", "plus|turbo|max|coder|thinking|instruct|b|a"),
            ("qwen", "Qwen", "plus|turbo|max|coder|thinking|instruct|b|a"),
            ("minimax-", "MiniMax", "m" + dottedVersion + "|text|chat"),
            ("glm-", "GLM", "air|flash|plus|turbo"),
            ("kimi-", "Kimi", "k" + dottedVersion + "|thinking|turbo"),
            ("moonshot-", "Kimi", "v1|k"),
            ("mistral-", "Mistral", "large|small|medium|nemo|instruct"),
            ("mixtral-", "Mixtral", "instruct|b|x"),
            ("codestral-", "Codestral", ""),
            ("devstral-", "Devstral", "small|medium"),
            ("magistral-", "Magistral", "small|medium"),
            ("gemma-", "Gemma", "b|it"),
            ("phi-", "Phi", "mini|medium|instruct"),
            ("command-", "Command", "r|plus|a"),
            ("sonar-", "Sonar", "pro|reasoning|deep|research"),
            ("dall-e-", "DALL-E", ""),
            ("text-embedding-", "OpenAI Embeddings", "small|large|ada"),
            ("tts-", "OpenAI TTS", "hd"),
            ("whisper-", "Whisper", ""),
        ]
        for family in families where name.hasPrefix(family.prefix) {
            let tail = String(name.dropFirst(family.prefix.count)).replacingOccurrences(
                of: #"^([0-9]{1,3})-([0-9]{1,3})(?=-|$)"#, with: "$1.$2", options: .regularExpression)
            let numeric = dottedVersion + #"(?:b|x[0-9]{1,3}b|a[0-9]{1,3}b)?"#
            let allowed = family.variants.isEmpty ? numeric : "(?:" + numeric + "|" + family.variants + ")"
            guard tail.range(of: "^" + allowed + "(?:-" + allowed + ")*$", options: .regularExpression) != nil
            else { return nil }
            return family.label + " " + tail.split(separator: "-").map { part in
                part.first?.isNumber == true ? String(part) : part.capitalized
            }.joined(separator: " ")
        }
        return nil
    }

    private static func safeLabel(
        _ rawValue: String,
        maximumLength: Int,
        maximumWords: Int,
        requireModelShape: Bool) -> String?
    {
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty,
              value.count <= maximumLength,
              !value.contains("@"),
              !value.contains(where: { $0.isNewline || $0.isASCII && $0.asciiValue.map { $0 < 0x20 } == true }),
              value.split(whereSeparator: { $0.isWhitespace }).count <= maximumWords,
              value
                .range(of: #"(?i)(^|[/\\])(?:Users|home|private|Volumes)([/\\]|$)"#, options: .regularExpression) ==
                nil,
              value.range(of: #"(?i)^[a-z]:\\"#, options: .regularExpression) == nil,
              value.range(
                  of: #"(?i)\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b"#,
                  options: .regularExpression) == nil,
              value.range(of: #"(?i)\b[0-9a-f]{24,}\b"#, options: .regularExpression) == nil,
              value.range(of: #"^[\p{L}\p{N}][\p{L}\p{N} ._+:/()\-]*$"#, options: .regularExpression) != nil
        else { return nil }

        if requireModelShape {
            let hasModelPunctuation = value.contains { "-_/+.".contains($0) }
            guard hasModelPunctuation || value.contains(where: \Character.isNumber) else { return nil }
        }
        return value
    }
}

enum ShareStatsBuilder {
    static func make(
        model: SpendDashboardModel,
        subscriptionNames: [String: ShareStatsSubscriptionName] = [:],
        sharedPoolGroupIDs: [ProviderInstanceID: String] = [:]) -> ShareStatsPayload?
    {
        var tokenSavings: [Int] = []
        let rankProvidersByCost = Set(model.groups.filter { !$0.providers.isEmpty }.map(\.currencyCode)).count == 1
        let providers = model.groups.flatMap { group in
            let rows = group.providers.map { row in
                let modelRows = group.models.filter { $0.provider == row.provider }
                let hasFullModelDetail = group.selectedDay == nil
                    // A different provider's missing models must not suppress this provider's coherent tokens.
                    && (!group.incompleteModelProviders.contains(row.provider)
                        || self.hasCoherentUnpricedModelDetail(rows: modelRows, totalTokens: row.totalTokens))
                    && row.incompleteRequestCount == 0
                    && !row.tokensAreLowerBound
                    && (row.totalTokens ?? 0) > 0
                    && group.providers.filter { $0.provider == row.provider }.count == 1
                return ShareStatsProviderPayload(
                    provider: row.provider,
                    providerName: row.provider.firstPartyProvider == nil
                        ? ShareStatsSanitizer.providerName(row.displayName) ?? row.provider.rawValue : row.displayName,
                    subscriptionName: subscriptionNames[row.id]?.displayName,
                    currencyCode: group.currencyCode,
                    totalTokens: row.totalTokens,
                    estimatedCost: self.finiteCost(row.totalCost),
                    coveredDayCount: row.coveredDayCount,
                    models: hasFullModelDetail ? self.providerModels(rows: modelRows, provider: row.provider) : [],
                    sharedPoolGroupID: sharedPoolGroupIDs[row.provider],
                    unpricedTokens: self.finiteCost(row.totalCost) == nil
                        ? row.totalTokens : (hasFullModelDetail ? self.unpricedTokens(rows: modelRows) : nil),
                    // Grok's local cost source supplies recorded ticks, never list-price estimates.
                    // Retain this subtotal as provenance; it is already included in totalCost.
                    grokRecordedCost: row.provider == .grok ? self.finiteCost(row.totalCost) : nil,
                    grokRecordedCostIsPartial: row.provider == .grok && row.costIsLowerBound)
            }
            let merged = self.sharedPools(rows, byCost: rankProvidersByCost)
            tokenSavings.append(merged.tokenSavings)
            return merged.providers
        }
        var hasPartialModels = false
        let sanitizedModels = model.groups.flatMap { group -> [ShareStatsModelPayload] in
            let incompleteProviders = group.incompleteModelProviders.union(
                group.providers.filter { $0.incompleteRequestCount > 0 }.map(\.provider))
            hasPartialModels = hasPartialModels || !incompleteProviders.isEmpty
            // Models can be day-scoped while shared totals still describe the full window.
            guard group.selectedDay == nil else {
                // Only proven-zero totals establish an idle full window.
                hasPartialModels = hasPartialModels || !group.models.isEmpty || group.providers.contains {
                    $0.totalTokens != 0 || $0.totalCost != 0
                }
                return []
            }
            return group.models.compactMap { row -> ShareStatsModelPayload? in
                let estimatedCost = self.finiteCost(row.totalCost)
                guard !incompleteProviders.contains(row.provider), row.incompleteRequestCount == 0,
                      let tokens = row.totalTokens, tokens >= 0
                else {
                    hasPartialModels = true
                    return nil
                }
                // Redaction preserves provider totals and is not a completeness failure.
                guard let modelName = ShareStatsSanitizer.modelName(row.modelName) else { return nil }
                return ShareStatsModelPayload(
                    provider: row.provider,
                    providerName: row.provider.firstPartyProvider == nil
                        ? ShareStatsSanitizer.providerName(row.providerName) ?? row.provider.rawValue : row
                        .providerName,
                    modelName: modelName,
                    currencyCode: group.currencyCode,
                    totalTokens: row.totalTokens,
                    estimatedCost: estimatedCost)
            }
        }
        let modelFamilies = Dictionary(grouping: sanitizedModels) { row in
            ShareStatsModelFamilyKey(
                provider: row.provider,
                providerName: row.providerName,
                modelName: row.modelName,
                currencyCode: row.currencyCode)
        }
        let topModels = modelFamilies.compactMap { key, rows -> ShareStatsModelPayload? in
            let totalTokens = self.combinedTotalTokens(rows.map(\.totalTokens))
            let costs = rows.compactMap(\.estimatedCost)
            let estimatedCost = costs.count == rows.count ? self.finiteCost(costs.reduce(0, +)) : nil
            guard totalTokens != nil || estimatedCost != nil else {
                hasPartialModels = true
                return nil
            }
            return ShareStatsModelPayload(
                provider: key.provider,
                providerName: key.providerName,
                modelName: key.modelName,
                currencyCode: key.currencyCode,
                totalTokens: totalTokens,
                estimatedCost: estimatedCost)
        }.sorted { lhs, rhs in
            switch (lhs.totalTokens, rhs.totalTokens) {
            case let (left?, right?) where left != right: return left > right
            case (_?, nil): return true
            case (nil, _?): return false
            default:
                if lhs.providerName != rhs.providerName {
                    return lhs.providerName < rhs.providerName
                }
                return lhs.modelName < rhs.modelName
            }
        }
        let currencies = model.groups.map { group in
            ShareStatsCurrencyPayload(
                currencyCode: group.currencyCode,
                estimatedCost: self.finiteCost(group.totalCost),
                coveredDayCount: group.coveredDayCount,
                isPartial: group.hasPartialCost,
                grokRecordedCost: self.knownCost(group.providers.filter { $0.provider == .grok }.map(\.totalCost)),
                grokRecordedCostIsPartial: group.providers.contains { $0.provider == .grok && $0.costIsLowerBound })
        }
        let totalTokens = self.combinedTotalTokens(model.groups.enumerated().map { index, group in
            group.totalTokens.map { max(0, $0 - tokenSavings[index]) }
        })
        let hasPartialTokens = model.groups.contains(where: \.hasPartialTokens)
            || providers.contains(where: \.tokensUsedMaxNotSum)
        guard let periodGroup = model.groups.max(by: { $0.chartDomain.upperBound < $1.chartDomain.upperBound }) else {
            return nil
        }
        // The chart extends through the next day's start; sharing names the last included civil day.
        let lastIncludedInstant = max(
            periodGroup.chartDomain.lowerBound,
            periodGroup.chartDomain.upperBound.addingTimeInterval(-1))
        let periodEnd = periodGroup.calendar.startOfDay(for: lastIncludedInstant)
        // Choose one ordering for the whole list; mixing cost and token comparisons per pair
        // would make the comparator non-transitive when multiple currencies are present.
        let payload = ShareStatsPayload(
            days: model.requestedDays,
            periodEnd: periodEnd,
            providers: providers.sorted { self.providerPrecedes($0, $1, byCost: rankProvidersByCost) },
            topModels: topModels,
            currencies: currencies,
            totalTokens: totalTokens,
            hasPartialTokens: hasPartialTokens,
            hasPartialModels: hasPartialModels,
            periodEndTimeZone: periodGroup.timeZone)
        return payload.hasShareableData ? payload : nil
    }

    private static func providerPrecedes(
        _ lhs: ShareStatsProviderPayload,
        _ rhs: ShareStatsProviderPayload,
        byCost: Bool) -> Bool
    {
        if byCost {
            switch (lhs.estimatedCost, rhs.estimatedCost) {
            case let (left?, right?) where left != right: return left > right
            case (_?, nil): return true
            case (nil, _?): return false
            default: break
            }
        }
        if lhs.totalTokens != rhs.totalTokens { return (lhs.totalTokens ?? -1) > (rhs.totalTokens ?? -1) }
        if lhs.providerName != rhs.providerName { return lhs.providerName < rhs.providerName }
        return lhs.currencyCode < rhs.currencyCode
    }

    private static func providerModels(
        rows: [SpendDashboardModel.ModelRow],
        provider: ProviderInstanceID) -> [ShareStatsProviderModelPayload]
    {
        guard !rows.isEmpty, rows.allSatisfy({ ($0.totalTokens ?? -1) >= 0 && $0.incompleteRequestCount == 0 })
        else { return [] }
        let named = Dictionary(grouping: rows.filter { ShareStatsSanitizer.modelName($0.modelName) != nil }) {
            ShareStatsSanitizer.modelName($0.modelName)!
        }
        var models: [ShareStatsProviderModelPayload] = []
        for (name, entries) in named {
            guard let tokens = CheckedSum.integers(entries.compactMap(\.totalTokens)) else { return [] }
            let label = provider == .claude && name.hasPrefix("Claude ") ? String(name.dropFirst(7)) : name
            models.append(.init(
                modelName: label,
                totalTokens: tokens,
                estimatedCost: self.completeCost(entries.map(\.totalCost)),
                unpricedTokens: self.unpricedTokens(rows: entries),
                hasKnownCost: entries.contains { self.finiteCost($0.totalCost) != nil }))
        }
        let redacted = rows.filter { ShareStatsSanitizer.modelName($0.modelName) == nil }
        if !redacted.isEmpty {
            guard let tokens = CheckedSum.integers(redacted.compactMap(\.totalTokens)) else { return [] }
            let count = Set(redacted.map(\.modelName)).count
            models.append(.init(
                modelName: L("Other models (%d)", count),
                totalTokens: tokens,
                estimatedCost: self.completeCost(redacted.map(\.totalCost)),
                otherModelCount: count,
                unpricedTokens: self.unpricedTokens(rows: redacted),
                hasKnownCost: redacted.contains { self.finiteCost($0.totalCost) != nil }))
        }
        return models
    }

    private static func unpricedTokens(rows: [SpendDashboardModel.ModelRow]) -> Int? {
        guard !rows.isEmpty, rows.allSatisfy({ ($0.totalTokens ?? -1) >= 0 && $0.incompleteRequestCount == 0 })
        else { return nil }
        return CheckedSum.integers(rows.filter { self.finiteCost($0.totalCost) == nil }.compactMap(\.totalTokens))
    }

    private static func hasCoherentUnpricedModelDetail(
        rows: [SpendDashboardModel.ModelRow],
        totalTokens: Int?) -> Bool
    {
        guard !rows.isEmpty, let totalTokens,
              rows.allSatisfy({ ($0.totalTokens ?? -1) >= 0 && $0.incompleteRequestCount == 0 }),
              rows.contains(where: { self.finiteCost($0.totalCost) == nil })
        else { return false }
        return CheckedSum.integers(rows.compactMap(\.totalTokens)) == totalTokens
    }

    private static func rollup(_ models: [ShareStatsProviderModelPayload]) -> [ShareStatsProviderModelPayload] {
        let named = models.filter { $0.otherModelCount == 0 && !$0.hasUnattributedModels }.sorted {
            $0.totalTokens == $1.totalTokens ? $0.modelName < $1.modelName : $0.totalTokens > $1.totalTokens
        }
        let redacted = models.filter { $0.otherModelCount > 0 || $0.hasUnattributedModels }
        guard named.count > 3 || !redacted.isEmpty else { return named }
        let overflow = Array(named.dropFirst(2)) + redacted
        let count = overflow.reduce(0) { $0 + max(1, $1.otherModelCount) }
        let hasUnattributedModels = overflow.contains(where: \.hasUnattributedModels)
        guard let tokens = CheckedSum.integers(overflow.map(\.totalTokens)) else { return [] }
        return Array(named.prefix(2)) + [.init(
            modelName: hasUnattributedModels ? L("Other models") : L("Other models (%d)", count),
            totalTokens: tokens,
            estimatedCost: self.completeCost(overflow.map(\.estimatedCost)),
            otherModelCount: count,
            usedMaxNotSum: overflow.contains(where: \.usedMaxNotSum),
            unpricedTokens: CheckedSum.integers(overflow.map(\.effectiveUnpricedTokens)),
            hasUnattributedModels: hasUnattributedModels,
            hasKnownCost: overflow.contains { $0.estimatedCost != nil || $0.hasKnownCost })]
    }

    private static func sharedPools(
        _ rows: [ShareStatsProviderPayload],
        byCost: Bool) -> (
        providers: [ShareStatsProviderPayload],
        tokenSavings: Int)
    {
        let grouped = Dictionary(grouping: rows.filter { $0.sharedPoolGroupID != nil }) { $0.sharedPoolGroupID! }
        var result: [ShareStatsProviderPayload] = []
        var tokenSavings = 0
        var consumed: Set<String> = []
        for row in rows.sorted(by: { self.providerPrecedes(
            $0,
            $1,
            byCost: byCost) })
        {
            let members = row.sharedPoolGroupID.flatMap { grouped[$0] } ?? [row]
            // Ambiguous account rows and different currencies never authorize collapsing a block.
            let canMerge = members.count > 1 && Set(members.map(\.provider)).count == members.count
                && Set(members.map(\.currencyCode)).count == 1
            if canMerge, let id = row.sharedPoolGroupID {
                guard consumed.insert(id).inserted else { continue }
                let merged = self.mergePool(members.sorted { self.providerPrecedes(
                    $0,
                    $1,
                    byCost: byCost) })
                result.append(merged.provider)
                tokenSavings += merged.tokenSavings
            } else {
                result.append(.init(
                    provider: row.provider,
                    providerName: row.providerName,
                    subscriptionName: row.subscriptionName,
                    currencyCode: row.currencyCode,
                    totalTokens: row.totalTokens,
                    estimatedCost: row.estimatedCost,
                    coveredDayCount: row.coveredDayCount,
                    models: self.rollup(row.models),
                    unpricedTokens: row.unpricedTokens,
                    grokRecordedCost: row.grokRecordedCost,
                    grokRecordedCostIsPartial: row.grokRecordedCostIsPartial))
            }
        }
        return (result, tokenSavings)
    }

    private static func mergePool(
        _ members: [ShareStatsProviderPayload])
        -> (
            provider: ShareStatsProviderPayload,
            tokenSavings: Int)
    {
        let primary = members[0]
        let missingDetail = members.filter { $0.models.isEmpty && $0.totalTokens != 0 }
        let poolModels = members.flatMap(\.models)
        let named = Dictionary(
            grouping: poolModels.filter { $0.otherModelCount == 0 },
            by: \.modelName)
        var tokenSavings = 0
        var unpricedSavings = 0
        var unpricedOverlap = false
        var models = named.map { name, entries -> ShareStatsProviderModelPayload in
            let tokens = entries.map(\.totalTokens).max() ?? 0
            let unpriced = entries.map(\.effectiveUnpricedTokens).max() ?? 0
            // Only tokens use MAX for uncertain display-name overlap within a proven pool.
            // Dollars stay additive: this presentation signal does not reconcile paid requests.
            tokenSavings += (CheckedSum.integers(entries.map(\.totalTokens)) ?? tokens) - tokens
            unpricedSavings += (CheckedSum.integers(entries.map(\.effectiveUnpricedTokens)) ?? unpriced) - unpriced
            unpricedOverlap = unpricedOverlap || (entries.count > 1 && unpriced > 0)
            return .init(
                modelName: name,
                totalTokens: tokens,
                estimatedCost: self.completeCost(entries.map(\.estimatedCost)),
                usedMaxNotSum: entries.count > 1,
                unpricedTokens: unpriced,
                hasKnownCost: entries.contains { $0.estimatedCost != nil || $0.hasKnownCost })
        } + poolModels.filter { $0.otherModelCount > 0 }
        if let tokens = self.combinedTotalTokens(missingDetail.map(\.totalTokens)), tokens > 0 {
            // No model count or identity can be inferred from tokens-only history.
            models.append(.init(
                modelName: L("Other models"),
                totalTokens: tokens,
                estimatedCost: self.completeCost(missingDetail.map(\.estimatedCost)),
                usedMaxNotSum: true,
                unpricedTokens: self.combinedTotalTokens(missingDetail.map(\.unpricedTokens)),
                hasUnattributedModels: true,
                hasKnownCost: missingDetail.contains { $0.estimatedCost != nil }))
        }
        let totalTokens = self.combinedTotalTokens(members.map(\.totalTokens)).map { max(0, $0 - tokenSavings) }
        let knownCosts = members.compactMap(\.estimatedCost)
        let cost = knownCosts.isEmpty ? nil : self.finiteCost(knownCosts.reduce(0, +))
        // Preserve a known unpriced subset even if another member cannot attribute its prices.
        // In that case the displayed subset is a lower bound, marked ~ alongside uncertain overlap.
        let unpriced = self.combinedTotalTokens(members.map(\.unpricedTokens)).map { max(0, $0 - unpricedSavings) }
        let hasUnknownUnpriced = members.contains { $0.unpricedTokens == nil && $0.totalTokens != 0 }
        let plans = Set(members.compactMap(\.subscriptionName))
        return (.init(
            provider: primary.provider,
            providerName: primary.providerName,
            subscriptionName: plans.count == 1 ? plans.first : nil,
            currencyCode: primary.currencyCode,
            totalTokens: totalTokens,
            estimatedCost: cost,
            coveredDayCount: members.map(\.coveredDayCount).min() ?? 0,
            models: (totalTokens ?? 0) > 0 ? self.rollup(models) : [],
            sharedPoolGroupID: primary.sharedPoolGroupID,
            partnerProviderNames: members.dropFirst().map(\.providerName),
            unpricedTokens: unpriced,
            tokensUsedMaxNotSum: !missingDetail.isEmpty || models.contains(where: \.usedMaxNotSum),
            unpricedTokensUsedMaxNotSum: !missingDetail.isEmpty || unpricedOverlap || hasUnknownUnpriced,
            grokRecordedCost: self.knownCost(members.map(\.grokRecordedCost)),
            grokRecordedCostIsPartial: members.contains(where: \.grokRecordedCostIsPartial)), tokenSavings)
    }

    private static func knownCost(_ costs: [Double?]) -> Double? {
        let known = costs.compactMap(self.finiteCost)
        return known.isEmpty ? nil : self.finiteCost(known.reduce(0, +))
    }

    private static func completeCost(_ costs: [Double?]) -> Double? {
        let known = costs.compactMap(self.finiteCost)
        return known.count == costs.count ? self.finiteCost(known.reduce(0, +)) : nil
    }

    private static func finiteCost(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0 else { return nil }
        return value
    }

    static func combinedTotalTokens(_ values: [Int?]) -> Int? {
        let known = values.compactMap(\.self)
        guard !known.isEmpty else { return nil }
        return CheckedSum.integers(known)
    }
}

@MainActor
enum ShareStatsPayloadFactory {
    static func make(model: SpendDashboardModel, store: UsageStore) -> ShareStatsPayload? {
        ShareStatsBuilder.make(
            model: model,
            subscriptionNames: self.subscriptionNames(model: model, store: store),
            sharedPoolGroupIDs: self.sharedPoolGroupIDs(model: model, cursorSnapshot: store.snapshot(for: .cursor)))
    }

    static func sharedPoolGroupIDs(
        model: SpendDashboardModel,
        cursorSnapshot: UsageSnapshot?) -> [ProviderInstanceID: String]
    {
        // With both rows present, Cursor's unified flag is the accepted Share presentation signal
        // for The X Subscription. It does not join Grok requests or exclude a separate SuperGrok account.
        guard cursorSnapshot?.cursorHasUnifiedWeeklyPool == true else { return [:] }
        let rows = model.groups.flatMap(\.providers)
        let cursor = rows.filter { $0.provider == .cursor }
        let grok = rows.filter { $0.provider == .grok }
        guard cursor.count == 1, grok.count == 1,
              model.groups.contains(where: { group in
                  group.providers.contains { $0.provider == .cursor } && group.providers
                      .contains { $0.provider == .grok }
              }) else { return [:] }
        return [.cursor: "x-subscription-shared-weekly", .grok: "x-subscription-shared-weekly"]
    }

    private static func subscriptionNames(
        model: SpendDashboardModel,
        store: UsageStore) -> [String: ShareStatsSubscriptionName]
    {
        var names: [String: ShareStatsSubscriptionName] = [:]
        for group in model.groups {
            for row in group.providers {
                guard let nativeProvider = row.provider.firstPartyProvider else { continue }
                let snapshots: [UsageSnapshot?] = if row.provider == .codex,
                                                     row.id.hasPrefix("codex:")
                {
                    [
                        store.codexAccountSnapshots.first {
                            row.id == "codex:\($0.id)"
                        }?.snapshot,
                    ]
                } else {
                    [store.snapshot(for: row.provider)]
                }
                if let name = ShareStatsSubscriptionName.first(from: snapshots, provider: nativeProvider) {
                    names[row.id] = name
                }
            }
        }
        return names
    }
}

enum ShareStatsFormatting {
    static func providerSummary(count: Int) -> String {
        count == 1 ? L("1 provider") : L("%d providers", count)
    }

    static func compactCount(_ value: Int) -> String {
        let magnitude = abs(Double(value))
        let (divisor, suffix): (Double, String)
        switch magnitude {
        case 1_000_000_000...: (divisor, suffix) = (1_000_000_000, "B")
        case 1_000_000...: (divisor, suffix) = (1_000_000, "M")
        case 1000...: (divisor, suffix) = (1000, "K")
        default: return value.formatted(.number.grouping(.automatic))
        }
        let scaled = Double(value) / divisor
        let digits = magnitude >= divisor * 100 ? 0 : magnitude >= divisor * 10 ? 1 : 2
        return scaled.formatted(.number.precision(.fractionLength(0...digits))) + suffix
    }

    static func currency(_ value: Double, code: String) -> String {
        UsageFormatter.currencyString(value, currencyCode: code)
    }

    static func dataThrough(_ payload: ShareStatsPayload) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = payload.periodEndTimeZone
        return self.dataThrough(payload.periodEnd, calendar: calendar)
    }

    static func dataThrough(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = codexBarLocalizedLocale()
        formatter.setLocalizedDateFormatFromTemplate("MMM d, yyyy")
        return formatter.string(from: date)
    }

    static func isAllTime(_ payload: ShareStatsPayload) -> Bool {
        payload.days >= SpendDashboardSource.scanDays
    }

    static func periodHeadline(_ payload: ShareStatsPayload) -> String {
        self.isAllTime(payload)
            ? L("My AI providers · all time")
            : L("My AI providers · last %d days", payload.days)
    }

    static func coverageFraction(covered: Int, payload: ShareStatsPayload) -> String {
        self.isAllTime(payload)
            ? L("%d/all", covered)
            : L("%d/%d days", covered, payload.days)
    }

    static func providerTotalParts(
        _ provider: ShareStatsProviderPayload,
        days: Int,
        compactCoverage: Bool = true) -> (primary: String, secondary: String)
    {
        let primary: String
        var secondary = ""
        if let cost = provider.estimatedCost, cost.isFinite, cost >= 0 {
            primary = provider.provider == .grok && !provider.isSharedPool && provider.grokRecordedCost != nil
                ? L("%@ recorded", self.currency(cost, code: provider.currencyCode))
                : L("~%@", self.currency(cost, code: provider.currencyCode))
            if let unpriced = provider.unpricedTokens, unpriced > 0 {
                secondary = provider.unpricedTokensUsedMaxNotSum
                    ? L(" known + ~%@ unpriced tokens", self.compactCount(unpriced))
                    : L(" known + %@ unpriced tokens", self.compactCount(unpriced))
            } else if let tokens = provider.totalTokens {
                secondary = provider.tokensUsedMaxNotSum
                    ? L(" (~%@ tokens)", self.compactCount(tokens))
                    : L(" (%@ tokens)", self.compactCount(tokens))
            }
        } else if let tokens = provider.totalTokens {
            primary = provider.tokensUsedMaxNotSum
                ? L("~%@ tokens", self.compactCount(tokens)) : L("%@ tokens", self.compactCount(tokens))
            secondary = L(" · no dollar data")
        } else {
            primary = L("Connected · no usage data")
        }
        if days < SpendDashboardSource.scanDays, provider.coveredDayCount < days {
            secondary += compactCoverage
                ? L(" · %d/%dd", provider.coveredDayCount, days)
                : L(" · %d/%d days", provider.coveredDayCount, days)
        }
        return (primary, secondary)
    }

    static func providerTotal(
        _ provider: ShareStatsProviderPayload,
        days: Int,
        compactCoverage: Bool = true) -> String
    {
        let parts = self.providerTotalParts(provider, days: days, compactCoverage: compactCoverage)
        return parts.primary + parts.secondary
    }

    static func modelValueParts(
        _ model: ShareStatsProviderModelPayload,
        currencyCode: String) -> (primary: String, tag: String)
    {
        if let cost = model.estimatedCost, cost.isFinite, cost >= 0 {
            return (L("~%@", self.currency(cost, code: currencyCode)), "")
        }
        let value = model.usedMaxNotSum
            ? L("~%@ tokens", self.compactCount(model.totalTokens))
            : L("%@ tokens", self.compactCount(model.totalTokens))
        let fullyUnpriced = model.effectiveUnpricedTokens == model.totalTokens && !model.hasKnownCost
        return (value, fullyUnpriced ? L(" · no price") : "")
    }

    static func modelValue(_ model: ShareStatsProviderModelPayload, currencyCode: String) -> String {
        let parts = self.modelValueParts(model, currencyCode: currencyCode)
        return parts.primary + parts.tag
    }

    static func modelShare(_ model: ShareStatsProviderModelPayload, providerTokens: Int?) -> Double {
        guard let total = providerTokens, total > 0 else { return 0 }
        return min(1, max(0, Double(model.totalTokens) / Double(total)))
    }

    static func shareText(_ share: Double) -> String {
        let percent = min(1, max(0, share)) * 100
        return percent > 0 && percent < 1 ? L("%.1f%%", percent) : L("%d%%", Int(percent.rounded()))
    }

    static func text(_ payload: ShareStatsPayload) -> String {
        var lines = [self.periodHeadline(payload)]
        if let tokens = payload.totalTokens {
            let count = self.compactCount(tokens)
            lines.append(payload.hasPartialTokens ? L("~%@ tracked tokens", count) : L("%@ tracked tokens", count))
        }
        lines.append(contentsOf: payload.currencies.map { currency in
            let spend = currency.estimatedCost.flatMap { value -> String? in
                guard value.isFinite, value >= 0 else { return nil }
                return currency.grokRecordedCost != nil
                    ? L("~%@ tracked spend", self.currency(value, code: currency.currencyCode))
                    : L("~%@ estimated", self.currency(value, code: currency.currencyCode))
            } ?? L("No dollar data")
            let coverage = self.coverageFraction(covered: currency.coveredDayCount, payload: payload)
            return L("%@: %@ · coverage %@", currency.currencyCode, spend, coverage)
        })
        if let disclosure = self.grokRecordedSpendDisclosure(payload) { lines.append(disclosure) }
        lines.append("")
        lines.append(L("Top providers:"))
        for provider in payload.providers.prefix(4) {
            let subscription = provider.subscriptionName.map { " · \($0)" } ?? ""
            let total = self.providerTotal(provider, days: payload.days, compactCoverage: false)
            let pool = provider.isSharedPool ? L(" · shared pool") : ""
            lines.append("\(provider.displayTitle)\(subscription)\(pool): \(total)")
            if provider.models.isEmpty {
                lines.append("  " + L("Model detail unavailable"))
            } else {
                lines.append(contentsOf: provider.models.map { model in
                    let share = self.shareText(self.modelShare(model, providerTokens: provider.totalTokens))
                    let value = self.modelValue(model, currencyCode: provider.currencyCode)
                    return "  \(model.modelName) · \(share) · \(value)"
                })
            }
        }
        if payload.providers.count > 4 { lines.append(L("+%d more", payload.providers.count - 4)) }
        lines.append("")
        lines.append(L("Same model through another provider is listed under that provider."))
        lines.append(L("Generated locally by CodexBar · Data through %@", self.dataThrough(payload)))
        return lines.joined(separator: "\n")
    }

    static func grokRecordedSpendDisclosure(_ payload: ShareStatsPayload) -> String? {
        let recorded = payload.currencies.compactMap { currency -> String? in
            guard let cost = currency.grokRecordedCost else { return nil }
            let amount = self.currency(cost, code: currency.currencyCode)
            return currency.grokRecordedCostIsPartial ? L("%@ · Partial recorded spend", amount) : amount
        }
        guard !recorded.isEmpty else { return nil }
        return L("Includes Grok CLI recorded spend (not a bill): %@", recorded.joined(separator: "; "))
    }
}
