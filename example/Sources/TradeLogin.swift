import Foundation
import WirexMobileSDK

/// One `WirexTrade`'s or `WirexCrypto`'s bearer source: the login for the Config values it was built with. A call that
/// still runs after a Config change keeps them, so it never sends the new config's bearer to the old one's host.
final class BoundTokenProvider: WirexTradeTokenProvider {
    let snapshot: TradeLogin.Snapshot

    init(_ snapshot: TradeLogin.Snapshot) { self.snapshot = snapshot }

    func accessToken() async throws -> String { try await TradeLogin.shared.accessToken(for: snapshot) }
}

/// The Trade and Crypto screens' bearer: a pasted `bearer` wins, else a wallet-signature login with `ownerKey`, held
/// in memory per login scope until 30 s before `expires_at`, as the route allows 10 logins per 15 minutes per IP.
actor TradeLogin {
    static let shared = TradeLogin()

    /// The Config screen's values a bearer comes from, taken at one moment.
    struct Snapshot: Sendable, Equatable {
        let bearer: String
        let ownerKey: String
        let chainId: String
        let companyId: String
        let baasApiUrl: String

        static func current(_ config: LiveConfig = .shared) -> Snapshot {
            Snapshot(
                bearer: config.credential("bearer"), ownerKey: config.credential("ownerKey"),
                chainId: config.credential("chainId"), companyId: config.credential("companyId"),
                baasApiUrl: config.credential("baasApiUrl")
            )
        }
    }

    enum Failure: Error, CustomStringConvertible {
        case missing(String)
        case refused(status: Int, reason: String)
        case malformed

        var description: String {
            switch self {
            case .missing(let what): return "login needs \(what) on the Config screen"
            case .refused(let status, let reason): return "login refused: HTTP \(status) \(reason)"
            case .malformed: return "login answered without access_token and expires_at"
            }
        }
    }

    private struct Session {
        let scope: String
        let bearer: String
        let expiresAt: Date
    }

    /// The tokens held now, by login scope: a surface of one config never evicts the token of another that still runs.
    private var sessions: [String: Session] = [:]
    /// The logins running now, by scope. A caller for another scope never ends or replaces one that runs.
    private var inFlight: [String: Task<Session, Error>] = [:]

    /// The bearer the Config screen gives now, for a call outside the SDK surfaces.
    func accessToken() async throws -> String { try await accessToken(for: .current()) }

    /// The bearer of one snapshot of the Config screen.
    func accessToken(for snapshot: Snapshot) async throws -> String {
        if !snapshot.bearer.isEmpty { return snapshot.bearer }

        let request = try LoginRequest(snapshot: snapshot)
        if let session = sessions[request.scope], session.expiresAt.timeIntervalSinceNow > 30 {
            return session.bearer
        }
        // One login at a time per scope: parallel reads share it instead of each spending an attempt. The actor is
        // reentrant at the await, so each scope keeps its own task, and only that task's caller removes it.
        if let running = inFlight[request.scope] { return try await running.value.bearer }
        let task = Task { try await Self.login(request) }
        inFlight[request.scope] = task
        defer { if inFlight[request.scope] == task { inFlight[request.scope] = nil } }
        let fresh = try await task.value
        sessions[request.scope] = fresh
        return fresh.bearer
    }

    /// Drops the held tokens, so the next call logs in again.
    func forget() { sessions.removeAll() }

    private struct LoginRequest {
        let host: String
        let chainId: String
        let companyId: String
        let signer: TestOnlySigner

        /// A token is for one key, company, chain and host; a change to any of them logs in again.
        var scope: String { [signer.address, companyId, chainId, host].joined(separator: "|") }

        init(snapshot: Snapshot) throws {
            // The host comes from Config only: the example names no host of its own.
            host = snapshot.baasApiUrl
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
            chainId = snapshot.chainId
            companyId = snapshot.companyId
            let key = snapshot.ownerKey
            // SECURITY: https only, as the signed login goes to whatever host is typed.
            guard host.hasPrefix("https://") else { throw Failure.missing("an https BaaS API URL on the Config screen") }
            guard !chainId.isEmpty else { throw Failure.missing("the chain id") }
            guard !companyId.isEmpty else { throw Failure.missing("the company id") }
            guard !key.isEmpty else { throw Failure.missing("ownerKey, or a pasted bearer") }
            signer = try TestOnlySigner(hexKey: key)
        }
    }

    private static func login(_ request: LoginRequest) async throws -> Session {
        guard let url = URL(string: "\(request.host)/api/v1/user/authorize") else { throw Failure.missing("a valid BaaS API URL") }
        let nonce = Int(Date().timeIntervalSince1970)
        let message = "I, owner of account \(request.signer.address) confirm that I request access token for company \(request.companyId) on chain \(request.chainId) at \(nonce)"
        let signature = try request.signer.signMessage(message)

        var http = URLRequest(url: url)
        http.httpMethod = "POST"
        http.setValue("application/json", forHTTPHeaderField: "Content-Type")
        http.setValue(request.companyId, forHTTPHeaderField: "X-Company-Id")
        http.setValue(request.chainId, forHTTPHeaderField: "X-Chain-Id")
        http.httpBody = try JSONSerialization.data(withJSONObject: [
            "owner_address": request.signer.address,
            "message_signature": "0x" + Hex.encode(signature),
            "nonce": nonce,
        ])
        diag.sdk("trade: login started")
        let (data, response) = try await URLSession.shared.data(for: http)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard status == 200 else {
            // The route's reason name only: never the body, which can quote what was sent.
            let reason = (body?["error_reason"] as? String) ?? ""
            diag.err("trade: login failed HTTP \(status) \(reason)")
            throw Failure.refused(status: status, reason: reason)
        }
        guard let bearer = body?["access_token"] as? String, !bearer.isEmpty,
              let expiresAt = (body?["expires_at"] as? NSNumber)?.doubleValue
        else { throw Failure.malformed }
        diag.sdk("trade: login done")
        return Session(scope: request.scope, bearer: bearer, expiresAt: Date(timeIntervalSince1970: expiresAt))
    }
}
