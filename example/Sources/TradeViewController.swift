import UIKit
import WirexMobileSDK

/// The Trade screen: stocks and coins through the SDK's `WirexTrade`, with the same panels, buttons and
/// wording on every platform's example. The screen signs with the test user's key, held in memory. With a
/// pasted bearer and no key it reads only.
final class TradeViewController: UIViewController, PanelBuilding {

    private let scrollView = UIScrollView()
    private var keyboardAvoider: KeyboardAvoider?

    private let signerLabel = UILabel()
    private let accountLabel = UILabel()
    private let holdingsChart = HoldingsChart()
    private let catalogLabel = UILabel()
    private let catalogRows = UIStackView()
    private let marketLabel = UILabel()
    /// The chart sits under the row it belongs to: the list can be a hundred rows long.
    private let priceChart = PriceChart()
    private let catalogFilter = UISegmentedControl(items: ["stocks", "coins"])
    /// `run` writes its progress line here, off screen: the chart shows its own line under its row.
    private let chartRunLabel = UILabel()
    /// The catalog's numbers from the BaaS API (rates, tokens, the markets route), by upper-case symbol. Not an SDK call.
    private var prices: [String: MarketData.Price]?
    private var catalogItems: [WirexTradeCatalogItem] = []
    private let quoteLabel = UILabel()
    private let tradeLabel = UILabel()
    private let stepRows = UIStackView()
    private let orderLabel = UILabel()
    private let ordersLabel = UILabel()
    /// The last read of the open orders: how many and when, or why it failed.
    private let ordersReadLabel = UILabel()
    private let orderRows = UIStackView()

    private let marketControl = UISegmentedControl(items: ["stock", "coin"])
    private let sideControl = UISegmentedControl(items: ["buy", "sell"])
    private let symbolField = ConfigField()
    private let amountField = ConfigField()
    private var actionButtons: [UIButton] = []
    private var executeButton: UIButton?
    /// Not held by the screen's one call at a time: it reads while Execute or Resume runs.
    private var loadOrdersButton: UIButton?
    private var resumeButtons: [UIButton] = []

    /// The last quote: the one Execute runs.
    private var quote: WirexTradeQuote?
    /// Every quote this run made, in memory only, so Resume finds the quote of its own order: its transfer fee, and
    /// the terms the SDK carries the order on with.
    private var madeQuotes: [WirexTradeQuote] = []
    /// Where the quote was made. A config change since then means a new quote.
    private var quoteScope = ""
    /// False once the quote ran, or when the cap refused it.
    private var quoteExecutable = false
    private var openOrders: [WirexTradeOpenOrder] = []
    private var stepLabels: [WirexTradeStep: UILabel] = [:]
    private var busy = false

