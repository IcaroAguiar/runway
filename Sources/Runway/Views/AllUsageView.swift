import SwiftUI

struct AllUsageView: View {
    let sections: [UsageOverview.Section]
    let displayMode: WidgetDisplayMode
    @Environment(DashboardClock.self) private var clock: DashboardClock?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(displayMode == .remaining ? "Available Quota" : "Used Quota")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 2)
            ForEach(sections) { section in
                AllUsageCard(section: section, now: clock?.halfMinute ?? Date())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct AllUsageCard: View {
    let section: UsageOverview.Section
    let now: Date

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Label {
                    Text(section.title).font(.system(size: 13, weight: .semibold))
                } icon: {
                    UsageProviderIcon(source: section.icon).frame(width: 20, height: 20)
                }
                .frame(width: 112, alignment: .leading)
                Text(isWeekly ? "Weekly" : "Current Usage")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if section.showsSession {
                    Text("5 Hours").foregroundStyle(.secondary)
                        .frame(width: 113, alignment: .leading)
                }
            }
            .font(.caption2)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .accessibilityAddTraits(.isHeader)
            ForEach(section.rows) { row in
                Divider()
                usageRow(row)
            }
        }
        .cardSurface()
        .clipShape(.rect(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9).strokeBorder(.quaternary, lineWidth: 0.5)
                .allowsHitTesting(false)
        }
    }

    private var isWeekly: Bool {
        section.rows.contains { $0.primary?.isWeeklyQuota == true }
    }

    private func usageRow(_ row: UsageOverview.Row) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 9) {
                rowLabel(row).frame(width: 112, alignment: .leading)
                if let primary = row.primary {
                    reading(primary, secondary: false)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text("No Data").font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if section.showsSession {
                    Group {
                        if let session = row.session {
                            reading(session, secondary: true)
                        }
                    }
                    .frame(width: 113, alignment: .leading)
                }
            }
            if let notice = row.notice {
                Text(notice).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func rowLabel(_ row: UsageOverview.Row) -> some View {
        let label = row.label ?? row.primary.map { $0.isWeeklyQuota ? "Quota" : $0.descriptor.title } ?? "Account"
        return VStack(alignment: .leading, spacing: 3) {
            ViewThatFits(in: .horizontal) {
                Text(label).fixedSize(horizontal: true, vertical: false)
                Text(row.shortLabel ?? label).lineLimit(2)
            }
            .font(.system(size: 12, weight: .semibold))
            .accessibilityLabel(label)
            if let pool = row.poolLabel {
                Text(pool).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func reading(_ reading: UsageOverview.Reading, secondary: Bool) -> some View {
        let data = reading.data
        let exhausted = QuotaWindow.isExhausted(data)
        let low = data.isBounded && data.hasData && data.remainingFraction <= 0.15
        let tint: Color = exhausted ? .red : low ? .orange : secondary ? .secondary : .primary
        let headline = exhausted && secondary
            ? "Limit Reached"
            : data.isFreshSessionWindow(now: now) ? "Not Started" : data.hasData ? data.valueText : "—"
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(headline)
                    .font(.system(size: secondary ? 11 : 15, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .foregroundStyle(tint)
                if !secondary, data.hasData, data.isBounded {
                    quotaMeter(fraction: data.fraction, tint: low ? tint : .secondary)
                }
            }
            if let detail = readingDetail(reading), detail != headline {
                Text(detail).font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(secondary ? "5 Hours" : reading.descriptor.title)
        .accessibilityValue([headline, readingDetail(reading)].compactMap { $0 }.joined(separator: ", "))
    }

    private func readingDetail(_ reading: UsageOverview.Reading) -> String? {
        let data = reading.data
        if !data.hasData { return "No Data" }
        if !data.isBounded { return data.unboundedSubtitle }
        guard data.resetsAt != nil else { return data.subtitleOverride }
        return data.boundedTrailingText(now: now)
    }

    private func quotaMeter(fraction: Double, tint: Color) -> some View {
        Capsule()
            .fill(Color.primary.opacity(0.12))
            .overlay(alignment: .leading) {
                Capsule().fill(tint).frame(width: 42 * fraction)
            }
            .frame(width: 42, height: 4)
            .accessibilityHidden(true)
    }
}
