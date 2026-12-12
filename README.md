# Playbook for iOS

A native SwiftUI app for **Edge Ledger**, the trading journal at
[revalent.ai/playbooks](https://revalent.ai/playbooks). It reads and writes
the same ledger as the website, so playbooks, trades and daily reviews stay in
sync between the phone and the web.

## What's in the app

| Tab | What it does |
| --- | --- |
| **Today** | The daily review (positions valid? meddled? process grade, regime, what you're watching), your streak, open positions, journal notes, the last 7 days. |
| **Trades** | Open, planned and closed trades. Plan a trade or take it now, tick the entry and execution checklists, add daily marks, close it with the result, grade and lessons. |
| **Playbooks** | Your setups, by type (stocks, stocks swing, options, options swing), with their fields, checklists and trades. Create and edit them. |
| **Stats** | Streak, held rate, record, playbook match rate, total P&L, cumulative R, and a breakdown by playbook. |
| **More** | Learnings (tagged, pinnable), the full journal, account and sync status. |

Everything the web app does is in the app too:

- **Today, Trades, Playbooks**: daily log, trade logging and closing, setups.
- **Charts**: custom index baskets as candles with SMA/EMA/VWAP/Bollinger,
  RSI and MACD, AVWAP anchors and daily support/resistance readings.
- **Reviews** (More): the backlog of closed trades, pinned chart snapshots,
  five whys, and fixes that go back into the playbook or Learnings.
- **Coach**: chat, the morning read and automatic debriefs.
- **Robinhood** (More): connect, sync and disconnect.
- **Widgets**: streak, whether today is logged, open positions and trades to
  review, on the Home Screen or Lock Screen. The **large** widget logs the
  day in place (still valid? held or tinkered? grade A–F, one tap each),
  shows the week's grades, flags positions near their time exit, and has
  shortcuts to a new trade, reviews and the coach. On the **Lock Screen**:
  "Log the day" asks one question at a time with tap-to-answer buttons,
  "Open positions" lists positions by nearest time exit, and the round
  widget is a streak ring that fills as you log.

Edits save automatically. The app keeps a copy of the ledger on the phone, so
it opens offline and saves pending changes when you're back online.

## How it talks to revalent.ai

The app uses a small API in `rvsblabs/revalent`
(`apps/web/src/app/api/mobile`):

- **Sign-in.** Google won't sign in inside an embedded web view, so the app
  opens a secure browser sheet on `/api/mobile/auth/start`. After you sign in
  with Google, the site sends a one-time code back to
  `revalentplaybook://auth`, and the app trades the code plus its PKCE
  verifier for a 90-day token at `/api/mobile/auth/token`. The token is kept
  in the Keychain.
- **Data.** `GET /api/mobile/ledger` returns the ledger, and
  `PATCH /api/mobile/ledger` saves `{ set, unset }` of the top-level keys that
  changed. The web uses the same patch format and the same save code, so the
  premium gate and the Robinhood sync work the same on both.

The app treats every ledger item as raw JSON with typed accessors
(`PlaybookKit`), so fields the app doesn't know about (chart settings, review
snapshots, anything the web adds later) are never dropped.

## Layout

```
Playbook.xcodeproj    Xcode project (Xcode 16+, folder-synced groups)
Playbook/             The app: SwiftUI views, auth, sync store, assets
PlaybookKit/          Swift package: ledger model, sync patches, stats, API client.
                      Pure Foundation, so `swift test` runs on macOS and Linux.
.github/workflows/    CI: PlaybookKit tests + an iOS Simulator build
```

Files added under `Playbook/` are picked up by Xcode automatically; there's no
need to edit the project file.

## Run it on your iPhone

You need a Mac with **Xcode 16 or newer** and an Apple Developer account. A
paid team (like the arvyax one) signs the app for a year; a free Apple ID
works too but has to be re-signed every 7 days.

1. Clone this repo and open `Playbook.xcodeproj`.
2. Select the **Playbook** target → **Signing & Capabilities** and choose your
   developer **Team**. Do the same for the **PlaybookWidget** target (the
   Home Screen widget).
3. If Xcode says `ai.revalent.playbook` is taken: select the project (the
   blue icon) → **Build Settings**, search for `APP_BUNDLE_ID`, and change it
   to something unique, e.g. `com.arvyax.playbook`. The widget's bundle id
   and the shared App Group (`group.<that id>`) follow it automatically, and
   Xcode registers the App Group with your team on the first build.
4. Plug in your iPhone (or pick it over Wi-Fi), select it as the run
   destination, and press **Run** (⌘R).
5. The first time, iOS asks you to trust the developer: **Settings → General →
   VPN & Device Management** → your team → **Trust**. You may also need to turn
   on **Developer Mode** (Settings → Privacy & Security).
6. Open the app and tap **Sign in with Google**.
7. Optional: long-press the Home Screen → **Edit → Add Widget → Playbook** for
   your streak, today's log and open positions. Pick the **large** size to log
   the day without opening the app.

The sign-in needs the mobile API to be live on revalent.ai (the revalent pull
request that adds `api/mobile`). To try it against a local dev server
instead, go to **More → Server** and enter its URL.

## Development

```bash
cd PlaybookKit && swift test      # core logic tests (macOS or Linux)
xcodebuild build -project Playbook.xcodeproj -scheme Playbook \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
```

CI runs both on every push and pull request.
