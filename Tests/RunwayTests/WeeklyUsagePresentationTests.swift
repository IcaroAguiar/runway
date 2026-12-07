import AppKit
import XCTest
@testable import Runway

@MainActor
final class WeeklyUsagePresentationTests: XCTestCase {
    func testStripGroupsAccountsAndKeepsWeeklyVisibleDuringSessionExhaustion() throws {
        let personal = provider("claude", family: "claude")
        let team = provider("claude@team", family: "claude")
        let antigravity = provider("antigravity", family: "antigravity")
        let cursor = provider("cursor", family: "cursor")
        let session = reading(personal, "session", used: 100, period: MetricPeriod.sessionMs)
        let weekly = reading(personal, "weekly", used: 41, period: MetricPeriod.weekMs)
        let teamWeek = reading(team, "weekly", used: 30, period: MetricPeriod.weekMs)
        let gemini = reading(antigravity, "geminiWeekly", used: 8, period: MetricPeriod.weekMs)
        let otherSession = reading(antigravity, "nonGeminiSession", used: 100, period: MetricPeriod.sessionMs)
        let modelUsage = reading(cursor, "autoUsage", used: 41, period: MetricPeriod.monthMs)
        let groups = [group(personal, [session, weekly]), group(antigravity, [gemini]),
                      group(team, [teamWeek]), group(cursor, [modelUsage])]
        let values = [session, weekly, teamWeek, gemini, otherSession, modelUsage]
        let names = UsageAccountNames(providers: groups.map(\.provider), label: { $0.displayName }) {
            [personal.id: "Me", team.id: "Tetra"][$0.id]
        }
        let content = MenuBarContentBuilder.buildWeekly(
            groups: groups,
            data: { descriptor in values.first { $0.id == descriptor.id }?.data ?? descriptor.sample },
            title: { $0.displayName },
            accountNames: names,
            sessionDescriptors: { id in values.filter { $0.descriptor.providerID == id }.map(\.descriptor) },
            loginRequired: { _ in false }
        )

        XCTAssertEqual(content.groups.map(\.providerID), [personal.id, team.id, antigravity.id])
        XCTAssertEqual(content.groups.map { $0.weekly?.showMark }, [true, false, true])
        XCTAssertEqual(content.groups.map { $0.weekly?.alias }, ["Me", "Tetra", nil])
        XCTAssertEqual(content.groups.flatMap(\.metrics).map(\.value), ["59%", "70%", "92%"])
        XCTAssertEqual(content.groups.map(\.hasSessionAlert), [true, false, false])
        XCTAssertTrue(content.accessibilityText.contains("Weekly 59%, 5-hour limit reached"))

        let light = try XCTUnwrap(MenuBarStripRenderer.presentation(for: content, style: .text))
        let dark = try XCTUnwrap(MenuBarStripRenderer.presentation(for: content, style: .text, darkAppearance: true))
        XCTAssertFalse(light.image.isTemplate)
        XCTAssertFalse(dark.image === light.image)
        XCTAssertLessThanOrEqual(light.image.size.height, 22)
        XCTAssertLessThanOrEqual(dark.image.size.height, 22)
        XCTAssertEqual(light.toolTipRegions.count, 3)
        XCTAssertTrue(light.toolTipRegions[0].displayName.contains("5-hour limit reached"))
    }

    func testStripNeverShowsAReadingFromAnUnavailableLogin() throws {
        let claude = provider("claude", family: "claude")
        let week = reading(claude, "weekly", used: 10, period: MetricPeriod.weekMs)
        let content = MenuBarContentBuilder.buildWeekly(
            groups: [group(claude, [week])],
            data: { _ in week.data },
            title: { $0.displayName },
            accountNames: UsageAccountNames(providers: [claude], label: { $0.displayName }, nickname: { _ in nil }),
            sessionDescriptors: { _ in [] },
            loginRequired: { _ in true }
        )
        let visible = try XCTUnwrap(content.groups.first)
        XCTAssertTrue(visible.loginRequired)
        XCTAssertTrue(visible.metrics.isEmpty)
        XCTAssertNil(visible.weekly?.alias)
    }

