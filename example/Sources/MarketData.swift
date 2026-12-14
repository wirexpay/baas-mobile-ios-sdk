import Foundation

/// Prices, the 24-hour change and a 30-day chart for the catalog, from the Wirex BaaS API, with the same bearer as
/// the Trade screen. This is NOT part of the SDK: the SDK gives symbols, not prices.
///
/// - `GET /api/v1/rates`: Wirex's own price of each token, the one a trade uses. A stock's row also carries its
///   multiplier, the shares one token stands for.
/// - `GET /api/v1/config/tokens` on Base, the chain the SDK's catalog reads: each token's `default_symbol`, the
///   asset it follows (ABTC follows BTC), and its type.
/// - `GET /api/v1/markets/...`: market data in CoinMarketCap's format.
///   `v3/cryptocurrency/quotes/latest` gives the 24-hour change, by symbol; `v2/cryptocurrency/ohlcv/historical`
///   the daily closes, by CoinMarketCap id. The route refuses more than 100 symbols in one request.
enum MarketData {
    static let quotesPath = "/api/v1/markets/v3/cryptocurrency/quotes/latest"
    static let historyPath = "/api/v1/markets/v2/cryptocurrency/ohlcv/historical"
    static let ratesPath = "/api/v1/rates"
    static let tokensPath = "/api/v1/config/tokens"
    /// The SDK's catalog reads Base's tokens, whatever the chain of the account.
    static let catalogChain = "8453"
    /// Symbols per request: the markets route refuses more than 100, and a short URL keeps the rates read safe.
    static let chunk = 50
    static let chartDays = 30

    /// One catalog row's market numbers.
    struct Price: Equatable {
        /// USD for one token, from `/api/v1/rates`; nil when Wirex has no rate.
        let price: Double?
        /// The 24-hour change in percent, from CoinMarketCap; nil with no listing.
        let change24h: Double?
        /// CoinMarketCap's id for the chart; nil with no listing.
        let id: Int?
        /// What the chart's closes are multiplied by: a stock's shares per token, as CoinMarketCap prices a share.
        var scale: Double = 1
    }

    /// What `/api/v1/config/tokens` says of a token.
    struct TokenInfo: Equatable {
        let type: String
        let defaultSymbol: String
    }

    struct Rate: Equatable {
        let ask: Double?
        let multiplier: Double?
    }

    struct Quote: Equatable {
        let id: Int
        let price: Double?
        let change24h: Double?
    }

    struct Point: Equatable {
        let time: Date
        let close: Double
    }

    struct Summary: Equatable {
        let low: Double
        let high: Double
        let first: Double
        let last: Double
        /// The change from the first close to the last, in percent; nil when the first close is 0.
        let changePct: Double?
    }

    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    /// Keys are upper case: CoinMarketCap and the rates read compare symbols without case.
    static func symbol(_ symbol: String) -> String { symbol.trimmingCharacters(in: .whitespaces).uppercased() }

    /// The rates route checks each ticker against `^[A-Za-z0-9]{2,10}/[A-Za-z0-9]{2,10}$`; one bad ticker fails the read.
    static func rateable(_ symbol: String) -> Bool { symbol.range(of: "^[A-Za-z0-9]{2,10}$", options: .regularExpression) != nil }
    /// CoinMarketCap fails a whole request on a symbol with other characters.
    static func listable(_ symbol: String) -> Bool { symbol.range(of: "^[A-Za-z0-9]{1,20}$", options: .regularExpression) != nil }

    static func chunks<T>(_ list: [T], _ size: Int) -> [[T]] {
        stride(from: 0, to: list.count, by: size).map { Array(list[$0..<min($0 + size, list.count)]) }
    }

    // MARK: - Reading the answers

