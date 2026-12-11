import XCTest
@testable import WirexMobileSdkExample

/// The catalog's numbers: Wirex's rates, the token config and CoinMarketCap through the markets route, in the shapes
/// the BaaS API answered in the test environment. No network.
final class MarketDataTests: XCTestCase {

    private func ok(_ data: Any) -> Any { ["status": ["error_code": "0", "error_message": ""], "data": data] }

    private func listing(_ id: Int, _ symbol: String, _ rank: Any, _ price: Any, _ change: Double) -> [String: Any] {
        ["id": id, "symbol": symbol, "cmc_rank": rank, "quote": [["symbol": "USD", "price": price, "percent_change_24h": change]]]
    }

    private func day(_ date: String, _ close: Double) -> [String: Any] {
        ["time_close": "\(date)T23:59:59.999Z", "quote": ["USD": ["close": close]]]
    }

    func testTheListingWithTheBestRankWins() throws {
        let quotes = try MarketData.readQuotes(ok([
            listing(7894, "AAPLX", NSNull(), NSNull(), 0),
            listing(36994, "AAPLX", 713, 346.74, 0.17),
        ]))
        XCTAssertEqual(quotes["AAPLX"], MarketData.Quote(id: 36994, price: 346.74, change24h: 0.17))
        XCTAssertThrowsError(try MarketData.readQuotes(["status": ["error_code": 400, "error_message": "bad symbol"]])) { error in
            XCTAssertEqual("\(error)", "market data: 400 bad symbol")
        }
    }

    func testTheRatesAndTheTokenConfig() {
        let rates = MarketData.readRates(["data": [
            ["ticker": "AMZNc/USD", "ask": 255.34, "multiplier": 1], ["ticker": "ABTC/USD", "ask": 47061.27], ["ticker": "ETH/EUR", "ask": 1],
        ]])
        XCTAssertEqual(rates["AMZNC"], MarketData.Rate(ask: 255.34, multiplier: 1))
        XCTAssertEqual(rates["ABTC"], MarketData.Rate(ask: 47061.27, multiplier: nil))
        XCTAssertNil(rates["ETH"])
        let tokens = MarketData.readTokens(["data": [
            ["symbol": "ABTC", "token_type": "DerivativeVolatile", "default_symbol": "BTC"],
            ["symbol": "ANZD", "token_type": "DerivativeStable", "default_symbol": "NZD"],
        ]])
        XCTAssertEqual(MarketData.cmcSymbol(for: "ABTC", info: tokens["ABTC"], market: "coin"), "BTC")
        XCTAssertNil(MarketData.cmcSymbol(for: "ANZD", info: tokens["ANZD"], market: "coin"))
        XCTAssertNil(MarketData.cmcSymbol(for: "ABTC", info: nil, market: "coin"))
        XCTAssertEqual(MarketData.cmcSymbol(for: "AMZNc", info: nil, market: "stock"), "AMZNC")
    }

    func testTheClosesOldestFirstFlatOrKeyedById() throws {
        let flat = try MarketData.readHistory(ok(["id": 1, "quotes": [day("2026-12-05", 2), day("2026-12-04", 1)]]), id: 1)
        XCTAssertEqual(flat.map(\.close), [1, 2])
        XCTAssertEqual(try MarketData.readHistory(ok(["1": [["id": 1, "quotes": [day("2026-12-04", 1)]]]]), id: 1).count, 1)
    }

    func testChunksOfFiftyAndTheSymbolsTheRoutesTake() {
        XCTAssertEqual(MarketData.chunks(Array(0..<110), MarketData.chunk).map(\.count), [50, 50, 10])
        XCTAssertTrue(MarketData.rateable("AMZNc"))
        XCTAssertFalse(MarketData.rateable("USD₮0"))
        XCTAssertFalse(MarketData.listable("A.B"))
    }

    func testTheURLRepeatsTheTickersAndEncodesTheSlash() throws {
        let request = MarketData.Request(host: "https://api.example.test", bearer: "b", chainId: "5042")
        let url = try MarketData.url(request, MarketData.ratesPath, [("tickers", "AMZNc/USD"), ("tickers", "ABTC/USD")])
        XCTAssertEqual(url.absoluteString, "https://api.example.test/api/v1/rates?tickers=AMZNc%2FUSD&tickers=ABTC%2FUSD")
        let quotes = try MarketData.url(request, MarketData.quotesPath, [("symbol", "AMZNC,BTC"), ("convert", "USD")])
        XCTAssertEqual(quotes.absoluteString, "https://api.example.test/api/v1/markets/v3/cryptocurrency/quotes/latest?symbol=AMZNC%2CBTC&convert=USD")
        XCTAssertThrowsError(try MarketData.url(MarketData.Request(host: "http://x.test", bearer: "b", chainId: ""), MarketData.ratesPath, []))
    }

    func testTheSummaryAndTheDisplay() {
        let points = [10.0, 8, 12, 11].enumerated().map { MarketData.Point(time: Date(timeIntervalSince1970: Double($0.offset)), close: $0.element) }
        XCTAssertEqual(MarketData.summary(points), MarketData.Summary(low: 8, high: 12, first: 10, last: 11, changePct: 10))
        XCTAssertNil(MarketData.summary(Array(points.prefix(1))))
        XCTAssertEqual(MarketData.showPrice(48404.933), "48,404.9330 USD")
        XCTAssertEqual(MarketData.showPrice(133.0865), "133.0865 USD")
        XCTAssertEqual(MarketData.showPrice(0.000676473), "0.000676473 USD")
        XCTAssertEqual(MarketData.showChange(-0.4), "-0.40%")
    }

    func testTheHoldingsNote() {
        XCTAssertEqual(HoldingsChart.note(HoldingsChart.bars(holdings: [], cash: ("0", 6))), "no holdings and no cash yet")
        XCTAssertEqual(
            HoldingsChart.note(HoldingsChart.bars(holdings: [("AMZNC", nil)], cash: ("0", 6))),
            "no USD value for the holding: the SDK gives none for it"
        )
        XCTAssertNil(HoldingsChart.note(HoldingsChart.bars(holdings: [("A", "0.92")], cash: nil)))
    }
}
