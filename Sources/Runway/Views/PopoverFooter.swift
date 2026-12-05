import SwiftUI

/// Fixed popover footer chrome, shown on the dashboard only: a single compact line with the app
/// identity and the next-update countdown (plus the transient copy
/// confirmation and pin-limit notice). Keyed on the screen of the page it sits on (never the
/// destination) — during the screen-switch push both pages are briefly mounted, and each keeps its
/// own footer as it travels (see `DashboardView.screenView`).
///
/// The footer is a **fixed-height safe-area bar** (`pinnedFooter` in `DashboardView.screenView`):
/// the bar's position is re-derived from the per-frame layout of the animated panel frame, which is
/// what keeps it hugging the panel's bottom edge on every interpolated frame of a height morph. (A
/// bottom-aligned overlay on the height frame was tried and reverted — an overlay's position animates
/// as its own attribute, and when content changes land in one transaction with the height retarget in
/// a second, that spring runs phase-shifted and the footer visibly trails the moving edge.)
struct PopoverFooter: View {
    let screen: PopoverScreen
    let layout: LayoutStore
    let dataStore: WidgetDataStore
    let horizontalPadding: CGFloat
    /// The bar's fixed height — `DashboardView.footerHeight`, the same constant the height
    /// coordinator sums into each screen's morph target.
    let height: CGFloat

    @Environment(DashboardClock.self) private var clock: DashboardClock?

    @ViewBuilder
    var body: some View {
        if screen == .dashboard {
            HStack(alignment: .center, spacing: 10) {
                footerIdentity
                Spacer(minLength: 8)
                updateStatusLabel(now: clock?.perSecond ?? Date())
            }
            .padding(.horizontal, horizontalPadding)
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .barGlass()
            .overlay(alignment: .top) {
                if layout.shareConfirmation {
                    shareCopiedPill
                        .offset(y: -34)
                }
            }
            .animation(Motion.spring, value: layout.shareConfirmation)
            .animation(Motion.spring, value: layout.shareConfirmationTrigger)
        }
    }

    private var shareCopiedPill: some View {
        TransientPill(
            systemImage: "checkmark.circle.fill",
            text: "Copied to clipboard",
            tint: Theme.positive,
            trigger: layout.shareConfirmationTrigger
        )
    }

    /// The leading identity line — the app version, swapped for the transient pin-limit notice while
    /// one is showing.
    private var footerIdentity: some View {
        Group {
            if let notice = layout.pinLimitNotice {
                Text(notice)
                    .foregroundStyle(Theme.notice)
                    .denyShake(trigger: layout.pinNoticeShakeTrigger, shakeOnAppear: true)
            } else {
                Text("Runway \(AppInfo.version)")
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .animation(Motion.spring, value: layout.pinLimitNotice)
    }

    private func updateStatusLabel(now: Date) -> some View {
        HStack(spacing: 4) {
            if isUpdating {
                ProgressView()
                    .controlSize(.mini)
            } else {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 9, weight: .semibold))
                // The countdown must sit perfectly still: no rolling-digit transition, and a slot
                // reserved for the widest value ("59s") so a tick that drops a digit can't nudge the
                // glyph or the gear sideways. The text just swaps in place each second.
                ZStack(alignment: .leading) {
                    Text("59s")
                        .monospacedDigit()
                        .hidden()
                    Text(countdownText(now: now))
                        .monospacedDigit()
                }
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private var isUpdating: Bool {
        dataStore.isPreparingInteractiveRefresh || !dataStore.refreshingProviderIDs.isEmpty
    }

    private func countdownText(now: Date) -> String {
        let base = dataStore.lastRefreshAt ?? now
        let remaining = max(0, base.addingTimeInterval(RefreshSetting.interval).timeIntervalSince(now))
        let totalSeconds = Int(remaining.rounded(.up))
        if totalSeconds >= 60 {
            let minutes = Int((Double(totalSeconds) / 60).rounded(.up))
            return "\(minutes)m"
        }
        return "\(totalSeconds)s"
    }
}
