import UIKit

/// A line through the daily closes of one symbol, with the low, the high and the change over the period.
final class PriceChart: UIStackView {
    private let titleLabel = UILabel()
    private let plot = LineView()
    private let legendLabel = UILabel()

    init() {
        super.init(frame: .zero)
        axis = .vertical
        spacing = 6
        titleLabel.font = .systemFont(ofSize: 13, weight: .bold)
        titleLabel.textColor = Theme.text
        legendLabel.font = .systemFont(ofSize: 12)
        legendLabel.textColor = Theme.textFaint
        legendLabel.numberOfLines = 0
        plot.heightAnchor.constraint(equalToConstant: 120).isActive = true
        [titleLabel, plot, legendLabel].forEach(addArrangedSubview)
        isHidden = true
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("not used") }

    func clear() { isHidden = true }

    /// A line in place of the chart: it loads, or there is nothing to draw.
    func show(line: String) {
        isHidden = false
        titleLabel.text = line
        titleLabel.font = .systemFont(ofSize: 12)
        titleLabel.textColor = Theme.textDim
        plot.isHidden = true
        legendLabel.text = nil
        isAccessibilityElement = true
        accessibilityLabel = line
    }

    func show(symbol: String, points: [MarketData.Point]) {
        isHidden = false
        guard let summary = MarketData.summary(points) else {
            titleLabel.text = "No price history for \(symbol)."
            plot.isHidden = true
            legendLabel.text = nil
            return
        }
        let change = MarketData.showChange(summary.changePct)
        titleLabel.font = .systemFont(ofSize: 13, weight: .bold)
        titleLabel.textColor = Theme.text
        titleLabel.text = "\(symbol) · \(MarketData.chartDays) days · \(change)"
        plot.isHidden = false
        plot.closes = points.map(\.close)
        plot.color = (summary.changePct ?? 0) < 0 ? Theme.pink : Theme.green
        legendLabel.text = "low \(MarketData.showPrice(summary.low)) · high \(MarketData.showPrice(summary.high))"
            + " · last \(MarketData.showPrice(summary.last))"
        isAccessibilityElement = true
        accessibilityLabel = "\(symbol) \(MarketData.chartDays) days \(change)"
    }

    /// The line itself, drawn again at each layout.
    private final class LineView: UIView {
        var closes: [Double] = [] { didSet { setNeedsLayout() } }
        var color: UIColor = Theme.green { didSet { line.strokeColor = color.cgColor } }
        private let line = CAShapeLayer()

        override init(frame: CGRect) {
            super.init(frame: frame)
            line.fillColor = nil
            line.lineWidth = 2
            line.lineJoin = .round
            line.strokeColor = color.cgColor
            layer.addSublayer(line)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not used") }

        override func layoutSubviews() {
            super.layoutSubviews()
            line.frame = bounds
            guard closes.count >= 2, let low = closes.min(), let high = closes.max() else { line.path = nil; return }
            let span = high - low == 0 ? 1 : high - low
            let path = UIBezierPath()
            for (index, close) in closes.enumerated() {
                let point = CGPoint(
                    x: bounds.width * CGFloat(index) / CGFloat(closes.count - 1),
                    y: bounds.height * CGFloat(1 - (close - low) / span)
                )
                index == 0 ? path.move(to: point) : path.addLine(to: point)
            }
            line.path = path.cgPath
        }
    }
}
