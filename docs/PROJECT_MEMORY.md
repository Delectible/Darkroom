# Darkroom project memory (paste into Project settings > Memory)

## The owner
- Tests on a Pixel 9 Pro and an iPhone, from his phone, often low on usage.
- Short plain replies, one topic at a time, no long recaps. Results first.
- The repo's CLAUDE.md is the rulebook (push, publish, stores, never-do list). Don't repeat it here; follow it.

## Spending tokens and builds wisely
- As few builds as possible: check changes here first (analyze, a screenshot test, the data in hand). Before asking for "push", lump in everything else worth adding (pending fixes, the next experiment's switches, new Speed Test plans).
- Measure with Speed Test plans (`assets/speed_plans/*.json`, pushed to the `speed-plan` branch, no build needed) instead of builds that only add measurements.
- Full test suite (~4 min) only on "push". While iterating: `flutter analyze lib test` and the one relevant test.
- Read only the files a task needs. Grep first, read the relevant section, not whole files (several are 2–4k lines: camera_screen.dart, whole_body.dart, body_swap.dart, speed_test_run.dart).
- Delegate broad searches or web lookups to a subagent and keep only the conclusion.
- One or two threads at a time, not a swarm.
- Don't poll CI in a loop: schedule one check (~20 min after a push).

## Lessons learnt
- A widget between a `Stack` and its `Positioned` child turns into a grey error box over the whole screen in release builds (2.5.16 broke the camera that way). Wrappers such as `Probe` go inside the `Positioned`.
- Look before you diagnose: the 2.5.16 grey screen was first misread as a stuck cover. Read the code path and the logs before proposing a cause.
- The Speed Test's simulated finger gets no Android touch boost (processor or 120 Hz), so "after rest" lateness and 60 Hz rows may not happen with a real finger. Plans now have `{"by hand": {...}}` steps for real swipes.
- The Pixel holds the screen at 60 Hz while the camera runs.
- The CI iOS job is sometimes cancelled after 15 min for lack of a macOS runner: re-run the failed jobs (`gh api -X POST repos/delectible/darkroom/actions/runs/{id}/rerun-failed-jobs`).
- GitHub keeps every build as a release (APK + IPA, ~200 MB each). Run "Remove old builds" (`prune-releases.yml`, up_to = newest − 6) every few dozen builds, only when no Build run is in progress (it also deletes the artifacts those jobs need).

## Where things stand (6 Dec 2026)
- main = 2.5.20+213 (build 296). Live stores: Play production and the iPhone App Store are behind (iPhone on 2.4.8): remind him.
- Camera swipe smoothness (CHANGELOG 246–255):
  - Done: the strap is drawn from sampled points (was ~1.5–5.7 ms a frame, now ~1 ms); the 3D copy is gone (`Surface.swapchainDepth` = 4, a patch to our flutter_scene); probes cover each 3D render pass and draw calls.
  - Remaining costs: the 3D ScenePass (~1–2.4 ms a frame for two bodies) and the ResolvePass (~0.4 ms).
  - Next: he runs Run Plan > "Camera swipe by hand" on 2.5.20. It answers: real finger vs the test's; whether "strap half rate" or "3D half rate" helps real swipes; 3D draw calls per frame (whether merging meshes is worth it).
- Open questions for him: send in-between builds to external TestFlight? App Review test party code, App Privacy edits, listing changes (older items).
- Competitor noted: (Not Boring) Camera (iOS, 3D camera interface, LUTs, RAW, manual controls, $22.99 a year). Ideas: seasonal/collab film stocks, shareable body colours, lock-screen/widget launch.
