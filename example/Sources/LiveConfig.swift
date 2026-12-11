import CryptoKit
import Foundation
import UIKit
import WirexMobileSDK

/// Everything the example needs at runtime that a rebuild would otherwise be required to change.
///
/// Filled on the Config screen and from a seed link. **Merge, not replace**: a key absent from a
/// pasted document keeps its previous value, so when one credential
/// expires you paste a document containing only that one. That is the whole reason this exists —
/// `action_token` lives 300 seconds, and rebuilding for each is not a workflow.
///
/// SECURITY: in memory only. Nothing here reaches `UserDefaults`, a file, or the keychain — the SDK
/// makes that promise about card values and an example that persisted a bearer would be teaching the
/// opposite. Values die with the process.
/// Why a type rather than `Result<String, String>`: the failure type of `Result` must conform to
/// `Error`, and making `String` conform is a module-wide side effect for one example's convenience.
enum ConfigOutcome {
    case merged(String)
    case rejected(String)
}

final class LiveConfig {
    static let shared = LiveConfig()

    private let lock = NSLock()
    private var credentials: [String: String] = [:]
    /// The example keeps one map per mode and hands over the one that matches.
    private var appearanceTokens: [String: Any] = [:]
    /// The map handed over when dark is showing. Complete on its own — nothing is layered.



    private init() {
        // Credentials and identity are entered in the app (the Config screen), never passed on the
        // command line — a bearer in a process's argument vector is visible in `ps` and in crash logs.
        // The map starts empty.
        credentials = [:]
    }

    // MARK: - Credentials

    func credential(_ key: String) -> String {
        lock.wirexWithLock { credentials[key] ?? "" }
    }

    /// Merges a pasted document. Returns a human-readable summary, or an error to show.
    func applyCredentials(json: String) -> ConfigOutcome {
        guard let parsed = Self.parse(json) else { return .rejected("not valid JSON") }

        let known = [
            "environment", "bearer", "email", "wallet", "cardId", "chainId", "actionToken", "cardholderName", "baasApiUrl",
            // The Trade screen: the company the login names, and the test user's key, memory only.
            "companyId", "ownerKey",
            // Screen-capture protection. Only "true" disables it; unset / anything else keeps it ON — the
            // secure default. Set it from the Config screen or a seed link to capture the surfaces in a test.
            "disableScreenProtection",
            // Per-surface inputs a seed link may carry, so a test device needs no typing at all: the 3DS
            // screen's orchestrator URL and the Wallet screen's checkout token / estimation id / provider.
            "threeDsUrl", "checkoutToken", "estimationId", "walletProvider",
        ]
        var applied: [String] = []
        var cleared: [String] = []
        var unknown: [String] = []

        lock.wirexWithLock {
            for (key, value) in parsed {
                guard known.contains(key) else { unknown.append(key); continue }
                guard let text = value as? String else { continue }
                // An EMPTY string clears the key. Merge semantics are "a key you did not mention keeps
                // its value" — an empty string mentions it, so treating that as "not mentioned" left a
                // credential settable but never clearable. That matters most for `actionToken`: while
                // it holds a value the example short-circuits minting, so a stale one freezes every
                // reveal and the only escape was restarting the app.
                if text.isEmpty {
                    credentials.removeValue(forKey: key)
                    cleared.append(key)
                    continue
                }
                credentials[key] = text
                applied.append(key)
            }
        }

        if applied.isEmpty && cleared.isEmpty && unknown.isEmpty {
            return .rejected("no recognised keys")
        }
        var summary = "merged: \(applied.sorted().joined(separator: ", "))"
        if !cleared.isEmpty { summary += " · CLEARED: \(cleared.sorted().joined(separator: ", "))" }
        // Named rather than ignored: a typo in a key would otherwise look like a successful paste.
        if !unknown.isEmpty { summary += " · IGNORED unknown: \(unknown.sorted().joined(separator: ", "))" }
        return .merged(summary)
    }

    /// Posted whenever a credential / identity value changes, so a screen can rebuild. Separate from
    /// `appearanceDidChange`: a credential change may have to rebuild a session or a form, an
    /// appearance change must never do either.
    static let credentialsDidChange = Notification.Name("wirex.example.credentialsDidChange")

    private func announceCredentialsChange() {
        DispatchQueue.main.async { NotificationCenter.default.post(name: Self.credentialsDidChange, object: nil) }
    }

