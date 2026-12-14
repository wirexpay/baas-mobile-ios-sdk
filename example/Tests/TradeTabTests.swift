import WirexMobileSDK
import XCTest
@testable import WirexMobileSdkExample

/// The Trade screen's money guard, its test-only signer and the lines it shows. No network, no key of value.
final class TradeTabTests: XCTestCase {

    // MARK: - The 10 USD cap


    /// A decimal comma reads as a dot, as a comma-locale keyboard types it; anything else stays as typed.
    func testTypedAmountReadsADecimalCommaAsADot() {
        XCTAssertEqual(TradeGuards.typedAmount(" 0,02 "), "0.02")
        XCTAssertEqual(TradeGuards.typedAmount("1,5"), "1.5")
        XCTAssertEqual(TradeGuards.typedAmount("0.02"), "0.02")
        XCTAssertEqual(TradeGuards.typedAmount("1,000.5"), "1,000.5")
        XCTAssertEqual(TradeGuards.typedAmount("1,0,0"), "1,0,0")
        XCTAssertEqual(TradeGuards.usd(TradeGuards.typedAmount("0,02")), Decimal(string: "0.02"))
        XCTAssertNil(TradeGuards.usd("0,02"))
        XCTAssertEqual(TradeGuards.shortId("12345678-90ab-cdef-1234-567890abcdef"), "12345678…")
    }
    func testCapAllowsTenAndRefusesMoreOnProductionOnly() {
        XCTAssertNil(TradeGuards.refusal(environment: "production", usd: 10))
        XCTAssertNotNil(TradeGuards.refusal(environment: "production", usd: Decimal(string: "10.01")!))
        XCTAssertNil(TradeGuards.refusal(environment: "test", usd: 1000))
    }

    func testBuyQuoteCountsCirclesFee() {
        XCTAssertNil(TradeGuards.refusal(environment: "production", quote: quote(side: .buy, amountIn: "9990000"), chainId: "8453"))
        XCTAssertNotNil(
            TradeGuards.refusal(
                environment: "production", quote: quote(side: .buy, amountIn: "9990000", transferFee: "20000"), chainId: "8453"
            )
        )
    }

    func testSaleQuoteIsWorthItsUSDCOut() {
        XCTAssertNil(TradeGuards.refusal(environment: "production", quote: quote(side: .sell, estimatedOut: "10000000"), chainId: "8453"))
        XCTAssertNotNil(TradeGuards.refusal(environment: "production", quote: quote(side: .sell, estimatedOut: "10000001"), chainId: "8453"))
    }

    func testOrderTermsMeetTheCap() {
        let refused = TradeGuards.refusal(
            environment: "production", side: .buy, amountIn: "11000000", inDecimals: 6,
            estimatedOut: "1", outDecimals: 18, transferFee: nil
        )
        XCTAssertNotNil(refused)
        XCTAssertNotNil(TradeGuards.refusal(environment: "production", units: "12x", decimals: 6), "garbage is refused")
    }

    func testTypedAmountIsDigitsAndOneDot() {
        XCTAssertEqual(TradeGuards.usd("2.50"), Decimal(string: "2.5"))
        XCTAssertNil(TradeGuards.usd("2.5abc"))
        XCTAssertNil(TradeGuards.usd("1.2.3"))
        XCTAssertNil(TradeGuards.usd("0"))
    }

    // MARK: - The signer

    func testWellKnownTestKeyOneAddress() throws {
        let signer = try TestOnlySigner(hexKey: "0x" + String(repeating: "0", count: 63) + "1")
        XCTAssertEqual(signer.address, "0x7E5F4552091A69125d5DfCb7b8C2659029395Bdf")
    }

