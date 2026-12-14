import Foundation
import WirexMobileSDK

/// The Trade screen's own limits, checked before the SDK is asked to sign anything.
enum TradeGuards {
    /// The most a trade on `production` may be worth, in USD. A test trade uses a small real amount.
    static let productionCapUSD: Decimal = 10

    // SECURITY: answers why a trade is refused, or nil to let it run. Only `production` moves real money.
    static func refusal(environment: String, usd: Decimal) -> String? {
        guard environment == "production" else { return nil }
        guard usd <= productionCapUSD else {
            return "refused: on production a trade may be worth at most \(productionCapUSD) USD, this one is \(usd) USD"
        }
        return nil
    }

    /// The same check for a value in base units, such as a quote's USDC out at 6 decimals.
    static func refusal(environment: String, units: String, decimals: Int) -> String? {
        guard let usd = value(units: units, decimals: decimals) else { return "refused: the trade's value is not a number" }
        return refusal(environment: environment, usd: usd)
    }

    // SECURITY: a buy is worth its USDC in plus Circle's fee on Arc; a sale is worth its USDC out.
    static func refusal(
        environment: String, side: WirexTradeSide, amountIn: String, inDecimals: Int,
        estimatedOut: String, outDecimals: Int, transferFee: String?
    ) -> String? {
        guard side == .buy else { return refusal(environment: environment, units: estimatedOut, decimals: outDecimals) }
        guard let paid = value(units: amountIn, decimals: inDecimals),
              let fee = value(units: transferFee ?? "0", decimals: inDecimals)
        else { return "refused: the trade's value is not a number" }
        return refusal(environment: environment, usd: paid + fee)
    }

    /// The largest fee the SDK lets an Arc buy's funding pay: it refuses a burn whose Circle fee is over 5 USDC. The
    /// SDK reads that fee again when it funds the buy, so the quote's `transferFee` is an estimate and bounds nothing.
    static let maxFundingFeeUSD: Decimal = 5
    /// The steps of an open buy before its funding: the funding still takes `amountIn` and, on Arc, Circle's fee.
    static let beforeFunding: Set<WirexTradeStep> = [.store, .submit, .fundRequest, .fundExecute]
    /// Base, where a buy's funding is a plain transfer with no fee.
    static let baseChainId = 8453

    /// The SDK reads the chain as a number, so `08453` is Base to it: the cap reads it the same way. A chain that is
    /// not a number counts as Arc, which reserves the fee.
    static func onArc(_ chainId: String) -> Bool { Int(chainId.trimmingCharacters(in: .whitespaces)) != baseChainId }

    // SECURITY: a buy whose funding on Arc is still ahead can spend its amount and Circle's largest fee.
    private static func arcBuyRefusal(environment: String, spendsUSD: Decimal) -> String? {
        guard environment == "production" else { return nil }
        let most = spendsUSD + maxFundingFeeUSD
        guard most <= productionCapUSD else {
            return "refused: on production an Arc buy may spend at most \(productionCapUSD) USD with Circle's largest fee of "
                + "\(maxFundingFeeUSD) USDC, this one can spend \(most) USD"
        }
        return nil
    }

    /// Before the quote: a typed buy amount, with Circle's largest fee reserved on Arc.
    static func buyRefusal(environment: String, usd: Decimal, chainId: String) -> String? {
        onArc(chainId) ? arcBuyRefusal(environment: environment, spendsUSD: usd) : refusal(environment: environment, usd: usd)
    }

    /// The rule on its parts, so a test can drive it: a buy whose funding on Arc is still ahead counts Circle's
    /// largest fee instead of the quote's estimate; anything else counts its own terms.
    static func refusal(
        environment: String, side: WirexTradeSide, amountIn: String, inDecimals: Int,
        estimatedOut: String, outDecimals: Int, transferFee: String?, chainId: String, fundingAhead: Bool
    ) -> String? {
        guard side == .buy, fundingAhead, onArc(chainId) else {
            return refusal(
                environment: environment, side: side, amountIn: amountIn, inDecimals: inDecimals,
                estimatedOut: estimatedOut, outDecimals: outDecimals, transferFee: transferFee
            )
        }
        guard environment == "production" else { return nil }
        guard let paid = value(units: amountIn, decimals: inDecimals) else { return "refused: the trade's value is not a number" }
        return arcBuyRefusal(environment: environment, spendsUSD: paid)
    }

    /// At the quote and again at Execute: the funding of a new order is always ahead.
    static func refusal(environment: String, quote: WirexTradeQuote, chainId: String) -> String? {
        refusal(
            environment: environment, side: quote.side, amountIn: quote.amountIn, inDecimals: quote.tokenInDecimals,
            estimatedOut: quote.estimatedAmountOut, outDecimals: quote.tokenOutDecimals, transferFee: quote.transferFee,
            chainId: chainId, fundingAhead: true
        )
    }

    /// Before Resume. An open order carries no transfer fee, so the quote that made the order, when this run holds
    /// it, gives the terms. A buy whose funding is still ahead on Arc reserves Circle's largest fee either way; one past
    /// its funding paid the fee already.
    static func resumeRefusal(environment: String, order: WirexTradeOpenOrder, heldQuote: WirexTradeQuote?, chainId: String) -> String? {
        resumeRefusal(
            environment: environment, orderId: order.orderId, side: order.side, amountIn: order.amountIn,
            inDecimals: order.tokenInDecimals, estimatedOut: order.estimatedAmountOut, outDecimals: order.tokenOutDecimals,
            nextStep: order.nextStep, heldQuote: heldQuote, chainId: chainId
        )
    }

