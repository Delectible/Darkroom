# Lessons

By topic. True for more than one project; app-specific ones stay in each
project's notes. How they travel: `README.md`.

## Working with Luca
- Short, plain replies. Ask clarifying questions before big revisions as
  multiple choice (recommended option first, one line of trade-off each),
  then build without further check-ins.
- Keep changes focused; don't gold-plate. Say plainly what wasn't checked.
- Text he pastes mid-task is a new request: answer it in the same turn.
- He reads on his phone. End a turn with one clear question when a
  decision is his (push / hold), recommendation first.
- Open-ended visual changes: show 2–3 screenshot options before building.
- Keep his photos and personal data out of the public repos; renders go to
  scratch or sent files only.

## Builds: fewer, and never wasted
- Work collects on the session's work branch (pushed as a backup:
  containers are ephemeral). Only Luca's push word (Duel: "push to main";
  Darkroom: "push") pushes `main`, which makes one build per batch.
- The build workflow ignores docs, `*.md` and server-only paths, so
  changelog, lessons and doc commits never build: push those to `main`
  freely. Know which paths trigger which workflow before pushing.
- One release commit (version + build number + in-app version + What's
  new); unpushed changes share one version. The changelog follows each
  repo's own format.
- Never ship a guess to fix in the next build: prove it here first with a
  test that measures the thing (log rects / sizes frame by frame through
  the gesture), screenshots, the data in hand. (Darkroom: "print grows on
  swipe" was AnimatedSwitcher's loose Stack letting the image take its
  intrinsic size; a 30-line probe test proved it before any build.)
- Before asking for a push, lump in everything pending: fixes, the next
  experiment's switches, extra measurements. One build should answer
  several questions.
- Measure without a build where possible: runtime Debug switches (A/B a
  code path on the phone), data the app fetches from a branch (Darkroom's
  `speed-plan` branch). When a phone report can't pinpoint a problem,
  ship instrumentation that will with the next real change.
- A slow frame the phone report can't explain: make the report name what
  ran during each worst frame (a span per step, then frames over ~50 ms
  with the steps they overlapped). One build of that beats several of
  guessing.
- Risky new paths go behind a Debug switch, default off, with a
  self-check and fallback: a failed experiment then costs no extra build.
- A CI job cancelled for want of a runner: rerun only the failed jobs
  (`POST actions/runs/<id>/rerun-failed-jobs`), don't re-push.
- Fast-forward `main` only (check `git merge-base --is-ancestor`).
- A new test for a fix: break the fix once and run it; it must fail (new
  tests have passed with and without the fix). In widget tests
  `DateTime.now` doesn't advance with `pump()`: key rules on state, not
  wall-clock time, where you can.
- While iterating: analyze + the tests for what changed. Right before a
  main push, more (see below): most red builds came from a new overlay or
  a layout breaking on one screen size, not from logic.
- Watch runs with a background Monitor / loop over
  `gh api repos/<o>/<r>/actions/runs/<id>/jobs` (one line per finished
  job, stop when the run completes, cover failures too); never
  foreground sleeps. Only REST `gh api` works (GraphQL is refused).