    func testOverviewPairsIndependentWindowsAndKeepsMissingDifferentFromZero() throws {
        let antigravity = provider("antigravity", family: "antigravity")
        let gemini = reading(antigravity, "geminiWeekly", used: 8, period: MetricPeriod.weekMs)
        let session = reading(antigravity, "geminiSession", used: 31, period: MetricPeriod.sessionMs)
        let other = reading(antigravity, "nonGeminiWeekly", used: 100, period: MetricPeriod.weekMs)
        let missing = reading(antigravity, "nonGeminiSession", used: 0, period: MetricPeriod.sessionMs, hasData: false)
        let rows = UsageOverview.rows(provider: antigravity, accountName: nil,
                                      readings: [session, gemini, missing, other], notice: nil)

        XCTAssertEqual(rows.map(\.label), ["Gemini", "Claude & GPT"])
        XCTAssertEqual(rows[0].session?.data.valueText, "69%")
        XCTAssertEqual(rows[1].primary?.data.valueText, "0%")
        XCTAssertEqual(rows[1].session?.data.hasData, false)
        XCTAssertFalse(QuotaWindow.isExhausted(try XCTUnwrap(rows[1].session?.data)))
    }

    func testModelSpecificSevenDayWindowsDoNotReplaceAccountQuota() throws {
        let claude = provider("claude", family: "claude")
        let fable = reading(claude, "fable", used: 80, period: MetricPeriod.weekMs)
        let weekly = reading(claude, "weekly", used: 41, period: MetricPeriod.weekMs)
        let session = reading(claude, "session", used: 100, period: MetricPeriod.sessionMs)
        let readings = [fable, weekly, session]

        let content = MenuBarContentBuilder.buildWeekly(
            groups: [group(claude, [fable, weekly])],
            data: { descriptor in readings.first { $0.id == descriptor.id }?.data ?? descriptor.sample },
            title: { $0.displayName },
            accountNames: UsageAccountNames(providers: [claude], label: { $0.displayName }, nickname: { _ in nil }),
            sessionDescriptors: { _ in [session.descriptor] },
            loginRequired: { _ in false }
        )
        XCTAssertEqual(content.groups.flatMap(\.metrics).map(\.value), ["59%"])
        XCTAssertTrue(try XCTUnwrap(content.groups.first).hasSessionAlert)

        let claudeRows = UsageOverview.rows(provider: claude, accountName: nil,
                                            readings: [fable, weekly, session], notice: nil)
        XCTAssertEqual(claudeRows.compactMap { $0.primary?.id }, [weekly.id])
    }

    func testGrokBotAppearsUnderGrokSectionAndWithGrokIconInWeeklyStrip() throws {
        let cursor = provider("cursor", family: "cursor")
        let grok = reading(cursor, "grokBot", used: 61, period: MetricPeriod.weekMs)
        let total = reading(cursor, "totalUsage", used: 45, period: MetricPeriod.monthMs)
        let readings = [grok, total]

        let content = MenuBarContentBuilder.buildWeekly(
            groups: [group(cursor, [grok, total])],
            data: { descriptor in readings.first { $0.id == descriptor.id }?.data ?? descriptor.sample },
            title: { $0.displayName },
            accountNames: UsageAccountNames(providers: [cursor], label: { $0.displayName }, nickname: { _ in nil }),
            sessionDescriptors: { _ in [] },
            loginRequired: { _ in false }
        )
        let stripGroup = try XCTUnwrap(content.groups.first)
        XCTAssertEqual(stripGroup.displayName, "Grok Bot")
        XCTAssertEqual(stripGroup.icon, .providerMark("grok"))
        XCTAssertEqual(stripGroup.metrics.map(\.value), ["39%"])

        let sections = UsageOverview.sections(groups: [
            .init(provider: cursor, accountName: nil, readings: [grok, total], notice: nil)
        ])
        XCTAssertEqual(sections.map(\.id), ["cursor", "grok"])
        XCTAssertEqual(sections[0].rows.compactMap { $0.primary?.id }, [total.id])
        XCTAssertEqual(sections[1].title, "Grok")
        XCTAssertEqual(sections[1].icon, .providerMark("grok"))
        XCTAssertEqual(sections[1].rows.map(\.label), ["Grok Bot"])
        XCTAssertEqual(sections[1].rows.compactMap { $0.primary?.id }, [grok.id])

        // When Grok Build is also enabled, Grok Bot merges into the same Grok section.
        let grokProvider = provider("grok", family: "grok")
        let grokWeekly = reading(grokProvider, "weekly", used: 20, period: MetricPeriod.weekMs)
        let merged = UsageOverview.sections(groups: [
            .init(provider: cursor, accountName: nil, readings: [grok, total], notice: nil),
            .init(provider: grokProvider, accountName: nil, readings: [grokWeekly], notice: nil)
        ])
        XCTAssertEqual(merged.map(\.id), ["cursor", "grok"])
        XCTAssertEqual(merged[1].rows.compactMap { $0.primary?.id }, [grokWeekly.id, grok.id])
    }