    /// Writes a single key — the per-field Config screen's edit. An EMPTY value CLEARS the key, matching
    /// `applyCredentials`. `notify` is false while a field is mid-edit (every keystroke) and true when
    /// it ends, so a screen rebuilds once on blur rather than on every character.
    ///
    /// The value is stored without the spaces and line breaks around it: a pasted token often brings a
    /// trailing newline, and the SDK then refuses the token ("Failed to parse token").
    func setCredential(_ key: String, _ value: String, notify: Bool = true) {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let changed: Bool = lock.wirexWithLock {
            let before = credentials[key] ?? ""
            if value.isEmpty { credentials.removeValue(forKey: key) } else { credentials[key] = value }
            return before != value
        }
        // Key and length only — never the value.
        if changed { diag.config(value.isEmpty ? "cleared \(key)" : "set \(key) = \(ConfigValueLog.shown(key, value))") }
        if notify { announceCredentialsChange() }
    }

    /// The SDK environment NAME the Config screen selected, defaulting to `test`. A name, never a URL —
    /// the SDK resolves it to the hosts it ships with.
    var environment: String {
        let value = credential("environment")
        return value.isEmpty ? "test" : value
    }

    /// `test` everywhere but the production name — mirrors `exampleConfig.ts`.
    var isTestMode: Bool { environment != "production" }

    /// Whether to pass `dangerouslyDisableScreenProtection: true` to the SDK. Default false (protection
    /// ON); `disableScreenProtection=true` lets a test capture the surfaces (the Simulator renders the secure
    /// layer blank). Never ship it on.
    var isScreenProtectionDisabled: Bool { credential("disableScreenProtection") == "true" }

    // MARK: - Seed link

    /// Applies a `wirexqa://seed?d=<base64url(JSON)>` link — the deep link the example registers — from
    /// the launch URL or from text pasted into the Config screen. Returns how many values were set, or nil
    /// when it is not a seed link (other scheme or host, no `d`, undecodable). Any key is applied, the
    /// bearer and action token included, except a launch-environment key; a link with `ownerKey` is
    /// refused whole. The RN example names identity `userWallet` / `userEmail`,
    /// which map to this example's `wallet` / `email`. A real integration mints these from its own auth
    /// and the user's wallet; this only saves typing on a test device.
    /// How a seed link was handled: the keys it set, or why it was refused.
    enum SeedOutcome {
        case applied([String])
        case rejected(String)

        var appliedCount: Int? {
            if case .applied(let keys) = self { return keys.count }
            return nil
        }
    }

    /// `source` names the delivery path (`url`, `launch url`, `paste`) for the diagnostic log.
    @discardableResult
    func applySeedLink(_ url: URL, source: String = "url") -> SeedOutcome {
        let text = url.absoluteString
        diag.link("received \(url.scheme ?? "?")://\(url.host ?? "") (\(text.count) chars) source=\(source)")
        let outcome = seed(url)
        switch outcome {
        case .applied(let keys): diag.link("applied \(keys.count) values: \(keys.joined(separator: ","))")
        case .rejected(let reason): diag.link("rejected: \(reason)")
        }
        return outcome
    }

    @discardableResult
    func applySeedLink(_ text: String, source: String = "paste") -> SeedOutcome {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else {
            diag.link("received text (\(trimmed.count) chars) source=\(source)")
            diag.link("rejected: not a URL")
            return .rejected("not a URL")
        }
        return applySeedLink(url, source: source)
    }

