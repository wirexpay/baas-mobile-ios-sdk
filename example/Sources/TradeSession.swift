import CryptoKit
import Foundation
import WirexMobileSDK

/// One `WirexTrade` and one `WirexCrypto`, built again when the environment, the chain, the signer, the company, the
/// host or the bearer changes. Each keeps a token provider bound to the Config values it was built with.
final class TradeSession: @unchecked Sendable {
    static let shared = TradeSession()

    private let lock = NSLock()
    private var current: (key: String, trade: WirexTrade)?
    private var currentCrypto: (key: String, crypto: WirexCrypto)?

    /// What a surface is built from: the identity's scope, and the company, the host and the bearer its token provider
    /// keeps. The bearer counts as a short hash, so the key never holds it.
    static func key(scope: String, _ snapshot: TradeLogin.Snapshot) -> String {
        [scope, snapshot.companyId, snapshot.baasApiUrl, fingerprint(snapshot.bearer)].joined(separator: "|")
    }

    /// A short hash of the bearer: two bearers tell apart without the key holding either.
    static func fingerprint(_ text: String) -> String {
        guard !text.isEmpty else { return "" }
        return Hex.encode(Array(SHA256.hash(data: Data(text.utf8)).prefix(8)))
    }

    func trade() throws -> WirexTrade {
        let identity = try TradeIdentity.current()
        let snapshot = TradeLogin.Snapshot.current()
        let key = Self.key(scope: identity.scope, snapshot)
        return try lock.wirexWithLock {
            if let current, current.key == key { return current.trade }
            let trade = try WirexTrade.create(
                testMode: LiveConfig.shared.isTestMode, chainId: identity.chainId, tokenProvider: BoundTokenProvider(snapshot),
                signer: identity.signer, logging: WirexLogging(level: .debug, sink: ConsoleLogSink())
            )
            current = (key, trade)
            diag.sdk("trade: built for \(identity.environment) on chain \(identity.chainId)\(identity.isReadOnly ? ", read-only" : "")")
            return trade
        }
    }

    /// The Crypto screen's `WirexCrypto`, on the same signer and login as the trade.
    func crypto() throws -> WirexCrypto {
        let identity = try TradeIdentity.current()
        let snapshot = TradeLogin.Snapshot.current()
        let key = Self.key(scope: identity.scope, snapshot)
        return try lock.wirexWithLock {
            if let currentCrypto, currentCrypto.key == key { return currentCrypto.crypto }
            let crypto = try WirexCrypto.create(
                testMode: LiveConfig.shared.isTestMode, chainId: identity.chainId, tokenProvider: BoundTokenProvider(snapshot),
                signer: identity.signer, logging: WirexLogging(level: .debug, sink: ConsoleLogSink())
            )
            currentCrypto = (key, crypto)
            diag.sdk("crypto: built for \(identity.environment) on chain \(identity.chainId)\(identity.isReadOnly ? ", read-only" : "")")
            return crypto
        }
    }
}

/// One line per failure, the same on every platform's example: the reason first, then what helps.
enum TradeErrorText {
    static let hints: [WirexTradeError.Reason: String] = [
        .signerMismatch: "the key does not own this account",
        .investmentWalletRequired: "set up the account first",
        .quoteExpired: "get a new quote",
        .insufficientFunds: "the main account cannot cover the buy",
        .orderNotEnded: "the order is still open: resume it from Open orders",
    ]

    /// The Crypto screen's hints, the same text in every app.
    static let cryptoHints: [WirexCryptoError.Reason: String] = [
        .invalidAddress: "the recipient is not an address of that network",
        .recipientIsAccount: "the recipient is the main account itself",
        .insufficientFunds: "the main account cannot cover the send",
        .quoteExpired: "get a new quote",
        .quoteMismatch: "the quote is not this send's",
        .overLimit: "try a smaller amount",
        .amountTooSmall: "try a larger amount",
        .bridgeUnavailable: "the bridge is unavailable: try again later",
        .rhinoKeyMissing: "the company has no rhino.fi key",
        .depositUnavailable: "no deposit network is left: ask again later",
        .signerMismatch: "the key does not own this account",
        .tokenUnavailable: "sign in again",
    ]

    /// `reason · (hint) · step <step> · route <routeReason> / <detailKey> · HTTP <status> · <entryPointCode>`,
    /// each absent part left out. Anything that is neither error shows its own description.
    static func line(_ error: Error) -> String {
        if let error = error as? WirexTradeError {
            return line(
                error.name, hints[error.reason], error.step?.rawValue, error.routeReason, error.detailKey,
                error.httpStatus, error.entryPointCode
            )
        }
        if let error = error as? WirexCryptoError {
            return line(
                error.name, cryptoHints[error.reason], error.step?.rawValue, error.routeReason, error.detailKey,
                error.httpStatus, error.entryPointCode
            )
        }
        return "\(error)"
    }

    private static func line(
        _ name: String, _ hint: String?, _ step: String?, _ routeReason: String?, _ detailKey: String?,
        _ httpStatus: Int?, _ entryPointCode: String?
    ) -> String {
        var parts = [name]
        if let hint { parts.append("(\(hint))") }
        if let step { parts.append("step \(step)") }
        switch (routeReason, detailKey) {
        case let (reason?, key?): parts.append("route \(reason) / \(key)")
        case let (reason?, nil): parts.append("route \(reason)")
        case let (nil, key?): parts.append("route / \(key)")
        case (nil, nil): break
        }
        if let httpStatus { parts.append("HTTP \(httpStatus)") }
        if let entryPointCode { parts.append(entryPointCode) }
        return parts.joined(separator: " · ")
    }
}