    func testShortNamesStayDistinctWhenReordered() {
        let first = provider("claude", family: "claude")
        let second = provider("claude@other", family: "claude")
        func names(_ providers: [Provider]) -> UsageAccountNames {
            UsageAccountNames(providers: providers, label: { $0.displayName }) { _ in "Engineering Team" }
        }
        XCTAssertNotEqual(names([first, second]).names[first.id]?.short, names([first, second]).names[second.id]?.short)
        XCTAssertEqual(names([first, second]).names[first.id]?.short, names([second, first]).names[first.id]?.short)
        XCTAssertNil(names([first]).names[first.id])
        let identicalNames = UsageAccountNames(providers: [first, second], label: { _ in "Engineering" }, nickname: { _ in nil })
        XCTAssertNotEqual(identicalNames.names[first.id]?.full, identicalNames.names[second.id]?.full)
    }

    func testColorArtworkLoadsFromTheAppBundle() {
        XCTAssertEqual(Set(UsageProviderIcon.originals.keys), ["claude", "codex", "antigravity", "cursor"])
    }

    func testCodexMarkLeavesTheMenuBarVisibleAroundTheCloud() throws {
        let artwork = try XCTUnwrap(UsageProviderIcon.originals["codex"])
        let image = try XCTUnwrap(artwork.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let bitmap = NSBitmapImageRep(cgImage: image)

        let insetX = bitmap.pixelsWide * 18 / 100
        let insetY = bitmap.pixelsHigh * 18 / 100
        for x in [insetX, bitmap.pixelsWide - 1 - insetX] {
            for y in [insetY, bitmap.pixelsHigh - 1 - insetY] {
                XCTAssertEqual(try XCTUnwrap(bitmap.colorAt(x: x, y: y)).alphaComponent, 0)
            }
        }
        let center = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2))
        XCTAssertEqual(center.alphaComponent, 1)
    }

    private func provider(_ id: String, family: String) -> Provider {
        Provider(id: id, displayName: id.capitalized, icon: .providerMark(family))
    }

    private func reading(_ provider: Provider, _ key: String, used: Double, period: Int,
                         hasData: Bool = true) -> UsageOverview.Reading {
        let title = key == "weekly" ? "Weekly" : key
        let descriptor = WidgetDescriptor.percent(id: "\(provider.id).\(key)", provider: provider, title: title)
            .exportingLimit(key, unit: "percent")
        return .init(descriptor: descriptor, data: WidgetData(
            title: title, icon: provider.icon, kind: .percent, used: used, limit: 100,
            displayMode: .remaining, periodDurationMs: period, hasData: hasData
        ))
    }

    private func group(_ provider: Provider, _ readings: [UsageOverview.Reading]) -> ProviderMetrics {
        ProviderMetrics(provider: provider, alwaysShownMetrics: readings.map(\.descriptor), expandedMetrics: [])
    }
}
