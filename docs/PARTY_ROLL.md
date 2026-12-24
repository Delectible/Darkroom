# Darkroom Party Roll: where it stands

Shared event cameras (was "Group Rolls"). Plan and **guiding principles**: the
Group Rolls doc, https://claude.ai/artifact/FYhgFx4TNx9zkQsU2GGVaP (principles
win over anything else in it). App mockups:
https://claude.ai/artifact/6ma2DMHEF27SkeNqnxQztN. Change log items 143-147.

## Branches (as of 1 Dec 2026)

- **Darkroom**: everything up to 2.4.19 (build 191) is on `main`. Three more
  commits sit on `claude/modest-wright-irf4ji`, not yet on main: Debug
  password remembered per phone, the real-server client (`HttpPartyApi`) and
  its Debug switch, and `test/party_server_test.dart`. Merge (fast-forward)
  them with the next "push" (bump to 2.4.20).
- **darkroom-site**: `main` is live (invite + gallery pages at `/p/<code>`,
  sent on to `/party/?c=<code>` by `404.html`; `_redirects` rewrites broke
  the deploy, so none). The **server** (`api/`) is on `main` and live
  since 1 Dec 2026: Worker `darkroom-site`, D1 `party`, R2 `party-photos`,
  daily cleanup cron. Not yet tried end to end from a phone.

## App (lib/features/party)

