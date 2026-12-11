import Foundation
import WirexMobileSDK

/// What a pasted bearer says about its user: the owner, the main account, the chain, the company and the
/// expiry. The example reads the token's payload for convenience only. The server checks the token, and the
/// example never shows or logs the token itself.
struct BearerClaims: Equatable {
    let owner: String?
    let account: String?
    let chainId: String?
    let companyId: String?
    let expiresAt: Date?

    /// The middle part of a JWT, base64url JSON. Nil when the text is not a JWT with a JSON payload.
    init?(bearer: String) {
        let parts = bearer.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var base64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64.append("=") }
        guard let data = Data(base64Encoded: base64),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return nil }
        func text(_ key: String) -> String? {
            if let value = json[key] as? String, !value.isEmpty { return value }
            if let value = json[key] as? NSNumber { return value.stringValue }
            return nil
        }
        owner = text("user_address").flatMap(Self.address)
        account = text("user_account_address").flatMap(Self.address)
        chainId = text("chain_id").flatMap { $0.allSatisfy { ("0"..."9").contains($0) } ? $0 : nil }
        companyId = text("company_id")
        expiresAt = (json["exp"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
    }

    /// `0x` and 40 hex digits, or nil.
    private static func address(_ text: String) -> String? {
        text.count == 42 && text.hasPrefix("0x") && text.dropFirst(2).allSatisfy(\.isHexDigit) ? text : nil
    }
}

/// The signer of a session with a bearer and no key. It has the bearer owner's address, so the SDK's reads
/// find that user's accounts. It refuses to sign: the set-up, a trade and a send need `ownerKey`.
final class ReadOnlySigner: WirexTradeSigner {
    struct NoKey: Error, CustomStringConvertible {
        var description: String { TradeIdentity.readOnlyLine }
    }

    let address: String

    init(address: String) { self.address = address }

    func signPersonal(hash: Data) async throws -> Data { throw NoKey() }
}

/// Who the Trade and Crypto screens act as, from the Config screen. `ownerKey` signs. With no key, a pasted
/// bearer reads as its owner. The chain is the Config screen's, else the bearer's.
struct TradeIdentity {
    enum Failure: Error, CustomStringConvertible {
        case noCredential
        case noChain
        case badKey

        var description: String {
            switch self {
            case .noCredential: return "set ownerKey or a bearer on the Config screen"
            case .noChain: return "set the chain id on the Config screen, or paste a bearer that names one"
            case .badKey: return "ownerKey is not a 32-byte hex private key"
            }
        }
    }

    static let zeroAddress = "0x0000000000000000000000000000000000000000"
    static let readOnlyLine = "read-only: the set-up, a trade and a send need ownerKey on the Config screen"

    let environment: String
    let signer: WirexTradeSigner
    let chainId: String
    let claims: BearerClaims?
    let bearerPasted: Bool

    /// No key is set: the reads run, and the example refuses anything that signs before the SDK is asked.
    var isReadOnly: Bool { signer is ReadOnlySigner }

    /// A surface is built again when the environment, the chain or the signer changes.
    var scope: String {
        [environment, chainId, signer.address, isReadOnly ? "read-only" : "key"].joined(separator: "|")
    }

    static func current(_ config: LiveConfig = .shared) throws -> TradeIdentity {
        try make(environment: config.environment, credential: config.credential)
    }

    static func make(environment: String, credential: (String) -> String) throws -> TradeIdentity {
        let key = credential("ownerKey")
        let bearer = credential("bearer")
        let claims = bearer.isEmpty ? nil : BearerClaims(bearer: bearer)
        let signer: WirexTradeSigner
        if !key.isEmpty {
            guard let keySigner = try? TestOnlySigner(hexKey: key) else { throw Failure.badKey }
            signer = keySigner
        } else if !bearer.isEmpty {
            signer = ReadOnlySigner(address: claims?.owner ?? zeroAddress)
        } else {
            throw Failure.noCredential
        }
        let typed = credential("chainId")
        guard let chainId = typed.isEmpty ? claims?.chainId : typed else { throw Failure.noChain }
        return TradeIdentity(
            environment: environment, signer: signer, chainId: chainId, claims: claims, bearerPasted: !bearer.isEmpty
        )
    }

    /// The signer and bearer lines of the screens' Signer panel. An address shows; a key or a token never does.
    func summary(now: Date = Date()) -> [String] {
        var lines = ["environment \(environment) · chain \(chainId)"]
        lines.append(isReadOnly ? "read-only as \(signer.address)" : "signs as \(signer.address)")
        guard bearerPasted else {
            lines.append("bearer from the login with ownerKey")
            return lines
        }
        guard let claims else {
            lines.append("bearer pasted; it is not a JWT, so the example reads nothing from it")
            return lines
        }
        var bearer = ["bearer pasted"]
        if let expiresAt = claims.expiresAt {
            let minutes = Int(expiresAt.timeIntervalSince(now) / 60)
            bearer.append(minutes > 0 ? "expires in \(minutes / 60) h \(minutes % 60) min" : "EXPIRED: paste a new one")
        }
        lines.append(bearer.joined(separator: " · "))
        if let owner = claims.owner, owner.lowercased() != signer.address.lowercased() {
            lines.append("the key is not this bearer's owner (\(owner)): a trade fails with signer_mismatch")
        }
        if let chain = claims.chainId, chain != chainId {
            lines.append("the bearer is for chain \(chain), not \(chainId)")
        }
        return lines
    }
}
