import UIKit
import WirexMobileSDK

/// The investment account as bars of USD value: each holding, largest first, then the cash. It draws
/// `account()` and nothing else, as a partner's app can.
final class HoldingsChart: UIStackView {
    struct Bar: Equatable {
        let name: String
        /// The value in cents, or nil when the SDK gives none.
        let cents: Decimal?
    }

    /// A holding's `valueCents` as cents. The SDK gives the USD value to the cent as decimal text, "182.72",
    /// whatever the name says; anything else is nil.
    static func cents(usd text: String) -> Decimal? {
        guard text.range(of: "^[0-9]+(\\.[0-9]{1,2})?$", options: .regularExpression) != nil,
              let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return value * 100
    }

    /// The bars of an account. A holding without a value goes after those with one.
    static func bars(holdings: [(symbol: String, valueCents: String?)], cash: (units: String, decimals: Int)?) -> [Bar] {
        let held = holdings
            .map { Bar(name: $0.symbol, cents: $0.valueCents.flatMap { cents(usd: $0) }) }
            .sorted { ($0.cents ?? -1) > ($1.cents ?? -1) }
        let cashCents = cash.flatMap { TradeGuards.value(units: $0.units, decimals: $0.decimals) }.map { $0 * 100 }
        return held + [Bar(name: "cash", cents: cashCents)]
    }

    /// What the chart says when it has no bar to draw, or nil when it has one. A holding with no USD value from the
    /// SDK draws no bar, so "no holdings" would be wrong while the account holds a stock.
    static func note(_ bars: [Bar]) -> String? {
        if bars.contains(where: { ($0.cents ?? 0) > 0 }) { return nil }
        let held = bars.filter { $0.name != "cash" }.count
        if held == 0 { return "no holdings and no cash yet" }
        return held == 1
            ? "no USD value for the holding: the SDK gives none for it"
            : "no USD value for the \(held) holdings: the SDK gives none for them"
    }

    static func bars(_ account: WirexTradeAccount) -> [Bar] {
        bars(holdings: account.holdings.map { ($0.symbol, $0.valueCents) }, cash: account.cash.map { ($0.units, $0.decimals) })
    }

    /// Cents as `12.34 USD`, or a dash.
    static func usd(_ cents: Decimal?) -> String {
        guard let cents else { return "— USD" }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        formatter.minimumIntegerDigits = 1
        return "\(formatter.string(from: NSDecimalNumber(decimal: cents / 100)) ?? "—") USD"
    }

    init() {
        super.init(frame: .zero)
        axis = .vertical
        spacing = 6
    }

    required init(coder: NSCoder) { fatalError("not from a storyboard") }

    func show(_ account: WirexTradeAccount) {
        clear()
        let bars = Self.bars(account)
        let largest = bars.compactMap(\.cents).max() ?? 0
        if let note = Self.note(bars) {
            addArrangedSubview(Self.label(note, width: nil))
            return
        }
        guard largest > 0 else { return }
        for bar in bars {
            let fraction = bar.cents.map { CGFloat(NSDecimalNumber(decimal: $0 / largest).doubleValue) } ?? 0
            let value = Self.usd(bar.cents)
            let row = UIStackView(arrangedSubviews: [
                Self.label(bar.name, width: 64), Track(fraction: fraction), Self.label(value, width: 104, right: true),
            ])
            row.axis = .horizontal
            row.alignment = .center
            row.spacing = 8
            row.isAccessibilityElement = true
            row.accessibilityLabel = "\(bar.name) \(value)"
            addArrangedSubview(row)
        }
    }

    func clear() {
        arrangedSubviews.forEach { $0.removeFromSuperview() }
    }

    private static func label(_ text: String, width: CGFloat?, right: Bool = false) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        label.textColor = Theme.textDim
        label.textAlignment = right ? .right : .left
        if let width { label.widthAnchor.constraint(equalToConstant: width).isActive = true }
        return label
    }

    /// A rounded track filled to `fraction` of its width.
    private final class Track: UIView {
        private let fraction: CGFloat
        private let fill = UIView()

        init(fraction: CGFloat) {
            self.fraction = min(max(fraction, 0), 1)
            super.init(frame: .zero)
            backgroundColor = Theme.border
            layer.cornerRadius = 5
            clipsToBounds = true
            fill.backgroundColor = Theme.accent
            addSubview(fill)
            heightAnchor.constraint(equalToConstant: 10).isActive = true
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            fill.frame = CGRect(x: 0, y: 0, width: bounds.width * fraction, height: bounds.height)
        }
    }
}
