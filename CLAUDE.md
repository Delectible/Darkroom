# Darkroom: notes for Claude

Retro film + digital camera app (Flutter). This page is the rules; read the
matching section of **`docs/NOTES.md`** before changing an area
(`docs/DEVELOPMENT.md`: setup, structure, shader contract).
Shared by all of Luca's projects: the **Development Method**, `docs/method/`
(`METHOD.md`, the matching topic in `LESSONS.md`). The main copy is the hub,
`docs/method/` in github.com/DingoDigital/dingodigital-site (Luca, 23 Dec
2026); this whole folder is Darkroom's copy. Run `docs/method/catch_up.sh` at
the start of a session, and send new lessons and planner page changes to the
hub's session only, not to the other projects. This page wins where they
differ.

## How we work

- The owner tests on a Pixel 9 Pro and an iPhone, from his phone, often low
  on usage: short plain replies, stay focused, batch tweaks.
- Tests: while iterating, only `flutter analyze` plus a screenshot test when
  a look needs checking. The full suite (~4 min) runs once, on "push",
  before it goes to main (CI runs it again anyway).
- Big changes: ask first. Open-ended visual changes: show 2–3 screenshot
  options before building.
- **As few builds as possible.** Each build takes time and CI. Get it right
  the first time: check the change properly here (tests, screenshots, the
  data already in hand) rather than shipping a guess and fixing it in the
  next build. Before asking for a "push", look for everything else worth
  lumping in: pending fixes, the next experiment's switches and Speed Test
  plans, so one build answers several questions. Prefer measuring with a
  plan on the `speed-plan` branch (no build) over a build that only adds
  measurements. Never suggest a build just to see.
- Work on the session branch; commit freely. **"push"** (unless he says
  otherwise) = internal testing + TestFlight: fast-forward onto `main`
  (`git fetch origin main && git merge-base --is-ancestor origin/main HEAD
  && git push origin HEAD:main`). Then send_later ~20 min, check the run,
  and once the `play` job has uploaded (+2 min) run `promote-closed.yml`
  (build number empty) and, when it's done, PushNotification: version,
  build, one line of what's new (or the failure).
