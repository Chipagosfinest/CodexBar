import SwiftUI

struct ShareStatsCardView: View {
    static let size = CGSize(width: 1200, height: 630)

    let payload: ShareStatsPayload

    static func providerDisplayLimit(for providerCount: Int) -> Int {
        min(providerCount, 4)
    }

    @Environment(\.colorScheme) private var colorScheme
    private let accent = Color(red: 0.93, green: 0.56, blue: 0.36)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            self.header
            self.hero
                .padding(.top, 16)
            Rectangle()
                .fill(Color.secondary.opacity(0.22))
                .frame(height: 1)
                .padding(.vertical, 17)
            self.rankings
                .frame(height: 306, alignment: .top)
            Spacer(minLength: 10)
            self.footer
        }
        .padding(.horizontal, 52)
        .padding(.vertical, 34)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(self.colorScheme == .dark ? Color(white: 0x17 / 255) : .white)
        .foregroundStyle(.primary)
    }

    private var header: some View {
        HStack(alignment: .center) {
            HStack(spacing: 14) {
                ShareStatsMark(accent: self.accent)
                    .frame(width: 34, height: 34)
                Text("CodexBar")
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
            }
            Spacer()
            Text(L("LOCAL SNAPSHOT"))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .tracking(1.8)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 15)
                .padding(.vertical, 9)
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.secondary.opacity(0.45), lineWidth: 1)
                }
        }
    }

    private var hero: some View {
        HStack(alignment: .bottom, spacing: 52) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("TRACKED TOKENS · %@", String(describing: self.periodLabel)))
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .tracking(1.8)
                    .foregroundStyle(.secondary)
                Text(self.trackedTokensText)
                    .font(.system(size: 104, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 9) {
                Text(self.payload.currencies.contains { $0.grokRecordedCost != nil }
                    ? self.spendLabel : L("EST. %@", String(describing: self.spendLabel)))
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
                ForEach(self.payload.currencies.prefix(2)) { currency in
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(currency.currencyCode) · \(currency.coveredDayCount)/\(self.coverageDenominator)")
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(self.spendText(for: currency))
                            .font(.system(size: 32, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                    }
                }
                Text(self.currencySummary)
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 390, alignment: .leading)
        }
        .frame(height: 132, alignment: .bottom)
    }

    private var currencySummary: String {
        let hiddenCount = self.payload.currencies.count - min(self.payload.currencies.count, 2)
        return hiddenCount > 0
            ? L("+%d more currencies · see provider blocks", hiddenCount)
            : ShareStatsFormatting.providerSummary(count: self.payload.providers.count)
            + L(" · native currencies kept separate")
    }

    private var rankings: some View {
        VStack(alignment: .leading, spacing: 0) {
            self.sectionHeader(L("TOP PROVIDERS"), detail: L("MODELS BY % OF PROVIDER TOKENS"))
                .frame(height: 21)
                .padding(.bottom, 8)
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: 16, alignment: .top),
                    count: self.payload.providers.count == 1 ? 1 : 2),
                alignment: .leading,
                spacing: 12)
            {
                ForEach(Array(self.payload.providers.prefix(4).enumerated()), id: \.offset) { _, provider in
                    ShareStatsProviderBlock(
                        provider: provider,
                        days: self.payload.days,
                        isFullWidth: self.payload.providers.count == 1)
                }
            }
            .frame(height: 232, alignment: .topLeading)
            .padding(.bottom, 8)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 12) {
                    Text(L("Only aggregate usage, plan tier, and spend are included."))
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if self.payload.providers.count > 4 {
                        Text(L("+%d more", self.payload.providers.count - 4))
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                }
                .frame(height: 17)
                Text(ShareStatsFormatting.grokRecordedSpendDisclosure(self.payload)
                    ?? L("Same model through another provider is listed under that provider."))
                    .font(.system(size: 13.5, weight: .regular, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                    .frame(height: 17)
            }
            .foregroundStyle(.secondary)
        }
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

    private var coverageDenominator: String {
        self.isAllTime ? L("all") : L("%dd", self.payload.days)
    }

    private func spendText(for currency: ShareStatsCurrencyPayload) -> String {
        guard let cost = currency.estimatedCost else { return L("Unavailable") }
        let formatted = ShareStatsFormatting.currency(cost, code: currency.currencyCode)
        return "~\(formatted)"
    }

    private func sectionHeader(_ title: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .tracking(1.5)
            Spacer()
            Text(detail)
                .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                .tracking(1.0)
        }
        .foregroundStyle(.secondary)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Label(L("LOCAL · AGGREGATE ONLY"), systemImage: "lock.shield")
            Spacer()
            Text(L("DATA THROUGH %@", String(describing: ShareStatsFormatting.dataThrough(self.payload).uppercased())))
        }
        .font(.system(size: 14, weight: .medium, design: .rounded))
        .tracking(0.7)
        .foregroundStyle(.secondary)
    }
}