    /// The SDK's shared trade vectors: test key 1 there (0x01 repeated) signs a UserOp hash, made with viem.
    func testSignsLikeTheSharedVector() async throws {
        let signer = try TestOnlySigner(hexKey: "0x" + String(repeating: "01", count: 32))
        XCTAssertEqual(signer.address, "0x1a642f0E3c3aF545E7AcBD38b07251B3990914F1")
        let hash = Data(Hex.decode("0x2ff57582a0fa7dcaf3cffd1d527fef9ebd89b9e388d65a9ed0650a255b61d1ae")!)
        let signature = try await signer.signPersonal(hash: hash)
        XCTAssertEqual(
            "0x" + Hex.encode([UInt8](signature)),
            "0xda207abbbf46ef8857cbb1a2a9c7b93dd78435c9de35c51b972ef72bf7c2330a4a5c1d0f74a5c1a0709b628899dfb97d8e045003b0d5d24a7d42fbfcb8128b571c"
        )
    }

    func testSignerRefusesAnythingButThirtyTwoBytes() async throws {
        let signer = try TestOnlySigner(hexKey: "0x" + String(repeating: "01", count: 32))
        do {
            _ = try await signer.signPersonal(hash: Data(repeating: 1, count: 31))
            XCTFail("a 31-byte hash was signed")
        } catch {}
        XCTAssertThrowsError(try TestOnlySigner(hexKey: "0x1234"))
    }

    // MARK: - Config and logs

