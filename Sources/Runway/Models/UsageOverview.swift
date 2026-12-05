import Foundation

enum QuotaWindow {
    static let sessionByWeek = [
        "weekly": "session",
        "geminiWeekly": "geminiSession",
        "nonGeminiWeekly": "nonGeminiSession",
        "sparkWeekly": "spark"
    ]

    static func weeklyKey(_ descriptor: WidgetDescriptor, data: WidgetData) -> String? {
        let keys = descriptor.limitResources.map(\.key)
        if let key = keys.first(where: { sessionByWeek[$0] != nil }) { return key }
        guard data.kind == .percent,
              data.periodDurationMs == MetricPeriod.weekMs || descriptor.sample.periodDurationMs == MetricPeriod.weekMs
        else { return nil }
        return keys.first ?? "weekly"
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
            let repeats = Dictionary(grouping: entries, by: { $0.short.lowercased() })
            for entry in entries {
                let repeated = (repeats[entry.short.lowercased()]?.count ?? 0) > 1
                let suffix = ProviderAccountID.hash8(entry.provider.id).prefix(4)
                names[entry.provider.id] = Name(
                    full: entry.full,
                    short: repeated ? "\(entry.short.prefix(5))·\(suffix)" : entry.short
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
        var weeklyKey: String? { QuotaWindow.weeklyKey(descriptor, data: data) }
        var sessionKey: String? { QuotaWindow.sessionKey(descriptor, data: data) }
    }

    struct Row: Identifiable {
        let label: String?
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
        accountName: String?,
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
                let label = [accountName, pool].compactMap { $0 }.joined(separator: " · ").nilIfEmpty
                return Row(label: label, primary: reading, session: session,
                           notice: index == 0 ? notice : nil, id: reading.id)
            }
        }
        let primary = readings.first { $0.data.hasData && $0.data.isBounded }
            ?? readings.first { $0.data.hasData && !$0.data.isChart }
            ?? readings.first { !$0.data.isChart }
        return [Row(label: accountName, primary: primary, session: nil, notice: notice, id: provider.id)]
    }
}