    /// The open orders' own state: they read while another call runs, one read at a time.
    private let ordersRefresh = OpenOrdersRefresh()
    private var ordersTimer: Timer?
    /// Moves when the identity, chain, environment, company or host changes, so a call or a read that started
    /// before shows nothing.
    private var epoch = 0
    /// What the shown results belong to: see `resultsScope()`.
    private var shownScope = ""
    /// Execute or Resume runs: the list reads on its timer even before it shows the order.
    private var trading = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Trade"
        view.backgroundColor = Theme.bg
        buildLayout()
        refreshSigner()
        shownScope = resultsScope()
        NotificationCenter.default.addObserver(
            self, selector: #selector(credentialsChanged), name: LiveConfig.credentialsDidChange, object: nil,
        )
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshSigner()
    }

    /// The screen is on top: the open orders read now, then on a timer while a read is due.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        ordersTimer?.invalidate()
        ordersTimer = Timer.scheduledTimer(
            timeInterval: OpenOrdersRefresh.interval, target: self, selector: #selector(ordersTick), userInfo: nil, repeats: true
        )
        readOrders()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        ordersTimer?.invalidate()
        ordersTimer = nil
    }

    @objc private func ordersTick() {
        if ordersRefresh.isDue(tradeRunning: trading) { readOrders() }
    }

    /// A new identity, chain, environment, company or host: everything shown for the old one goes, and a call that
    /// started before shows nothing. The list reads again when the screen is next on top. Any other Config edit only
    /// refreshes the signer line.
    @objc private func credentialsChanged() {
        refreshSigner()
        let scope = resultsScope()
        guard scope != shownScope else { return }
        shownScope = scope
        epoch += 1
        ordersRefresh.reset()
        openOrders = []
        ordersReadLabel.text = nil
        renderOpenOrders()
        accountLabel.text = "—"
        accountLabel.textColor = Theme.textDim
        holdingsChart.clear()
        prices = nil
        catalogItems = []
        marketLabel.text = nil
        catalogLabel.text = "—"
        catalogLabel.textColor = Theme.textDim
        priceChart.clear()
        renderCatalog()
        quote = nil
        quoteScope = ""
        quoteExecutable = false
        madeQuotes = []
        quoteLabel.text = "—"
        quoteLabel.textColor = Theme.textDim
        resetSteps()
        ordersLabel.text = "—"
        ordersLabel.textColor = Theme.textDim
        syncButtons()
    }

    /// True while the call that started at `at` is still the screen's own: no Config change since.
    private func isLive(_ at: Int) -> Bool { at == epoch }

    // MARK: - Layout

    private func buildLayout() {
        let content = UIStackView()
        content.axis = .vertical
        content.spacing = 10
        content.translatesAutoresizingMaskIntoConstraints = false

        content.addArrangedSubview(titleLabel("Trade"))
        content.addArrangedSubview(caption(
            "Stocks and coins through the SDK's Trade surface. On production a trade moves real money, at most "
                + "\(TradeGuards.productionCapUSD) USD a trade. A pasted bearer with no key reads only."
        ))

        content.addArrangedSubview(sectionLabel("Signer"))
        content.addArrangedSubview(card([signerLabel]))

        content.addArrangedSubview(sectionLabel("Account"))
        content.addArrangedSubview(card([
            buttonRow(button("Read account", #selector(readAccount)), button("Set up account", #selector(setUpAccount))),
            accountLabel,
            holdingsChart,
        ]))

        content.addArrangedSubview(sectionLabel("Catalog"))
        catalogRows.axis = .vertical
        catalogRows.spacing = 6
        content.addArrangedSubview(card([
            hint(
                "Stock and coin symbols, with Wirex's price and the 24-hour change. Tap one to quote it and to see its "
                    + "30-day chart. The numbers come from the BaaS API (rates, tokens and the markets route), not from the SDK."
            ),
            buttonRow(button("Load catalog", #selector(loadCatalog))),
            catalogLabel,
            catalogFilter,
            marketLabel,
            catalogRows,
        ]))
        catalogFilter.selectedSegmentIndex = 0
        catalogFilter.isHidden = true
        catalogFilter.setTitleTextAttributes([.foregroundColor: Theme.textDim], for: .normal)
        catalogFilter.setTitleTextAttributes([.foregroundColor: UIColor.black], for: .selected)
        catalogFilter.addAction(UIAction { [weak self] _ in
            diag.tap("catalog filter \(self?.catalogFilter.selectedSegmentIndex == 0 ? "stock" : "coin")")
            self?.renderCatalog()
        }, for: .valueChanged)

        content.addArrangedSubview(sectionLabel("Quote"))
        for control in [marketControl, sideControl] {
            control.selectedSegmentIndex = 0
            control.setTitleTextAttributes([.foregroundColor: Theme.textDim], for: .normal)
            control.setTitleTextAttributes([.foregroundColor: UIColor.black], for: .selected)
        }
        symbolField.placeholder = "symbol, such as AAPL or ETH"
        symbolField.autocapitalizationType = .allCharacters
        amountField.placeholder = "amount"
        amountField.keyboardType = .decimalPad
        content.addArrangedSubview(card([
            labeled("Market", marketControl),
            labeled("Side", sideControl),
            labeled("Symbol", symbolField),
            labeled("Amount", amountField),
            hint("A buy's amount is USD. A sale's amount is the token."),
            buttonRow(button("Get quote", #selector(getQuote))),
            quoteLabel,
        ]))

        content.addArrangedSubview(sectionLabel("Trade"))
        let execute = button("Execute", #selector(executeQuote))
        executeButton = execute
        stepRows.axis = .vertical
        stepRows.spacing = 4
        content.addArrangedSubview(card([buttonRow(execute), tradeLabel, stepRows, orderLabel]))

        content.addArrangedSubview(sectionLabel("Open orders"))
        orderRows.axis = .vertical
        orderRows.spacing = 8
        let loadOrders = button("Load open orders", #selector(loadOpenOrders))
        loadOrdersButton = loadOrders
        content.addArrangedSubview(card([
            hint(
                "Orders that have not ended, to carry on after the app is killed. An ended order is not listed. The list "
                    + "reads by itself: when the screen opens, at each step of Execute or Resume, when they end, and every "
                    + "\(Int(OpenOrdersRefresh.interval)) seconds while it shows an order or a trade runs."
            ),
            buttonRow(loadOrders), ordersLabel, ordersReadLabel, orderRows,
        ]))

        for label in [
            signerLabel, accountLabel, catalogLabel, marketLabel, quoteLabel, tradeLabel, orderLabel, ordersLabel, ordersReadLabel,
        ] {
            style(label)
        }
        [accountLabel, catalogLabel, quoteLabel, tradeLabel, ordersLabel].forEach { $0.text = "—" }
        syncButtons()

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.keyboardDismissMode = .onDrag
        scrollView.addSubview(content)
        view.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            content.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 16),
            content.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -16),
            content.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -40),
            content.widthAnchor.constraint(equalTo: scrollView.widthAnchor, constant: -32),
        ])
        keyboardAvoider = KeyboardAvoider(scrollView: scrollView, root: view)
        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tap.cancelsTouchesInView = false
        scrollView.addGestureRecognizer(tap)
    }

    @objc private func refreshSigner() {
        signerLabel.text = signerSummary()
        syncButtons()
    }

    // MARK: - Account and catalog

    @objc private func readAccount() {
        run("Read account", accountLabel) { trade, at in
            let account = try await trade.account()
            let cash = account.cash.map { Self.amount($0.units, $0.decimals) } ?? "none"
            diag.sdk("trade: account chain \(account.chainId), set up \(account.isSetUp ? "yes" : "no"), "
                + "\(account.holdings.count) holdings, cash \(cash)")
            guard self.isLive(at) else { return }
            self.show(account)
        }
    }

    @objc private func setUpAccount() {
        guard canSign({ fail(accountLabel, $0) }) else { return }
        resetSteps()
        run("Set up account", accountLabel) { trade, at in
            let account = try await trade.setUpAccount(onStep: self.stepHandler(at: at))
            guard self.isLive(at) else { return }
            self.show(account)
        }
    }

    private func show(_ account: WirexTradeAccount) {
        var lines = ["chain \(account.chainId)", "main \(account.mainAccount)"]
        if let investment = account.investmentAccount {
            lines.append("investment \(investment) (\(account.isSetUp ? "set up" : "not set up"))")
        } else {
            lines.append("investment none: the config lists no Base")
        }
        lines.append("cash " + (account.cash.map { "\(Self.amount($0.units, $0.decimals)) USDC" } ?? "—"))
        lines.append(account.holdings.isEmpty ? "holdings none" : "holdings")
        for holding in account.holdings {
            let size = holding.sharesShown.map { "\($0) shares" } ?? Self.amount(holding.units, holding.decimals)
            let value = holding.valueCents.map { " · \($0) USD" } ?? ""
            lines.append("  \(holding.market.rawValue) \(holding.symbol) \(size)\(value)")
        }
        accountLabel.text = lines.joined(separator: "\n")
        accountLabel.textColor = Theme.textDim
        holdingsChart.show(account)
    }

    @objc private func loadCatalog() {
        // The Config values of the trade in use, read with it: its host and bearer read the prices too.
        let snapshot = TradeLogin.Snapshot.current()
        let chainId = (try? TradeIdentity.current())?.chainId ?? ""
        run("Load catalog", catalogLabel) { trade, at in
            let items = try await trade.catalog()
            guard self.isLive(at) else { return }
            self.prices = nil
            self.marketLabel.text = nil
            // Prices are not part of the SDK: a failed read, or no request to read with, leaves the catalog as it is,
            // and says which read failed.
            let found: MarketData.CatalogPrices
            do {
                let request = try await MarketData.request(snapshot: snapshot, chainId: chainId)
                found = await MarketData.loadPrices(request, items: items.map { ($0.symbol, $0.market.rawValue) })
            } catch {
                found = MarketData.CatalogPrices(prices: [:], problems: [TradeErrorText.line(error)])
            }
            guard self.isLive(at) else { return }
            self.prices = found.prices
            let priced = found.prices.values.filter { $0.price != nil }.count
            if found.problems.isEmpty {
                diag.sdk("market: prices for \(priced) of \(items.count)")
            } else {
                diag.err("market: prices for \(priced) of \(items.count); \(found.problems.joined(separator: " · "))")
                self.marketLabel.text = "prices: \(found.problems.joined(separator: " · "))"
                self.marketLabel.textColor = Theme.pink
            }
            self.catalogItems = items
            self.catalogFilter.selectedSegmentIndex = items.contains { $0.market == .stock } ? 0 : 1
            self.catalogLabel.text = items.isEmpty
                ? "nothing to trade" : "\(items.count) symbols: tap one to fill the quote and see its chart"
            self.catalogLabel.textColor = Theme.textDim
            self.renderCatalog()
        }
    }

    /// The rows of the market the filter picks, and the filter with its counts.
    private func renderCatalog() {
        let stocks = catalogItems.filter { $0.market == .stock }.count
        catalogFilter.setTitle("stocks · \(stocks)", forSegmentAt: 0)
        catalogFilter.setTitle("coins · \(catalogItems.count - stocks)", forSegmentAt: 1)
        catalogFilter.isHidden = catalogItems.isEmpty
        priceChart.removeFromSuperview()
        priceChart.clear()
        catalogRows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let market: WirexTradeMarket = catalogFilter.selectedSegmentIndex == 0 ? .stock : .coin
        for item in catalogItems where item.market == market { catalogRows.addArrangedSubview(symbolRow(item)) }
    }

    /// One row of the list: the symbol, the market, the price and the 24-hour change.
    private func symbolRow(_ item: WirexTradeCatalogItem) -> UIView {
        let price = prices?[MarketData.symbol(item.symbol)]
        let change = price?.change24h
        let row = UIButton(type: .custom)
        row.accessibilityIdentifier = "catalog \(item.symbol)"
        row.accessibilityLabel = "\(item.symbol) \(item.market.rawValue)"
        row.layer.cornerRadius = 10
        func cell(_ text: String, _ color: UIColor, _ font: UIFont, _ alignment: NSTextAlignment = .natural) -> UILabel {
            let label = UILabel()
            label.text = text
            label.textColor = color
            label.font = font
            label.textAlignment = alignment
            return label
        }
        let name = cell(item.symbol, Theme.text, .systemFont(ofSize: 14, weight: .bold))
        let market = cell(item.market.rawValue, Theme.textFaint, .systemFont(ofSize: 12))
        let value = cell(MarketData.showPrice(price?.price), Theme.text, .monospacedDigitSystemFont(ofSize: 13, weight: .regular), .right)
        let delta = cell(
            MarketData.showChange(change), change.map { $0 < 0 ? Theme.pink : Theme.green } ?? Theme.textFaint,
            .monospacedDigitSystemFont(ofSize: 12, weight: .regular), .right
        )
        let line = UIStackView(arrangedSubviews: [name, market, value, delta])
        line.spacing = 8
        line.alignment = .center
        line.isUserInteractionEnabled = false
        line.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(line)
        NSLayoutConstraint.activate([
            name.widthAnchor.constraint(equalToConstant: 76),
            market.widthAnchor.constraint(equalToConstant: 40),
            delta.widthAnchor.constraint(equalToConstant: 64),
            line.topAnchor.constraint(equalTo: row.topAnchor, constant: 8),
            line.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -8),
            line.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 8),
            line.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -8),
        ])
        row.addAction(UIAction { [weak self, weak row] _ in
            guard let self else { return }
            guard let row else { return }
            self.catalogRows.arrangedSubviews.forEach { $0.backgroundColor = $0 === row ? Theme.surfaceAlt : .clear }
            self.fillQuote(item, row: row)
        }, for: .touchUpInside)
        return row
    }

    private func fillQuote(_ item: WirexTradeCatalogItem, row: UIView) {
        // While a call runs the rows wait: a chart call would move the chart under another row before that call ends.
        guard !busy else { return }
        diag.tap("catalog \(item.symbol)")
        marketControl.selectedSegmentIndex = item.market == .stock ? 0 : 1
        symbolField.text = item.symbol
        guard let prices else { return }
        // The chart goes under the row tapped.
        priceChart.removeFromSuperview()
        if let at = catalogRows.arrangedSubviews.firstIndex(where: { $0 === row }) {
            catalogRows.insertArrangedSubview(priceChart, at: at + 1)
        }
        guard let price = prices[MarketData.symbol(item.symbol)], let id = price.id else {
            priceChart.show(line: "no market data for \(item.symbol)")
            return
        }
        priceChart.show(line: "loading the chart…")
        let snapshot = TradeLogin.Snapshot.current()
        let chainId = (try? TradeIdentity.current())?.chainId ?? ""
        run("Chart \(item.symbol)", chartRunLabel) { _, at in
            do {
                let request = try await MarketData.request(snapshot: snapshot, chainId: chainId)
                let points = try await MarketData.loadHistory(request, id: id, scale: price.scale)
                if self.isLive(at) { self.priceChart.show(symbol: item.symbol, points: points) }
            } catch {
                if self.isLive(at) { self.priceChart.show(line: "chart: \(TradeErrorText.line(error))") }
            }
        }
    }

    // MARK: - Quote and execute

    @objc private func getQuote() {
        let market: WirexTradeMarket = marketControl.selectedSegmentIndex == 0 ? .stock : .coin
        let side: WirexTradeSide = sideControl.selectedSegmentIndex == 0 ? .buy : .sell
        let symbol = (symbolField.text ?? "").trimmingCharacters(in: .whitespaces)
        let typed = (amountField.text ?? "").trimmingCharacters(in: .whitespaces)
        // A refused or incomplete ask leaves nothing to execute: the last quote was for other terms. Resume still
        // finds it among the quotes this run made.
        quoteExecutable = false
        syncButtons()
        // A decimal comma reads as a dot: the SDK takes only `0.02`.
        let text = TradeGuards.typedAmount(typed)
        if text != typed { diag.app("trade: amount \"\(typed)\" read as \(text)") }
        guard !symbol.isEmpty else { return fail(quoteLabel, "set a symbol") }
        guard let amount = TradeGuards.usd(text) else { return fail(quoteLabel, "set a positive amount") }
        // SECURITY: the typed buy amount, with Circle's largest fee reserved on Arc, meets the cap before anything is
        // asked of the backend. The environment and the chain are the trade's: it is built from the same Config.
        let environment = LiveConfig.shared.environment
        let chainId = (try? TradeIdentity.current())?.chainId ?? ""
        if side == .buy, let refusal = TradeGuards.buyRefusal(environment: environment, usd: amount, chainId: chainId) {
            return fail(quoteLabel, refusal)
        }
        // The quote belongs to the config of the ask, read now: the answer can come after a change.
        let scope = configScope()
        run("Get quote", quoteLabel) { trade, at in
            diag.sdk("trade: quote ask \(market.rawValue) \(side.rawValue) \(symbol) amount \(text)")
            let quote = try await trade.quote(market: market, side: side, symbol: symbol, amount: text)
            diag.sdk("trade: quote order \(TradeGuards.shortId(quote.orderId)) in \(quote.amountIn)/\(quote.tokenInDecimals) "
                + "out \(quote.estimatedAmountOut) min \(quote.minimumAmountOut)/\(quote.tokenOutDecimals) fee \(quote.feeAmount) "
                + "transfer \(quote.transferFee ?? "-") \(quote.executionMethod) until \(quote.validUntil)")
            guard self.isLive(at) else { return }
            self.quote = quote
            self.madeQuotes = self.madeQuotes.filter { $0.orderId != quote.orderId } + [quote]
            self.quoteScope = scope
            // SECURITY: the most the quote can spend meets the cap; a refused quote cannot be executed.
            let refusal = TradeGuards.refusal(environment: environment, quote: quote, chainId: chainId)
            self.quoteExecutable = refusal == nil
            self.quoteLabel.text = Self.describe(quote) + (refusal.map { "\n\($0)" } ?? "")
            self.quoteLabel.textColor = refusal == nil ? Theme.textDim : Theme.pink
        }
    }

    @objc private func executeQuote() {
        guard let quote, quoteExecutable else { return fail(tradeLabel, "get a quote first") }
        guard quoteScope == configScope() else { return fail(tradeLabel, "the config changed since the quote: get a new quote") }
        guard canSign({ fail(tradeLabel, $0) }) else { return }
        // SECURITY: the cap again at Execute, on the environment and chain the trade in use is built from.
        let chainId = (try? TradeIdentity.current())?.chainId ?? ""
        if let refusal = TradeGuards.refusal(environment: LiveConfig.shared.environment, quote: quote, chainId: chainId) {
            quoteExecutable = false
            syncButtons()
            return fail(tradeLabel, refusal)
        }
        quoteExecutable = false
        resetSteps()
        run("Execute", tradeLabel) { trade, at in
            self.trading = true
            defer { self.tradeEnded() }
            let order = try await trade.execute(quote, onStep: self.stepHandler(at: at))
            guard self.isLive(at) else { return }
            self.tradeLabel.text = "ended"
            self.show(order)
        }
    }

    /// Execute or Resume ended, either way: the list reads once more.
    private func tradeEnded() {
        trading = false
        readOrders()
    }

    // MARK: - Open orders

    @objc private func loadOpenOrders() {
        readOrders(manual: true)
    }

    /// Reads the open orders once, apart from the screen's one call at a time: one read at a time, and one more
    /// after it when something asked while it ran. A failed read keeps the list as it was. `manual` is the tap: it
    /// logs even a line that did not change, and shows why there is no trade.
    private func readOrders(manual: Bool = false) {
        if manual { diag.tap("Load open orders") }
        let trade: WirexTrade
        do {
            trade = try TradeSession.shared.trade()
        } catch {
            // No trade yet: the signer lines above say which field is missing, so only the tap shows it here.
            if manual { showOrdersRead(TradeErrorText.line(error), failed: true) }
            return
        }
        guard ordersRefresh.begin() else { return }
        let at = epoch
        syncButtons()
        Task { @MainActor in
            var listed: Int?
            do {
                let open = try await trade.openOrders()
                if at == self.epoch {
                    listed = open.count
                    let line = "trade: \(open.count) open orders" + open.map {
                        "; \(TradeGuards.shortId($0.orderId)) \($0.side.rawValue) \($0.status) next \($0.nextStep?.rawValue ?? "-")"
                    }.joined()
                    if let logged = self.ordersRefresh.logLine(line, force: manual) { diag.sdk(logged) }
                    self.openOrders = open
                    self.showOrdersRead(OpenOrdersRefresh.readLine(open.count, at: Date()), failed: false)
                    self.renderOpenOrders()
                }
            } catch {
                let reason = TradeErrorText.line(error)
                if let logged = self.ordersRefresh.logLine("trade: open orders failed: \(reason)", force: manual) {
                    diag.err(logged)
                }
                if at == self.epoch {
                    self.showOrdersRead("\(reason) · \(OpenOrdersRefresh.clock(Date()))", failed: true)
                }
            }
            let again = self.ordersRefresh.end(listed: listed)
            self.syncButtons()
            if again { self.readOrders() }
        }
    }

    private func showOrdersRead(_ line: String, failed: Bool) {
        ordersReadLabel.text = line
        ordersReadLabel.textColor = failed ? Theme.pink : Theme.textDim
    }

    private func renderOpenOrders() {
        orderRows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        actionButtons.removeAll { button in resumeButtons.contains { $0 === button } }
        resumeButtons = []
        for (index, order) in openOrders.enumerated() {
            let label = UILabel()
            style(label)
            let next = order.nextStep?.rawValue ?? "nothing to run"
            label.text = "\(order.orderId)\n\(order.side.rawValue) \(order.market.rawValue) · \(order.status) · next \(next)"
            let resume = button("Resume", #selector(resumeRow(_:)))
            resume.tag = index
            resumeButtons.append(resume)
            orderRows.addArrangedSubview(card([label, buttonRow(resume)]))
        }
        syncButtons()
    }

    @objc private func resumeRow(_ sender: UIButton) {
        guard openOrders.indices.contains(sender.tag) else { return }
        let order = openOrders[sender.tag]
        guard canSign({ fail(ordersLabel, $0) }) else { return }
        let paired = Self.resumeQuote(madeQuotes, for: order.orderId)
        // SECURITY: the cap of Execute, on the terms of the quote that made the order when this run holds it, with
        // Circle's largest fee reserved while an Arc funding is ahead (see resumeRefusal).
        let chainId = (try? TradeIdentity.current())?.chainId ?? ""
        if let refusal = TradeGuards.resumeRefusal(
            environment: LiveConfig.shared.environment, order: order, heldQuote: paired, chainId: chainId
        ) {
            return fail(ordersLabel, refusal)
        }
        resetSteps()
        run("Resume", ordersLabel) { trade, at in
            self.trading = true
            defer { self.tradeEnded() }
            let ended = try await trade.resume(orderId: order.orderId, quote: paired, onStep: self.stepHandler(at: at))
            guard self.isLive(at) else { return }
            self.ordersLabel.text = "resumed \(ended.orderId): \(ended.status)"
            self.ordersLabel.textColor = Theme.textDim
            self.tradeLabel.text = "ended"
            self.show(ended)
        }
    }

    /// The quote that goes with `resume`: the one this run made for that same order, or none.
    static func resumeQuote(_ quotes: [WirexTradeQuote], for orderId: String) -> WirexTradeQuote? {
        quotes.last { $0.orderId == orderId }
    }

    // MARK: - Steps

    private func resetSteps() {
        stepRows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        stepLabels = [:]
        orderLabel.text = nil
        tradeLabel.text = "—"
        tradeLabel.textColor = Theme.textDim
    }

    /// `onStep` arrives off the main thread; each event updates its step's row in place. A step of an order moves
    /// the order on, so the open orders read again. Steps of a call from before a Config change go to the log only.
    private func stepHandler(at: Int) -> WirexTrade.StepHandler {
        { [weak self] event in
            diag.sdk("trade: \(event.step.rawValue) \(event.state.rawValue)\(event.status.map { " \($0)" } ?? "")\(event.reason.map { " \($0)" } ?? "")")
            DispatchQueue.main.async {
                guard let self, self.isLive(at) else { return }
                self.show(event)
                if event.orderId != nil { self.readOrders() }
            }
        }
    }

    private func show(_ event: WirexTradeStepEvent) {
        let label = stepLabels[event.step] ?? {
            let label = UILabel()
            style(label)
            stepLabels[event.step] = label
            stepRows.addArrangedSubview(label)
            return label
        }()
        var parts = [event.step.rawValue.padding(toLength: 12, withPad: " ", startingAt: 0), event.state.rawValue]
        if let status = event.status { parts.append(status) }
        if let reason = event.reason { parts.append(reason) }
        if let hash = event.userOpHash { parts.append("userOp \(short(hash))") }
        if let hash = event.transactionHash { parts.append("tx \(short(hash))") }
        label.text = parts.joined(separator: " · ")
        label.textColor = event.state == .failed ? Theme.pink : (event.state == .done ? Theme.green : Theme.textDim)
    }

    private func show(_ order: WirexTradeOrder) {
        var lines = ["order \(order.orderId)", "status \(order.status)" + (order.statusReason.map { " · \($0)" } ?? "")]
        lines.append("in \(Self.amount(order.amountIn, order.tokenInDecimals))")
        lines.append(
            "out \(Self.amount(order.amountOut, order.tokenOutDecimals)) (estimated "
                + "\(Self.amount(order.estimatedAmountOut, order.tokenOutDecimals)), minimum "
                + "\(Self.amount(order.minimumAmountOut, order.tokenOutDecimals)))"
        )
        if let shares = order.shares {
            let decimals = order.side == .buy ? order.tokenOutDecimals : order.tokenInDecimals
            lines.append("shares \(Self.amount(shares, decimals))")
        }
        if order.refundedAmount != "0" { lines.append("refunded \(Self.amount(order.refundedAmount, order.tokenInDecimals))") }
        if let hash = order.transactionHash { lines.append("tx \(hash)") }
        orderLabel.text = lines.joined(separator: "\n")
        orderLabel.textColor = order.status == "Completed" ? Theme.green : Theme.textDim
    }

    // MARK: - Running a member

    /// Gets the session's trade, runs `body` on the main actor with every action disabled, and shows a
    /// failure in `label` as the error line every platform shares. `body` gets the call's start, `at`: once
    /// `isLive(at)` is false a Config change came, and the call's result, steps and failure go to the log only. The
    /// screen stays busy until the call ends.
    private func run(_ name: String, _ label: UILabel, _ body: @escaping @MainActor (WirexTrade, Int) async throws -> Void) {
        diag.tap(name)
        view.endEditing(true)
        guard !busy else { return }
        let trade: WirexTrade
        do {
            trade = try TradeSession.shared.trade()
        } catch {
            return fail(label, TradeErrorText.line(error))
        }
        let at = epoch
        busy = true
        syncButtons()
        label.text = "\(name)…"
        label.textColor = Theme.textDim
        Task { @MainActor in
            do {
                try await body(trade, at)
                if !self.isLive(at) { diag.app("trade: \(name) ended after a Config change, not shown") }
            } catch {
                let line = TradeErrorText.line(error)
                diag.err("trade: \(name) failed: \(line)")
                if self.isLive(at) { self.fail(label, line) }
            }
            self.busy = false
            self.syncButtons()
        }
    }

    private func fail(_ label: UILabel, _ line: String) {
        label.text = line
        label.textColor = Theme.pink
        syncButtons()
    }

    private func syncButtons() {
        for button in actionButtons {
            let enabled = button === loadOrdersButton
                ? !ordersRefresh.isLoading
                : !busy && (button !== executeButton || (quote != nil && quoteExecutable))
            button.isEnabled = enabled
            button.alpha = enabled ? 1 : 0.4
        }
        // The catalog rows wait while a call runs, as the buttons do.
        for row in catalogRows.arrangedSubviews { (row as? UIControl)?.isEnabled = !busy }
    }

    // MARK: - Formatting

    static func describe(_ quote: WirexTradeQuote) -> String {
        let usdc = quote.side == .buy
        let inName = usdc ? "USDC" : quote.symbol
        let outName = usdc ? quote.symbol : "USDC"
        var lines = [
            "order \(quote.orderId) · \(quote.executionMethod)",
            "in \(amount(quote.amountIn, quote.tokenInDecimals)) \(inName)",
            "out ≈ \(amount(quote.estimatedAmountOut, quote.tokenOutDecimals)) \(outName), "
                + "minimum \(amount(quote.minimumAmountOut, quote.tokenOutDecimals))",
        ]
        if let estimated = quote.estimatedShares {
            let decimals = usdc ? quote.tokenOutDecimals : quote.tokenInDecimals
            let minimum = quote.minimumShares.map { ", minimum \(amount($0, decimals))" } ?? ""
            lines.append("shares ≈ \(amount(estimated, decimals))\(minimum)")
        }
        lines.append("fee \(quote.feeAmount) base units")
        if let fee = quote.transferFee { lines.append("transfer fee \(amount(fee, 6)) USDC") }
        lines.append("sign by \(quote.signBy) · valid until \(quote.validUntil)")
        return lines.joined(separator: "\n")
    }

    /// Base units as decimal text at `decimals`, or the units as they came when they are not digits.
    static func amount(_ units: String, _ decimals: Int) -> String {
        guard let value = TradeGuards.value(units: units, decimals: decimals) else { return units }
        return "\(value)"
    }

    @objc private func dismissKeyboard() { view.endEditing(true) }

    private func button(_ title: String, _ action: Selector) -> UIButton {
        let button = pill(title)
        button.addTarget(self, action: action, for: .touchUpInside)
        actionButtons.append(button)
        return button
    }
}