    /// `data` from CoinMarketCap's envelope. A `status.error_code` other than 0 is an error; it comes as a number or text.
    static func openEnvelope(_ body: Any?) throws -> Any? {
        guard let body = body as? [String: Any] else { throw Failure(description: "market data: the answer is not an object") }
        let status = body["status"] as? [String: Any] ?? [:]
        let code = (status["error_code"] as? NSNumber)?.intValue ?? Int(status["error_code"] as? String ?? "0") ?? 0
        if code != 0 {
            let message = status["error_message"] as? String ?? "no message"
            throw Failure(description: "market data: \(code) \(message)")
        }
        return body["data"]
    }

    /// A number, not a Boolean that JSON decoding also gives as an `NSNumber`.
    private static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let double = number.doubleValue
        return double.isFinite ? double : nil
    }

    /// The USD values of an entry. v3 lists the conversions; v1 and v2 key them by currency.
    private static func usd(_ quote: Any?) -> [String: Any]? {
        if let list = quote as? [[String: Any]] { return list.first { $0["symbol"] as? String == "USD" } }
        return (quote as? [String: Any])?["USD"] as? [String: Any]
    }

    /// Entries of `data`: v3 sends a list; v1 and v2 key it by symbol, each key with one listing or a list.
    private static func entries(_ data: Any?) -> [[String: Any]] {
        if let list = data as? [Any] { return list.compactMap { $0 as? [String: Any] } }
        guard let keyed = data as? [String: Any] else { return [] }
        return keyed.values.flatMap { value -> [[String: Any]] in
            if let list = value as? [Any] { return list.compactMap { $0 as? [String: Any] } }
            return (value as? [String: Any]).map { [$0] } ?? []
        }
    }

    /// The rows of a Wirex list answer: `{data: [...]}` or the list itself.
    private static func rows(_ body: Any?) -> [[String: Any]] {
        let data = (body as? [String: Any])?["data"] ?? body
        return (data as? [Any])?.compactMap { $0 as? [String: Any] } ?? []
    }

    /// CoinMarketCap's quote of each symbol, by upper-case symbol. When a symbol names several listings, the one
    /// with the best rank wins; a listing with no rank comes last.
    static func readQuotes(_ body: Any?) throws -> [String: Quote] {
        var best: [String: (rank: Double, quote: Quote)] = [:]
        for entry in entries(try openEnvelope(body)) {
            guard let id = number(entry["id"]), let name = entry["symbol"] as? String else { continue }
            let rank = number(entry["cmc_rank"]) ?? .greatestFiniteMagnitude
            let values = usd(entry["quote"])
            let quote = Quote(id: Int(id), price: number(values?["price"]), change24h: number(values?["percent_change_24h"]))
            let key = symbol(name)
            if let held = best[key], held.rank <= rank { continue }
            best[key] = (rank, quote)
        }
        return best.mapValues(\.quote)
    }

    /// `/api/v1/rates`: each ticker's USD ask and, for a stock, its multiplier, by upper-case symbol.
    static func readRates(_ body: Any?) -> [String: Rate] {
        var rates: [String: Rate] = [:]
        for row in rows(body) {
            guard let ticker = row["ticker"] as? String else { continue }
            let parts = ticker.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[0].isEmpty, parts[1] == "USD" else { continue }
            var ask = number(row["ask"])
            if ask == nil, let precise = row["ask_precise"] as? String, let units = Double(precise),
               let decimals = number(row["decimals"]) {
                ask = units / pow(10, decimals)
            }
            rates[symbol(String(parts[0]))] = Rate(ask: ask, multiplier: number(row["multiplier"]))
        }
        return rates
    }

    /// `/api/v1/config/tokens`: each token's type and the asset it follows, by upper-case symbol.
    static func readTokens(_ body: Any?) -> [String: TokenInfo] {
        var tokens: [String: TokenInfo] = [:]
        for row in rows(body) {
            guard let name = row["symbol"] as? String else { continue }
            let def = (row["default_symbol"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? name
            tokens[symbol(name)] = TokenInfo(type: row["token_type"] as? String ?? "", defaultSymbol: def)
        }
        return tokens
    }

    /// The symbol to ask CoinMarketCap for, or nil for none. A stock is listed under its own symbol (AMZNc). A
    /// derivative follows its `default_symbol` (ABTC is BTC). A stable derivative follows a fiat currency (ANZD is
    /// NZD), which CoinMarketCap would match to an unrelated coin, so it gets none. With no token config, only a
    /// stock is asked for: a coin's own symbol (ABTC) names another coin there.
    static func cmcSymbol(for name: String, info: TokenInfo?, market: String) -> String? {
        guard let info else { return market == "stock" ? symbol(name) : nil }
        switch info.type {
        case "DerivativeStable": return nil
        case "Stock": return symbol(name)
        default: return symbol(info.defaultSymbol)
        }
    }

    /// The daily closes, oldest first. `data` is the series itself, or the series keyed by the id.
    static func readHistory(_ body: Any?, id: Int) throws -> [Point] {
        let data = try openEnvelope(body)
        var series = data as? [String: Any]
        if let keyed = series?[String(id)] {
            series = (keyed as? [Any])?.first as? [String: Any] ?? keyed as? [String: Any]
        }
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let quotes = series?["quotes"] as? [[String: Any]] ?? []
        return quotes.compactMap { row -> Point? in
            let stamp = row["time_close"] as? String ?? row["time_open"] as? String ?? ""
            guard let time = parser.date(from: stamp), let close = number(usd(row["quote"])?["close"]) else { return nil }
            return Point(time: time, close: close)
        }
        .sorted { $0.time < $1.time }
    }

    static func summary(_ points: [Point]) -> Summary? {
        guard points.count >= 2, let first = points.first?.close, let last = points.last?.close else { return nil }
        let closes = points.map(\.close)
        return Summary(
            low: closes.min() ?? first, high: closes.max() ?? first, first: first, last: last,
            changePct: first == 0 ? nil : (last - first) / first * 100
        )
    }

    // MARK: - Display only

    /// A price in USD with 4 decimals, and 9 below 0.001.
    static func showPrice(_ price: Double?) -> String {
        guard let price else { return "—" }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        let decimals = abs(price) < 0.001 ? 9 : 4
        formatter.minimumFractionDigits = decimals
        formatter.maximumFractionDigits = decimals
        return "\(formatter.string(from: NSNumber(value: price)) ?? "—") USD"
    }

    /// "+1.23%" or "-0.40%".
    static func showChange(_ pct: Double?) -> String {
        guard let pct else { return "—" }
        return String(format: "%@%.2f%%", pct >= 0 ? "+" : "", pct)
    }

    // MARK: - The requests

    struct Request {
        /// The BaaS API host, https, with no path.
        let host: String
        let bearer: String
        let chainId: String
    }

    /// The host and bearer of one snapshot of the Config screen: the one the trade in use was built from.
    static func request(snapshot: TradeLogin.Snapshot, chainId: String) async throws -> Request {
        let host = snapshot.baasApiUrl
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
        return Request(host: host, bearer: try await TradeLogin.shared.accessToken(for: snapshot), chainId: chainId)
    }

    /// The URL of a GET. `query` is a list, so a key can repeat: the rates read takes one `tickers` per ticker.
    static func url(_ request: Request, _ path: String, _ query: [(String, String)]) throws -> URL {
        // SECURITY: https only, because the bearer goes to whatever host is typed on the Config screen.
        guard request.host.hasPrefix("https://"), var parts = URLComponents(string: request.host + path) else {
            throw Failure(description: "Set an https BaaS API URL on the Config screen")
        }
        if !query.isEmpty {
            // `/` and `,` stay as they are in URLQueryItem; the routes take both encoded, so encode them as the
            // other platforms do.
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "/,&=+?")
            parts.percentEncodedQuery = query.map { key, value in
                "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
            }.joined(separator: "&")
        }
        guard let url = parts.url else { throw Failure(description: "Set an https BaaS API URL on the Config screen") }
        return url
    }

    private static func getJSON(_ request: Request, _ path: String, _ query: [(String, String)], chainId: String? = nil)
        async throws -> Any? {
        var call = URLRequest(url: try url(request, path, query))
        call.setValue("Bearer \(request.bearer)", forHTTPHeaderField: "Authorization")
        let chain = chainId ?? request.chainId
        if !chain.isEmpty { call.setValue(chain, forHTTPHeaderField: "X-Chain-Id") }
        let (data, response) = try await URLSession.shared.data(for: call)
        let body = try? JSONSerialization.jsonObject(with: data)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let reason = ((body as? [String: Any])?["error_reason"] as? String).map { " (\($0))" } ?? ""
            throw Failure(description: "GET \(path.replacingOccurrences(of: "/api/v1", with: "")) → HTTP \(status)\(reason)")
        }
        return body
    }

    /// The market numbers of the catalog and the reads that failed.
    struct CatalogPrices {
        /// By upper-case symbol; every symbol has a row, with nils for what is unknown.
        let prices: [String: Price]
        /// One line per read that failed. The other reads still count.
        let problems: [String]
    }

    /// The market numbers of the catalog's symbols. Three reads, each on its own: a failed one leaves its numbers out
    /// and adds a line to `problems`.
    static func loadPrices(_ request: Request, items: [(symbol: String, market: String)]) async -> CatalogPrices {
        var problems: [String] = []
        var symbols: [String] = []
        for item in items {
            let name = item.symbol.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty, !symbols.contains(name) { symbols.append(name) }
        }
        guard !symbols.isEmpty else { return CatalogPrices(prices: [:], problems: []) }
        var marketOf: [String: String] = [:]
        for item in items { marketOf[symbol(item.symbol)] = item.market }

        var tokens: [String: TokenInfo] = [:]
        do {
            tokens = readTokens(try await getJSON(request, tokensPath, [], chainId: catalogChain))
        } catch {
            problems.append("tokens: \(error)")
        }

        var rates: [String: Rate] = [:]
        for part in chunks(symbols.filter(rateable), chunk) {
            do {
                let read = readRates(try await getJSON(request, ratesPath, part.map { ("tickers", "\($0)/USD") }))
                rates.merge(read) { _, new in new }
            } catch {
                problems.append("rates: \(error)")
            }
        }

        var cmcSymbols: [String: String] = [:]
        for name in symbols {
            let key = symbol(name)
            if let cmc = cmcSymbol(for: name, info: tokens[key], market: marketOf[key] ?? "coin"), listable(cmc) {
                cmcSymbols[key] = cmc
            }
        }
        var unique: [String] = []
        for cmc in cmcSymbols.values.sorted() where !unique.contains(cmc) { unique.append(cmc) }
        var quotes: [String: Quote] = [:]
        for part in chunks(unique, chunk) {
            do {
                let query = [("symbol", part.joined(separator: ",")), ("convert", "USD"), ("skip_invalid", "true")]
                quotes.merge(try readQuotes(try await getJSON(request, quotesPath, query))) { _, new in new }
            } catch {
                problems.append("market data: \(error)")
            }
        }

        var prices: [String: Price] = [:]
        for name in symbols {
            let key = symbol(name)
            let rate = rates[key]
            let quote = cmcSymbols[key].flatMap { quotes[$0] }
            let multiplier = rate?.multiplier ?? 0
            prices[key] = Price(
                price: rate?.ask, change24h: quote?.change24h, id: quote?.id,
                scale: marketOf[key] == "stock" && multiplier > 0 ? multiplier : 1
            )
        }
        var lines: [String] = []
        for line in problems where !lines.contains(line) { lines.append(line) }
        return CatalogPrices(prices: prices, problems: lines)
    }

    /// The last 30 daily closes of one listing, times `scale`.
    static func loadHistory(_ request: Request, id: Int, scale: Double = 1) async throws -> [Point] {
        let query = [
            ("id", String(id)), ("convert", "USD"), ("time_period", "daily"), ("interval", "daily"), ("count", String(chartDays)),
        ]
        return try readHistory(try await getJSON(request, historyPath, query), id: id).map { Point(time: $0.time, close: $0.close * scale) }
    }
}