    /// The same rule on an open order's parts, so a test can drive it: the SDK makes `WirexTradeOpenOrder` only itself.
    static func resumeRefusal(
        environment: String, orderId: String, side: WirexTradeSide, amountIn: String, inDecimals: Int,
        estimatedOut: String, outDecimals: Int, nextStep: WirexTradeStep?, heldQuote: WirexTradeQuote?, chainId: String
    ) -> String? {
        let fundingAhead = side == .buy && nextStep.map { beforeFunding.contains($0) } == true
        if let heldQuote, heldQuote.orderId == orderId {
            return refusal(
                environment: environment, side: heldQuote.side, amountIn: heldQuote.amountIn, inDecimals: heldQuote.tokenInDecimals,
                estimatedOut: heldQuote.estimatedAmountOut, outDecimals: heldQuote.tokenOutDecimals,
                transferFee: heldQuote.transferFee, chainId: chainId, fundingAhead: fundingAhead
            )
        }
        return refusal(
            environment: environment, side: side, amountIn: amountIn, inDecimals: inDecimals,
            estimatedOut: estimatedOut, outDecimals: outDecimals, transferFee: nil, chainId: chainId, fundingAhead: fundingAhead
        )
    }

    /// What a send's token counts as in USD: dollar coins at face value, euro coins at 1.25.
    static let sendRates: [String: Decimal] = [
        "USDC": 1, "USDT": 1, "WUSD": 1, "EURC": Decimal(string: "1.25")!, "WEUR": Decimal(string: "1.25")!,
    ]

    // SECURITY: a send's worth meets the cap; on production a token with no rate here is refused.
    static func sendRefusal(environment: String, symbol: String, amount: Decimal) -> String? {
        guard environment == "production" else { return nil }
        guard let rate = sendRates[symbol.uppercased()] else {
            return "refused: on production the screen sends only USDC, USDT, WUSD, EURC or WEUR, not \(symbol)"
        }
        return refusal(environment: environment, usd: amount * rate)
    }

    /// What leaves on a send, the fee included: the unwrap when the quote has one, otherwise the pay token.
    static func leaving(_ quote: WirexSendQuote) -> (token: String, units: String) {
        quote.unwrap.map { ($0.token, $0.units) } ?? (quote.payToken, quote.payUnits)
    }

    // SECURITY: what leaves at Send and Resume, valued by its symbol and decimals from a fresh balances
    // read. `paying` is nil when that read has no row for the token, which is refused.
    static func sendRefusal(environment: String, units: String, paying: (symbol: String, decimals: Int)?) -> String? {
        guard environment == "production" else { return nil }
        guard let paying else { return "refused: the paying token is not among the main account's balances" }
        guard let amount = value(units: units, decimals: paying.decimals) else {
            return "refused: the send's value is not a number"
        }
        return sendRefusal(environment: environment, symbol: paying.symbol, amount: amount)
    }

    static func sendRefusal(environment: String, quote: WirexSendQuote, balances: [WirexCryptoBalance]) -> String? {
        let (token, units) = leaving(quote)
        let row = balances.first { $0.token.lowercased() == token.lowercased() }
        return sendRefusal(environment: environment, units: units, paying: row.map { ($0.symbol, $0.decimals) })
    }

    /// The typed amount as the SDK and the caps read it: trimmed, and with a decimal comma read as a dot. A
    /// keyboard on a comma locale (fr, de, uk) types `0,02`; the SDK takes only `0.02`. Text with a dot, or with
    /// more than one comma, stays as typed and is refused as before.
    static func typedAmount(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains("."), trimmed.filter({ $0 == "," }).count == 1 else { return trimmed }
        return trimmed.replacingOccurrences(of: ",", with: ".")
    }

    /// An id's first 8 characters, for a log line.
    static func shortId(_ id: String) -> String { id.count > 8 ? "\(id.prefix(8))…" : id }

    /// Decimal text as it is typed, such as `5` or `2.50`. Nil when it is not a positive amount.
    static func usd(_ text: String) -> Decimal? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Digits and at most one dot: `Decimal(string:)` alone would read `2.5abc` as 2.5.
        guard trimmed.allSatisfy({ $0.isASCIIDigit || $0 == "." }), trimmed.filter({ $0 == "." }).count <= 1,
              let value = Decimal(string: trimmed, locale: posix), value > 0
        else { return nil }
        return value
    }

    /// Base units as decimal text, scaled by `decimals`. Nil for anything but digits.
    static func value(units: String, decimals: Int) -> Decimal? {
        guard !units.isEmpty, units.allSatisfy(\.isASCIIDigit), let raw = Decimal(string: units, locale: posix) else {
            return nil
        }
        var scale = Decimal(1)
        for _ in 0..<max(decimals, 0) { scale *= 10 }
        return raw / scale
    }

    private static let posix = Locale(identifier: "en_US_POSIX")
}

private extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
