# From here to a website and two app stores

## The website
`node tool/deploy.mjs` puts the built site live at the address in
`project.json`, as a Cloudflare Worker named after its `id`. It refuses to
touch a name or address that belongs to something else, and ends only when
the address shows the new build. In Claude's cloud the Cloudflare key is
added on the way; it never appears in the repo.

- **More addresses:** `"also": ["www.example.app"]` in `project.json`; each leads
  to the main one.
- **A server of its own:** `server/index.js` exporting
  `api(request, env, ctx)` answers everything under `/api/`. Storage, limits
  and Durable Objects go in `server/wrangler.json` (merged into the
  deployment); export their classes from the same file.
- **A bigger site** (over 3 MB packed): put large pictures and sound in
  Cloudflare R2, or publish from GitHub with Cloudflare Pages, as Duel does.

## The apps
`"apps": true` in `project.json`; every push to `main` then makes:

| What | Needs |
|---|---|
| `.apk` and `.aab` on the repo's Releases page, opened once on an emulator | nothing (the public test key) or the Android secrets |
| TestFlight | the Apple secrets, and the app made once in App Store Connect |
| Google Play internal testing | the Play secret, and the app made once in Play Console with the first `.aab` uploaded by hand |

A store that isn't ready never fails the build: the run's summary says what's
missing, with the names to type in. On a private repo the iPhone build
runs only with `[ios]` in the commit message or by hand (Mac minutes count
ten times there).

An app installed with the test key can't be updated by one signed with the
real key: remove it from the phone first.

## Once, for all projects
Secrets of the GitHub organization, for all its repos:
`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`,
`PLAY_SERVICE_ACCOUNT_JSON`, `APPSTORE_KEY`, `APPSTORE_KEY_ID`,
`APPSTORE_ISSUER_ID`, `APPLE_TEAM_ID`. On GitHub's free plan private
repos can't read them.

- The Play service account must be allowed to release every app of the
  account, not just one (Play Console, Users and permissions).
- The App Store Connect key needs the Admin role.
- The Cloudflare key must cover the domain, saved in the cloud
  environment for `api.cloudflare.com`.
