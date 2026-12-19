import XCTest
@testable import CheryWidgetStore

final class WidgetSigningCheckTests: XCTestCase {
    func testExplicitProfileMustMatchEachBundleSeparately() {
        XCTAssertEqual(WidgetSigningCheck.status(bundleID: "cn.local.CheryControl", applicationID: "TEAM.cn.local.CheryControl", prefixes: ["TEAM"]), .matches)
        XCTAssertEqual(WidgetSigningCheck.status(bundleID: "cn.local.CheryControl.widgets", applicationID: "TEAM.cn.local.CheryControl", prefixes: ["TEAM"]), .mismatch)
        XCTAssertEqual(WidgetSigningCheck.status(bundleID: "cn.local.CheryControl", applicationID: "TEAM.unrelated.app", prefixes: ["TEAM"]), .mismatch)
    }
    func testWildcardPrefixAndUnavailableMetadata() {
        XCTAssertEqual(WidgetSigningCheck.status(bundleID: "cn.local.CheryControl.widgets", applicationID: "TEAM.cn.local.*", prefixes: ["TEAM"]), .matches)
        XCTAssertEqual(WidgetSigningCheck.status(bundleID: "cn.local.CheryControl", applicationID: "OTHER.*", prefixes: ["TEAM"]), .mismatch)
        XCTAssertEqual(WidgetSigningCheck.status(bundleID: "cn.local.CheryControl", applicationID: "TEAM.cn.*.CheryControl", prefixes: ["TEAM"]), .mismatch)
        XCTAssertEqual(WidgetSigningCheck.status(bundleID: "cn.local.CheryControl", applicationID: "TEAM.*", prefixes: []), .unavailable)
    }
}
