import XCTest
@testable import WirexMobileSdkExample

/// When the Trade screen's open orders read again: one read at a time, a timed read only when it can show
/// something new, and a log line only when the list changed.
final class OpenOrdersRefreshTests: XCTestCase {

    func testOneReadAtATimeAndOneMoreAfterItWhenAskedWhileItRan() {
        let refresh = OpenOrdersRefresh()
        XCTAssertTrue(refresh.begin())
        XCTAssertTrue(refresh.isLoading)
        XCTAssertFalse(refresh.begin())
        XCTAssertFalse(refresh.begin())
        // Asked twice while it ran: one more read, not two.
        XCTAssertTrue(refresh.end(listed: 1))
        XCTAssertFalse(refresh.isLoading)
        XCTAssertTrue(refresh.begin())
        XCTAssertFalse(refresh.end(listed: 0))
    }

    func testATimedReadIsDueWhileTheListShowsAnOrderOrATradeRuns() {
        let refresh = OpenOrdersRefresh()
        XCTAssertFalse(refresh.isDue(tradeRunning: false))
        XCTAssertTrue(refresh.isDue(tradeRunning: true))
        _ = refresh.begin()
        XCTAssertFalse(refresh.isDue(tradeRunning: true))
        _ = refresh.end(listed: 2)
        XCTAssertTrue(refresh.isDue(tradeRunning: false))
        // A failed read keeps the list as it was.
        _ = refresh.begin()
        _ = refresh.end(listed: nil)
        XCTAssertTrue(refresh.isDue(tradeRunning: false))
        refresh.reset()
        XCTAssertFalse(refresh.isDue(tradeRunning: false))
    }

    func testTheLogTakesALineOnceUntilItChangesOrATapLogsIt() {
        let refresh = OpenOrdersRefresh()
        XCTAssertEqual(refresh.logLine("a"), "a")
        XCTAssertNil(refresh.logLine("a"))
        XCTAssertEqual(refresh.logLine("a", force: true), "a")
        XCTAssertEqual(refresh.logLine("b"), "b")
        XCTAssertEqual(refresh.logLine("a"), "a")
        refresh.reset()
        XCTAssertEqual(refresh.logLine("a"), "a")
    }

    func testTheReadLineNamesTheCountAndTheLocalTime() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let at = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 7, minute: 5, second: 3))!
        XCTAssertEqual(OpenOrdersRefresh.clock(at, calendar: calendar), "07:05:03")
        XCTAssertEqual(OpenOrdersRefresh.readLine(0, at: at, calendar: calendar), "no open orders · read 07:05:03")
        XCTAssertEqual(OpenOrdersRefresh.readLine(2, at: at, calendar: calendar), "2 open · read 07:05:03")
    }
}
