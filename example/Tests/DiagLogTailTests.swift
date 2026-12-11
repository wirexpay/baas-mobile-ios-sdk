import XCTest
@testable import WirexMobileSdkExample

/// What the Config screen's log card draws: the newest lines only, each cut short. Share and Copy keep the whole log.
final class DiagLogTailTests: XCTestCase {

    // `clear()` leaves one line of its own, "log cleared".
    override func setUp() {
        super.setUp()
        DiagLog.shared.clear()
    }

    func testKeepsOnlyTheNewestLines() {
        (1...5).forEach { DiagLog.shared.append(.app, "line \($0)") }

        let tail = DiagLog.shared.tail(2, maxLineChars: 300).components(separatedBy: "\n")

        XCTAssertEqual(tail.count, 2)
        XCTAssertTrue(tail[0].hasSuffix("[app] line 4"))
        XCTAssertTrue(tail[1].hasSuffix("[app] line 5"))
    }

    func testCutsALongLineAndMarksTheCut() {
        DiagLog.shared.append(.sdk, String(repeating: "x", count: 1000))

        let line = DiagLog.shared.tail(1, maxLineChars: 50)

        XCTAssertEqual(line.count, 50 + " …".count)
        XCTAssertTrue(line.hasSuffix(" …"))
    }

    func testTheWholeLogStaysForShareAndCopy() {
        DiagLog.shared.append(.sdk, String(repeating: "y", count: 1000))

        XCTAssertTrue(DiagLog.shared.text.contains(String(repeating: "y", count: 1000)))
    }
}
