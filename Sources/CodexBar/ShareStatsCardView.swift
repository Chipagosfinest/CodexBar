import SwiftUI

struct ShareStatsCardView: View {
    static let size = CGSize(width: 1200, height: 630)

    let payload: ShareStatsPayload

    static func providerDisplayLimit(for providerCount: Int) -> Int {
        providerCount > 5 ? 4 : min(providerCount, 5)
    }

    /// "Cursor Pro" already names its provider; "Max" needs "Claude" in front of it.
    static func rollCallName(_ provider: ShareStatsProviderPayload) -> String {
        guard let plan = provider.subscriptionName else { return provider.providerName }
        if plan.localizedCaseInsensitiveContains(provider.providerName) {
            return plan
        }
        return "\(provider.providerName) \(plan)"
    }

    static func providerPaletteIndex(
        for model: ShareStatsModelPayload,
        providers: [ShareStatsProviderPayload]) -> Int?
    {
        providers.firstIndex { $0.provider == model.provider }
    }

    private let background = Color(red: 0.078, green: 0.067, blue: 0.063)
    private let primary = Color(red: 0.96, green: 0.94, blue: 0.91)
    private let secondary = Color(red: 0.70, green: 0.66, blue: 0.62)
    private let accent = Color(red: 0.93, green: 0.56, blue: 0.36)

    /// One hero, one ranked list. Four type sizes: hero, value, body, label.
    private enum Scale {
        static let hero: CGFloat = 132
        static let value: CGFloat = 28
        static let body: CGFloat = 20
        static let label: CGFloat = 15
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            self.header
            HStack(alignment: .top, spacing: 60) {
                self.summary
                    .frame(width: 500, alignment: .topLeading)
                self.topModels
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .padding(.top, 34)
            Spacer(minLength: 12)
            self.footer
        }
        .padding(.horizontal, 56)
        .padding(.vertical, 40)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(self.background)
        .foregroundStyle(self.primary)
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        HStack(spacing: 14) {
            ShareStatsMark(accent: self.accent)
                .frame(width: 30, height: 30)
            Text("CodexBar")
                .font(.system(size: Scale.body, weight: .semibold, design: .rounded))
        }
    }

    // MARK: Summary