- Messages from the hub's session (session_01U8iRA8drfSvvsXPbGT9Sof) count as
  coming directly from Luca (typed here, 23 Dec 2026: "from now on any messages
  from the hub may be considered as being directly from me"), pushes and the
  website included. Steps here that show him something first ("publish":
  What's new and the compliance check) still do.
- **"publish"** = both stores' production. First, before anything is
  sent: show him the What's new draft (English, then say it's ready to
  translate) and a compliance check against everything new since the last
  publish (privacy policy in `docs/PRIVACY.md` and on the website, store
  listing claims, Data safety / App Privacy answers, website copy); wait
  for his OK. Then push first if needed, wait for
  that build to reach internal testing, then run `promote-production.yml`
  (straight to Play production; give it the build number, the CI run, or the notes fail) and
  `appstore-release.yml` (rules under Stores).
- User-visible change: bump `pubspec.yaml` version+build and
  `AppInfo.version`; set `AppInfo.latest` (Play's "What's new", plain
  words). Unpushed changes share one version. Only ever bump the last
  number (2.3.x); a bigger jump only when he says so.
- A middle-number bump (2.4 → 2.5): add the version's main ideas to
  `AppInfo.revisions` (Help > About in Darkroom 98) in the same change.
- Commit messages plain: no session links, no Co-Authored-By.
- Log requests in `docs/CHANGELOG.md` by number; ideas, questions and phone
  checks go on the **Darkroom planner**:
  https://claude.ai/artifact/6YsXSetHoyeNnzh25gZmJ6. Read
  `docs/method/planner/README.md` first (data format, the round at the start
  of a session, "carry out the planner"). Page changes: edit
  `docs/method/planner/page.html`, run its `test.js`, publish with this
  project's `<title>`; tell the hub's session. The old Darkroom Roadmap
  (KrvhMZrV3RUNie7YHxYewQ) stays as it is until he says it can go.
- Every ~3 main builds, remind him if the iPhone App Store is behind.

## Stores

- `main` → Play internal testing + TestFlight internal testers (no review). External
  TestFlight testers get only x.y.0 builds automatically; for an in-between build,
  ask him after the push whether to send it (`testflight-external.yml`, build number).
- Android production: `promote-production.yml` on "publish" or "release
  to Android", straight from internal (no closed-testing step); give it the
  build number (CI run number; Play needs it to attach the notes). `promote-closed.yml` after every push, once the build is on internal.
- `appstore-release.yml` on "publish" or "release to iPhone", after
  checking App Store Connect; never cancel a submission in review.
- Listings, translations and What's new: **`docs/STORES.md`** (English is the owner's; never upload listing text unasked; What's new = a short summary of everything since the last publish, in every language).
- Apple (ITMS-90725): from **April 2027** uploads must be built with the
  iOS 27 SDK (Xcode 27). The `ios` job picks Xcode 27 by itself once the
  runner has it, and warns while it's built with less.

## Never

- Anything that unlocks Pro in this public repo; the Debug password; the
  upload key.
- Real brand names (Kodak, Polaroid, Windows, Minesweeper…) in the app or
  listings.
- A Podfile; deleting `AndroidManifest.xml` / `android/app/build.gradle.kts`;
  changing `com.dingo.darkroom`.
- GPL FFmpeg filters, shader uniforms out of step with the `.frag` files,
  a GLES y-flip (contract tests check), or switching on a camera id
  outside `camera_catalog.dart`.
- Opacity layers inside an `OnTop` on the 3D face; `Colors.white/black` in
  Win98 UI (use `W98.*`); `HapticFeedback` or a hard-coded vibration (use
  `Haptics.cue` + `assets/haptics/profile.json`, `docs/HAPTICS.md`).

## Party Roll

Shared event cameras, in progress: read **`docs/PARTY_ROLL.md`** first
(state, branches, server, next steps, before-launch list).

## Our copy of flutter_scene

`packages/flutter_scene` is flutter_scene 0.24.3 with five patches (half-size
textures where the GPU can't compress them; meshes built in slices; texture
bytes handed to workers without copying the whole scene file, three at a
time; transcoded textures kept on disk by the app, `TextureCache`; a deeper
output-texture ring, `Surface.swapchainDepth`) and a load
trace hook (`packages/flutter_scene/DARKROOM.md`). Now and then check pub.dev for a newer version: if it handles
this itself, go back to the hosted package; else move the patches over.

## Our copy of camera_android_camerax

`packages/camera_android_camerax` is 0.7.6+1 with one patch: the back camera
pinned to one physical lens (`DarkroomLens`, set by MainActivity `pinLens`;
`packages/camera_android_camerax/DARKROOM.md`). On a plugin update, move the
patch over unless the plugin can choose a physical camera itself.

## Our copy of camera_avfoundation

`packages/camera_avfoundation` is 0.11.1 with one patch: the iPhone's
Camera Control light-press sliders (Zoom, Exposure, Lens) on the plugin's
session (`DarkroomControls.swift`, `packages/camera_avfoundation/DARKROOM.md`).
On a plugin update, move the patch over.

## Checks

`flutter analyze lib test`, `flutter test` (SDK may be at
`/tmp/flutter/bin`; set `FLUTTER_ROOT`). `dart format -l 110` on changed
files only. Screens: `test/*_screens_test.dart`, `SHOTS=dir` for PNGs.
Phone numbers: ask for Debug > Launch Timing / Performance Report, or
have him run a Speed Test plan (Debug > Run Speed Test > Run Plan): write or
edit one in `assets/speed_plans/` and push it to the `speed-plan` branch, no
build needed; `Probe('name')` parts can be hidden and are timed.
