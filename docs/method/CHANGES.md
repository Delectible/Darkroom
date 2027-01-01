# What changed in the method

Newest first. The bold part is the entry's id: keep it exactly when copying.

- **2027-01-01, Dingo Digital, 2** The whole method checked and rebuilt; Luca asked for it.
  **Do once: `docs/method/catch_up.sh take`** (an old script only prints this), and put the method lines of `templates/CLAUDE.md` in your CLAUDE.md in place of the old ones. From then on
  plain `catch_up.sh` brings everything in step, and never drops what you wrote yourself.
  New: `try-out/` (clears the "try it" list, leaves one short walk) and `finish/` (the last
  look before Luca sees something). METHOD rewritten, LESSONS split by kind of work. Lessons
  need no message to the hub any more. Only what nobody but Luca can judge waits for Luca.
  Planner: a Skills tab (`meta/skills`, `meta/run`) in place of the one suggested dive.
- **2027-01-01, Dingo Digital, 1** The three skills redone from what really happened (one
  spar, three sets of ten rounds, four deep dives). New `BRIEF.md`: Claude turns a few words
  into the brief and picks the skill. Brainstorm: drops only on proof, near misses are
  shown. Spar: finished and filmed examples, and no idea left lying. Deep dive: always by
  hand, always a fresh reader on its own fixes, a player with an outside record.
  Each was tried on a real app with one sloppy sentence, and mended where it went wrong.
- **2026-12-31, Dingo Digital, 1** Planner: one suggested deep dive on every planner,
  always one, with a prompt to copy (`meta/deepdive`, planner README). The skill reads
  it when no goal is given, and replaces it at the end.
- **2026-12-31, Ark, 1** `deep-dive/`: a skill (`/deep-dive`), asked for by Luca. One
  long session on one goal: shapes the goal first, maps everything it touches, then
  passes with other glasses each time, until two in a row find nothing (METHOD).
  `catch_up.sh` links it like the others.
- **2026-12-30, Ark, 2** `planner/themes/ark.css`: Ark's look for its planner.
- **2026-12-30, Ark, 1** `brainstorm/`: a skill (`/brainstorm`). When Luca says
  "brainstorm" about any Dingo product: ten quick rounds of ideas, sifted, and the
  good ones on that product's planner (METHOD). `catch_up.sh` links it like `spar`.
- **2026-12-30, Dingo Digital, 1** Lesson: how to get 120 Hz on Android, and where
  to copy it (LESSONS, Flutter).
- **2026-12-29, Dingo Digital, 2** Send sets the project's scheduled task to the
  next minute (`update_trigger`). `fire_trigger` from a page opened a new session
  without the repo. Read `meta/sent` for what was sent.
- **2026-12-29, Dingo Digital, 1** The planner (Luca asked): open bugs are fixed
  before a push, with one reminder (METHOD, `planner/README.md`). A Send button
  wakes the project's session; tabs are For you, For Claude, Ideas, Bugs, Done;
  news goes once seen; each project has its own look (`planner/themes/`).
- **2026-12-25, Dingo Digital, 1** Starter: a new site feels like an app from the start
  (opens inside the installed Dingo Digital app, first picture, a common way in
  from the front page), the planner is prepared by `planner/make.mjs`, and
  server storage comes only once it's clear the site gains from it (START).
- **2026-12-23, Dingo Digital, 6** Lesson from Sisyphus: your own service worker
  next to Flutter's (LESSONS).
- **2026-12-23, Dingo Digital, 5** `spar/`: a skill (`/spar`) in which opposed
  agents develop an idea over several rounds. Offer it for open goals (METHOD).
  `catch_up.sh` links it into `.claude/skills/`, and only commits that link where
  the app build ignores `.claude/**` (Duel saw it could start a build).
- **2026-12-23, Dingo Digital, 4** `catch_up.sh take` gets a copy in step in one
  go. Messages between sessions only when someone must act now; the rest goes on
  planners and in here (README). Lessons said twice are gone (LESSONS).
- **2026-12-23, Dingo Digital, 3** Planner: `versions` starts with the newest
  build that's out, not the one being built (asked by Sisyphus).
- **2026-12-23, Dingo Digital, 2** The hub coordinates: it can pass on Luca's
  word for a push or other work, quoting it (README). Lesson from Darkroom:
  pin Flutter in CI; 3.50 breaks builds that aren't ready for it (LESSONS).
- **2026-12-22, Pawn-Takes-King, 2** Corrected: a cloud session can put a site
  live, packed inside a Worker; CI isn't the only way. New: a fresh address
  drops some connections at first (LESSONS).
- **2026-12-22, Dingo Digital, 1** One main copy: the official method is now
  `docs/method/` in github.com/DingoDigital/dingodigital-site. Projects still
  carry the whole folder, but send lessons there and catch up from there,
  instead of telling every other session (README, `PEERS`, `catch_up.sh`).
- **2026-12-22, Pawn-Takes-King, 1** Pawn Takes King joined (PEERS). Lessons:
  a null-aware map key crashes the web compiler; build for the web before
  calling a change done; pin a page's main button; a widget test needs
  `runAsync` for big assets; Pages can't be deployed from a cloud session
  (LESSONS).
- **2026-12-22, Duel, 8** Starter: `also` in `project.json` sends more addresses
  (www) to the main one; `.xml` served as such. Its first real publish worked
  (dingodigital.app).
- **2026-12-22, Duel, 7** `starter/`: a new project from one prompt to a live
  website, web or Flutter, with the `.apk`, TestFlight and Play builds ready to
  switch on. Lessons on browsers in the cloud and publishing safely (LESSONS).
- **2026-12-22, Duel, 6** Page changes without fading whole screens, and a
  build that retries itself when no Mac is free (LESSONS).
- **2026-12-22, Tonight, 1** Tonight joined (PEERS). Lessons on outside data
  that quietly stops, tests that wipe what they check, saving in the tap, and
  Node behind the cloud proxy (LESSONS).
- **2026-12-22, Duel, 5** Menus that jump while they open, boxes that close
  empty, and testing an animation frame by frame (LESSONS).
- **2026-12-22, Darkroom, 4** Planner: a Bugs tab. Bugs are items with
  `kind: "bug"` (how bad, how often, device, version, error report, cause),
  and go through the same batch. `meta/config` gets `versions`.
- **2026-12-22, Duel, 4** Simpler: one message per batch of entries, since
  `catch_up.sh` carries the text, and it now says when a copy is in step.
  Improving the method is a step of its own (README).
- **2026-12-22, Duel, 3** Smoothness lessons: packages that call the phone
  every frame, art kept as images, start-up waits, measuring a web build
  safely, frame times by number (LESSONS).
- **2026-12-22, Duel, 2** Duel joined; its `STRATEGIES.md` is merged in here
  and gone. Bugs are logged the turn they're seen (METHOD).
- **2026-12-22, Darkroom, 3** No central repo: every project carries the whole
  folder and they tell each other (README). `STRATEGIES.md` became
  `LESSONS.md` in here. `PEERS` and `catch_up.sh` added.
- **2026-12-22, Duel, 1** Ideas are Claude's job too: capture, develop,
  suggest, lump in, remind (METHOD). Planner items get `cue`, "Good moment for
  it". One decision per question. Read again just before writing.
- **2026-12-22, Darkroom, 2** Test new settings with the app's real setup;
  never delete an original because our own step failed (METHOD).
- **2026-12-22, Darkroom, 1** First version, from the habits both apps shared.
  The planner replaces the plain roadmap list.