- Out of Debug since 2.5.4: on for everyone, talking to the real server
  (`HttpPartyApi`, darkroomcamera.app/api, every request signed with the
  phone's Ed25519 key, `PartyIdentity` / `PartyVault`); labelled "(preview)"
  on the Start a Party Roll screen. The on-phone stand-in server
  (`FakePartyServer`) now lives in `test/support/` for the tests only; the
  Test lab and the Debug switches are gone.
- Events of up to 3 cameras (film or digital), start and end times, reveal
  the morning after (9am, host's time) or instant. Shots go to `party_shots`
  (kept apart from the person's own), upload queue `PartyUploader`.
- Wording in one place: `PartyText`. Reminders on the phone:
  `PartyReminders` (opens, over, photos ready).

## Server (darkroom-site `api/`)

`api/worker.js` (runs in the site Worker for `/api/*`), `api/schema.sql`
(D1), R2 for photos, daily cron cleanup 30 days after the reveal. Local test:
see `api/README.md` (71 checks in `api/test.mjs`, plus
`PARTY_API=http://localhost:8788 flutter test test/party_server_test.dart`).

## Network: how the app and server talk (2.5.12)

Rules: anything someone is looking at shows at once (kept on the phone,
fetched ahead); everything else is one lean request, or a 304.

- **Two addresses, raced.** darkroomcamera.app and the workers.dev address
  are the same Worker. Reads (no body) and picture downloads go to the one
  that answered last; after 1.5 s without an answer the other is asked too,
  first answer wins (`PartyHttp.raceGet`). The winner is remembered across
  launches (`party_address.txt`). Writes go to one address only (never
  twice), after a raced health check (`_probe`). Why: the owner's network
  held darkroomcamera.app for the full 15 s on every request.
- **Warm start.** A phone with a party on / within a day loads its key,
  finds the fastest address and opens a connection as the app starts
  (`warmUp` from `_restore`). No party: no request.
- **Photo files by ticket.** Lists carry `x-dr-ticket` (also on 304s) and a
  `file` path per photo: `/api/f/<event>/<photo>?t=..[&thumb|&v]`. A ticket
  is an HMAC of the event and a 12-hour window (valid 12-24 h, key from
  ADMIN_KEY): no signature, no database trip, served from Cloudflare's cache
  (1 h at the edge), R2 only on a miss. Deleting a photo drops its files and
  this colo's cached copies. The public gallery uses the same links. Old
  signed photo paths still work (older app builds, hosts' report thumbnails).
- **Three sizes.** Upload = one request: [4K photo][1440 px view copy]
  [480 px thumb] (`x-dr-view-bytes`, `x-dr-thumb-bytes`; the view only to a
  server saying `x-dr-api: 2`). The board shows thumbs, the viewer the view
  copy (both neighbours preloaded), Save/Download the 4K. Fat-pixel cameras
  send their true size only.
- **Lists kept on the phone** (`party_lists/<event>.json`: rows, ETag,
  cursor, ticket): after a relaunch the board/Corkboard strip show at once,
  and the first ask is a 304 or `?since` changes.
- **The party rides on its list.** `x-dr-event` (end, reveal, kept, guests,
  shots, joining, role, removed) is merged in (`PartyNotifier.merge`): no
  separate party refreshes for the Corkboard, widgets, board.
- **Party Info** polls every 30 s (2 min alone) with an ETag: an empty 304
  unless photos, shots, guests or roles, the end, joining, this phone's place
  or reports changed (no guest list made). The invite lookup is one query.
- **Preloading.** The Corkboard's party panel fetches every photo's thumb
  and the view copies of the four it shows (`PartyPreload`, 2 at a time).
- **Cadence.** Lists: every minute while a party is on and the app is in
  front (304s), every 10 min the day after, then never; standby (alone, or
  nothing shot yet): only the party every 5 min. Shots taken are said in 4 s
  batches. Moderation: kept copies + ETags, a quiet check 20 s after launch.

Rough load, 300 parties x 30 phones open: ~150 list requests/s, each one
D1 trip (mostly 304s); photo files from Cloudflare's cache with no D1 at all.

### Where it runs, and how we see it (2.5.12)

- **No Smart Placement.** It ran every /api request beside the database, so
  `caches.default` (per data center) was that one's, far from most phones.
  Now the Worker runs where the phone is: photos from the nearest cache.
- **D1 read replication + sessions.** Each request opens
  `env.DB.withSession(bookmark)`: reads from the nearest copy of the
  database, writes to the main one. Answers carry `x-d1-bookmark`; the app
  sends the last one back, so what it wrote is in what it reads next. Until
  replication is switched on (Cloudflare: D1 > party > Settings > Enable
  Read Replication) everything goes to the main copy as before.
- **Rate limits** (binding, per Cloudflare location): 120 invite-code
  requests a minute per network (a venue's guests share one), 600 signed
  requests a minute per phone (a stuck app). 429 + `retry-after: 60`.
- **Logs:** Workers Logs on, errors only (`invocation_logs: false`): no
  request logs, in line with the privacy policy.
- **Server-Timing** on every answer: `total` (the server's own wait on
  D1/R2/cache) and `rtt` (the phone's round trip to Cloudflare, Cloudflare's
  measure); `x-dr-cache: hit|miss` on photo files. With `cf-ray`'s data
  center and the protocol (h2/h3), the app's Network Report tells a slow
  network from a slow server.
- **Zone settings worth switching on** (Cloudflare dashboard, Speed >
  Settings > Protocol Optimization): HTTP/3 and 0-RTT (GETs only; ours are
  signed reads, harmless to replay).
- **Free-plan limits to watch before launch:** Workers Free is 100k
  requests a day (every photo file is one); D1 Free fails queries past 5M
  rows read / 100k written a day. Workers Paid ($5/month) lifts both.

### On the phone (2.5.12)

- **Network Report** (Debug > Party Roll > Network Report, `NetLog`): every
  request (address, race, ms to first byte and whole, data, status, the
  server's own ms, data center, protocol), errors in plain words then the
  stack's, pictures from the phone vs fetched, preloads, the waits people
  saw, invite steps, the phone's connection (Wi-Fi/mobile, internet
  checked, VPN, Private DNS, Low Data Mode, Data Saver), what's kept on the
  phone. The last 3 launches are kept (`network_log.json`). Party Roll is
  out of the Performance Report.
- **"Waiting on server…"** (`PartyWait`): a party screen still loading
  after 2 s says what it's waiting on, from NetLog's live view: asking
  darkroomcamera.app, racing the backup, one couldn't be reached (why),
  downloading (KB so far), offline / Wi-Fi without internet; slower than
  usual at 8 s, a Wi-Fi hint at 12 s, "you can leave" at 20 s. On the
  invite, join, board, Party Info guests, new party, moderation and a photo
  that's slow in the viewer. Each message (with its stage) is in the report.
  Where what's around the note stays (the Join button, the viewer), keep the
  note there and set `waiting` false: it folds away (2.6.12).
- **Kept on the phone:** photo lists, Party Info (guest list + ETag,
  `party_info/<event>.json`), moderation lists, pictures (400 MB / 35 days),
  the faster address. A party's lists go when it leaves the phone.
- Timed asks are spread by a few random seconds (a reveal at 9 for hundreds
  of parties isn't one second's burst). Cronet asks for Brotli.

## Server migrations

- 0002 (photo list ETag, stored counts): run on the live database (owner, 1 Dec 2026).
- 0004 (reports, blocks, review queue): waiting; run BEFORE deploying the Worker that uses it (`npx wrangler d1 execute party --remote --file api/migrations_0004_reports.sql`), and `npx wrangler secret put ADMIN_KEY`.
- 0003 (shots counted when taken, `taken` table): waiting. On the owner's PC: merge darkroom-site's session branch, `npx wrangler d1 execute party --remote --file api/migrations_0003_taken.sql`, deploy. The Worker copes in either order.

## Next steps

1. ~~Go live with the server~~: done 1 Dec 2026. Next: try it from a phone
   (make a test event).
2. **App links**: `/.well-known/apple-app-site-association` (needs the
   Apple Team ID) and `/.well-known/assetlinks.json` (needs the Play app
   signing SHA-256), then Associated Domains in the app and an https
   intent filter with autoVerify.
3. Push from the server (APNs key .p8, Firebase for Android), the install
   referrer / iPhone clipboard hand-off of an invite, "Is this you?" claim.

## Before launch (also on the Roadmap checklist)

Draft wording for launch (design review, 1 Dec 2026; not live, needs the owner's OK):
- Home page line: "Free to use · No account · Your photos stay on your phone unless you join a Party Roll".
- Privacy policy, new section "Party Roll": "If you join or start a Party Roll, the photos you take for it, the name you give and a random key made on your phone are sent to our server (Cloudflare) so the other guests can see them. There is no account and no email. A party's photos and names are deleted 30 days after its photos are revealed, or sooner if the host deletes them. Photos you report are kept until we've looked at them. If you never use Party Roll, nothing is sent."
- The "In short" panel: "...no servers of its own, except for Party Roll photos you choose to share with a party."


- ~~Block a person~~ and reports acted on: done (2.5.4, server migration 0004). A report hides the photo for the reporter; a host's or co-host's report, or a second guest's, hides it for everyone; a guest's report during the party asks the hosts (Remove the person / Delete photo / Keep it: `PartyAlertListener` on the board and Party Info); a host's own report offers to remove the person; guests can block the person as they report (their photos hidden at every party). Every reported photo waits on the review page, `/api/admin/<ADMIN_KEY>` (a Worker secret), kept past the cleanup until looked at; check it daily (Apple expects action within a day).
- **Privacy policy + store answers**: a Party Roll section; nothing changes
  for anyone who never uses Party Roll (no accounts, a per-phone key and a
  name, event photos for 30 days, no analytics).
