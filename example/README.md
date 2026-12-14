# Wirex Mobile SDK — iOS example

A native iOS app (UIKit) that exercises **every surface** of `WirexMobileSDK` — card **Reveal**, card
**Collect**, the **3-D Secure** step-up and **Wallet** top-up (Apple Pay / Google Pay). One `import
WirexMobileSDK` brings all four; the wallet surface is part of the same package.

## Install

The app resolves the published SDK via Swift Package Manager (`project.yml` → `WirexMobileSDK` from
`github.com/wirexpay/baas-mobile-ios-sdk`). The project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```sh
brew install xcodegen
xcodegen generate
open WirexMobileSdkExample.xcodeproj
```

Build and run on a simulator or device from Xcode.

## Configure on device

Nothing is compiled in. The **Config** screen is a per-field editor over `LiveConfig`, the single store
every surface reads live — type a value and the next call picks it up, no rebuild. It holds:

- the **environment** (`test` / `production`), a name the SDK maps onto the hosts it ships with;
- integration parameters — chain id, company id, user email, user wallet, card id, cardholder name,
  the BaaS API host;
- secrets (bearer, step-up action token, the `ownerKey` the Trade and Crypto screens sign with), held in
  memory only and never
  persisted or logged.

Credentials are never passed on the command line — a bearer in a process's argument vector is visible
in `ps` and in logs.

## The surfaces

The app opens on a list of its screens in three groups: Setup, Cards, and Trade and Crypto. A tap on a
row opens that screen, and Back returns to the list. Each screen is built on its first open and keeps
its state until the app quits. `-wirexScreen <name>` opens one screen at launch, above the list.

| Screen | What it shows |
|---|---|
| **Config** | a per-field editor for the environment, integration parameters and secrets, shared by every surface |
| **Reveal** | the cardholder's own PAN / expiry / CVV / PIN in sealed native rows |
| **Collect** | a sealed form that tokenizes an external funding card at the acquirer |
| **3DS** | paste a top-up orchestrator URL → the issuer challenge, and the outcome |
| **Wallet** | an availability probe + the hosted Apple Pay / Google Pay checkout (paste a provider block, build a quote; token mode via a checkout token) |
| **Trade** | a stock or coin trade end to end: Account, Catalog, Quote, Trade and Open orders, signed with a test user's key |
| **Crypto** | a send to any network and deposit addresses: Balances, Send, Pending and Deposit, signed with the same key |
| **Appearance** | restyle every sealed surface at once — presets or a pasted token document |

The field contract is the same across the React Native / Android / Flutter examples — see
`../PARTNER-CONFIG.md`.

> A revealed value is drawn in a capture-proof layer that the **iOS Simulator renders blank** — that is
> PCI protection, not a bug. The Apple Pay sheet likewise cannot present on the Simulator; the checkout
> still arms, only the sheet needs a real device.

## The Trade screen

The screen runs a real trade. On `production` it moves real money, so it refuses any trade worth more
than 10 USD: on the typed buy amount, on the quote, again at **Execute**, and on an open order before
**Resume**. On Arc the SDK reads Circle's fee again when it funds a buy, up to 5 USDC, so the cap counts that
largest fee: a production buy on Arc is at most 5 USD. On `test`, the catalog and quotes work, but the set-up and
trades cannot run.

It signs with a test user's exported key, `ownerKey`. The key stays in memory, and the
`TestOnlySigner.swift` file that uses it is for testing only. The screen gets its bearer by logging in
with the key, through `POST /api/v1/user/authorize`, on `baasApiUrl`, which must be set. A pasted `bearer` wins
over the login. A change on the Config screen builds a new `WirexTrade` and `WirexCrypto`; a call that still runs
keeps the bearer, the host and the key it started with.

With a pasted `bearer` and no `ownerKey`, the Trade and Crypto screens read only. They read the account, the
catalog, a quote, the open orders, the balances, the pending sends and the deposit addresses. The example refuses
the set-up, `Execute`, `Send` and `Resume` before it asks the SDK. It takes the owner's address and the chain from
the bearer's claims, so `chainId` can stay empty. It never shows the token.

`Read account` also draws the investment account as bars of USD value: each holding, largest first, then the cash.

`Load catalog` also shows each symbol's price in USD and its 24-hour change, with a filter for stocks and coins. A
tap on a symbol fills the quote and draws its daily closes over 30 days under its row. These numbers do not come
from the SDK. They come from the BaaS API, with the same bearer: `GET /api/v1/rates` for Wirex's price (one
`tickers` per symbol), `GET /api/v1/config/tokens` on Base for the asset each token follows (ABTC follows BTC), and
`/api/v1/markets/...` for the change and the closes. The markets route answers in CoinMarketCap's format and
refuses more than 100 symbols at a time, so the example asks for 50 at a time. A stable
derivative (ANZD follows NZD) has a price but no change or chart. A failed read shows `prices: …` above the list
and leaves the symbols.

## The Crypto screen

The screen sends from the main account, on its own chain or to another network, and gets deposit
addresses. It signs and logs in as the Trade screen does, with the same `ownerKey`.

- **Balances:** `Read balances` lists the main account's tokens.
- **Send:** a network, a token, a recipient, an amount and an optional provider, then `Get quote`. The
  quote shows the rail, the fee and what arrives. `Send` runs it with a steps table. `Check delivery`
  shows for a send to another network, never for a transfer on the account's own chain.
- **Pending:** `Load pending` lists the requests that have not run or expired. A row's `Resume` runs
  only when this run of the app still holds the quote that made it, matched by its hash. Quotes live
  in memory only, so a row from an earlier run shows "no quote held for this send".
- **Deposit:** a family, then `Get deposit address`, which shows the address, its networks, and each
  token's minimum and maximum in USD.

On `production` the screen refuses a send worth more than 10 USD. It checks the typed amount at
`Get quote`. At `Send` and `Resume` it checks what leaves, the fee included, valued from a fresh
balances read. USDC, USDT and WUSD count at face value, and EURC and WEUR at 1.25 USD. It refuses any
other token, and a paying token missing from the balances.

## Tests

`xcodebuild test` runs the unit tests in `Tests/`: both screens' 10 USD caps, the signer, the Crypto
screen's resume match, the error lines and the readers of the markets route's answer. There are no UI
tests; a person taps through a trade and a send.