    func testSeedLinkNeverCarriesOwnerKey() throws {
        let json = Data(#"{"ownerKey":"0x01","chainId":"1"}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let outcome = LiveConfig.shared.applySeedLink(try XCTUnwrap(URL(string: "wirexqa://seed?d=\(json)")))
        guard case .rejected(let reason) = outcome else { return XCTFail("a seed link with ownerKey was applied") }
        XCTAssertEqual(reason, "a seed link never carries ownerKey")
    }

    func testDiagnosticLogMasksThirtyTwoByteHex() {
        let key = "0x" + String(repeating: "ab", count: 32)
        let line = DiagLog.redact("value \(key)")
        XCTAssertFalse(line.contains("abab"))
        XCTAssertTrue(line.contains("<hex32>"))
    }

    // MARK: - Error lines and resume

    func testErrorLineOrderAndHints() {
        XCTAssertEqual(
            TradeErrorText.line(WirexTradeError(.signerMismatch, step: .setup)),
            "signer_mismatch · (the key does not own this account) · step setup"
        )
        XCTAssertEqual(
            TradeErrorText.line(WirexTradeError(
                .apiError, step: .submit, routeReason: "ErrorGeneral", detailKey: "amount", httpStatus: 400, entryPointCode: "AA22"
            )),
            "api_error · step submit · route ErrorGeneral / amount · HTTP 400 · AA22"
        )
        XCTAssertEqual(TradeErrorText.line(WirexTradeError(.quoteRequired)), "quote_required")
        XCTAssertEqual(
            TradeErrorText.line(WirexTradeError(.orderNotEnded)),
            "order_not_ended · (the order is still open: resume it from Open orders)"
        )
    }

    func testResumeTakesTheQuoteOnlyForItsOwnOrder() {
        let held = quote(side: .buy, amountIn: "1000000")
        XCTAssertEqual(TradeViewController.resumeQuote([held], for: held.orderId), held)
        XCTAssertNil(TradeViewController.resumeQuote([held], for: "another-order"))
        XCTAssertNil(TradeViewController.resumeQuote([], for: held.orderId))
    }

    func testResumeChecksTheHeldQuoteWithItsTransferFee() {
        // 9.99 USDC and a 0.02 transfer fee: over the cap, though the open order's own terms are not.
        let held = quote(side: .buy, amountIn: "9990000", transferFee: "20000")
        XCTAssertNotNil(TradeGuards.refusal(environment: "production", quote: held, chainId: "8453"))
        let under = quote(side: .buy, amountIn: "9000000", transferFee: "20000")
        XCTAssertNil(TradeGuards.refusal(environment: "production", quote: under, chainId: "8453"))
    }

    func testArcBuyCountsCirclesLargestFeeNotTheQuoteEstimate() {
        let arc = "5042002"
        // The SDK reads the fee again at funding, up to 5 USDC: a 5.00 USD buy can spend 10.00 USD.
        XCTAssertNil(TradeGuards.refusal(environment: "production", quote: quote(side: .buy, amountIn: "5000000", transferFee: "10000"), chainId: arc))
        XCTAssertNotNil(
            TradeGuards.refusal(environment: "production", quote: quote(side: .buy, amountIn: "5000001", transferFee: "10000"), chainId: arc)
        )
        XCTAssertNil(TradeGuards.buyRefusal(environment: "production", usd: 5, chainId: arc))
        XCTAssertNotNil(TradeGuards.buyRefusal(environment: "production", usd: Decimal(string: "5.01")!, chainId: arc))
        XCTAssertNil(TradeGuards.buyRefusal(environment: "production", usd: 10, chainId: "8453"))
        // A sale pays no funding fee.
        XCTAssertNil(TradeGuards.refusal(environment: "production", quote: quote(side: .sell, estimatedOut: "10000000"), chainId: arc))
    }

    func testResumeReservesTheFeeWhileAnArcFundingIsAhead() {
        let arc = "5042002"
        func refusal(_ amountIn: String, fundingAhead: Bool, chainId: String, environment: String = "production") -> String? {
            TradeGuards.refusal(
                environment: environment, side: .buy, amountIn: amountIn, inDecimals: 6, estimatedOut: "1", outDecimals: 18,
                transferFee: nil, chainId: chainId, fundingAhead: fundingAhead
            )
        }
        XCTAssertNil(refusal("5000000", fundingAhead: true, chainId: arc))
        XCTAssertNotNil(refusal("9990000", fundingAhead: true, chainId: arc))
        XCTAssertNil(refusal("9990000", fundingAhead: false, chainId: arc), "past its funding the fee was paid")
        XCTAssertNotNil(refusal("10010000", fundingAhead: false, chainId: arc))
        XCTAssertNil(refusal("9990000", fundingAhead: true, chainId: "8453"))
        XCTAssertNil(refusal("9990000", fundingAhead: true, chainId: "08453"), "the chain reads as a number, as the SDK reads it")
        XCTAssertNil(refusal("99990000", fundingAhead: true, chainId: arc, environment: "test"))
    }

    func testResumeDerivesTheFundingFromTheNextStepWithAndWithoutTheHeldQuote() {
        let arc = "5042002"
        let orderId = quote(side: .buy).orderId
        func resume(_ amountIn: String, _ next: WirexTradeStep?, held: WirexTradeQuote? = nil, chainId: String = arc) -> String? {
            TradeGuards.resumeRefusal(
                environment: "production", orderId: orderId, side: .buy, amountIn: amountIn, inDecimals: 6,
                estimatedOut: "1", outDecimals: 18, nextStep: next, heldQuote: held, chainId: chainId
            )
        }
        // Before the funding on Arc: Circle's largest fee is reserved, with the held quote or without it.
        for step: WirexTradeStep in [.store, .submit, .fundRequest, .fundExecute] {
            XCTAssertNil(resume("5000000", step), "\(step) with no quote")
            XCTAssertNotNil(resume("5000001", step), "\(step) with no quote")
            XCTAssertNil(resume("5000000", step, held: quote(side: .buy, amountIn: "5000000", transferFee: "20000")), "\(step) with the quote")
            XCTAssertNotNil(resume("5000001", step, held: quote(side: .buy, amountIn: "5000001", transferFee: "20000")), "\(step) with the quote")
        }
        // Past the funding the fee was paid: the order's own amount counts.
        XCTAssertNil(resume("9990000", .awaitOrder))
        XCTAssertNotNil(resume("10010000", .awaitOrder))
        // A quote of another order is not this order's: the order's own terms count.
        let other = quote(side: .buy, amountIn: "1000000", transferFee: "0", orderId: "another-order")
        XCTAssertNotNil(resume("9990000", .fundRequest, held: other))
        // On Base the funding has no fee.
        XCTAssertNil(resume("9990000", .fundRequest, chainId: "8453"))
        XCTAssertNotNil(resume("9990000", .fundRequest, held: quote(side: .buy, amountIn: "9990000", transferFee: "20000"), chainId: "8453"))
    }

    func testTheSurfaceKeyChangesWithTheCompanyTheHostAndTheBearer() {
        let base = TradeLogin.Snapshot(
            bearer: "", ownerKey: "", chainId: "8453", companyId: "company-a", baasApiUrl: "https://api.example.invalid"
        )
        let scope = "production|8453|0x0000000000000000000000000000000000000001|key"
        let key = TradeSession.key(scope: scope, base)
        XCTAssertEqual(TradeSession.key(scope: scope, base), key)
        let variants = [
            TradeLogin.Snapshot(bearer: "", ownerKey: "", chainId: "8453", companyId: "company-b", baasApiUrl: base.baasApiUrl),
            TradeLogin.Snapshot(bearer: "", ownerKey: "", chainId: "8453", companyId: base.companyId, baasApiUrl: "https://other.example.invalid"),
            TradeLogin.Snapshot(bearer: "fake-bearer", ownerKey: "", chainId: "8453", companyId: base.companyId, baasApiUrl: base.baasApiUrl),
        ]
        for variant in variants { XCTAssertNotEqual(TradeSession.key(scope: scope, variant), key) }
        XCTAssertFalse(TradeSession.key(scope: scope, variants[2]).contains("fake-bearer"))
    }

    func testTheSurfaceKeyTellsTwoBearersApartWithoutHoldingEither() {
        let first = TradeSession.fingerprint("fake-bearer-a")
        XCTAssertNotEqual(first, TradeSession.fingerprint("fake-bearer-b"))
        XCTAssertEqual(first, TradeSession.fingerprint("fake-bearer-a"))
        XCTAssertEqual(first.count, 16)
        XCTAssertFalse(first.contains("fake"))
        XCTAssertEqual(TradeSession.fingerprint(""), "")
    }

    func testTheLogShowsNoSecretOrPersonalData() {
        XCTAssertEqual(ConfigValueLog.shown("checkoutToken", "fake-short-token"), "<16 chars>")
        XCTAssertEqual(ConfigValueLog.shown("email", "user@example.com"), "<16 chars>")
        XCTAssertEqual(ConfigValueLog.shown("cardholderName", "Test Holder"), "<11 chars>")
        let url = ConfigValueLog.shown("threeDsUrl", "https://3ds.example.invalid/challenge/abc?session=fake-session#frag")
        XCTAssertTrue(url.hasPrefix("https://3ds.example.invalid"), url)
        XCTAssertFalse(url.contains("fake-session"), url)
        XCTAssertFalse(url.contains("challenge"), url)
    }

    // MARK: - A pasted bearer

    func testBearerClaimsGiveTheOwnerTheChainAndTheExpiry() throws {
        let claims = try XCTUnwrap(BearerClaims(bearer: Self.jwt([
            "user_address": "0x7E5F4552091A69125d5DfCb7b8C2659029395Bdf",
            "user_account_address": "0x0000000000000000000000000000000000000002",
            "chain_id": "8453", "company_id": "11111111-2222-3333-4444-555555555555", "exp": 2_000_000_000,
        ])))
        XCTAssertEqual(claims.owner, "0x7E5F4552091A69125d5DfCb7b8C2659029395Bdf")
        XCTAssertEqual(claims.account, "0x0000000000000000000000000000000000000002")
        XCTAssertEqual(claims.chainId, "8453")
        XCTAssertEqual(claims.expiresAt, Date(timeIntervalSince1970: 2_000_000_000))
        XCTAssertNil(BearerClaims(bearer: "not-a-jwt"))
        XCTAssertNil(BearerClaims(bearer: Self.jwt(["chain_id": "84 53"]))?.chainId)
    }

    func testABearerWithNoKeyReadsOnlyAsItsOwnerOnItsChain() async throws {
        let bearer = Self.jwt(["user_address": "0x7E5F4552091A69125d5DfCb7b8C2659029395Bdf", "chain_id": "8453"])
        let identity = try TradeIdentity.make(environment: "production") { ["bearer": bearer][$0] ?? "" }
        XCTAssertTrue(identity.isReadOnly)
        XCTAssertEqual(identity.signer.address, "0x7E5F4552091A69125d5DfCb7b8C2659029395Bdf")
        XCTAssertEqual(identity.chainId, "8453")
        do {
            _ = try await identity.signer.signPersonal(hash: Data(repeating: 1, count: 32))
            XCTFail("a read-only session signed")
        } catch {}
    }

    func testTheKeySignsAndTheTypedChainWins() throws {
        let values = [
            "ownerKey": "0x" + String(repeating: "0", count: 63) + "1", "chainId": "5042",
            "bearer": Self.jwt(["user_address": "0x0000000000000000000000000000000000000009", "chain_id": "8453"]),
        ]
        let identity = try TradeIdentity.make(environment: "production") { values[$0] ?? "" }
        XCTAssertFalse(identity.isReadOnly)
        XCTAssertEqual(identity.chainId, "5042")
        let summary = identity.summary().joined(separator: "\n")
        XCTAssertTrue(summary.contains("signer_mismatch"))
        XCTAssertTrue(summary.contains("the bearer is for chain 8453, not 5042"))
        XCTAssertThrowsError(try TradeIdentity.make(environment: "test") { _ in "" })
    }

    // MARK: - The holdings chart

    func testHoldingsChartSortsByValueAndEndsWithTheCash() {
        let bars = HoldingsChart.bars(
            // The SDK's valueCents is USD to the cent as decimal text.
            holdings: [("AAPL", "12.34"), ("ETH", nil), ("TSLA", "999.99")], cash: (units: "2500000", decimals: 6)
        )
        XCTAssertEqual(bars.map(\.name), ["TSLA", "AAPL", "ETH", "cash"])
        XCTAssertEqual(bars.map(\.cents), [99999, 1234, nil, 250])
        XCTAssertEqual(HoldingsChart.cents(usd: "182.72"), 18272)
        XCTAssertEqual(HoldingsChart.cents(usd: "1.5"), 150)
        XCTAssertNil(HoldingsChart.cents(usd: "1.234"))
        XCTAssertEqual(bars.last?.cents, 250)
        XCTAssertEqual(HoldingsChart.usd(1234), "12.34 USD")
        XCTAssertEqual(HoldingsChart.usd(nil), "— USD")
    }

    // MARK: - Helpers

    /// An unsigned JWT with the payload given. The example reads claims and never checks a signature.
    private static func jwt(_ payload: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data()
        let body = data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return "eyJhbGciOiJub25lIn0.\(body).c2ln"
    }

    /// A quote with fake terms: USDC at 6 decimals on the USD side, a token at 18 on the other.
    private func quote(
        side: WirexTradeSide, amountIn: String = "1", estimatedOut: String = "1", transferFee: String? = nil,
        orderId: String = "00000000-0000-0000-0000-000000000001"
    ) -> WirexTradeQuote {
        let usdc = "0x0000000000000000000000000000000000000001"
        let token = "0x0000000000000000000000000000000000000002"
        let buy = side == .buy
        return WirexTradeQuote(
            orderId: orderId, market: .stock, side: side, symbol: "TEST", token: token,
            wallet: usdc, executionMethod: "System", tokenIn: buy ? usdc : token, amountIn: amountIn,
            tokenInDecimals: buy ? 6 : 18, tokenOut: buy ? token : usdc, estimatedAmountOut: estimatedOut,
            minimumAmountOut: estimatedOut, tokenOutDecimals: buy ? 18 : 6, recipient: usdc, returnTo: usdc,
            validUntil: "2026-01-01T00:00:00Z", storeTo: usdc, storeData: "0x", feeAmount: "0",
            signBy: "2026-01-01T00:00:00Z", estimatedShares: nil, minimumShares: nil, transferFee: transferFee
        )
    }
}
