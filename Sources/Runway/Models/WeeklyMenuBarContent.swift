import Foundation

extension MenuBarContentBuilder {
    static func buildWeekly(
        groups: [ProviderMetrics],
        data: (WidgetDescriptor) -> WidgetData,
        title: (Provider) -> String,
        accountNames: UsageAccountNames,
        sessionDescriptors: (String) -> [WidgetDescriptor],
        loginRequired: (String) -> Bool
    ) -> MenuBarContent {
        let families = groupByProvider(groups, provider: \.provider)
        let visible = families.flatMap { family in
            var showMark = true
            return family.compactMap { group -> MenuBarContent.Group? in
                let weekly = group.metrics.map { UsageOverview.Reading(descriptor: $0, data: data($0)) }
                    .filter { $0.weeklyKey != nil || QuotaWindow.isGrokBot($0.descriptor) }
                let needsLogin = loginRequired(group.id)
                guard let chosen = weekly.first(where: { $0.data.hasData }) ?? (needsLogin ? weekly.first : nil) else {
                    return nil
                }
                let pairedKey = chosen.weeklyKey.flatMap { QuotaWindow.sessionByWeek[$0] }
                let sessionExhausted = !needsLogin && pairedKey.map { key in
                    sessionDescriptors(group.id).contains { descriptor in
                        let value = data(descriptor)
                        return QuotaWindow.sessionKey(descriptor, data: value) == key && QuotaWindow.isExhausted(value)
                    }
                } == true
                let mark = showMark
                showMark = false
                let isGrokBot = QuotaWindow.isGrokBot(chosen.descriptor)
                return MenuBarContent.Group(
                    providerID: group.id,
                    displayName: isGrokBot ? "Grok Bot" : title(group.provider),
                    icon: isGrokBot ? .providerMark("grok") : group.provider.icon,
                    metrics: needsLogin ? [] : [resolve(chosen.descriptor, chosen.data)],
                    loginRequired: needsLogin,
                    weekly: .init(
                        alias: accountNames.names[group.id]?.short,
                        showMark: mark,
                        sessionExhausted: sessionExhausted,
                        lowWeeklyBalance: !needsLogin && chosen.data.remainingFraction <= 0.15
                    )
                )
            }
        }
        return MenuBarContent(groups: visible, bars: [])
    }
}