    private func seed(_ url: URL) -> SeedOutcome {
        guard url.scheme == "wirexqa" else {
            return .rejected("scheme '\(url.scheme ?? "")' is not accepted by this example (accepts: wirexqa)")
        }
        guard url.host == "seed" else { return .rejected("host is '\(url.host ?? "")', expected seed") }
        guard let d = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "d" })?.value, !d.isEmpty
        else { return .rejected("no d= parameter") }
        guard let data = Self.base64urlDecode(d) else { return .rejected("base64 decode failed") }
        let obj: [String: Any]
        do {
            guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return .rejected("JSON parse failed: not an object")
            }
            obj = parsed
        } catch {
            // SECURITY: never the parser's message — it can quote the payload, bearer included.
            return .rejected("JSON parse failed: the link looks cut short (\(url.absoluteString.count) chars, \(data.count) decoded) — copy the whole link again")
        }
        // SECURITY: a link travels in chats and QR codes, and a key never expires the way a bearer does.
        guard obj["ownerKey"] == nil else { return .rejected("a seed link never carries ownerKey") }
        let aliases = ["userWallet": "wallet", "userEmail": "email"]
        var applied: [String] = []
        for (rawKey, value) in obj.sorted(by: { $0.key < $1.key }) {
            let string = (value as? String) ?? "\(value)"
            guard !string.isEmpty else { continue }
            let key = aliases[rawKey] ?? rawKey
            setCredential(key, string, notify: false)
            applied.append(key)
        }
        announceCredentialsChange()
        return .applied(applied)
    }

    private static func base64urlDecode(_ input: String) -> Data? {
        var s = input.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        return Data(base64Encoded: s)
    }

    /// Clears every credential / identity value back to empty (environment falls back to `test`).
    func resetCredentials() {
        lock.wirexWithLock { credentials = [:] }
        diag.config("reset all")
        announceCredentialsChange()
    }

    /// Per-key presence, and for JWTs whether they are still valid. The expiry check is the point:
    /// an expired `action_token` and a missing one fail identically at the API, and knowing which is
    /// the difference between pasting a new token and hunting a bug.
    func credentialsStatus() -> String {
        ["bearer", "actionToken", "cardId", "cardholderName", "email", "wallet", "companyId", "ownerKey"].map { key in
            let value = credential(key)
            guard !value.isEmpty else { return "\(key): —" }
            // SECURITY: a key shows as the address it signs for, never its length or a digest.
            if key == "ownerKey" {
                let signer = try? TestOnlySigner(hexKey: value)
                return "ownerKey: " + (signer.map { "set · signs as \($0.address)" } ?? "set · not a valid key")
            }
            // Length and a short digest, so a value mangled in transit is VISIBLE rather than
            // inferred. iOS text substitution can rewrite a `-` inside a JWT into an en dash; the
            // result still parses as JSON and still looks like a token, and the only symptom is a
            // 400 from the backend. Comparing this line against the source settles it in seconds.
            let mark = "len=\(value.count) sha=\(Self.shortDigest(value))"
            guard let expiry = Self.jwtExpiry(value) else { return "\(key): set · \(mark)" }
            let remaining = Int(expiry.timeIntervalSinceNow)
            let life = remaining > 0 ? "valid \(remaining)s" : "EXPIRED \(-remaining)s ago"
            return "\(key): \(life) · \(mark)"
        }.joined(separator: "\n")
    }

    /// First 4 hex of SHA-256. One-way and truncated, so it identifies a value without disclosing
    /// it — enough to tell "the same token" from "almost the same token".
    private static func shortDigest(_ value: String) -> String {
        let digest = SHA256.hash(data: Data(value.utf8))
        return digest.compactMap { String(format: "%02x", $0) }.joined().prefix(4).description
    }

    // MARK: - Appearance

    /// Merges appearance tokens, named exactly as `contract/appearance.tokens.json` names them, so a
    /// partner can paste the token map it already has.
    /// Posted whenever the appearance tokens change, so every screen restyles at once.
    ///
    /// Without this each screen read the tokens only when it happened to rebuild — the collect form
    /// picked up a new theme on the next profile switch, which looked like the tokens had not applied.
    static let appearanceDidChange = Notification.Name("wirex.example.appearanceDidChange")

    private func announceAppearanceChange() {
        NotificationCenter.default.post(name: Self.appearanceDidChange, object: nil)
    }

    /// The HOST's light / dark / system policy — the example's own, not the SDK's.
    ///
    /// This is the whole shape of the change: the SDK takes one appearance and draws it. Deciding
    /// which one, and noticing when the device flips, belongs to the application that owns the design
    /// system. `system` here resolves against the trait collection at the moment of asking.


    /// Replaces both maps outright. What a preset does, as opposed to the merge a pasted document
    /// does.
    func setAppearance(_ tokens: [String: Any]) {
        lock.wirexWithLock { appearanceTokens = tokens }
        announceAppearanceChange()
    }

    func applyAppearance(json: String) -> ConfigOutcome {
        guard let parsed = Self.parse(json) else { return .rejected("not valid JSON") }
        lock.wirexWithLock {
            for (key, value) in parsed { appearanceTokens[key] = value }
        }
        announceAppearanceChange()
        return .merged("merged: \(parsed.keys.sorted().joined(separator: ", "))")
    }


    func resetAppearance() {
        defer { announceAppearanceChange() }
        lock.wirexWithLock { appearanceTokens.removeAll() }
    }

    /// The map for the mode being shown. `system` is the EXAMPLE's own policy, resolved here — the
    /// SDK is handed one map and told which mode it is.
    ///
    /// The token reading is the SDK's, not the example's. `WirexAppearanceTokens` is that mapping,
    /// in core, where the vocabulary is generated from `contract/` — an example that reimplements what it
    /// is demonstrating teaches the wrong thing.
    /// The HOST picks; the SDK draws what it is given.
    ///
    /// ONE document, handed over as-is. Which document that is, is the host's decision — this example
    /// swaps it when the theme changes, in `AppearanceViewController`, because that is where an
    /// application's design system would do it. The SDK resolves no theme.
    func appearance(osIsDark: Bool) -> WirexAppearance {
        let tokens = lock.wirexWithLock { appearanceTokens }
        // The DEVICE decides, and only it. `mode` tells the SDK which set of built-in defaults an
        // absent token falls through to — it is not a theme the SDK resolves.
        return WirexAppearanceTokens.appearance(
            tokens: tokens,
            mode: osIsDark ? .dark : .light
        )
    }

    /// Whether the SELECTION resolves to dark right now, for a host deciding which document to send.
    /// Whether the DEVICE is dark. Nothing else decides.
    ///
    /// The example used to carry its own `light | dark | system` selection, and the Appearance screen
    /// had three buttons for it. That put a theme vocabulary on screen the SDK does not have: it
    /// resolves no theme and holds no palette — it draws the one complete document it is handed. A
    /// control the SDK cannot honour teaches a partner the wrong contract, so the OS decides and the
    /// example swaps the document.
    func isDarkMode(osIsDark: Bool) -> Bool { osIsDark }

    // MARK: - Helpers

    private static func parse(_ json: String) -> [String: Any]? {
        let trimmed = json.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    /// `exp` from an unverified JWT payload. Signature is NOT checked and must not be: this is a
    /// convenience for the operator, and the server is the only thing entitled to trust a token.
    private static func jwtExpiry(_ token: String) -> Date? {
        let segments = token.split(separator: ".")
        guard segments.count == 3 else { return nil }

        var payload = String(segments[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)

        guard let data = Data(base64Encoded: payload),
              let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let exp = claims["exp"] as? Double else { return nil }
        return Date(timeIntervalSince1970: exp)
    }
}

/// What a Config value looks like in the log. A key shows its form only, a bearer its claims, any other value
/// itself with addresses and long tokens cut; spaces around a value are flagged, since they break a paste.
enum ConfigValueLog {
    static func shown(_ key: String, _ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let spaces = trimmed == value ? "" : " (spaces around the value)"
        let lower = key.lowercased()
        if lower.contains("ownerkey") || lower.contains("privatekey") {
            let hex = trimmed.range(of: "^(0x)?[0-9a-fA-F]{64}$", options: .regularExpression) != nil
            return "<\(value.count) chars, \(hex ? "64 hex" : "NOT 64 hex")\(trimmed.hasPrefix("0x") ? ", 0x" : "")>\(spaces)"
        }
        if lower.contains("bearer") || lower.contains("actiontoken") {
            let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
            if parts.count == 3 {
                var payload = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
                while payload.count % 4 != 0 { payload += "=" }
                if let data = Data(base64Encoded: payload),
                   let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    let exp = (claims["exp"] as? NSNumber).map { ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: $0.doubleValue)) } ?? "?"
                    return "<jwt \(value.count) chars iss=\(claims["iss"] ?? "?") company=\(claims["company_id"] ?? "-") "
                        + "chain=\(claims["chain_id"] ?? "-") exp=\(exp)>\(spaces)"
                }
            }
            return "<\(value.count) chars, not a JWT>\(spaces)"
        }
        // A checkout token is a secret whatever its shape: its length only.
        if lower.contains("checkouttoken") { return "<\(value.count) chars>\(spaces)" }
        // The 3DS URL carries the backend's session in its query: its origin only, as the 3DS screen logs it.
        if lower.contains("threedsurl") {
            let url = URLComponents(string: trimmed)
            let origin = url.flatMap { parts in parts.scheme.flatMap { scheme in parts.host.map { "\(scheme)://\($0)" } } }
            return "\(origin ?? "<not a url>") (\(value.count) chars)\(spaces)"
        }
        // Personal data: its length only.
        if lower.contains("email") || lower.contains("cardholder") { return "<\(value.count) chars>\(spaces)" }
        var shown = trimmed
        for (pattern, keep) in [("0x[0-9a-fA-F]{40}", true), ("[A-Za-z0-9+/_=-]{48,}", false)] {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let source = shown as NSString
            var out = ""
            var at = 0
            for match in regex.matches(in: shown, range: NSRange(location: 0, length: source.length)) {
                out += source.substring(with: NSRange(location: at, length: match.range.location - at))
                let piece = source.substring(with: match.range)
                out += keep ? "\(piece.prefix(6))…\(piece.suffix(4))" : "<token \(piece.count) chars>"
                at = match.range.location + match.range.length
            }
            shown = out + source.substring(from: at)
        }
        return "\"\(shown)\"\(spaces)"
    }
}
