import SwiftUI

/// The dashboard-only scrolling content. Screen switching, panel sizing, fixed bars, keyboard handling,
/// and close/reset behavior stay with `DashboardView`.
struct DashboardContentView: View {
    let container: AppContainer
    let layout: LayoutStore
    let updater: UpdaterController
    /// The auto-fit height sink this screen's scroll content reports into (owned by `DashboardView`).
    let heightCoordinator: PanelHeightCoordinator
    let reorderSpaceName: String
    let horizontalPadding: CGFloat
    let bottomGap: CGFloat

    @Binding var reorderLift: ReorderLift?
    @Binding var scrollPosition: ScrollPosition

    @State private var showsDetails = false

    private let density = DensitySetting.compact
    @AppStorage(TotalSpendSetting.key) private var showTotalSpend = true

    var body: some View {
        let displayGroups = layout.dashboardGroups(dataStore: container.dataStore)
        PopoverScrollView(heightCoordinator: heightCoordinator, screen: .dashboard) {
            VStack(alignment: .leading, spacing: 0) {
                // A pending update found by a scheduled Sparkle check tops everything — it's the
                // reminder the buried Sparkle window can't deliver for a dockless app.
                if let updateVersion = updater.availableUpdateVersion {
                    UpdateBannerCard(version: updateVersion)
                        .padding(.bottom, density.sectionSpacing)
                        .transition(.scaleOrInstant(scale: 0.95))
                }
                // The one-time first-run hint sits above the provider sections (and above the
                // empty-state line, which a fresh install can hit while nothing has data yet).
                if container.onboarding.isCustomizeHintPending {
                    CustomizeHintCard()
                        .padding(.bottom, density.sectionSpacing)
                        .transition(.scaleOrInstant(scale: 0.95))
                }
                widgetContent(displayGroups)
            }
            .animation(Motion.spring, value: container.onboarding.isCustomizeHintPending)
            .animation(Motion.spring, value: updater.availableUpdateVersion)
            .padding(.horizontal, horizontalPadding)
            .padding(.top, density.contentTopPadding)
            .padding(.bottom, bottomGap)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollPosition($scrollPosition)
    }

    @ViewBuilder
    private func widgetContent(_ displayGroups: [ProviderGroup]) -> some View {
        if displayGroups.isEmpty {
            Text("Open Customize to choose what to show.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .padding(.horizontal, 16)
        } else {
            AllUsageView(sections: overviewSections, displayMode: container.dataStore.meterStyle)
        }
        let showsSpend = showTotalSpend && layout.hasSpendCapableProvider
        if showsSpend || !displayGroups.isEmpty {
            DisclosureGroup("More Details", isExpanded: $showsDetails) {
                VStack(alignment: .leading, spacing: density.sectionSpacing) {
                    if showsSpend { TotalSpendCard() }
                    if !displayGroups.isEmpty {
                        WidgetGroupedListView(
                            groups: displayGroups,
                            reorderSpaceName: reorderSpaceName,
                            reorderLift: $reorderLift
                        )
                    }
                }
                .padding(.top, density.sectionSpacing)
            }
            .padding(.top, density.sectionSpacing)
        }
    }

    private var overviewSections: [UsageOverview.Section] {
        let store = container.dataStore
        let groups = layout.displayGroups(matching: store.isMetricApplicable)
        let names = container.usageAccountNames.names
        return groupByProvider(groups, provider: \.provider).compactMap { family in
            guard let first = family.first?.provider else { return nil }
            let rows = family.flatMap { group in
                let descriptors = group.widgets.compactMap(layout.descriptor(for:))
                let readings = descriptors.map { UsageOverview.Reading(descriptor: $0, data: store.data(for: $0)) }
                let notice = store.headerNotice(for: group.id) ?? store.stalenessHint(for: group.id)?.label
                return UsageOverview.rows(
                    provider: group.provider,
                    accountName: names[group.id]?.full,
                    readings: readings,
                    notice: notice
                )
            }
            return UsageOverview.Section(
                id: ProviderAccountID.family(of: first.id),
                title: ProviderAccountID.familyDisplayName(ProviderAccountID.family(of: first.id))
                    ?? first.displayName,
                icon: first.icon,
                rows: rows
            )
        }
    }
}
