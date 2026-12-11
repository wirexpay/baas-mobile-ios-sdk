# Changelog

## 0.4.7

The first public release of the 0.4 line: Trade and Crypto, and the wallet top-up takes the user's chain.

- Install: CocoaPods trunk is read-only since 2 December 2026, so `WirexMobileSDK` is published to the Wirex specs repository. Add `source 'https://github.com/wirexpay/cocoapods-specs.git'` above `source 'https://cdn.cocoapods.org/'` in the Podfile. Swift Package Manager does not change.
- Trade: `WirexTrade` buys and sells US stocks and coins from a main account on Base or Arc, through an investment account on Base. `WirexTrade.create(testMode:chainId:tokenProvider:signer:)` takes the partner's chain, a bearer source (`WirexTradeTokenProvider`) and the host's signer (`WirexTradeSigner`). It has seven members: `account`, `setUpAccount`, `catalog`, `quote`, `execute`, `openOrders` and `resume`.
- Trade: the host app signs. The SDK hands it a 32-byte hash and takes back 65 bytes; no key enters the SDK. Each step reports through `onStep`, and each failure is a `WirexTradeError` with one reason name.
- Trade: nothing is kept between calls. `openOrders` and `resume` read where an order stands, so a trade carries on after the app restarts.
- Example: a **Trade** screen runs a trade end to end. It signs with a test user's key from the Config screen, held in memory only, and logs in with it. It refuses a production trade worth more than 10 USD.
- Crypto: `WirexCrypto` sends from a main account on Base or Arc, on its own chain or to another network over CCTP, rhino.fi or Across. It also makes deposit addresses and reads them back. `WirexCrypto.create(testMode:chainId:tokenProvider:signer:)` takes the same token provider and signer as `Trade`. It has seven members: `balances`, `quoteSend`, `send`, `resumeSend`, `sendStatus`, `pendingSends` and `depositAddress`.
- Crypto: nothing is kept between calls. The host keeps each `WirexSendQuote` and `WirexSendResult`; `pendingSends` and `resumeSend` carry a send on, and `sendStatus` reads its delivery. Each failure is a `WirexCryptoError` with one reason name.
- Example: a **Crypto** screen sends to any network and gets deposit addresses, with the Trade screen's key and login. It holds quotes in memory only, and refuses a production send worth more than 10 USD, the fee included.
- Example: the app opens on a list of its screens instead of a tab bar, which no longer fits eight screens. A screen keeps its state after a return to the list.
- Example: the Trade screen's catalog shows each symbol's price and 24-hour change, with a filter for stocks and coins, and a tap draws a 30-day chart under the row. The numbers come from the BaaS API with the same bearer, not from the SDK: the price from `/api/v1/rates`, the change and the closes from the markets route, at most 50 symbols a request.
- Example: the holdings chart says "no USD value for the holding" when the SDK gives a holding no value, instead of "no holdings".
- Example: the diagnostic log writes the whole error line of a failed call (reason, step, route and HTTP status), as the screen shows it.
- Trade: `catalog()` lists the stocks and the coins the swap route trades. It leaves out `Synthetic` tokens, the `DerivativeStable` and `DerivativeVolatile` types, the chain's USDC, and OUSD and OEUR. A quote for a symbol the catalog does not list fails with `unknown_symbol` before any request.
- Wallet: `WirexWalletCheckoutAuth(checkoutToken:userEmail:userWallet:chainId:)` and the same `chainId:` initializer of `WirexWalletLaunchParams` take the user's chain. The page sends it as the `X-Chain-Id` of the top-up, in place of the chain of the company that the client id names. A value that is not a positive whole number of at most 12 digits throws `WirexWalletChainIdError`. A re-arm whose auth names no chain keeps the current chain.
- Collect: an expiry that arrives whole (AutoFill, a paste over the whole field) is read as a date, so `12/2030` no longer becomes `12/20`. On iOS 17 and later the cardholder name declares `.creditCardName`, so AutoFill offers the name on the saved card.
- Example: the Trade login and the Wallet "Fetch estimate" helper use the BaaS API URL of the Config screen, and name no host of their own. An empty field is reported.
- Example: the Wallet screen has a chainId field, filled from Config's Chain ID. The Config screen trims the spaces and line breaks around a pasted value.
- Example: the example depends on WirexMobileSDK 0.4.7.

## 0.3.16

- Version aligned with the other mobile SDKs. No iOS code change.

## 0.3.15

- 3-D Secure: the challenge now renders inside a Flutter host. The step-up view no longer moves the box the host owns; a host that re-assigns the box's frame while nothing is showing (Flutter does, every frame) left the challenge off-screen.
- 3-D Secure: `dangerouslyDisableScreenProtection` on `WirexThreeDS`, the same switch Reveal and Collect have. Set, the challenge is not covered while the screen is recorded or mirrored; app-switcher masking still applies. Off by default; never ship a build with it set.

## 0.3.14

- Version aligned with the other mobile SDKs (0.3.14). No iOS code change: iOS already honours `dangerouslyDisableScreenProtection` per field, so the Android reveal fix in this release has no iOS counterpart.

## 0.3.13

Reveal
- A row masked when the app leaves the foreground keeps your reveal request and draws again on return, as long as the session still holds the value. Past the session's 120 s lifetime the row stays masked until you load again.
- A hidden segmented field (PIN) shows the masked placeholder's glyph in every cell instead of empty boxes.
- Deployment floor is iOS 15.
- Reveal: new string `maskedSegmentGlyph`, drawn in every PIN cell while masked (default `*`; pass `•` for dots).

## 0.3.7

- 3-D Secure: presents the card issuer's authentication page a top-up asks for and reports the outcome.
- Wallet top-up: token mode. The checkout can execute the top-up itself and report executing / executed / failed instead of handing back a token. Standalone launch helpers build the checkout URL and parse the return link for hosts that open the checkout in a browser tab; the return link is matched at a path boundary.
- Privacy manifests ship with the iOS artifacts.
- Reveal: a field row pinned shorter than its content clips instead of collapsing.

## 0.3.1

First public release.

- Card reveal: shows a cardholder their own card number, expiry, CVV and PIN inside the host app.
- Card collect: takes a card the user is entering and returns a token.
- Wallet top-up: hosts the Wirex checkout with Apple Pay.
- One environment model for every surface: `production` and `test`, selected with `testMode`.
