import Foundation

/// When the Trade screen's open orders read again. The list has its own state, apart from the screen's one call
/// at a time: it reads while Execute or Resume runs, so an order shows each status without a tap. Main thread only.
final class OpenOrdersRefresh {
    /// How often the list reads while it shows an order or a trade runs.
    static let interval: TimeInterval = 5

    /// A read runs now.
    private(set) var isLoading = false
    private var again = false
    private var listed = 0
    private var lastLine: String?

    /// True when a read may start now. While one runs, it asks for one more after it and answers false.
    func begin() -> Bool {
        if isLoading {
            again = true
            return false
        }
        isLoading = true
        return true
    }

    /// The read ended: `listed` is how many orders it showed, or nil when it failed and the list stays as it was.
    /// True when something asked for a read while this one ran: the caller starts it.
    func end(listed: Int?) -> Bool {
        isLoading = false
        if let listed { self.listed = listed }
        defer { again = false }
        return again
    }

    /// A timed read is due: no read runs, and the list shows an order or a trade runs.
    func isDue(tradeRunning: Bool) -> Bool { !isLoading && (listed > 0 || tradeRunning) }

    /// `line` for the log, or nil when it is the line logged last. `force` logs it anyway: a tap.
    func logLine(_ line: String, force: Bool = false) -> String? {
        if !force && line == lastLine { return nil }
        lastLine = line
        return line
    }

    /// A new config: the old list and its last log line are gone. A read that runs goes on.
    func reset() {
        listed = 0
        lastLine = nil
    }

    /// `HH:mm:ss` of `date`, local time.
    static func clock(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return String(format: "%02d:%02d:%02d", parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }

    /// The line under the button after a read: how many orders, and when.
    static func readLine(_ listed: Int, at date: Date, calendar: Calendar = .current) -> String {
        "\(listed == 0 ? "no open orders" : "\(listed) open") · read \(clock(date, calendar: calendar))"
    }
}
