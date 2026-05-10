import XCTest
import GRDB
@testable import FocusTrack

@MainActor
final class AllowlistViewModelTests: XCTestCase {

    // MARK: - Pre-check rules

    func testPreCheckExactMatches() {
        XCTAssertTrue(AllowlistViewModel.shouldPreCheck(bundleId: "com.apple.dt.Xcode"))
        XCTAssertTrue(AllowlistViewModel.shouldPreCheck(bundleId: "com.microsoft.VSCode"))
        XCTAssertTrue(AllowlistViewModel.shouldPreCheck(bundleId: "com.figma.Desktop"))
        XCTAssertTrue(AllowlistViewModel.shouldPreCheck(bundleId: "com.jetbrains.intellij"))
        XCTAssertTrue(AllowlistViewModel.shouldPreCheck(bundleId: "com.jetbrains.pycharm"))
        XCTAssertTrue(AllowlistViewModel.shouldPreCheck(bundleId: "com.jetbrains.WebStorm"))
        XCTAssertTrue(AllowlistViewModel.shouldPreCheck(bundleId: "com.jetbrains.AppCode"))
    }

    func testPreCheckDoesNotMatchUnknown() {
        XCTAssertFalse(AllowlistViewModel.shouldPreCheck(bundleId: "com.example.app"))
        XCTAssertFalse(AllowlistViewModel.shouldPreCheck(bundleId: "com.apple.mail"))
    }

    func testPreCheckGlobMatchesPremiereVersions() {
        XCTAssertTrue(AllowlistViewModel.shouldPreCheck(bundleId: "com.adobe.PremierePro.13"))
        XCTAssertTrue(AllowlistViewModel.shouldPreCheck(bundleId: "com.adobe.PremierePro.25"))
        XCTAssertTrue(AllowlistViewModel.shouldPreCheck(bundleId: "com.adobe.PremierePro.99"))
        XCTAssertFalse(AllowlistViewModel.shouldPreCheck(bundleId: "com.adobe.PremierePro"),
                       "exact prefix without version should not match the .* glob")
    }

    func testGlobMatchPureFunction() {
        XCTAssertTrue(AllowlistViewModel.globMatch(pattern: "com.foo.*", candidate: "com.foo.bar"))
        XCTAssertTrue(AllowlistViewModel.globMatch(pattern: "com.foo.*", candidate: "com.foo."))
        XCTAssertFalse(AllowlistViewModel.globMatch(pattern: "com.foo.*", candidate: "com.bar.baz"))
        XCTAssertTrue(AllowlistViewModel.globMatch(pattern: "exact.id", candidate: "exact.id"))
        XCTAssertFalse(AllowlistViewModel.globMatch(pattern: "exact.id", candidate: "other.id"))
    }

    // MARK: - Selection / write set

    func testSelectedBundleIdsReflectsToggles() {
        let vm = AllowlistViewModel(items: [
            .init(id: "com.a", bundleId: "com.a", displayName: "A", path: "/A.app", iconData: nil, selected: true),
            .init(id: "com.b", bundleId: "com.b", displayName: "B", path: "/B.app", iconData: nil, selected: false),
            .init(id: "com.c", bundleId: "com.c", displayName: "C", path: "/C.app", iconData: nil, selected: true),
        ])

        XCTAssertEqual(vm.selectedBundleIds(), ["com.a", "com.c"])

        vm.toggle(vm.items[0])  // a off
        vm.toggle(vm.items[1])  // b on
        XCTAssertEqual(vm.selectedBundleIds(), ["com.b", "com.c"])
    }

    func testFilterMatchesNameOrBundleId() {
        let vm = AllowlistViewModel(items: [
            .init(id: "com.apple.dt.Xcode", bundleId: "com.apple.dt.Xcode", displayName: "Xcode", path: "/X", iconData: nil, selected: true),
            .init(id: "com.microsoft.VSCode", bundleId: "com.microsoft.VSCode", displayName: "Visual Studio Code", path: "/V", iconData: nil, selected: true),
            .init(id: "com.apple.mail", bundleId: "com.apple.mail", displayName: "Mail", path: "/M", iconData: nil, selected: false),
        ])

        vm.filter = "code"
        // Substring match — "code" is in both "Xcode" and "Visual Studio Code".
        XCTAssertEqual(Set(vm.filteredItems.map(\.bundleId)),
                       ["com.apple.dt.Xcode", "com.microsoft.VSCode"])

        vm.filter = "visual"
        XCTAssertEqual(Set(vm.filteredItems.map(\.bundleId)), ["com.microsoft.VSCode"])

        vm.filter = "apple"
        XCTAssertEqual(Set(vm.filteredItems.map(\.bundleId)), ["com.apple.dt.Xcode", "com.apple.mail"])

        vm.filter = ""
        XCTAssertEqual(vm.filteredItems.count, 3)
    }

    // MARK: - Persist

    func testPersistInsertsSelectedAppsAndUpdatesEnabled() throws {
        let dbDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FocusTrackTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dbDir) }
        let dbURL = dbDir.appendingPathComponent("focustrack.sqlite")
        let manager = try DatabaseManager(databaseURL: dbURL)
        let repo = TrackedAppRepository(manager.dbQueue)

        let vm = AllowlistViewModel(items: [
            .init(id: "com.a", bundleId: "com.a", displayName: "A", path: "/A.app", iconData: nil, selected: true),
            .init(id: "com.b", bundleId: "com.b", displayName: "B", path: "/B.app", iconData: nil, selected: false),
        ])

        try vm.persist(to: repo)

        XCTAssertEqual(try repo.fetchAll().map(\.bundleId), ["com.a"])
        XCTAssertTrue(try XCTUnwrap(repo.findByBundleId("com.a")).enabled)

        // Toggle: a off, b on.
        vm.toggle(vm.items[0])
        vm.toggle(vm.items[1])
        try vm.persist(to: repo)

        let stored = try repo.fetchAll()
        XCTAssertEqual(Set(stored.map(\.bundleId)), ["com.a", "com.b"])
        XCTAssertFalse(try XCTUnwrap(repo.findByBundleId("com.a")).enabled,
                       "previously-selected app should be soft-disabled, not deleted")
        XCTAssertTrue(try XCTUnwrap(repo.findByBundleId("com.b")).enabled)
    }
}
