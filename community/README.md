# SimpleMoney community fixes

SMS formats and statement layouts that users fixed with the AI, shared with
every phone, so the next person with the same bank doesn't need the AI again.
A Cloudflare Worker with a D1 database, and a dashboard only you can sign in to.
Runs on Cloudflare's free plan.

Shared fixes hold no messages, amounts or names: only the rule itself (fixed
bank text, sender IDs, column names), plus salted hashes of the phone and its
network so the same phone counts once.

The one exception is **SMS reports**: messages a user picks in Help › Report SMS
are also kept here, readable, for the dashboard's SMS reports tab (see below).

## How a fix goes live

1. The app sends a fix here in one of two ways:
   - the user approves an AI fix and taps **Share** (asked each time);
   - an SMS rule taught on the phone (by hand or by AI) reads 2 new messages
     after it was taught. It is sent once, on app start or resume, unless the
     user tapped **Not now** for it. Only `{ bankName, senders, format }`, the
     same as a shared AI fix.
2. The same fix from many phones is one row, keyed by a hash of its JSON.
3. It goes live **by itself** when all of these are true:
   - it has no warnings (a number or email/UPI ID in its fixed text, a phone-number sender, or a header that clashes with a live layout);
   - enough **different networks** sent it (Settings: 3 for SMS, 2 for statements). Phones on one Wi-Fi count once;
   - auto-publish is on for its kind.
4. Anything else waits on the dashboard for you to **Approve** or **Reject**.
5. A live fix is hidden by itself when phones report it (Settings: at least 3 reports, and at least 30% of the phones using it). You can **Restore** it.

Phones download `GET /v1/pack` (every live fix) about once a day. It's a 304 when nothing changed.

## API (for the app)

| Call | Body | Answer |
|---|---|---|
| `POST /v1/submit` | `{ install: 32 hex, appVersion, items: [{ kind: "sms_rule", payload: { bankName, senders, format } } \| { kind: "statement_layout", payload: { signature, mapping } }] }` | `{ results: [{ hash, status } \| { error }] }` |
| `POST /v1/report` | `{ install, hash }` | `{ ok: true }` |
| `POST /v1/sms-reports` | `{ install, appVersion, note?, contact?, messages: [{ address, body, dateMs, kind, reason, parsed? }] }` (up to 50) | `{ ok: true }`. Stored readable in `sms_reports`; a resend of the same message is ignored; rows older than 180 days are dropped. Shares the 10 a minute limit. |
| `POST /v1/feedback` | multipart form: `install` (32 hex), `appVersion`, `text`, optional `file` (up to 30 MB) | `{ ok: true }`. Sent on to a Telegram channel as a plain message, with the file as a document. Needs the secrets below. 3 a minute per IP. |
| `GET /v1/pack` | send `If-None-Match` | `{ version, builtAt, sms: [{ hash, bankName, senders, format }], statements: [{ hash, signature, mapping }] }` |

`install` is a random ID the app makes once. Up to 20 items per call, 10 calls a minute per IP.

## Issue reports (Help › Report an issue)

The app posts the user's text and an optional attachment to `POST /v1/feedback`,
and the Worker forwards them to a Telegram channel through a bot. The bot token
lives only here, never in the app. Nothing is stored in the database.

1. In Telegram, make a bot with @BotFather and add it to the channel as an admin.
2. Get the channel's chat id (a number like `-100…`; the bot's `getUpdates` shows it after a post).
3. `npx wrangler secret put TELEGRAM_BOT_TOKEN` and `npx wrangler secret put TELEGRAM_CHAT_ID`, then `npm run deploy`.

Until both secrets are set, the endpoint answers 503 and the app says it couldn't send.

## SMS reports (Help › Report SMS)

The app still sends the encrypted archive to Telegram, and now also posts the
same messages here as they are. The dashboard's **SMS reports** tab lists them
newest first (sender, text, what the app read, note, contact) with Delete and
Delete all. Banks already mask account numbers, and the app never offers
personal or one-time-password messages. The post is best effort: if it fails,
the Telegram copy is unaffected. Run `npm run migrate` once to create the table.

## Dashboard security

- Username and password (at least 8 characters), both checked in constant time.
- Session cookie: `__Host-`, `Secure`, `HttpOnly`, `SameSite=Strict`, signed, 8 hours.
- Posts from other sites are refused (Origin check). Pages run no scripts, can't be framed, and aren't cached.
- 5 sign-in tries a minute per IP. Failed tries go in the Log.
- Settings › **Sign out everywhere else** ends every session.
- The dashboard stays shut until all four secrets are set.
- Served at Cloudflare's own `workers.dev` address, so it never depends on a domain.

Optional extra lock: put Cloudflare Access (Zero Trust, free for a few users) in front of `/admin`.

## Set up and deploy

```sh
cd community
npm install
npm run setup          # username (--user NAME, default admin) + password, session key, salt
                       # saved in .dev.vars and ../secrets/community-secrets.json
                       # (the password isn't printed: read it from that file)
```

```sh
npx wrangler d1 create simplemoney-community   # only once; its id is already in wrangler.jsonc
npm run migrate                                 # creates the tables on Cloudflare
npx wrangler secret bulk ../secrets/community-secrets.json
npm run deploy
```

Open `https://simplemoney-community.<subdomain>.workers.dev/admin`, and put
the same address in the `secrets/.env` as `FIXES_URL`.

To change the password: `npm run setup -- --force`, then `secret bulk` again. Every session signs out.

## Local check

```sh
npx wrangler d1 migrations apply DB --local --persist-to .wrangler/test-state
npx wrangler dev --port 8811 --persist-to .wrangler/test-state
npm test -- http://localhost:8811     # needs a fresh test-state folder each run
```

## Free plan limits

Workers: 100,000 requests a day. D1: 5 million rows read and 100,000 written a day, 5 GB.
One phone uses about one request a day. The pack is one row; past about 1.5 MB of
live fixes it needs splitting by kind.
