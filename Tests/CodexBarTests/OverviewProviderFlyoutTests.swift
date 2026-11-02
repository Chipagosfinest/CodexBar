import AppKit
import CodexBarCore
import Foundation
import Testing
@testable import CodexBar

@MainActor
struct OverviewProviderFlyoutTests {
    private func controller(layout: MergedOverviewLayout) -> StatusItemController {
        let suite = "OverviewProviderFlyoutTests-\(UUID().uuidString)"
        let settings = SettingsStore(
            userDefaults: UserDefaults(suiteName: suite)!,
            configStore: testConfigStore(suiteName: suite),
            zaiTokenStore: NoopZaiTokenStore(),
            syntheticTokenStore: NoopSyntheticTokenStore())
        settings.statusChecksEnabled = false
        settings.refreshFrequency = .manual
        settings.mergeIcons = true
        settings.mergedMenuLastSelectedWasOverview = true
        settings.mergedOverviewLayout = layout
        let providers: [UsageProvider] = [.claude, .codex]
        for provider in UsageProvider.allCases {
            guard let metadata = ProviderRegistry.shared.metadata[provider] else { continue }
            settings.setProviderEnabled(provider: provider, metadata: metadata, enabled: providers.contains(provider))
        }
        let fetcher = UsageFetcher()
        let store = UsageStore(
            fetcher: fetcher,
            browserDetection: BrowserDetection(cacheTTL: 0),
            settings: settings,
            startupBehavior: .testing)
        for provider in providers {
            store._setSnapshotForTesting(
                UsageSnapshot(
                    primary: RateWindow(
                        usedPercent: 40,
                        windowMinutes: 300,
                        resetsAt: Date().addingTimeInterval(3600),
                        resetDescription: nil),
                    secondary: nil,
                    updatedAt: Date()),
                provider: provider)
        }
        return StatusItemController(
            store: store,
            settings: settings,
            account: fetcher.loadAccountInfo(),
            updater: DisabledUpdaterController(),
            preferencesSelection: PreferencesSelection(),
            statusBar: testStatusBar())
    }

    /// The flyout is how detail opens, and it must not move anything in the menu it came from.
    @Test
    func `the row flyout carries the detail and leaves the parent menu alone`() throws {
        let wasEnabled = StatusItemController.menuCardRenderingEnabled
        StatusItemController.menuCardRenderingEnabled = true
        defer { StatusItemController.menuCardRenderingEnabled = wasEnabled }
        let controller = self.controller(layout: .compact)
        defer { controller.releaseStatusItemsForTesting() }
        let menu = controller.makeMenu()
        controller.mergedMenu = menu
        controller.populateMenu(menu, provider: nil)
        let parentItems = menu.items.count

        let row = try #require(menu.items.first { ($0.representedObject as? String) == "overviewRow-claude" })
        let flyout = try #require(row.submenu)
        #expect(flyout is OverviewProviderDetailMenu)
        #expect(controller.isHostedSubviewMenu(flyout))
        #expect(controller.hydrateHostedSubviewMenuIfNeeded(flyout, width: 310))
        #expect(flyout.items.first?.view != nil)
        #expect(flyout.items.contains { $0.action == #selector(StatusItemController.selectOverviewProvider(_:)) })
        // A hydrated flyout stays hosted, or its next open would rebuild it as the root menu.
        #expect(controller.isHostedSubviewMenu(flyout))
        controller.menuWillOpen(flyout)
        defer { controller.menuDidClose(flyout) }
        #expect(flyout.items.first?.view != nil)
        #expect(!flyout.items.contains { $0.title == L("Quit") })
        #expect(menu.items.count == parentItems)
    }

    @Test
    func `a reopened flyout rebuilds only when its provider's data changed`() throws {
        let wasEnabled = StatusItemController.menuCardRenderingEnabled
        StatusItemController.menuCardRenderingEnabled = true
        defer { StatusItemController.menuCardRenderingEnabled = wasEnabled }
        let controller = self.controller(layout: .compact)
        defer { controller.releaseStatusItemsForTesting() }
        /// No reset date, so nothing in the card ticks with the clock between opens.
        func publish(_ secondary: RateWindow?) {
            controller.store._setSnapshotForTesting(
                UsageSnapshot(
                    primary: RateWindow(usedPercent: 40, windowMinutes: 300, resetsAt: nil, resetDescription: nil),
                    secondary: secondary,
                    updatedAt: Date(timeIntervalSince1970: 1_800_000_000)),
                provider: .claude)
        }
        publish(nil)
        let menu = controller.makeMenu()
        controller.mergedMenu = menu
        controller.populateMenu(menu, provider: nil)
        let row = try #require(menu.items.first { ($0.representedObject as? String) == "overviewRow-claude" })
        let flyout = try #require(row.submenu)
        func reopen() throws -> NSView {
            controller.menuWillOpen(flyout)
            defer { controller.menuDidClose(flyout) }
            return try #require(flyout.items.first?.view)
        }
        _ = try reopen()
        let settled = try reopen()
        #expect(try reopen() === settled)

        // A new window fails the live monitor's layout check, so only this rebuild can show it.
        publish(RateWindow(usedPercent: 20, windowMinutes: 10080, resetsAt: nil, resetDescription: nil))
        let refreshed = try reopen()
        #expect(refreshed !== settled)
        #expect(flyout.items.contains { $0.action == #selector(StatusItemController.selectOverviewProvider(_:)) })
    }

    @Test
    func `show details in the flyout opens the provider tab from the parent menu`() throws {
        let wasEnabled = StatusItemController.menuCardRenderingEnabled
        StatusItemController.menuCardRenderingEnabled = true
        defer { StatusItemController.menuCardRenderingEnabled = wasEnabled }
        let controller = self.controller(layout: .compact)
        defer { controller.releaseStatusItemsForTesting() }
        let menu = controller.makeMenu()
        controller.mergedMenu = menu
        controller.populateMenu(menu, provider: nil)
        let row = try #require(menu.items.first { ($0.representedObject as? String) == "overviewRow-codex" })
        let flyout = try #require(row.submenu)
        #expect(controller.hydrateHostedSubviewMenuIfNeeded(flyout, width: 310))
        let open = try #require(flyout.items.first {
            $0.action == #selector(StatusItemController.selectOverviewProvider(_:))
        })
        #expect(open.menu?.supermenu === menu)

        controller.selectOverviewProvider(open)

        #expect(controller.settings.mergedMenuLastSelectedWasOverview == false)
        #expect(controller.settings.selectedMenuProvider == .codex)
    }

    @Test
    func `the detailed layout keeps its existing chart submenu`() throws {
        let controller = self.controller(layout: .detailed)
        defer { controller.releaseStatusItemsForTesting() }
        let menu = controller.makeMenu()
        controller.mergedMenu = menu
        controller.populateMenu(menu, provider: nil)
        let row = try #require(menu.items.first { ($0.representedObject as? String) == "overviewRow-claude" })
        #expect(!(row.submenu is OverviewProviderDetailMenu))
    }
}