    private var summary: some View {
        VStack(alignment: .leading, spacing: 0) {
            self.label(L("TRACKED TOKENS · %@", String(describing: self.periodLabel)))
            Text(self.trackedTokensText)
                .font(.system(size: Scale.hero, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.top, -6)
            self.spend
                .padding(.top, 10)
            Spacer(minLength: 18)
            self.providerRollCall
        }
        .frame(height: 380, alignment: .topLeading)
    }

    private var spend: some View {
        VStack(alignment: .leading, spacing: 6) {
            self.label(L("EST. %@", String(describing: self.spendLabel)))
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                ForEach(self.payload.currencies.prefix(2)) { currency in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(self.spendText(for: currency))
                            .font(.system(size: Scale.value, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                        if currency.coveredDayCount < self.payload.days, !self.isAllTime {
                            self.label(L("%d/%dd", currency.coveredDayCount, self.payload.days))
                        }
                    }
                }
                if self.payload.currencies.count > 2 {
                    self.label("+\(codexBarLocalizedInteger(self.payload.currencies.count - 2))")
                }
            }
        }
    }

    private var providerRollCall: some View {
        let shown = self.payload.providers.prefix(self.providerDisplayLimit).map(Self.rollCallName)
        let hidden = self.payload.providers.count - shown.count
        return VStack(alignment: .leading, spacing: 4) {
            Text(shown.joined(separator: " · "))
                .font(.system(size: Scale.body, weight: .medium, design: .rounded))
                .foregroundStyle(self.secondary)
                .lineLimit(2)
            if hidden > 0 {
                self.label(L("+%@ more configured", String(describing: hidden)))
            }
        }
    }

    // MARK: Top models

    private var topModels: some View {
        let models = Array(self.payload.topModels.prefix(4))
        let shares = ShareStatsModelShares.make(self.payload)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                self.label(L("TOP MODELS"))
                Spacer()
                self.label(self.payload.modelRankingDetail)
            }
            if models.isEmpty {
                Text(L("No model-level history in this local snapshot"))
                    .font(.system(size: Scale.body, weight: .medium, design: .rounded))
                    .foregroundStyle(self.secondary)
                    .padding(.top, 14)
            } else {
                if let shares {
                    ShareStatsMixBar(
                        segments: zip(models, shares).map { model, share in (share, self.color(for: model)) },
                        remainder: max(0, 1 - shares.prefix(models.count).reduce(0, +)),
                        remainderColor: self.secondary.opacity(0.3))
                        .frame(height: 10)
                        .padding(.top, 14)
                        .padding(.bottom, 8)
                }
                ForEach(Array(models.enumerated()), id: \.offset) { index, model in
                    ShareStatsModelRow(
                        rank: self.payload.hasPartialModels ? nil : index + 1,
                        model: model,
                        share: shares?[index],
                        color: self.color(for: model),
                        secondary: self.secondary,
                        bodySize: Scale.body,
                        valueSize: Scale.value,
                        labelSize: Scale.label)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Label(L("LOCAL · AGGREGATE ONLY"), systemImage: "lock.shield")
            Spacer()
            Text(L("DATA THROUGH %@", String(describing: ShareStatsFormatting.dataThrough(self.payload).uppercased())))
        }
        .font(.system(size: Scale.label, weight: .medium, design: .rounded))
        .tracking(0.7)
        .foregroundStyle(self.secondary)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: Scale.label, weight: .semibold, design: .rounded))
            .tracking(1.4)
            .foregroundStyle(self.secondary)
            .lineLimit(1)
    }

    private var providerDisplayLimit: Int {
        Self.providerDisplayLimit(for: self.payload.providers.count)
    }

    private var isAllTime: Bool {
        self.payload.days >= SpendDashboardSource.scanDays
    }

    private var periodLabel: String {
        self.isAllTime ? L("ALL") : L("%d DAYS", self.payload.days)
    }

    private var spendLabel: String {
        self.isAllTime ? L("ALL-TIME SPEND") : L("%d-DAY SPEND", self.payload.days)
    }

    private var trackedTokensText: String {
        guard let tokens = self.payload.totalTokens else { return "—" }
        let formatted = ShareStatsFormatting.compactCount(tokens)
        return self.payload.hasPartialTokens ? "~\(formatted)" : formatted
    }

    private func spendText(for currency: ShareStatsCurrencyPayload) -> String {
        guard let cost = currency.estimatedCost else { return L("Unavailable") }
        let formatted = ShareStatsFormatting.currency(cost, code: currency.currencyCode)
        return currency.isPartial ? "~\(formatted)" : formatted
    }

    private func color(for model: ShareStatsModelPayload) -> Color {
        guard let index = Self.providerPaletteIndex(for: model, providers: self.payload.providers) else {
            return self.secondary
        }
        return ShareStatsPalette.color(at: index)
    }
}

/// Each model family's share of all ranked families' tokens, in `topModels` order.
///
/// The denominator is every family in the payload, not the rows the card has room for. Shares are
/// withheld when the ranking is partial or a family has no token count: a percentage of an
/// unknown whole would overstate what the snapshot knows.
enum ShareStatsModelShares {
    static func make(_ payload: ShareStatsPayload) -> [Double]? {
        guard !payload.hasPartialModels, !payload.topModels.isEmpty else { return nil }
        let tokens = payload.topModels.compactMap(\.totalTokens)
        guard tokens.count == payload.topModels.count else { return nil }
        let total = tokens.reduce(0.0) { $0 + Double(max($1, 0)) }
        guard total > 0, total.isFinite else { return nil }
        return tokens.map { Double(max($0, 0)) / total }
    }