private struct ShareStatsProviderBlock: View {
    let provider: ShareStatsProviderPayload
    let days: Int
    let isFullWidth: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            self.header
                .frame(height: 22)
            Rectangle()
                .fill(Color.primary.opacity(self.colorScheme == .dark ? 0.11 : 0.08))
                .frame(height: 1)
                .padding(.vertical, 4)
            VStack(alignment: .leading, spacing: self.isFullWidth ? 4 : 3) {
                if self.provider.models.isEmpty {
                    Text(L("Model detail unavailable"))
                        .font(.system(size: 13.5, weight: .regular, design: .rounded))
                        .foregroundStyle(.secondary)
                        .frame(height: self.isFullWidth ? 22 : 19)
                } else {
                    ForEach(Array(self.provider.models.prefix(3).enumerated()), id: \.offset) { _, model in
                        ShareStatsProviderModelRow(
                            model: model,
                            provider: self.provider,
                            isFullWidth: self.isFullWidth,
                            hasUnpricedModel: self.provider.models.prefix(3).contains { $0.estimatedCost == nil })
                    }
                }
            }
            .frame(height: self.isFullWidth ? 74 : 63, alignment: .topLeading)
        }
        .padding(.horizontal, self.isFullWidth ? 14 : 12)
        .padding(.vertical, self.isFullWidth ? 12 : 8)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(
            Color.primary.opacity(self.colorScheme == .dark ? 0.05 : 0.035),
            in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.primary.opacity(self.colorScheme == .dark ? 0.12 : 0.10), lineWidth: 1)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            SpendProviderIcon(provider: self.provider.provider, size: 20)
            self.providerLabel
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .truncationMode(.tail)
                .layoutPriority(1)
            Spacer(minLength: 10)
            self.totalLabel
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .layoutPriority(0)
        }
    }

    @ViewBuilder
    private var providerLabel: some View {
        if self.provider.isSharedPool {
            ViewThatFits(in: .horizontal) {
                self.providerTitle(includePlan: true)
                    .fixedSize(horizontal: true, vertical: false)
                HStack(spacing: 0) {
                    self.providerTitle(includePlan: false, includePool: false)
                    self.sharedPoolLabel
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        } else {
            self.providerTitle(includePlan: true)
        }
    }

    private var sharedPoolLabel: Text {
        Text(L(" · shared pool"))
            .font(.system(size: 13.5, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
    }

    private func providerTitle(includePlan: Bool, includePool: Bool = true) -> Text {
        let name = Text(self.provider.displayTitle)
            .font(.system(size: 16, weight: .semibold, design: .rounded))
        let plan = Text(includePlan ? self.provider.subscriptionName.map { " · \($0)" } ?? "" : "")
            .font(.system(size: 14, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
        let pool = self.provider.isSharedPool && includePool ? self.sharedPoolLabel : Text("")
        return Text("\(name)\(plan)\(pool)")
    }

    private var totalLabel: some View {
        let parts = ShareStatsFormatting.providerTotalParts(self.provider, days: self.days)
        let primary = Text(parts.primary)
            .font(.system(size: 14, weight: .semibold, design: .rounded))
        let secondary = Text(parts.secondary)
            .font(.system(size: 13.5, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
        return ViewThatFits(in: .horizontal) {
            Text("\(primary)\(secondary)")
                .fixedSize(horizontal: true, vertical: false)
            primary
        }
    }
}

private struct ShareStatsProviderModelRow: View {
    let model: ShareStatsProviderModelPayload
    let provider: ShareStatsProviderPayload
    let isFullWidth: Bool
    let hasUnpricedModel: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 0) {
            Text(self.model.modelName)
                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                .foregroundStyle(self.isOther ? .secondary : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, self.isFullWidth ? 16 : 10)
            self.shareBar
                .padding(.trailing, self.isFullWidth ? 12 : 8)
            Text(ShareStatsFormatting.shareText(self.share))
                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: self.isFullWidth ? 48 : 40, alignment: .trailing)
                .padding(.trailing, self.isFullWidth ? 14 : 10)
            self.valueLabel
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(
                    width: self.hasUnpricedModel ? (self.isFullWidth ? 184 : 164) : (self.isFullWidth ? 118 : 102),
                    alignment: .trailing)
        }
        .frame(height: self.isFullWidth ? 22 : 19)
    }

    private var valueLabel: Text {
        let parts = ShareStatsFormatting.modelValueParts(self.model, currencyCode: self.provider.currencyCode)
        let value = Text(parts.primary)
            .font(.system(size: 13.5, weight: .medium, design: .rounded))
            .foregroundStyle(self.isOther ? .secondary : .primary)
        let tag = Text(parts.tag)
            .font(.system(size: 13.5, weight: .regular, design: .rounded))
            .foregroundStyle(.secondary)
        return Text("\(value)\(tag)")
    }

    private var isOther: Bool {
        self.model.otherModelCount > 0
    }

    private var share: Double {
        ShareStatsFormatting.modelShare(self.model, providerTokens: self.provider.totalTokens)
    }

    private var shareBar: some View {
        let width: CGFloat = self.isFullWidth ? 180 : 72
        return Capsule()
            .fill(Color.primary.opacity(self.colorScheme == .dark ? 0.14 : 0.10))
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(self.isOther ? 0.42 : self.colorScheme == .dark ? 0.62 : 0.58))
                    .frame(width: self.share > 0 ? max(3, width * CGFloat(self.share)) : 0)
            }
            .frame(width: width, height: 4)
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