- After the store upload job: wait ~2 min, then one PushNotification
  (version, build number, one-line what's new); notify failures too.
  Promote to closed testing / TestFlight only once `play` has uploaded.
- Every ~3 main builds, remind Luca if the App Store is behind TestFlight.
- How much to test locally before a main push is each repo's call
  (Darkroom: the full suite, ~5 min; Duel: sweep + desktop tests).

## Working method
- Big independent pieces go to background agents in git worktrees
  (`isolation: worktree`), each with a tight brief: goal, files to read,
  files NOT to touch, tests to run, commit on its branch, report back.
  Merge with `git merge --no-edit`; changelog conflicts are resolved by
  hand. Look at an agent's screenshots before trusting "fixed".
- Parallel agents: give each its own files. Merge conflicts land in
  shared lists (route tables, CI config lines, the docs index): keep both
  sides, then rerun version-gated tests (a new feature gate usually needs
  the version bump first).
- Visual bugs: reproduce by simulation, not guessing. Widget tests at
  several phone (upright and sideways) and desktop sizes, PNGs every few
  hundred ms, plus a per-frame programmatic check (e.g. overlapping
  rects); then read the images.
- Scripted edits to big files: replace an exact, asserted-unique string;
  when slicing, `s.index(end, a)` and assert `a < b`; check
  `git diff --stat` before committing.
- Layout clashes (bubbles, chips, lifted pieces) can pass every test and
  only show in screenshots: for any layout change, read the smallest
  upright and sideways PNGs at the busiest moment, and give anything that
  pops up its own room (a fixed slot smaller than its content spills under
  the next widget).
- Browser bugs: Playwright on a local release build (served with the
  site's real headers), screenshots after each step.
- Keep a persistent debug log in the app (kept over restarts, flushed on
  errors and on going to the background, a Copy report button): crashes
  and slow problems are otherwise invisible to a remote session.
- Lazy servers (no scheduler): time-based rules are applied on the next
  call that touches the data, and a returning client's first call must
  see the outcome, not undo it.
- Firestore: queries ordered / filtered on a field silently skip docs
  without it (and TTL never deletes them); when a count and a list
  disagree, suspect that.
- Play's pre-launch robots type names and can slip past Test Lab
  detection: clean up one-visit users server-side too.
- Flutter web (skwasm): text can be mis-measured after a window / DPR
  change; a debounced `reassembleApplication()` after `didChangeMetrics`
  fixes it.
- Agent worktrees start from main, not the work branch: tell each agent
  to merge the work branch first when it builds on unreleased work. Run
  analyze right after every agent merge (two agents each added a widget
  of the same name: the merge was "clean" and didn't compile).
- Late frames can come from a package: count the calls that cross to the
  phone while a screen is at rest, not only rebuilds. (Duel: audioplayers in
  low-latency mode asked Android for every used player's position on every
  frame, for good, since it never hears a sound end. Its
  `positionUpdater = null` stops it.)
- Start-up animations wait only for what the first screen needs, with a
  short cap. (Duel's intro stood still while every sound loaded.)
- Measuring a local web build: block every host but localhost and the
  engine's own (gstatic), or each run makes a user on the live server.
  Without a graphics chip compare old with new; the milliseconds mean
  nothing for a phone.
- Lock audit gains in with ceiling tests (reads/writes per server call,
  no frames requested at rest per screen, widgets rebuilt per change), so
  a regression fails the build.

## Flutter gotchas
- Flutter `Image` resets its frame state on a provider change even with
  `gaplessPlayback`: placeholder / frameBuilder logic must track "already
  shown" itself.
- Impeller dithers gradients with a fixed 8x8 pattern that bakes into
  exports as a dot grid; draw soft shading with `drawVertices` meshes.
- Shader tests: `flutter test --enable-impeller` (lavapipe) in CI; the
  Skia test backend rejects some constructs (uniform arrays with a
  computed index): use plain uniforms. What passes only under lavapipe
  stays Debug-only until a phone confirms it.
- Flutter 3.47+ Android page transitions: the default (predictive back,
  FadeForwards fallback) takes 450 ms and slides the previous screen under
  the finger, so taps feel ignored. A PredictiveBackPageTransitionsBuilder
  subclass at ~280 ms forward / 220 ms back fixes it; keep
  `android:enableOnBackInvokedCallback="true"` for the back peek.
- A `RepaintBoundary` saves recording a picture, not drawing it: Impeller
  and the browser work every path and clip out again each frame. Keep
  detailed art that doesn't change as an image (`Picture.toImageSync`),
  redrawn after the app returns from the background.
- Frame times arrive late, in batches: match them to what was on screen by
  `frameNumber`, and call a frame late by the screen's own rate (8.3 ms at
  120 Hz), not 16 ms.
- `MenuAnchor` and `showMenu` place a menu from its size on every frame,
  so one that grows open near an edge jumps. Lay it out whole, place it
  once, animate only the clip. (Duel's `context_menu.dart`.)
- `AnimatedSize` drops the old child at once and then closes an empty box.
  Keep the old child, fading, until it's shut (Duel's `Fold`).
- To check an animation, step it frame by frame in a widget test and
  compare where things are; tests that settle first never see a jump.
- AnimatedSwitcher's default layoutBuilder is a loose Stack: children can
  take their intrinsic size; give it a tight one when size must hold.
- A hidden spinner at opacity 0 still ticks: take it out of the tree.
- Dart AOT: a hot loop inside a big function with many live values runs
  ~3x slower (values spill to the stack); give each hot loop a small
  function of its own (`@pragma('vm:never-inline')`), and keep typed lists
  of one kind per loop (plain lists, not a mix with views).

## Docs as memory
- Keep CLAUDE.md and the lessons current and lean as you go, not at the
  end: a new strategy, a gotcha, a changed rule goes in the same session
  (docs-only commits need no permission and don't build). Prune what's
  stale or duplicated when you touch a file.
- A problem that has come up twice gets a lessons entry: never make the
  same mistake a third time.
- CLAUDE.md stays short: the rules for every session and a map of the
  docs to read per area.
- Every requested change gets a numbered changelog item, in each repo's
  own format.
