import Foundation

enum QuotaWindow {
    static let sessionByWeek = [
        "weekly": "session",
        "geminiWeekly": "geminiSession",
        "nonGeminiWeekly": "nonGeminiSession",
        "sparkWeekly": "spark"
    ]

    static func weeklyKey(_ descriptor: WidgetDescriptor) -> String? {
        descriptor.limitResources.lazy.map(\.key).first { sessionByWeek[$0] != nil }
    }

    static func isGrokBot(_ descriptor: WidgetDescriptor) -> Bool {
        descriptor.limitResources.contains { $0.key == "grokBot" }
    }

    static func sessionKey(_ descriptor: WidgetDescriptor, data: WidgetData) -> String? {
        guard data.kind == .percent else { return nil }
        let period = data.periodDurationMs ?? descriptor.sample.periodDurationMs
        let key = descriptor.limitResources.first?.key ?? "session"
        if period == MetricPeriod.sessionMs { return key }
        guard period == nil, descriptor.sample.sessionStartSignal != nil,
              sessionByWeek.values.contains(key) else { return nil }
        return key
    }

    static func isExhausted(_ data: WidgetData) -> Bool {
        guard data.hasData, let limit = data.limit, limit > 0,
              data.used.isFinite, limit.isFinite else { return false }
        return data.used >= limit
    }
}

struct UsageAccountNames {
    struct Name {
        let full: String
        let short: String
    }

    let names: [String: Name]

    init(providers: [Provider], label: (Provider) -> String, nickname: (Provider) -> String?) {
        var names: [String: Name] = [:]
        for family in groupByProvider(providers, provider: { $0 }) where family.count > 1 {
            let entries = family.map { provider in
                let displayName = label(provider)
                let candidate = nickname(provider) ?? displayName
                let short = String(candidate.prefix(10))
                return (provider: provider, full: displayName, short: short)
            }
            let shortLabels = Dictionary(grouping: entries, by: { $0.short.lowercased() })
            let fullLabels = Dictionary(grouping: entries, by: { $0.full.lowercased() })
            for entry in entries {
                let repeatedShort = (shortLabels[entry.short.lowercased()]?.count ?? 0) > 1
                let repeatedFull = (fullLabels[entry.full.lowercased()]?.count ?? 0) > 1
                let suffix = ProviderAccountID.hash8(entry.provider.id).prefix(4)
                names[entry.provider.id] = Name(
                    full: repeatedFull ? "\(entry.full) · \(suffix)" : entry.full,
                    short: repeatedShort || repeatedFull ? "\(entry.short.prefix(5))·\(suffix)" : entry.short
                )
            }
        }
        self.names = names
    }
}

func groupByProvider<Element>(_ elements: [Element], provider: (Element) -> Provider) -> [[Element]] {
    let groups = Dictionary(grouping: elements, by: { ProviderAccountID.family(of: provider($0).id) })
    var seen = Set<String>()
    return elements.compactMap { element in
        let family = ProviderAccountID.family(of: provider(element).id)
        return seen.insert(family).inserted ? groups[family] : nil
    }
}

struct UsageOverview {
    struct Reading: Identifiable {
        let descriptor: WidgetDescriptor
        let data: WidgetData
        var id: String { descriptor.id }
        var weeklyKey: String? { QuotaWindow.weeklyKey(descriptor) }
        var isWeeklyQuota: Bool { weeklyKey != nil || QuotaWindow.isGrokBot(descriptor) }
        var sessionKey: String? { QuotaWindow.sessionKey(descriptor, data: data) }
    }

    struct GroupInput {
        let provider: Provider
        let accountName: UsageAccountNames.Name?
        let readings: [Reading]
        let notice: String?
    }

    struct Row: Identifiable {
        let label: String?
        let shortLabel: String?
        let poolLabel: String?
        let primary: Reading?
        let session: Reading?
        let notice: String?
        let id: String
    }

    struct Section: Identifiable {
        let id: String
        let title: String
        let icon: IconSource
        let rows: [Row]
        var showsSession: Bool { rows.contains { $0.session != nil } }
    }

    static func rows(
        provider: Provider,
        accountName: UsageAccountNames.Name?,
        readings: [Reading],
        notice: String?
    ) -> [Row] {
        let weekly = readings.filter { $0.weeklyKey != nil }
        if !weekly.isEmpty {
            return weekly.enumerated().map { index, reading in
                let sessionKey = reading.weeklyKey.flatMap { QuotaWindow.sessionByWeek[$0] }
                let session = sessionKey.flatMap { key in readings.first { $0.sessionKey == key } }
                let pool: String?
                switch reading.weeklyKey {
                case "geminiWeekly": pool = "Gemini"
                case "nonGeminiWeekly": pool = "Claude & GPT"
                case "sparkWeekly": pool = "Spark"
                default: pool = nil
                }
                return Row(
                    label: accountName?.full ?? pool, shortLabel: accountName?.short,
                    poolLabel: accountName == nil ? nil : pool, primary: reading, session: session,
                    notice: index == 0 ? notice : nil, id: reading.id
                )
            }
        }
        let reported = readings.filter { $0.data.hasData && !$0.data.isChart }
        let primary = reported.first { $0.descriptor.limitResources.contains { $0.key == "totalUsage" } }
            ?? reported.first { $0.data.isBounded }
            ?? reported.first
            ?? readings.first { !$0.data.isChart }
        return [Row(label: accountName?.full, shortLabel: accountName?.short, poolLabel: nil,
                    primary: primary, session: nil, notice: notice, id: provider.id)]
    }

    static func sections(groups: [GroupInput]) -> [Section] {
        var grokBotRows: [Row] = []
        var sections: [Section] = []
        var cursorSectionIndex: Int?

        for family in groupByProvider(groups, provider: \.provider) {
            guard let first = family.first?.provider else { continue }
            let familyID = ProviderAccountID.family(of: first.id)
            let rows = family.flatMap { group -> [Row] in
                let grokBots = group.readings.filter {
                    QuotaWindow.isGrokBot($0.descriptor) && $0.data.hasData
                }
                for reading in grokBots {
                    grokBotRows.append(Row(
                        label: "Grok Bot",
                        shortLabel: nil,
                        poolLabel: nil,
                        primary: reading,
                        session: nil,
                        notice: nil,
                        id: reading.id
                    ))
                }
                let remaining = group.readings.filter { !QuotaWindow.isGrokBot($0.descriptor) }
                guard !remaining.isEmpty || grokBots.isEmpty else { return [] }
                return Self.rows(
                    provider: group.provider,
                    accountName: group.accountName,
                    readings: remaining,
                    notice: group.notice
                )
            }
            guard !rows.isEmpty else { continue }
            if familyID == "cursor" {
                cursorSectionIndex = sections.count
            }
            sections.append(Section(
                id: familyID,
                title: ProviderAccountID.familyDisplayName(familyID) ?? first.displayName,
                icon: first.icon,
                rows: rows
            ))
        }

        if !grokBotRows.isEmpty {
            if let grokIndex = sections.firstIndex(where: { $0.id == "grok" }) {
                let existing = sections[grokIndex]
                sections[grokIndex] = Section(
                    id: existing.id,
                    title: existing.title,
                    icon: existing.icon,
                    rows: existing.rows + grokBotRows
                )
            } else {
                let grokSection = Section(
                    id: "grok",
                    title: "Grok",
                    icon: .providerMark("grok"),
                    rows: grokBotRows
                )
                if let cursorIndex = cursorSectionIndex {
                    sections.insert(grokSection, at: cursorIndex + 1)
                } else {
                    sections.append(grokSection)
                }
            }
        }

        return sections
    }
}
