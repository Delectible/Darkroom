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
see `api/README.md` (22 checks in `api/test.mjs`, plus
`PARTY_API=http://localhost:8788 flutter test test/party_server_test.dart`).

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