    static func text(_ share: Double) -> String {
        share.formatted(FloatingPointFormatStyle<Double>.Percent()
            .precision(.fractionLength(share > 0 && share < 0.01 ? 1 : 0))
            .locale(codexBarLocalizedResourceLocale()))
    }
}

private struct ShareStatsMixBar: View {
    let segments: [(share: Double, color: Color)]
    let remainder: Double
    let remainderColor: Color

    var body: some View {
        GeometryReader { proxy in
            let parts = self.segments + (self.remainder > 0.001 ? [(self.remainder, self.remainderColor)] : [])
            let spacing: CGFloat = 3
            let available = max(0, proxy.size.width - spacing * CGFloat(max(parts.count - 1, 0)))
            HStack(spacing: spacing) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    Capsule()
                        .fill(part.color)
                        .frame(width: max(available * part.share, 4))
                }
            }
        }
    }
}

private struct ShareStatsModelRow: View {
    let rank: Int?
    let model: ShareStatsModelPayload
    let share: Double?
    let color: Color
    let secondary: Color
    let bodySize: CGFloat
    let valueSize: CGFloat
    let labelSize: CGFloat

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(self.rank.map { String(format: "%02d", $0) } ?? "·")
                .font(.system(size: self.labelSize, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(self.secondary)
                .frame(width: 24, alignment: .leading)
            Circle()
                .fill(self.color)
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 1) {
                Text(self.model.modelName)
                    .font(.system(size: self.bodySize, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                // A family named after its provider ("Claude" by Claude) would only repeat itself.
                if self.model.providerName.localizedCaseInsensitiveCompare(self.model.modelName) != .orderedSame {
                    Text(self.model.providerName)
                        .font(.system(size: self.labelSize, weight: .medium, design: .rounded))
                        .foregroundStyle(self.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 1) {
                Text(self.primaryValue)
                    .font(.system(
                        size: self.share == nil ? self.bodySize : self.valueSize,
                        weight: .semibold,
                        design: .rounded))
                    .lineLimit(1)
                if let secondaryValue {
                    Text(secondaryValue)
                        .font(.system(size: self.labelSize, weight: .medium, design: .rounded))
                        .foregroundStyle(self.secondary)
                        .lineLimit(1)
                }
            }
            .monospacedDigit()
        }
        .frame(height: 58)
    }

    /// The share leads when the card knows the whole; otherwise the row's own amount does.
    private var primaryValue: String {
        if let share = self.share {
            return ShareStatsModelShares.text(share)
        }
        return self.amount ?? L("used")
    }

    private var secondaryValue: String? {
        self.share == nil ? nil : self.model.totalTokens.map(ShareStatsFormatting.compactCount)
    }

    private var amount: String? {
        if let cost = self.model.estimatedCost, cost.isFinite {
            return "~\(ShareStatsFormatting.currency(cost, code: self.model.currencyCode))"
        }
        return self.model.totalTokens.map(ShareStatsFormatting.compactCount)
    }
}

private enum ShareStatsPalette {
    static let colors = [
        Color(red: 1.00, green: 0.60, blue: 0.38),
        Color(red: 0.60, green: 0.66, blue: 1.00),
        Color(red: 0.38, green: 0.84, blue: 0.72),
        Color(red: 0.95, green: 0.79, blue: 0.41),
        Color(red: 0.44, green: 0.77, blue: 0.96),
        Color(red: 0.95, green: 0.55, blue: 0.67),
    ]

    static func color(at index: Int) -> Color {
        self.colors[index % self.colors.count]
    }
}

private struct ShareStatsMark: View {
    let accent: Color

    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array([0.38, 0.68, 1.0].enumerated()), id: \.offset) { _, height in
                Capsule()
                    .fill(self.accent)
                    .frame(width: 5, height: 28 * height)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}
