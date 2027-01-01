# Builds, releases, going live

- Know which files start which build. Docs never should; put `.claude/**` there too, or the
  shared commands don't last.
- One release commit: version, build number, the version in the app, What's new.
- Fast-forward `main` only (`git merge-base --is-ancestor`).
- Never ship a guess to fix in the next build. (Darkroom's "print grows on swipe": a 30-line
  test found it before any build.)
- Following a run: one background loop over `gh api repos/<o>/<r>/actions/runs/<id>/jobs`
  that ends when the run does, failures too. Only REST works here, not GraphQL.
- A job that found no machine: `POST actions/runs/<id>/rerun-failed-jobs`, no new push. An
  automatic rerun must stop once a newer build exists: in the same `concurrency` group it
  knocks the newer one out.
- After the store upload, about 2 minutes' wait before promoting or telling Luca.
- Pin Flutter in CI, and move up on purpose with `pubspec.lock`. Stable 3.50 took Material
  out of the SDK, wants Java 21, and broke an unpinned build overnight.
- Play's own robots type names and get past their detection: clean up one-visit users on the
  server too.
- Signing keys for app builds sit in repo secrets, which a private repo on the free plan
  can't read from the organization: put them in the repo itself
  (`starter/common/docs/PIPELINE.md`).
- A first iPhone release: Ark's `docs/IPHONE.md` (github.com/DingoDigital/Ark).

## Going live
- **Publishing by name overwrites by name.** Before the first time, ask who holds the name
  and the address. Live means the address shows this very build, several times running: at
  first the old page and half a server still answer.
- From Claude's cloud: a site packed inside its Worker (3 MB in all). `wrangler pages
  deploy` (8000013) and a Worker's separate files (401) fail with a proxy-held token. Bigger
  sites go live from CI.
- A new address drops a few percent of connections at first, for some hours. Try again, and
  compare with an older address before blaming the app.
- An ignore rule drops files silently: `git check-ignore -v` after adding a folder.
