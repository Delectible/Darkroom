# Darkroom: detailed notes

The full hand-off notes (moved out of CLAUDE.md on 2026-11-04 so each
session loads less). CLAUDE.md has the rules and says when to read which
section here. Keep adding detail here, not to CLAUDE.md.

(How we work, the push/notify routine and the never-do rules are in
CLAUDE.md.)

## Where things stand (hand-off, 2026-11-12)

- **Shipped to `main`:** 2.2.3 (build 134), the bug batch: the "frozen
  viewfinder" (the digital screen's waking still left over the live
  picture: ViewfinderShutter.waking, dropped on complete or cancel; Camera
  Log says "unstuck: a waking still left up" if the safety net ever has to),
  flip shuts the viewfinder (CameraFlip), Win98 windows close by shrinking a
  snapshot, the rotate fade covers the whole app (UprightApp), a stock change
  to/from the ultra-wide fades (takesWidest), 2D stock label swipe area,
  quality manager (refresh missed past 30% late, severe window = 2 steps),
  corkboard notes go with their screen (Notes.show context, swipe / ×).
  Before it: 2.2.2 prints as real ageing paper (PaperWear,
  lib/core/processing/paper_wear.dart) + Mat / Snapshot frames; 2.2.1 videos
  stop 200 ms short of their end (StopShort: a clip running out froze the
  app); 2.2.0 the big 2.1.x feature set. CHANGELOG 64.x has every item.
- **Waiting on the owner:**
  - App Store search wording (name `Darkroom: Film & Retro Camera`,
    subtitle `Disposable, 35mm & instant cam`, keywords
    `analog,vintage,camcorder,super8,8mm,grain,y2k,ccd,digicam,old,photo,filter,effect,aesthetic,90s,cine`):
    on yes, add name.txt / subtitle.txt / keywords.txt to the meta dir in
    appstore-release.yml (fastlane deliver uploads them with the version).
  - Instagram kit offer (4:5 framed-print post template, film carousels,
    highlight covers); profile picture is docs/brand/instagram_profile.png
    (tool/brand/make_instagram.py). Owner's handle: @dark.roomphotos.
  - Saved prints' round corners sit on a dark "scanner bed": keep or square.
- **Ideas / checklist:** the Release Sweep artifact (CLAUDE.md) was updated
  2026-11-12 (v2.2.3); CHANGELOG 65.x (Toned ideas).
- **Tools found useful this session:**
  - Film looks on any photo, no phone: a tiny Dart main using
    FilmRenderer(FilmProfile.forStock(id)).render(...) (as
    tool/film_preview.dart does), `dart run` from the repo. Use the app's
    stock names in anything public (Vivid 100, Portrait 400, Golden 200,
    Night 800T, Chrome 50, Single-Use 27, Instant 600), never the real films'.
  - Live 3D preview on Linux (tool/live3d/preview.dart): needs
    `apt-get install libgtk-3-dev libjson-glib-dev`, a copy of the repo
    with shaders/ and flutter_scene_generated/ too, `flutter create
    --platforms linux --project-name darkroom .`, Flutter GPU on in
    my_application.cc; `cmake --install` puts the binary at
    /usr/local/darkroom. The scene loads after ~12-15 s (add a WAIT). Model
    materials must be changed before `scene.add(node)` (LiveBody), or they
    don't take.
- **App Store:** 2.3.0 sent to App Review on 2026-11-13 (appstore-release.yml,
  run 208's build; releases itself once approved). Before it: 2.2.0 (build
  191, live 2026-11-08), 2.0.3. Newer builds only on TestFlight until the
  owner says "release to iPhone".
- **Google Play:** production access granted 2026-11-16 (refused on
  2026-11-01, "needs more testing"; closed testing got it there). Production
  releases go out on "publish" (both stores) or "release to Android":
  `promote-production.yml` (Actions tab, by hand) promotes a build already
  on internal testing straight to production, optionally as a staged
  rollout. Internal testing still gets every `main` build; closed testing
  (`promote-closed.yml`) is skipped unless the owner asks.
- **To verify on the owner's phones (not possible in the cloud):** digital
  3D skins swapping in (grip has its own normal map: the desktop preview
  can't draw the digital model), Performance Report numbers (launches, frames,
  memory, 3D quality) and the Speed Tests switches from the Pixel 9 Pro and the iPhone, the CRT bulge on the
  Start menu, FLIP on the digital body.
- **Open ideas:** CHANGELOG 58.x (request the film from the lab: Pro,
  strip or whole roll, negative or scan; collage; more camera settings;
  fish-eye; digital effects; double exposure) and 59.7. The checklist
  artifact (CLAUDE.md) mirrors them.
- **Desktop 3D preview tips:** `tool/live3d/preview.dart` builds in a copy
  of the repo (cp lib/assets/tool/hook/pubspec into it; `flutter create
  --platforms linux .` there, enable Flutter GPU in
  `linux/runner/my_application.cc`, set the window to 1280x2856 for
  Pixel-size shots). Run under Xvfb with WAIT=12+ (the scene loads after
  the default 4 s); screenshot with ImageMagick `import -window root`.
  Handy env in a local patch: FINISH, RSCALE (renderScale), LOWQ.

Map: launch = "Build & release pipeline" (LaunchCurtain, LaunchTimer);
film engine = "Film engine"; Free/Pro = "Free and Pro"; camera UI, 3D
bodies, skins = "UI"; corkboard, darkroom, projector = "Film Mode";
Darkroom 98 = "Digital Mode"; landscape = "Things that bite"; tour and
How it works = "First run"; art = "Art"; backlog at the end.

## Build & release pipeline

- Pushes to `main` (only when the owner asks) build; work branches don't.
  Don't push half-done work to `main`.
- Push to `main` → `.github/workflows/build-apk.yml` builds the APK/AAB (the
  AAB goes to Play, never published) and an unsigned `Darkroom-N.ipa`, and
  publishes under **Releases** (`build-N`) the .ipa plus, from version 2.0
  on, the .apk (earlier versions have no limits, so no public APK). Workflow
  artifacts live one day (public repo: anyone signed in can download them).
  `prune-releases.yml` (by hand, input `up_to`) deletes old releases, their
  files and all artifacts. The repo is public: never put anything in it
  that unlocks Pro.
- iOS build runs on a macOS runner. On a private repo it only runs if the
  commit message contains `[ios]` or the workflow is started by hand (Mac
  minutes cost 10x). The .ipa is unsigned; the owner signs and installs it with
  Sideloadly + a free Apple ID (expires every 7 days).
- iOS: deployment target 15.0 (patched into the generated Xcode project by
  CI). Every plugin is a Swift Package, so there is **no Podfile**: adding
  one makes Flutter run CocoaPods and the build dies with "sandbox is not in
  sync with the Podfile.lock". CI ad-hoc signs the frameworks and app
  before zipping the .ipa (Sideloadly's signer fails on never-signed
  FFmpeg frameworks). On `main`, once the App Store Connect secrets exist
  (APPSTORE_KEY_ID, APPSTORE_ISSUER_ID, APPSTORE_KEY = the .p8 text, Admin
  role; APPLE_TEAM_ID), the same job archives unsigned (signing at archive
  time wants a registered device) and the export signs for the App Store
  (`-allowProvisioningUpdates` + the API key, cloud-managed cert; iPhone only) and uploads to
  TestFlight; CFBundleVersion = run number. `ios/` holds only Info.plist,
  AppDelegate.swift, the AppIcon set and the launch screen
  (`Base.lproj/LaunchScreen.storyboard` + `LaunchImage`: the rabbit on
  #0E0E12); CI generates the rest. Android's launch screen is ours too
  (`res/values*/styles.xml`, `drawable*/launch_background.xml`, v31
  splash attrs): dark, never white.
  Developing never needs the app running: prints store an absolute
  `ready_at`. Android re-arms notifications with WorkManager; iOS schedules
  them ahead (`scheduleIosBatches`) and holds a ~30 s background task while
  shots are still processing (`BackgroundTime`, channel `darkroom/background`
  in AppDelegate.swift). Android freezes a backgrounded app within seconds,
  so leaving with shots processing starts WorkManager `darkroom.finish`
  (`keepDeveloping`), which keeps the process awake while the app's
  `DevelopHeartbeat` file beats (develops film stills itself if the app was
  killed). With "Alarms & reminders" (SCHEDULE_EXACT_ALARM, optional:
  onboarding + Settings, `exactAlarmsProvider`) the next developed card is
  also an exact alarm (`scheduleNextDeveloped`, id 4101) and the Live Update
  ticks are exact (`DarkroomWidget.tickLive`, rationed by standby bucket).
  flutter_local_notifications' scheduled receivers must stay in the
  manifest. No battery-optimisation prompts on either.
- `android/` and `ios/` only contain the files we customised. CI runs
  `flutter create --org com.dingo --project-name darkroom --platforms android .`
  to fill in the rest (it never overwrites existing files, but it does
  re-resolve dependencies past pubspec.lock, so CI restores the lock and
  runs `flutter pub get --enforce-lockfile` after it, then fails the build if
  the lock still differs: an unpinned
  shared_preferences_android 2.5.0 once hung the app at launch). Don't delete
  `AndroidManifest.xml` or `android/app/build.gradle.kts`.
- `applicationId` / `namespace` = `com.dingo.darkroom` (the id registered on
  Google Play; was `com.darkroom.darkroom` until 1.3.16); must match the
  package of `MainActivity.kt` (ours, in the repo: gesture channel).
- **Google Play** is the main way the owner installs now (internal testing
  track). The `play` job in the workflow uploads every `main` build's .aab
  (secret `PLAY_SERVICE_ACCOUNT_JSON`, repo variable `PLAY_RELEASE_STATUS`,
  default `completed`). Play's "What's new" = version + **`AppInfo.latest`**
  (`tool/play/whats_new.py`).
  **External TestFlight** (approved 2026-10-24): the `testflight` job
  (`tool/appstore/testflight_external.py`, App Store Connect API) waits for
  Apple to process each main build, sets "What to Test" from
  AppInfo.latest, adds it to every external group and submits beta review
  when Apple wants it (up to an hour; the run finishes after it).
  **App Store** (once the first version is approved): every main build is
  on TestFlight; `appstore-release.yml` (run by hand or by Claude when the
  owner says "release to iPhone"; input `build`, empty = newest) submits
  it to App Review as a new version with "What's new" from AppInfo.latest
  and auto-releases on approval (fastlane deliver, the App Store Connect
  key secrets). It never cancels a submission already in review (input
  `replace_pending`, off by default): on 2026-10-27 it did, pulling 1.8.3
  out of the queue for 1.9.8. Check App Store Connect before running it.
  Pushes to `main` only reach TestFlight (its own beta review), never the
  App Store queue. **Remind the owner every ~3 main builds** that the iPhone
  App Store is behind if it hasn't been released since.
  **Closed testing** (for other testers) is the slow path: the
  `promote-closed.yml` workflow (Actions tab, run by hand) promotes a build
  already on internal testing to the closed track (`alpha`), which Play
  reviews. Internal testing stays the instant path for the owner.
  The store listing (title, descriptions, icon, feature graphic) lives in
  `fastlane/metadata/android/en-AU/`, as a reference only: since 2026-10-30
  the owner edits the listing himself in the Play Console (the same wording
  on the App Store), so the Console is the real copy. `play-listing.yml`
  (fastlane supply, same service account) runs only by hand and would
  overwrite the Console: never run it unless he asks. Screenshots aren't in
  the repo. Privacy policy for the listing: `docs/PRIVACY.md`.
- Release builds are signed with the owner's **private upload key** (alias
  `upload`), which CI decodes from the repo secrets `ANDROID_KEYSTORE_BASE64`
  and `ANDROID_KEYSTORE_PASSWORD`. Never commit it. Without the secrets
  (local builds) they fall back to the public test key
  (`android/app/darkroom-test.jks`), which won't install over a
  private-key build. versionCode = CI run number. CI also builds
  `Darkroom-N.aab` for the Play Console internal testing track (Play App
  Signing; once installed from Play, the phone only takes updates from Play).
- Manifest has `android:allowBackup="false"` (a reinstall starts clean;
  Auto Backup's 25 MB cap only restored part of the prints).
- Manifest already has `tools:replace="android:maxSdkVersion"` on
  `WRITE_EXTERNAL_STORAGE` (merger conflict with camera_android_camerax).
- Checks: `flutter analyze` and `flutter test` (CI runs both and won't
  publish a release unless they pass). If the session has no Flutter SDK,
  just push and read the GitHub Actions result. `pubspec.lock` is committed.
  Start-up runs under a 25 s watchdog (main.dart `_StartupFailed`): a hang
  or throw shows the step and a copyable report instead of the splash.
  The first frame is `LaunchCurtain` (app.dart builder,
  `core/startup/launch_curtain.dart`): the launch screen's rabbit plus a
  line of chatter (`LaunchCurtain.lines`, never the same twice running,
  `PrefKeys.launchLine`), held until `_ready` (camera session open, look
  shaders + LUT/grain loaded, the 3D camera in hand with Fancy graphics,
  450 ms since the session opened (counted while the rest loads); or the
  tour / a pushed screen / no permission; then 200 ms more so the 3D camera
  and stream have drawn), min 1.0 s, max 9 s, polled every 50 ms, then
  faded out (600 ms: at 400 ms, with work landing on it, it read as a cut;
  2.0.9: 0.3 s min, 150 ms hold, 300 ms fade, see Measuring). Launch speed (2.0.6): nothing heavy runs before `runApp`;
  the 3D bodies load alongside the camera opening (main.dart kicks
  `wholeArtProvider`), on the first run only once the welcome tour is up
  (`OnboardingScreen.initState`; `_toured` lets them land before the
  camera shows); WorkManager starts after the first frame
  (`WorkmanagerDevelopScheduler.ready`); the notification launch payload
  is read after it. Also started before `runApp` (onboarded only): the
  camera list (`CameraSessionController.prefetch`, starts CameraX), the
  look's shaders, LUT and grain. After the curtain (`LaunchCurtain.gone`):
  the other 3D camera (`loadRest`), capture recovery / orphan sweep /
  darkroom reschedule. System UI calls and Android exit-reason reading
  aren't awaited. `LaunchTimer` (core/diagnostics) marks each step;
  Debug > Launch Timing shows the last 5 launches (`PrefKeys.launchTimes`). Android
  12+'s splash fades into it (MainActivity `setOnExitAnimationListener`);
  the splash shows `drawable-*/splash_rabbit` (the same 96 dp rabbit on the
  288 dp splash canvas, `make_icons.py`), so nothing moves at the hand-over.
- UI checks without a phone: `test/*_screens_test.dart` pump screens at
  Pixel 9 Pro size (fail on overflow); `SHOTS=dir FLUTTER_ROOT=<sdk>` also
  saves PNGs with real fonts. `camcorder_osd_ffmpeg_test` runs the camcorder
  filtergraph through a desktop ffmpeg when one is installed.

## Stack

Flutter 3.50 (Dart 3.14; CI pins the exact version in build-apk.yml),
Material from the `material_ui` package (out of the SDK since 3.50:
`package:material_ui/material_ui.dart`, never `package:flutter/material.dart`),
Riverpod 3, `camera` (CameraX; zero shutter lag on where supported), `ffmpeg_kit_flutter_new_min`, `sensors_plus`,
`gal` 3, `workmanager`, `flutter_local_notifications`, sqflite (schema v2,
migrates itself). `shared_preferences_android` is held at 2.4.28
(dependency_overrides: 2.5.0 hung release builds at launch).

## Things that bite

- **Android builds need Java 21** since Flutter 3.50 (AGP 9.3.1's lint
  crashes on 17 with NoSuchMethodError List.removeLast). The app's own
  jvmTarget is 17; only the build JDK moved.
- **promote-closed.yml: leave the build number empty.** With a
  version_code fastlane said "Track 'internal' doesn't have any releases"
  (2026-11-12, build 136); empty (the newest internal build) worked.
- **The CRT bulge freezes route animations.** CrtWarp draws a still of
  the screen over everything while its route goes back (the filter doesn't
  move with a sliding page). A route whose screen stays put (a window
  zooming on the monitor) needs `ExplorerMonitor(inPlace: true)`, or its
  close animation is hidden under the still. Tests have no shader filters,
  so only a phone shows it.
- **FFmpegKit "min" is the LGPL build.** GPL filters (`boxblur`, `eq`,
  `hqdn3d`, `drawtext`, …) don't exist and make the whole filtergraph fail
  with "Error initializing complex filters". `test/look_and_shader_contract_test.dart`
  has a deny-list; keep it passing (`avgblur` instead of `boxblur`, etc.).
- **Shader uniform layouts** in Dart must match the `.frag` files exactly
  (float order/count, sampler count). The same test checks it.
  `shaders/film.frag` takes 3 samplers: camera, LUT, grain.
- **No GLES y-flip in the shaders.** Since Flutter 3.45 the engine already
  hands `ImageFilter.shader` its input upright on GLES; the old
  `#ifdef IMPELLER_TARGET_OPENGLES uv.y = 1 - uv.y` (still in the dart:ui
  docs) flipped the viewfinder on GLES phones (Galaxy S10+; Pixels use
  Vulkan). The contract test forbids it.
- **Landscape screens (1.5.1)**: routes with `settings:
  UprightApp.landscape` (corkboard, print viewer, projector with the deck
  beside the screen, Darkroom 98 and its viewer) really rotate the app
  once they've slid in and the phone is sideways (`UprightApp` in
  `core/device/upright.dart` calls `setPreferredOrientations` with the
  accelerometer's orientation, so it works with auto-rotate off); back to
  portrait as they slide out, so they slide in/out in portrait, following
  the swipe. The camera (home) is wrapped in `PortraitLock` so it keeps
  its portrait layout underneath. On push, heroes make the route offstage
  for a frame and its animation reads "completed": ignore that (test
  `upright_app_test`). No pop: each landscape page is wrapped in
  `UprightPage`, which lays it out turned (RotatedBox) while the app is
  still portrait and the phone is sideways, so it slides in already
  landscape; MainActivity sets ROTATION_ANIMATION_CROSSFADE so the real
  rotation is invisible (JUMPCUT and SEAMLESS both showed the last portrait
  frame turned for a frame or two: a flash as the page landed). Camera Shop
  and How it works are landscape pages too. Turning the phone while such a page is up fades
  it out (`UprightApp.veil`; it keeps its layout via `UprightApp.held`),
  turns the app, and fades it back in once the size settles
  (`didChangeMetrics`). Only with auto-rotate on (`AutoRotate`, channel
  `darkroom/rotation`, Android setting + changes); iOS (null) asks for
  portrait + landscape and lets the system turn within its lock. iOS
  Info.plist allows landscape. Turned, the system bars hide
  (immersiveSticky; on Android always, `UprightApp.systemUi`). Win98: the window
  sits on a strip of desktop; the monitor bezel (`ExplorerMonitor.bezelOf`) takes the system
  insets (status bar, gesture strip; landscape 24 dp sides for the cutout
  and the rounded corners, 4 dp top/bottom; the image viewer opens inside the same monitor,
  zooming in on its screen), `Win98Scale.factorFor` keeps 420 dp of height (short phones
  scale down); the big Transfer bar is dropped. `explorer_screens_test`
  runs portrait + four landscape phones.
- The app is **portrait** everywhere else. Landscape is detected with the
  accelerometer (`lib/core/device/physical_orientation.dart`); icons rotate in
  place (`Upright` / `UprightBox`) and photos are saved upright. UI reads
  `uprightOrientationProvider` (always portrait while Android's auto-rotate
  is off, so nothing turns); only capture and the Super 8 framing read
  `physicalOrientationProvider`. The print viewer puts its buttons in a
  column on the right in landscape.

## Film engine (`lib/core/processing/film/`)

Each stock is a film model baked into a 33³ 3D LUT (log shaper, per-channel
curves, hue tweaks, split toning). The same LUT drives the live GPU preview
(`shaders/film.frag`), the CPU renderer for stills, and FFmpeg `lut3d` (.cube)
for video. Plus a tileable grain texture, halation and exposure drift.

- Stock ids: `ektar100`, `portra400`, `hp5plus400`, `polaroid600`, `super8`
  (ids name the emulsion each look is modelled on; code only). On screen
  they're **Vivid 100, Portrait 400, Classic 400, Instant 600, Super 8**:
  never show real brand names (Kodak, Ilford, Polaroid, Windows,
  Minesweeper...) in the app or the store listing (1.4.3 trademark pass).
- Film stills capture at the sensor's full resolution (`CaptureQuality.high`
  = `ResolutionPreset.max`; CameraX keeps the preview preview-sized),
  output capped at 8192 (35mm) / 3072 (instant); ~4x the processing of the
  old 1080p stream (runs in the isolate while the print develops).
- Grain (`grain_field.dart`) is a Boolean model: thousands of tiny
  overlapping grains + sparse clumps, crisp (not blurred noise), dye layers
  mostly shared. Drawn at >= 1 px; finer grain is drawn fainter
  (`FilmSpatial.grainTexel`), so preview and small exports read like the
  photo seen at that size.
- Grain strength scales amount and size: weak 0.4x / 1.35x finer, normal,
  strong 2.4x / 0.55x (coarser). Set **per film stock, only in the settings
  menu** (each stock folds up to its name; the arrow opens it). When not
  "normal", the carousel shows a small tag. Digital cameras
  have no grain setting.
- Ektar 100 (clean, punchy), Portra 400 (the obviously-film stock: soft,
  green-teal shadows, cream highlights, visible grain) and HP5 (neutral,
  deep blacks, heavy grain strongest in the highlights via
  `FilmProfile.grainHighlights`, uniform `uGrainHi`) are tuned against
  the owner's reference scans; `grain_calibration_test` pins their Normal grain
  to the scans (Ektar ~0.0076, Portra ~0.034 in the scans but ~0.02 since
  1.9.5 at the owner's call, HP5 ~0.025 mid / ~0.055 bright).
- Developing process (stills only, `FilmProcess` in `film_process.dart`,
  one per stock on `FilmProfile.process`): the camera meters the frame
  itself (centre-weighted log average vs `meterKey`, weight `meter`), plus
  the frame's drift and the roll's `Development` (stock + 5am day:
  contrast, density, lab tint; `Development.rollSeedFor`). The scan fixes
  `scanFix` of the error; the curve sees the rest, and the full error
  drives fog / tint / grain (under) and pastel / warmth / finer grain
  (over). Grain = crystal part (noise in the shaper's log exposure, before
  the LUT) + dye part (after), coarser in the shadows, per-layer cloud
  sizes; `grainGain` calibrates stills to the scans (the viewfinder keeps
  `grainAmount`). Halation = core + wide skirt (`halationSpread`), `bloom`.
  Portrait 400 (1.9.2) is *made of grains* (`GrainFormation`,
  `grain_formation.dart`): crystals develop into soft round dye clouds and
  the scan inverts the density, formed in strips at the film's resolution
  (`frameHeight` = short side, Weak/Strong scale it and the crystal count)
  and scaled up; detail stops at the grain. It replaces the texture grain
  for that stock (calibration test still pins it); the app throttles it
  (`throttle: 0.25`; half the cores develop at once, at most 4,
  `CaptureProcessor.maxWorkers`; the shot due out soonest goes first;
  Debug > Development Stats: `DevelopStats`, all time + since reset;
  over 20% late after 10 shots = a one-time lab note, `slowPhoneNote`). Instant 600 too (1800 px, smooth); while an instant
  print is still processing the darkroom shows it developing on the raw
  photo (`_instantPicture`). Since 1.9.5 every film is: Ektar 4200 px /
  165 crystals (fine, ~0.0078), Velvia 4600 / 330 (finest), Gold 2800 / 36 (scans ~0.020 bright),
  Night 800T 2400 / 12 (scans ~0.025 bright), Single-Use 2200 / 10, HP5 mono 2600 / 11 with
  `speed: 3` (grain heaviest in the highlights), Epic 70 video plates 3200 / 24.
  Since 2.5.22 crystals come in two sizes (`clumps`: big fast ones with
  bigger clouds and clumpSize² the dye, so shadows clump and light tones
  stay fine; `clumpTint` a faint two-tone colour per stock) and `tone` sets
  the strength in the darks / mid-grey / light tones; Night 800T is the
  grainiest (~28 on `_grain_survey`'s scale) and crystals/tone per stock
  were refit to it (CHANGELOG 262).
  2.6.4: Instant Square and Snapshot 27 have no clumps (at the instant's
  low formation size they enlarged into splotches; CHANGELOG 283). The
  instant is near grainless (`crystals: 400`) and gets `dyeSoftness`, a
  light two-box blur before the film (stills only): its look is soft dye,
  not grain over a sharp phone picture. Don't add clumps back to either.
  Film speed (1.9.5): `sceneEvOf` reads the scene's EV from the phone's
  EXIF; `FilmProcess.iso` + `darkLimit` (the camera's widest aperture at
  its slowest shutter) give `underFor` stops under (no flash); formed grain
  is exposed by the full error and the scan pulls it back (`negGain`).
  Muddy darks (`FilmProfile.shadowMud`): shadows lose colour toward the
  stock's green/teal `shadowTint`, light tones stay clean. Tungsten film
  (`FilmProcess.daylight`, Night 800T): cool/cyan gains in bright scenes
  (EV >= 12), none under lamps (EV <= 8).
  Single-Use 27 has a plastic lens (`FilmProfile.lens`, `PlasticLens`:
  barrel, colour fringes, soft corners, highlight roll-off; stills only).
  Formation blurs coarse clouds with 3 boxes, fine ones (sigma < 1.6)
  with the Gaussian (boxes print single grains as squares).
  `FilmRenderer(nominal: true)` = none of it (tests); `EV=` in
  film_preview forces an exposure.
- Defects (`film_defects.dart`): developed stills only (never the
  viewfinder), rolled per frame from the shot's seed: a few dust specks
  (white on negative, dark on instant), sometimes a hair, a faint scratch
  along the film's long side, rarely a warm light leak from a long edge.
  `FilmProfile.defects` sets how often (Portra/HP5/Polaroid 1, Ektar 0.6,
  Super 8 0). Instant film (`negative: false`) gets chemistry flaws instead:
  pinprick sparkles, a little dark dust, milky streaks up from the rollers,
  a ragged undeveloped band along an edge, a fogged corner.
- Polaroid 600 is tuned against the owner's scans: cream highlights capped well
  below white, navy-teal shadows, very muted colour. The frame is off-white
  (`InstantFrame.paper`) with an embossed pebble texture (`PaperTexture`,
  a seamless tile drawn by `InstantPrint` on screen and baked into exports). Look
  iteration: `dart run tool/film_preview.dart out.jpg photos...` (env STOCKS,
  GRAIN, RES, CROP=1 for 1:1 crops).

## Film Engine 2 (`lib/core/processing/fe2/`, 2.6.5; the default from 2.6.8)

The new film engine for photos (video stays on the old one), ported from the
Film Lab (`tool/film_lab/README.md`, reference); on the CPU by default from
2.6.8: Debug > Film Engine 2 (CPU / GPU / Off; saved, `PrefKeys.fe2`). A shot taken with
it on carries `PhotoJob.fe2` (and the light, `PhotoJob.light`).

- Pack: `assets/film_engine/fe2.json` (lab `bake.py`). App stock ids map to
  the pack's in `Fe2App.stocks`. Grain setting: ×0.6 / 1 / 1.6 grain size.
- Size: the frame is cut to the stock's scan size (2000 px short side, 1600
  instant, 1500 single-use) before the film, not the old 8192 cap.
- Flow (`Fe2Engine.develop`): isolate (`Fe2Photo.front`: load, crop, lens,
  leak, flash; the meter on a small copy, which also renders a reference
  picture) -> main isolate (GPU: `Fe2Program` on `Fe2GpuDevice`, ~45 float
  passes, one shot at a time) -> isolate (`Fe2Photo.back`: check, else CPU;
  then the rim, date, file). The background worker has no GPU: all CPU
  (`Fe2Photo.run`).
- The Colour filter glass is part of the engine (not `FilterGlass.apply`).
- Light: the phone's white balance at the shutter (`WhiteBalance`: iPhone
  gives kelvin; Android the viewfinder frame's gains through the sensor's
  colour matrices, camera plugin patches), else a guess from the EV.
- Safety nets: the GPU check (`Fe2Probe`: float targets, every stock against
  the CPU) once per app version and pack, saved (`PrefKeys.fe2Probe`; a check
  the app died in counts as failed); low-RAM phones and frames over ~900 MB
  of float images go to the CPU; a GPU picture over 30 s, or off the meter's
  reference picture (`Fe2Check`: 8×8-block means, mean ≤ 6 and worst ≤ 34
  levels; real renders 0.3–2.4 / 5–17, a wrong channel, half-black or 80%
  frame 10+ / 50+), is made again on the CPU; two such and the GPU is off
  until the next version (Debug: Check GPU). Film Engine 2 failing outright
  falls back to the old engine on the same frame. Each shot's path and times
  are in the Debug window (copy to send).
- GPU facts that bit: uploads premultiply by alpha (the noise tile is
  uploaded 1024×2048 with alpha 1), unused uniforms and samplers are stripped
  and shift the indices (every one used; contract test), samplers can't be
  function parameters (macros), float readback needs Impeller.
- First phone test (2.6.5, Pixel 9 Pro, Dec 2026): the GPU check passed at
  64x48 but every 2000x3000 shot came back far off (58-77 levels; the CPU
  remade them, 34 s each) and the GPU switched itself off. Full size
  matches here (Impeller on SwiftShader). Debug > Film Engine 2 > Size Test
  (`Fe2SizeTest`) finds the size where it starts and the first pass that
  goes wrong on the phone (read through `peek.frag`: a readback divides
  colour by alpha), and tries the frame with nothing freed early. It also
  copies a plain float image at each size (does a big float target hold its
  numbers at all?) and runs the last real shot again (`Fe2Engine.lastShot`,
  kept in memory), pass by pass if it fails. Isolate work there is in
  top-level helpers: a closure inside `run` carried the Debug window's
  callback and couldn't be sent (2.6.5 build 307).
- Second phone test (build 308): the Size Test showed timing, not maths:
  a plain float copy came back as garbage at small sizes and exact at big
  ones, the same 300x400 frame was right with nothing freed early and
  wrong otherwise, and in the pass-by-pass check only the first image read
  per batch was right. The Pixel's GPU (Vulkan) samples uploads and passes
  before they are written. So the app's device is `careful`: each pass
  finished (a one-pixel read) before the next, and every upload (source,
  floats, the noise tile) read back until it holds what was sent. The saved
  GPU check carries `/g2`, so phones that switched the GPU off check again.
  If careful isn't enough on a phone, strict mode (`thorough`: each pass
  also read back in full, a few seconds slower) comes first: the GPU check
  tries it before failing, and the first rejected picture switches to it
  (saved); only two more rejects there turn the GPU off. The Size Test
  runs every size three ways (queued | careful | strict) and checks pass by
  pass in careful mode, reading each pass as soon as it's done.
- Third phone test (build 309, Pixel 9 Pro): careful fixed it. GPU check
  passed (3 levels); 4 shots at 2000x3000 all on the GPU (2.6-3.1 s, check
  0.5/6); Size Test queued wrong 7 of 8, careful and strict 0 (strict ~3x
  slower, not needed there). Shots still took 20-27 s end to end: the
  front half alone was 4.7-5.6 s.
- Where the time goes (build 309 log): 4 shots started together (the
  darkroom timer), the first also ran the one-off GPU check (10 s), the rest
  queued on the GPU lock (~3 s each). One shot alone: front ~5 s, GPU ~3 s,
  back ~2 s. Here (x86, 12 MP capture): decode 0.5 s, front 1.2-1.5 s
  (measure ~0.6), back 0.3-0.45 s (JPEG encode 0.3). The log now splits
  front (load), GPU wait, back (film, file); small GPU passes (< 1 MP) no
  longer wait for a screen frame (test shot GPU 2.1 → 0.7 s).
- Slow frames (`Fe2Jank`, in the Debug report): frames over 16 ms on the
  UI or raster thread, counted by what was running (front, waiting for the
  GPU, GPU, GPU check, back, 3 s after, old engine), from FrameTiming
  mapped onto our clock (smallest report gap).
- Build 310 report (one print at a time): few slow frames, but single
  raster frames of 384 ms at the end of the GPU stage and 174 ms after.
  A GPU job can't be interrupted, so the screen's frame waits behind any
  long one: a whole 6 MP readback, and each full-size pass (blurs are the
  slowest, ~5x the others under lavapipe). Now (`Fe2GpuDevice.bands`,
  `strips`): passes of 2 MP or more are drawn in ~1 MP bands (the same
  shader moved up into a shorter target; `FlutterFragCoord` is the pass's
  own, so shaders are unchanged), each finished, a screen frame between,
  then copied 1:1 into one picture (bit-identical, GPU test); the upload
  check reads eight 8-row strips; the result is read back in ~1 MP strips
  with a frame between. Debug > Film Engine 2 "Split: All / Reads / Off"
  compares; each shot's note lists its slowest GPU steps (`steps`).
- Build 311 (Split All, four prints at once): on the Pixel the row-strip
  upload check never matched and banded pictures came out 16-37 levels
  off (exact under lavapipe; not found why), so the GPU turned itself off;
  raster still 412 ms. Split Off, one print at a time: worst frame 66 ms,
  the slowest steps full-size blurs (50-105 ms), then halation, develop,
  lens2. So: Split is Off by default (Debug only); Engine 2 prints develop
  one at a time (`Fe2Engine.develop` chains them: front, GPU and back of
  the next wait); blur weights are worked out once per pass in Dart
  (`Fe2Program.blurUniforms`, plain uniforms uW0..uW18: SkSL rejects a
  uniform array with a computed index) instead of an exp() per tap per
  pixel (GPU tests ~30% faster, same pictures).
- Build 312 (one at a time, four shots in 16 s, indoors): still a 629 ms
  raster frame on the GPU/back boundary and a 203 ms build frame; the
  first shot's passes ~2.5x slower than the rest (warm-up or heat). The
  timings can't say which step, so the report now lists the worst frames
  (over 50 ms) with the steps that ran then (`Fe2Jank.step`: each pass and
  its wait on the GPU, upload, upload check, read back, front, back, and
  the 150 ms after a shot's pictures are freed).
- Cleanup (2.6.7): the experiments that served their purpose are gone:
  Split (bands / strips: wrong on the Pixel), the "At once" row (Engine 2
  is always one at a time), and the Size Test (`fe2_size_test.dart`; real
  shots and the per-shot check now cover big sizes). Debug > Film Engine
  2 is the mode switch, Check GPU, the report and Copy. The old engine
  stays: it is still the default, the fallback when the GPU or Engine 2
  fails, and what the viewfinder and video use.
- Build 313 report: the worst frames (552, 520, 264 ms raster) all ran
  while a shot's pictures were freed (~450 MB of float pictures at once,
  and big frees between passes). Now big pictures are freed one per
  screen frame (`Fe2GpuDevice._retire`), small ones at once.
- Engine 2's one-at-a-time line (`DueGate`) lets the print due out of the
  darkroom soonest go next, like the capture queue: an instant shot after
  a roll's frames no longer waits for all of them.
- Build 314 report: freeing big pictures one per frame didn't help: each
  single 2000x3000 free (and the final read back next to it) still came
  with a 550-720 ms frame. Debug > Film Engine 2 > Memory Test
  (`Fe2MemoryTest`) makes, reads and frees pictures (6 MP float, 6 MP
  8-bit, 1.5 MP float; three times each; one freed 3 s later; three freed
  at once) and gives the worst frame during each step, to find which one
  holds the screen and whether size or format matters.
- Memory Test on the Pixel: every step alone under 25 ms, so the freezes
  need a real shot (the owner is on the corkboard then, not the camera).
  A CPU-only run counted no frames at all: `Fe2Jank` maps the engine's
  frame clock (stops while the phone sleeps) to ours by the smallest gap
  seen, which went stale after a sleep; now a gap 5 s over it starts
  again. Until that build: reopen the app before a test.
- 2.6.8: the default, on the CPU. GPU mode shares the screen's own drawing
  thread, GPU queue and allocator, so a 6 MP float chain there always costs
  frames (worst 335 ms on the Pixel, freeing and reading back), while CPU
  prints (17-20 s each in isolates) never touched the screen. GPU stays in
  Debug for tests. `DueGate` has slots: CPU runs up to 2 at once
  (`Fe2Engine.atOnce`; fewer with little RAM), GPU one; a free slot always
  goes to the print due soonest.
- 2.6.9 (2.6.8 Pixel report): four CPU prints at once took 150-210 s each
  against 35-60 s alone (one after another would have been sooner), and
  frames up to 901 ms (build) while they ran. On a 4-core x86 box four at
  once scale fine (13 s alone, 13-15 s each), and reusing the float
  buffers changed nothing there, so it is the phone: few fast cores,
  shared memory bandwidth and heat. Now at most 2 on Android; the iPhone
  keeps `maxWorkers` (3 at once there: 8-19 s each, smooth). `tool/fe2_load_check.dart`
  times N prints at once and the main isolate's worst stall.
- 2.6.9 speed (same pictures): the CPU blur adds each pair of taps either
  side before one multiply (pixel-identical; 5.7 -> 4.1 s of blurs a
  print on x86). Grain fields come from a copy of the noise tile blurred
  once per size, around the tile's wrap (`Fe2CpuDevice.grainField`; the
  blur and the shared/own mix are linear, so the same field; only the
  outer ~12 px differ, no clamp at the frame's edge; the GPU keeps its two
  passes). A Soft 400 print: 13.9 -> 10.0 s on x86.
- A new saved key goes in `PrefKeys.all` too, or reading it throws
  (2.6.9 lost every photo to that; `test/pref_keys_test.dart` checks).
  Tests that leave `Fe2Engine.prefs` null don't see it: use the real
  allowlist where a photo's or a window's whole way is tested.
- 2.6.10 Night 800T halation (stocks.py `halation`, per layer R/G/B, and
  `halation_um`): 1.5 / 0.25 / 0 at 130 um, the owner's pick. The green
  share sets the colour: raised along with the red, the glow turns yellow.
  It is added for all light, not only highlights, so strong values lift
  the whole frame (the 4x trial hazed a city view).
- 2.6.15 the glow's source (stocks.py `halation_all`, `halation_from`,
  `halation_reach`; the pass `spill`): `halation_all` is the share of
  ordinary light that joins in, bright light always does. Neon 800T 0.5,
  the owner's pick between 1 (as before) and 0 (cleanest, but the red it
  takes away turns faces cool and greenish). The rest stay at 1, which
  skips the pass: with 0.5 they moved about a level or less on average.
- 2.6.9 the CPU's fast way (`Fe2Fast`, `fe2_fast.dart`; the owner: as
  fast as possible at a 98% match). The same `Fe2Program` chain, but the
  device only writes the passes down and then pulls the print row by row
  from the scanner back: a pass keeps a few rows (as many as the blurs
  after it reach), not a 85 MB image; only what a shrunk copy or the
  lens's remap reads is kept whole (2 images at most, 162 MB against
  ~500). The curves (film, print, scanner, logs, sRGB) are tables read
  with a straight line between steps (a value outside one is worked out
  in full), blurs are four floats at a time, the grain is read straight
  from the blurred tile. Every hot loop is a small function of its own
  (`@pragma('vm:never-inline')`): inside a big function Dart's compiler
  ran out of registers and the same loop was 3x slower. Wide blurs come
  from a copy half the lab's size again (`Fe2CpuWays.coarse`,
  `Fe2Program._lowBlur`; the blur's width less what the shrink and read
  back add). Then the back of the chain (after the last whole pass: film
  sharpness, exposure, curves, grain, print, scan; two thirds of the
  work) runs in strips side by side, an isolate each with a copy of its
  rows (`bytesBanded`; the very same picture as one strip).
  `Fe2Engine.strips`: half the cores shared between the prints
  developing, at most 4, one with little RAM. The metering copy runs on
  it too (`metering`: all kept whole). Against the plain passes
  (`Fe2CpuDevice`, still the reference for the lab, the GPU check and
  `plain: true`): 12 stock x glass cases on two of the owner's photos, at
  least 99.83% of values within one level, mean 0.01-0.06
  (`tool/fe2_bench.dart ref|cmp`; `test/fe2_fast_test.dart` on the
  fixtures, a 70x50 frame too). x86: a Soft 400 print 9.9 s -> 1.8 s on
  one core, 1.1-1.4 s in 3 strips. Fails -> the plain passes -> the old
  engine. Debug > Film Engine 2: the fourth button cycles Fast+strips /
  Fast / Plain (`PrefKeys.fe2Cpu`); a shot's note says "CPU fast in 3
  strips, 162 MB 2100 ms". Closing the app mid-print: nothing is written
  until the finished file's rename, the strips die with the app, the shot
  develops again from its raw at the next start.
  Not done (idea): the front half of the chain in strips.
- Capture decode by the phone (Debug, off by default; `capture_decode.dart`,
  `DecodeWay`, `PrefKeys.captureDecode`): the pure-Dart JPEG decode was
  1.2-2.7 s of every front on the phones. "Decode: Phone" asks the native
  side (`darkroom/decode`: `CaptureDecode.kt` BitmapFactory, `AppDelegate`
  ImageIO; both the CPU, no GPU) straight from the isolate
  (`BackgroundIsolateBinaryMessenger`, a binary channel answered on a
  background task queue: nothing crosses the screen's thread, no temp
  file). The pipeline stays synchronous: `CaptureDecode.warm(job, ask)`
  runs first in the isolate and leaves the pixels for `_load`
  (`CapturePre`, plain Dart so `tool/pipeline_smoke.dart` still runs on
  the VM). It asks for whole, 1/2, 1/4 or 1/8 size: the smallest that
  still covers the crop at the size the camera keeps (a 12 MP capture:
  whole for the 2000 px stocks, half for Instant / Snapshot, quarter for
  the darkroom's 900 px picture). Pixels come back as stored (EXIF's turn
  and the crop stay in Dart; note image 4.12's `decodeJpg` turns a picture
  upright itself, the phone's doesn't) and in the file's own colours (no
  P3 -> sRGB conversion: the values Dart's decoder reads). Any failure
  (no answer, wrong size, turned, out of memory, 10 s, not a JPEG, the
  background worker's engine having no such channel) is noted and Dart
  decodes: a shot never depends on it. The shot's note: "decode phone 1/1
  85 ms" or "decode phone failed (...), Dart". Debug > Film Engine 2 >
  Engine > Decode Test makes a 12 MP JPEG and reports Dart's time, the
  phone's at 1/1, 1/2, 1/4 with the difference from Dart's, and that a
  picture stored on its side comes back as stored. Flutter's own decoder
  was tried and dropped: from an isolate it brought the test engine down
  (segfault), and its picture passes through the GPU. The native side is
  not compiled or run here: the first build proves it (Decode Test first).
- Front at capture (`Fe2Ahead`): the darkroom's preview isolate now does
  Film Engine 2's front (decode, lens, scan size, meter) from the same
  decode and keeps it beside the raw (`<raw>.fe2`: header, meter copy,
  RGB; ~20 MB) until the print's turn, which then only runs the film. One
  at a time (`_aheadLine`), at most 6 waiting (`aheadMax`); a missing or
  damaged file just runs the front as before. The note says "front at
  capture X ms, read Y ms".
- GPU crash guard: `PrefKeys.fe2GpuBusy` holds the version while a print
  is on the GPU; still set at the next start means the app went down mid-
  print (2.6.8 iPhone: a crash loop, queued shots resuming on the GPU), so
  the GPU is off for that version and prints go to the CPU.
- Viewfinder: `Fe2Look.strip` bakes Engine 2's chain into film.frag's 33³
  LUT (`Fe2Program(flat: true)`: no blurs, lens or grain; the glass at its
  middle) with a fixed "scene" meter tuned to the owner's 20 samples
  (`sceneLow/High/Bias`); the vignette goes to `uVignette`. Built in an
  isolate, 8 kept (`Fe2ViewLuts`, `lib/core/shaders/fe2_viewfinder.dart`),
  per stock, glass and light; the light follows the phone's white balance
  every 2 s (`Fe2LiveLight`, steps of 15 mired). `tool/fe2_look_check.dart`
  compares prints and LUT on the samples: ~8-13 levels mean (4-8 with each
  photo's own meter). Not in it: per-scene metering, the glow of the
  Rose/Sunset glasses (spatial). The colour-filter glass overlay is off
  when Engine 2 is on (the LUT has it).
- Light: `Fe2Light` turns a measured "2650K/0.004" into a cast between the
  named lights (in mired; green Duv blends toward fluorescent); named
  lights unchanged.
- Exposure dial: the phone adds it; an automatic camera takes it within
  its range only (can't go past the widest aperture at the slowest
  shutter), a fixed camera ignores it. The lab's "too dark" note uses the
  same maths (`LabNote.fe2Under`; the glass costs light; darker on purpose
  doesn't count). The back of each print says it: "EV x, camera EV lo-hi,
  dial, glass, flash: stops; cast".
- Debug > Film Engine 2 (Open): mode, tabs Shots (last 40 shots, kept
  across restarts, `PrefKeys.fe2Log`, with mode, wait and how many ran
  with it), Light (last reading, raw gains, viewfinder light and LUT),
  Engine (cores, RAM, slots, running/waiting, pack, GPU check, Memory
  Test), Frames (`Fe2Jank`); Copy All for a report.
- Grain (2.6.8, the owner: real prints barely show grain): RMS halved on
  every stock but Postcard 50 and Instant (`tool/film_lab/fe2/stocks.py`,
  rebaked). 2.6.15: x1.3 on every stock but Snapshot 27 (same sizes), the
  owner's ask. The Grain setting multiplies it (Weak 0.6, Strong 1.6). Grain size: Noir and Neon 0.6 of the old, every other stock 0.7 (it was coarser than the picture's detail); `SIZES=` in the sheet tool compares sizes.
  `tool/fe2_grain_sheet.dart` renders a photo through the app's CPU engine
  at print size, 100% crops at several grain scales.
- Background: no GPU pass is drawn or read while the app isn't in front
  (`Fe2GpuDevice.away`, `GpuGate`; reading back in the background crashes
  some drivers, CHANGELOG 162). The shot finishes on the CPU, not counted
  against the GPU; a GPU check cut short this way runs again later.
- The screen comes first: the GPU device only records passes and draws them
  at the readback, one at a time, each finished (a one-pixel read) and then
  a screen frame waited for (`Fe2GpuDevice.pace`; 40 ms if no frame comes),
  so a develop never stalls the screen (it lagged for seconds when all ~49
  passes were queued at once). The source's RGB→RGBA is in an isolate; the
  CPU fallback rests 25% of each pass (`Fe2CpuDevice(rest:)`), like the old
  engine's throttle. Interior blur rows are a stride loop (CPU 12.6 → 9.8 s
  at 2000x3000 here, same numbers).
- Before it can be the default: the viewfinder needs a look that matches it.
- Heat (`core/device/heat.dart`, 2.6.11): the phone's thermal status, read
  before and after each print. `Fe2Engine.atOnce`, `strips` and the capture
  workers all go by it; cut the cores as well as the prints, or a lone print
  takes the others' cores and heats the phone the same.
- Stuck at the lab (2.6.11): a shot that failed `maxTries` times is `failed`
  with its `raw_path` and `job` kept (`MediaItem.isStuck`); `failed` without
  a raw is truly lost. `CaptureProcessor.recover` tries stuck ones once per
  app version (`app_settings` key `stuck.triedOn`) and sets aside a shot
  started `maxStarts` times without an end. Never delete a raw on an error.
- "Ready in about..." (`DevelopPace`, prefs `stats.pace`): 
  (2.6.13: the first half at capture, one photo at a time, counts too: key
  `<camera>:front`, `PaceJob.ahead`) the middle of the
  last five times per film, over `CaptureProcessor.line` and the slots. The
  guess and the real time are in the Film Engine 2 numbers.
- `Fold` (`core/theme/fold.dart`): to open and shut a part of a screen.
  `AnimatedSize` with a child swapped for nothing drops it at once.

## Adding a stock / camera

Pro-only stocks / cameras (1.9) set `pro: true` on their `CameraSpec`: the
picker tags them PRO, free users can pick them and see the look, and the
shutter shows the Pro sheet (`Allowance.check` -> `Blocked.proOnly`). Film
video without a gate (`FilmProfile.gate == 0`, Epic 70) gets a 24 fps cinema
`VideoProfile` instead of Super 8's, and shoots the way it's held
(portrait too; only Super 8 is `landscapeOnly`).
Epic 70 is a clean cinema print: 2.20 (default) / 1.43 frames, one look for both, rare single-frame
specks (`_renderPrintDirt`, not Super 8's dirt), no weave, and reel-change
cue marks (`_cuePng`) 8 s and 1 s before the end of takes >= 12 s
(`cinema_ffmpeg_test`, `SRC=photo SHOTS=dir` to look).

Everything a body needs lives on its `CameraSpec` in `camera_catalog.dart`:
look (`FilmProfile` in `film_profile.dart` for film, `LookSpec` for digital),
artwork, aspects, `developTime`, `printStyle` (print / instant), `roll`
(file prefix, frames, counter), `zoom` (digital only), `pickerTag`. No other
file should switch on a camera id. `test/catalog_contract_test.dart` fails if
an entry is incomplete. The owner sends requests on `docs/NEW_CAMERA_FORM.md`.

## Free and Pro (1.7)

- Free: one roll a day (`Allowance`, `core/monetization/allowance.dart`):
  any stock, fixed once its first frame is shot (24 frames 35mm, the
  instant pack, 60 s of Super 8), plus one battery charge shared by the
  digital bodies (10 units: a photo = 1, video 3 s = 1). Refills at 5am
  local (`Allowance.dayOf`). Kept in prefs (`PrefKeys.allowance`).
  The first film shot of the day asks first (`Blocked.unloaded` ->
  `showLoadRollSheet`: box art, shots/minutes, Pick another film / Load
  it); the carousel tags the loaded stock LOADED: n SHOTS LEFT (green;
  Super 8: SEC). An unfinished
  roll stays in overnight (`Allowance.carried`): the first film shot of
  the day asks Keep shooting / Rewind & swap (`showCarriedRollSheet`;
  rewinding loses the rest); finishing it brings that day's fresh roll.
  `pressShutter` checks it (`limitHitProvider` -> `showLimitSheet`), the
  capture controller consumes it and caps clip length. Counters, memo card
  and LCD show the free numbers.
- Pro (`proProvider`, `PrefKeys.pro`): one-time non-consumable
  `darkroom_pro` via `in_app_purchase` (`ProStore`: listens from launch,
  quietly restores). Pro ignores the allowance. `showProSheet` from
  Settings > Darkroom Pro and the limit sheet; kept understated.
- Giving Pro away: App Store offer codes on `darkroom_pro` (app promo codes
  are useless, the app is free). One-time setup in App Store Connect: an
  offer code named "Friend Code" (free, every country). Then on request:
  make an RSA key pair in the scratchpad (`openssl genpkey -algorithm RSA
  -pkeyopt rsa_keygen_bits:3072`), run `pro-codes.yml` with count (Apple makes batches of 500 and up only;
  unused codes cost nothing: give him one, keep the rest in his file), days
  (max 180) and `pubkey` = base64 of the public PEM, download the
  `pro-codes` artifact, decrypt (`openssl pkeyutl -decrypt ... oaep` the
  key.enc, then `openssl enc -d -aes-256-cbc -pbkdf2`), delete the
  artifact, hand him the codes as a file. Redeem link:
  `https://apps.apple.com/redeem?ctx=offercodes&id=<apple id>&code=<code>`,
  or in the app (Pro sheet > Have a code?). Play promo codes have no API:
  Play Console > Monetize > Promo codes.
- Debug (Win98 Help > Debug...) asks for a password once per run. It is
  the repo secret `DEBUG_PASSWORD`; CI passes only a salted SHA-256 of it
  (`--dart-define=DEBUG_KEY`, `DebugGate.hashOf`); never write it in the
  repo or the notes.
  No secret = Debug stays shut. It has Darkroom Pro on/off, Refill Film & Battery, and Darkroom
  Development (the 5-minute timer; no longer in Settings), Unlock All
  Skins (the shop itself is only in Settings).
- Fancy graphics fades the camera out and back in (`GraphicsVeil`).

## Product rules agreed with the owner

Film Mode
- Shots develop in the **darkroom** (~5 min), then get pinned to the
  **corkboard**. Notifications are quiet (channel `darkroom_quiet`, no vibration).
- Photos are deliberately "physical": **nothing reaches the phone gallery until
  the user taps Save on a print, or Save all.** Album: "Darkroom Film".
  Copies deleted from the phone's photos are noticed (`GalleryCheck`,
  channel `darkroom/gallery`: the album's file names; Android lists the
  app's own MediaStore entries with no permission, iOS needs full/limited
  library access, asked once with the reason, `PrefKeys.galleryAsked`).
  The board marks such prints unsaved (`markUnsaved`) and offers "Save
  again" (7 s snackbar with a close X, worded "deleted, or moved to the cloud by a backup app": the phone can't tell those apart; closed or swiped away, those prints
  are never mentioned again: `PrefKeys.galleryDismissed`); Win98 offers to copy missing C: files back (File > Copy to
  Photos; No is remembered the same way). Matching is by the saved name (`galleryNameFor`, numbered
  duplicates allowed).
- **Super 8** develops like the prints. Preview is a spool of film on a reel;
  playback is a projector (`projector_screen.dart`) in a dark wood-panelled
  room (`ProjectorRoom`, art by `tool/room/make_room.py`: tiled wall,
  walnut hi-fi console with a lit lamp and a plant; the screen is always
  the biggest the room and the reel's shape allow, and the console slides
  down under it, partly or all off the bottom, when it would otherwise
  shrink the picture (never higher than the floor), its light and a faint beam warm the wall and
  flicker with the lamp; `projector_room_test`), and a
  `ProjectorDeck` with the reel and a masking-tape label (tap: rename reel
  and file, `renameReel`), an amber dial + needle to seek, a drum counter
  for time left (no feet counter), and piano keys (start, prev, rew,
  play/pause, ffwd, next; each clicks: `Sfx.keyDown` / `keyUp`). FF/REW run **while held** (stepped seeks that
  spin up: smear, rolling frame line, sound off; resume playing on release
  if it was playing) and stop at the ends; START is one press. Seeks are
  coalesced (`_seek`). A reel that has ended re-threads a fresh player on
  PLAY (`_ended`; Android's player sticks), plus a one-shot stall watchdog.
  Prev/next blank only the screen while the next reel threads; the deck
  stays (on the old, paused player, keys idle: `_threading`).
  No swiping or tapping on the screen; only the keys. No REC badge in the Super 8 viewfinder. Shot the
  way it's held (2.1.7; was always landscape): upright a portrait frame with
  the sprocket holes along the top, sideways landscape with them on the
  viewer's left (`CameraViewport.stripTurns`; the export lays a portrait
  frame in the strip on its side and turns it back, `stripPortrait`). Reels are scanned a touch wide (`CineStrip`,
  `core/processing/cine_strip.dart`; 1.9.4, was the full gate): rounded
  frame corners, just the edge of the sprocket hole (glowing rim) on the
  viewer's left, thin frame lines. Grain is formed (1.9.4,
  `film/grain_plates.dart`): 16 plates of grain from the stills' model
  (`GrainFormation(frameHeight: 700)`), one per frame at a random offset,
  mixed by tone with `lut2`; the picture softens to the grain's size. The viewfinder shader draws the same strip (uniforms
  `uCanvas`, `uTurns`: the strip turns as above; the frame keeps its
  shape, so there's no swing any more (`uSpin` stays 0)); FFmpeg composites it from `gate.png`. Faded look tuned to
  the owner's scans, strong flicker, dust (dark + light), hairs, long scratches
  and the odd warm flare (`_renderDustFrames`).
- Corkboard pins must sit **on** the photo, not in the cork above it.
  Pins are renders of a traditional push pin, one per colour
  (`assets/corkboard/pin_N.webp`, `tool/render/blender/pin.py`, `PinImage`).
- The corkboard slides in from the left in a wooden frame
  (`CorkboardScreen.slideIn`, `_WoodFrame`): slow, no overshoot, woody
  swoosh, soft thud as it lands (`Sfx.corkThud`). No bounce or stretch when
  scrolling past the ends; content scrolls to the frame, under the system
  bars. Film mode: a clear swipe right on the camera opens it (triggered,
  not dragged), a swipe left on the board closes it (held sideways, also
  pulling down past the top: `_pullToClose`). Digital mode: a swipe
  left opens the Win98 explorer, which slides in from the right on a beige
  monitor (`ExplorerScreen.slideIn`, `ExplorerMonitor`) and slides back
  out however it's closed; a clear swipe right closes it (`_SwipeToClose`; held sideways, the reverse
  of the opening swipe, up/down, on parts that don't scroll). The body never moves the way with no camera.
- The cork wall scrolls with the prints (shader tiles keyed to the scroll
  offset): granulated cork after the owner's sample, with wear: pin holes,
  coffee rings, water marks, faded patches. Easter eggs: tap a
  pin -> "Would you like to discard this image?" -> pin pops, print falls
  (same as Throw away); tap a print's folded corner to see the back (lab
  stamp; instant prints show their black backing). Shake the phone on the
  board (`core/device/shake.dart`, 3 jolts) to clear it: asks, then every
  unsaved print unpins and falls, the board judders, the rest re-pin; a
  paper note in the corner says "shake to clear". The prints on screen
  drop once, together; the rest just go; all are deleted in one batch.
  The board never jumps: the drawn prints (`_shown`) change only through
  `_reflow`, which fades the grid out, swaps in the new order and fades it
  back (the whole board, cork too, after a shake or when near the end; it
  jumps to the top if the old spot is now past the end). While the phone
  is shaken the orientation holds (`PhysicalOrientationNotifier` ignores
  readings until |g| has been calm for 0.7 s).
- Super 8 reels on the board: a photoreal spool (`assets/corkboard/reel.webp`,
  rendered by `tool/render/blender/reel.py`) resting on two pins under its
  rim, with an instant photo of the first frame (file name in Caveat)
  taped on its front (`PinnedReel`, `_ReelCard`).
- Board drawing cost (2.4.9): Impeller keeps nothing between frames, so
  shadows of things shown many times (prints, reels, worn sheets, trays) are
  `BakedShadow` / `BakedBoxShadow` (blurred once into a nine-patch), never a
  live BoxShadow or MaskFilter blur. The darkroom strip's loops stop while it's
  scrolled away (`_OnScreen`); the board builds 6 prints a frame on opening.
- Darkroom strip: prints go DEV -> STOP -> FIX -> WASH trays under the
  safelight (image comes up in DEV); reels turn in a developing tank; instant
  prints develop in the open. Tap one for a close-up of it developing
  (`showDarkroomCloseUp`). The print viewer is see-through: the board stays
  behind it, dimmed. A tapped print zooms up from its spot on the board
  and back (`originOf`, `_FlyFrom`; the pager stops clipping meanwhile).
- Video audio: Super 8 = sound-stripe chain, camcorder = tape chain
  (`VideoProfile.super8Audio` / `camcorderAudio`).
- **Polaroid 600** (`printStyle: instant`): square only, 8-shot packs,
  develops in 40 s (watch it fade in on the corkboard's darkroom strip).
  Notes are typed in the print viewer (Write / tap the border), drawn in the
  bundled Caveat font, and baked into saved/shared files with the border
  (`core/processing/instant_frame.dart`). Note is stored in `note` (DB v3).

Digital Mode (1999 Floppy Cam, 2003 CCD Compact, Y2K Flip Phone, 90s Camcorder)
- Shots go to a virtual **SD card** in a Windows 98-style explorer.
- Files on the SD card are **locked** until moved to C: (prompt with
  Move / Move All). Moving removes them from the SD card and copies them to
  the gallery (album "Darkroom"); they stay viewable under C:.
- Zoom: W|T rocker on every digital body (none in film), 100x40; slide
  across to switch W/T (`_ClaimingPan` wins the touch on contact, so it
  never tosses the body). Held = fixed-rate
  motor zoom up to the body's `ZoomSpec.max` (floppy/CCD 3x, flip phone 4x,
  camcorder 10x, capped by the phone). No pinch. A quiet motor whir (`Sfx.zoomMotor`,
  looped) runs while the zoom moves. Camcorder shows a sliding
  W-T bar on its OSD, stills cameras a "2.4X" readout.
- Camcorder (`storage: DigitalStorage.floppy`) clips appear on **3½ Floppy
  (A:)**, not the SD card; copying them to C: is a multi-disk copy ("insert
  disk 2 of N", N = size / 1.44MB; after 3 swaps it offers to do the rest).
  With the OSD on, the tape OSD is burned into the video: blinking REC, SP +
  battery, the clock, and the zoom bar exactly as it moved
  (`CamcorderOsd` in `video_plan.dart`; the take's zoom track rides on the
  VideoJob).
  Look tuned to the owner's tapes (1.6.11): washed, soft, bright, edge halos
  (wide luma unsharp / the shader's 4-px halo). Tape dropouts and the odd
  torn line come at random: video overlays a few streak PNGs on random
  frames (`TapeDropouts`, enable windows from an exponential schedule,
  seeded per clip); the shader and stills roll per field / per shot.
  `LookSpec.tracking` = how often.
- Win98 colours come from the current `Win98Scheme` (`W98.scheme`; `W98.*`
  are getters, so they can't go in `const` expressions). Tools > Options >
  Themes picks one (`win98ThemeProvider`, `PrefKeys.win98Theme`; the
  explorer applies the saved one in initState); `W98.apply` restyles the
  whole tree at once. Use `W98.window` / `W98.windowInk` for list and field
  backgrounds/text, `W98.navy` / `W98.selectInk` for selection, never
  `Colors.white` / `Colors.black`. `win98_themes_test` renders every scheme.
  Tools > Options > Monitor picks the monitor's plastic (`MonitorFinish` in
  win98_widgets.dart: Beige, Platinum, Graphite, Ocean, Tangerine;
  `win98MonitorProvider`, `PrefKeys.win98Monitor`); swiping it away (or back)
  plays the CRT switch-off as it slides away (`CrtSwitchOff` in win98_shutdown.dart,
  started by `_SwipeToClose`, which holds the pop in a PopScope until then; the
  CRT bulge leaves flat and live, `CrtWarp.flatExit`, so the switch-off shows); `ExplorerMonitor` wraps
  every Darkroom 98 screen (explorer, viewer, shut down, blue screen), so
  the bezel never changes between them (`win98_monitor_test`).
  The monitor's settings (`Win98Display`, `win98_display.dart`, pref
  `ui.win98.display`, live in the static `Win98Display.current` so dialogs
  and `Win98Scale` read it): Tube (CRT) / Flat panel, resolution (640 /
  800 / 1024 = `Win98Scale` factor, plus real pixel blocks: `Win98Pixels`,
  `shaders/win98_pixels.frag` through ImageFilter.shader, off while a route
  moves; two scale ImageFilters in a row get merged into nothing), colour (warm, cool, green, amber),
  brightness/contrast (knobs on the bezel, `win98_monitor.dart`, eager
  gestures so they never swipe the explorer away; OSD bar), Large fonts
  (TextScaler 1.15 in `Win98Scale`). `Win98Glass` applies the colour
  matrix + scan lines to the screen and to every menu/window/message box
  (wrap new dialog panels in it). CRT degauss button (`Sfx.w98Degauss`).
  The CRT's picture really bulges (`CrtWarp`, `shaders/crt_bulge.frag`
  through ImageFilter.shader, `CrtWarp.amount` 0.05: the centre magnified, the
  edges fixed, so the picture keeps its outline; hits mapped through
  `CrtWarp.sourceOf`; the picture sits in the tube with an even black rim,
  `ExplorerMonitor.tubeRim`, under the glass (`CrtGlassPainter`, radius 26 =
  the opening's); the portrait chin is `ExplorerMonitor.chin` / gesture strip
  + 16, its parts `chinInset` in); Impeller only. A shader filter under a moving
  transition draws in the wrong place, so while the route slides `CrtWarp` paints
  a still of the flat screen through the same shader (`_StillBulge`, a paint
  shader follows its canvas) and the live filter takes over on landing.
  The Start menu is drawn in the explorer's own Stack (`StartMenuPanel`,
  `_startPick`), so it bulges with the screen; other menus and message
  boxes are still routes over the monitor.
  Screen savers (`win98_savers.dart`: 3D Pipes, Starfield, 3D Text, drawn
  live): `Win98SaverWatch` round the explorer pushes one after the wait
  (`Win98Idle`: a global pointer route; the media player pokes it while
  playing); tested in `win98_savers_test`, settings in
  `explorer_screens_test` (640 + large fonts + CRT, 1024). Opening a
  file zooms its window out from where it was touched (`_lastTap`,
  `Win98ZoomTransition.origin`).
  The window sits on a strip of desktop (6 dp portrait, 4-5 landscape).
- Win98 screens and dialogs render through `Win98Scale` (1.3x, uniform), in
  the pixel font family `W98` (DotGothic16; it lacks □ ▲ ▶ ✓, so use
  `Win98Glyph` for those). The
  viewer has no swipe: ◀ ▶, a zoom trackbar + Reset Zoom (pinch still
  works); clips play in `Win98MediaPlayer` (|◀ ◀◀ ▶/❚❚ ■ ▶▶ ▶|, hold ◀◀/▶▶ to
  scan with VHS noise bars). The status bar shows the camera from EXIF
  (photos get Make/Model on export).
- Recorded sounds (CC0, `tool/sfx/import_recorded.sh` downloads, trims and
  levels them; sources in its header): the Book's page turns
  (`Sfx.pageTurn()`, four takes each pitched a touch low and high, shuffled (never one of
  the last three), on their own players, so a burst of
  taps overlaps instead of cutting off; played as a turn starts, and as a
  dragged page is let go over) and the Studio snapshot (`Sfx.studioSnap`,
  started with `popWithFlash`'s white), and `flip_riffle.wav` (baked from
  the takes). Everything else is synthesized.
- Studio book pages (`studio_layout.dart`, worked out afresh from the
  pieces each time, so a rule change repacks old books): a scrapbook takes
  a page alone; anything else goes on the first page with room (still lays
  out with nothing under `_minSide`, score not lower). A page tries every
  split of its pieces into rows or columns; the score is coverage + 0.2 a
  piece, less for same-shaped pieces at different sizes and for one
  dwarfed by another; strips never end to end in a column. Spare room
  steps a row (`_steps`: 3 a triangle with the middle raised, 2 a step
  mirrored on odd pages, more an arch; ≤ `_stepMax`). Everything sits above
  `bookFootLine` (the page number), turned and nudged (`placeOnPage`).
- Rearranging the book (`studio_book_arrange.dart`, a part of the book
  screen; moves in `studio_book_order.dart`): pages arranged by hand are
  kept as ids in prefs (`StudioPages`, `studio.pages`) and passed to
  `layBook(kept:)`; anything in no kept page is placed first-fit. A piece
  lifts on a 320 ms long press (`_Hold`); from then on the finger is
  followed by a `Listener` round the whole screen (the piece's own widget
  becomes a dashed hole and the page may turn away). `_Arranger` hit-tests
  the open pages from their RepaintBoundary boxes plus `_placement` (the
  same math the page draws with), previews the target page with the
  pieces' `AnimatedPositioned`, and glides drops in with `_Flight`s
  (destination read a frame later, the piece hidden until it lands). All
  pages is an overlay over the scaled-back book; its thumbnails are
  `_AlbumPage(thumb: true)`. The two pills share a spot, so each only
  works once the finger has left it.
- Stapled flip book (`studio_flip_stapled.dart`, `FlipStyle.standard`):
  each page bent in its own plane (corner curl, nothing at the spine), then
  turned about the spine, drawn as a mesh with a cached page picture (front:
  paper, photo, spine shade; back: paper + photo at 8%) so a page just
  landed is drawn exactly as the pile's top (nothing changes when it
  lands). Stack edges ≤ 0.75% of the book width, by pages per side: the
  right drops as a page lifts, the left grows as it lands. `cues()` gives
  the sounds: the video mixes a take per turn and a quick high flick per
  riffled page (`StudioMake.mixFlipSound`); the Book plays `Sfx.pageTurn` /
  `Sfx.flipRiffle` as it plays. Video frames carry a 2-row colour mark
  below the frame, checked on readback (stale GPU memory can look like a
  real picture: the book, black) and cropped off; encoded MPEG-4 at -q:v 2
  with rd/trellis (ffmpeg-kit min has no H.264).
- Win98 sounds (`Sfx.w98*`, made by `tool/sfx/make_sfx.py`, all original,
  never Microsoft's): click on Win98Button / menu / Start items, error bong
  / warning ding from `showWin98MessageBox`, exit chime when the explorer
  closes, login chime when it opens. All sounds are kept quiet: levels are
  baked into the .wav files (`LEVELS` in make_sfx.py). Settings: Sound
  effects slider (`Sfx.level`, player volume = level², half by default)
  and Haptics (`Haptics`, use it instead of HapticFeedback). Start > Shut Down (no prompt) runs `showShutDownSequence` (sky +
  pixel rabbit + tune, then the CRT collapse). Start > Run knows RABBIT,
  DEVELOP, PING, README (`win98_programs.dart`), the games SOL / BRICKS /
  PINBALL (Space Rabbit: missions, ranks) / MINES (Minefield, `win98/games/`, rules
  and physics tested in `win98_games_test`), each with its own sounds,
  plus DEFRAG, WINVER, drive letters; Tip of the Day hints at them.
  Tools menu: Defragment Local Disk (C:), Format SD Card, Format 3½ Floppy (A:).
- Win98 touch targets: menu titles open on touch-down and touching another
  title while a menu is open switches to it (`showWin98Menu` siblings);
  caption buttons and toolbar buttons have padded hit areas.
- Tabs carry a dot (`Win98Tab.dot`): red on SD Card / A: while files wait to
  transfer, blue on C: for files moved there since C: was last
  opened (`cSeenProvider.seeAll`, `PrefKeys.cSeen`; older files count as seen). C: is
  `C:\My Pictures\Darkroom` (Start > My Pictures).
- Rename (File > Rename, viewer Rename; `renameMedia` in media_actions):
  the row, the file on disk and, on Android 10+, the photo-library copy
  (`GalleryCheck.rename`, MediaStore DISPLAY_NAME; iOS Photos keeps names).
  Library copies are tracked by the phone's id (`GalleryCheck.entries`,
  `GalleryLinks` in prefs, linked on the first name match), so one renamed
  in the phone's files app isn't "missing": C: adopts the new name.
- Toolbar button says **Transfer** (not Eject). Drive is named **SD Card**.
  Viewer has ◀ ▶ arrows. File/Edit/View/Help menus have settings, app info
  and easter eggs.

UI
- Film <-> Digital: two physical cameras on a desk (`body_swap.dart`,
  driven by `_swap` in camera_screen.dart). Drag the body sideways: it
  follows the thumb and tips away in perspective; a flick or a long drag
  tosses it and the other body comes in on the same motion (spring settle),
  else it springs back (and can be grabbed again mid-spring). While it
  moves, its viewfinder is a still (`CameraViewport.freeze`): shader
  filters under the 3D transform only move their input. Each body continues past the screen: rounded end,
  side wall with strap lug, neck strap (film) / wrist cord (digital): a
  verlet rope (`_HangingStrap`): heavy drag and a pull back to its resting
  hang at rest (a gentle sway from the smoothed tilt), light drag and extra
  lag while the body is flung (`_excite`), so a toss swings it; links are
  speed-limited (`_maxSpeed`) and never swing in over the viewfinder more
  than `_maxInward` past the lug. Until
  the toss commits the arriving body is a picture of it from last time
  (`_lastLook`, or `BodyStandIn`); on commit the leaving body becomes a
  picture and the live UI switches mode. Flutter flattens nested 3D
  transforms, so the side wall gets its own full matrix. The other camera
  also peeks in at the edge (digital on the right in film mode, film on the
  left); tap it to toss. Sound `assets/sfx/camera_swap.wav` (cloth swish,
  played via video_player at volume 0.15) and haptics.
- Shutter (`widgets/shutters.dart`, `_SpriteShutter.turntable` switches the
  3D frames on once they're in assets/shutters): digital = compact shutter key
  (camcorder: red dot), film = chrome release in an advance-lever hub (lever
  swings each frame), Super 8 = red RUN button that latches while filming.
  Drawn from path-traced turntable frames (`assets/shutters/`, made by
  `tool/render/items/shutter.js`: each whole button from -48..48 degrees
  in 12 degree steps, plus pressed; film also has base / lever / cap layers
  for the lever stroke). The frame follows the body's yaw while it tips
  (`BodyYaw` in body_swap.dart), cross-faded, stretched by 1/cos(yaw).
  Quiet sounds `Sfx.shutter*`. Fire via `pressShutter(ref)` so the button
  animates for volume keys too.
- The other camera's FILM/DIGITAL tag floats over the desk (outside the
  body's RepaintBoundary), tucks away during a swap and springs back.
- Gallery button: film = the latest print as a little photo on another
  print (`_PrintThumb`), digital = a review LCD (`_LcdThumb`).
- Under the viewfinder: film bodies show the box end in a memo holder
  (`CameraSpec.boxColor/boxInk`), digital bodies a segment-LCD panel (one
  fixed size for every body) with the phone's real battery
  (`core/device/battery.dart`, channel `darkroom/battery`) and card/tape
  remaining. The camcorder OSD burns in the same battery gauge.
- Volume buttons (Android; taken in MainActivity via `darkroom/volume` /
  `VolumeKeys` while the camera screen holds the edges; Flutter's own key
  events for them never arrived) are the shutter
  while the camera itself is on screen; setting "Volume buttons zoom" makes
  them the zoom on digital bodies. Elsewhere they change the volume.
  iOS 17.2+: the same channel from AppDelegate's `AVCaptureEventInteraction`
  (volume down + Camera Control press = primary, volume up = secondary; it
  only takes them while the camera session runs). Camera Control's
  light-press overlay (2.4.13): Zoom / Exposure sliders + Lens picker on the
  plugin's session (our copy, `packages/camera_avfoundation/DARKROOM.md`;
  `CameraControlBridge` in `core/device/camera_control.dart`). Button and
  overlay events log to Debug > Camera Log ("Camera Control: ..."). The
  press reportedly doesn't shoot on the owner's iPhone: read that log.
- Send feedback / Privacy policy (2.0, `core/support/support.dart`): Settings
  > HELP and Darkroom 98 Help open a mailto to `Support.email` (the owner's,
  his choice) with the version, OS and the last week's crash report, and the
  privacy policy (`docs/PRIVACY.md` on GitHub). Nothing is sent by the app.
- Crash reports stay on the phone (`core/diagnostics/crash_log.dart`):
  Dart errors + Android ApplicationExitInfo; Win98 Help > Debug... >
  Crash Reports. The Debug window (`win98/debug_menu.dart`, list `_tools`;
  add new tools there and name them in a `_groups` folder: Darkroom, Pro &
  Film, Performance, Cosmetics, Diagnostics, First Run & Store; a Win98
  tree with [+]/[-] folders) also has Camera Log, the tour, develop-now, frame
  graphs (`perfOverlayProvider`, top), an FPS counter with a 15 s chart
  (`fpsMeterProvider`, `fps_meter.dart`, bottom left: both can be on), slow motion,
  the lag prompt (`LagWatch`, `lag_watch.dart`: with Fancy graphics on,
  frames drawn averaging over 50 ms in 3 of the last six 10 s windows ->
  "Things feeling slow?" once ever, `PrefKeys.lagAsked`), system info, a test crash,
  and the Performance Recorder (`core/diagnostics/perf_recorder.dart`:
  `PerfRecorder.mark('label')` tags the next frames; the report splits UI
  vs GPU time per label). Mark new heavy moments with it.
- 3D files (2.0.7): `tool/render/blender/slim_glb.py` (run by
  bundle_live.py) makes `<body>.glb` (one skin: film classic / digital
  silver; body maps 2048) and `<body>_skin_<k>.glb` swatches (one
  triangle + material). `LiveBody.wear(skin)` swaps swatch textures onto
  the base materials; the other skins'
  finish nodes stay as empty nodes (their names list the skins). Scene
  templates are released after loading (`fs.releaseScene`).
  `WholeArt.load(skin:)`. Low RAM: `BodyQuality` (body_quality.dart) steers
  the body's draw scale from swap frame times (floor 60%, >= 648 px wide)
  and softens FLIP / the dial label to match; stats in Debug > 3D Quality
  Stats (all phones: `BodyQuality.init`). Screens >= 1100 px wide draw the body at 90%
  (`renderScale`). Artwork is 800 px. Low RAM also: adaptive render quality, render <= 1080 px wide,
  studio map 512, halation off, 60 Hz (settings_controllers `_apply`).
  Prints decode at screen size, full only zoomed (`PhotoPager.zoom`).
  Debug > Memory Report.
  Slowest phones (`DeviceMemory.lowest`) start the first run with Fancy
  graphics off and say so after the tour. Long untimed sounds are .m4a
  (make_sfx.py header).
- Memory (2.0.7): `DeviceMemory.apply()` at launch caps
  `CaptureProcessor.maxWorkers` and the image cache by RAM. The 3D model
  reads its parts right before it paints (`LiveBody.syncParts`), so keys
  and body stay in step when a frame drops. (2.0.8) It's drawn by our own
  `_BodyScene`, not `SceneView`: no GPU pacing (`maxGpuFramesInFlight = 0`;
  a paced frame re-showed the old body under moved keys) and each frame
  copied into a ring of 3 textures (the library's ring of 2 could be drawn
  over before the GPU read it). Android 90/120 Hz: display mode +
  `preferredRefreshRate` + a `Surface.setFrameRate` vote on Flutter's
  SurfaceView + Android 15 view frame-rate category (MainActivity).
- Measuring (2.0.8): Debug > Performance Report is the one report to ask
  for (phone, frames by activity, last 5 launches incl. Android's time
  before main and each 3D load step, 3D quality, memory); the frame
  recorder is always on. 2.3.x: one clock for everything (seconds since
  Dart's main = Launch Timing's): per activity UI / GPU / wait (vsync to
  UI start) avg/p90/p99/max and hiccups (gaps 2.5x the usual, the camera
  stream skipping); hitches (frame over 2x budget or a gap) for the first
  20 s and the last 80; stalls (a 50 ms timer late by 40 ms+: the UI
  thread busy with or without a frame due); events (`PerfRecorder.event`:
  marks, screens, app state, Camera Log lines, launch marks, quality
  steps); RSS every 5 s; heat / battery saver / live Hz / model (Android
  `deviceState`, iPhone `darkroom/device` `state`). Label new costly jobs
  with `PerfRecorder.mark` so they show by name. Debug > Speed Tests (`core/diagnostics/
  speed_tests.dart`, listed in debug_menu `_speedTests`) switch off one
  cost each and tag the frames; they reset on restart. **Run Speed Test**
  (Debug > Performance, first item; `speed_test_run.dart`) is what to ask
  the owner and his testers for: hands-off, ~4 min (synthetic swipes via
  hooks the camera screen sets: `tossDirection`, `open`, `setFancy`), a
  compact result to copy. Add steps to `SpeedTestRun._plan` (part one:
  round the app; part two: the camera swipe with each switch; part three
  (2.5.14): the corkboard scrolled with each of its drawing costs off,
  `_boardSwitches`; part four: Darkroom 98's files browsed in each view,
  then with each screen cost off, `_win98Switches`; ~10 min). Drawing
  switches (`SpeedTests._drawing`) are read in build/paint: flipping one
  redraws the whole app (`SpeedTests.watch`). Hooks: `boardScroll`,
  `explorerShow` / `explorerScroll`. Every result is kept on the phone
  (`SpeedTestHistory`, last 12): Run Speed Test > Earlier Results. Moving
  phases count only frames drawn while something moved (`PerfRecorder`
  tags frames: ticker running or finger down); "drop" = refreshes missed.
  Numbers from Android can be odd (a Pixel's peak_refresh_rate is
  Infinity): check `isFinite` before rounding. If a run misbehaves on a
  phone, ask for Debug > Diagnostics > Crash Reports first.
- **Phone Check** (2.6.12; Debug > Performance, on top; `phone_check.dart`)
  is what to ask for after a build: swipe and corkboard
  (`SpeedPlan.phoneCheck`, before anything warms the phone), Decode Test,
  made-up 12 MP photos for 30 s (at most ten) through `Fe2Engine.develop(keep: false)` (as many
  at once as real ones; not in the shots list, the pace or the board), one
  report, also in Earlier Results. No camera in it. Stop, closing its window
  or leaving the app ends it with what was measured; files are in a temp
  folder, cleared at the end and at the next start. 2.6.12's never ended: a
  closure given to `Isolate.run` took the check, its notifier and the open
  window along, and threw. Isolate work goes in static functions, and a
  thing with a window is tested with its window open.
- 2.0.15: Settings stops the camera's stream while open (as the picker);
  swipes do too (above). Low RAM is <= 4.2 GB now. 2.0.16: under Settings
  the camera screen is a picture of itself (`_coverScreen`; Offstage +
  TickerMode on the real one); a sheet over a live screen redraws it all
  each frame. Same idea would suit any panel that half-covers the camera.
  2.0.16: the viewfinder shuts while the camera is stopped
  (`viewfinder_shut.dart`, driven by `_shutter` from `CameraViewport.freeze`
  without `liveUnder`): a CustomPainter over the still, no shader.
- **Quality manager** (`core/performance/quality.dart`, 2.0.15): dials
  (`fxaa`, `noHalation`, `scale3d`, `cap60`, `lightStrap`, `slowGrain`) read
  by whole_body (edges), settings_controllers (halation, refresh rate),
  BodyQuality (3D scale; labels soften to match), body_swap (strap),
  live_look_preview (grain). Steered from moving frames (PerfRecorder calls
  `Quality.frame`), saved in prefs (`quality.gpu/ui`). Add new costly
  effects as steps on the ladder of the side they load. Debug > Performance
  > Quality Manager.
- **Launch picture** (`launch_picture.dart`, 2.0.15): the 3D model in hand
  saved as a PNG of its box (every 2 s check: at rest, drawn anew, then
  still). At launch, if it matches (body, skin, camera, video, GPU step,
  version, exact size) it stands in for the model; the curtain lifts on it
  only if the moving parts (`WholeBody.poses`: flash tab, dials, nothing
  pressed) are where they were in it, else it waits for the model as
  before. Touches and the volume keys wait (a note says why); the picture
  fades out the frame after the model has drawn under it; given up after
  10 s (Launch Timing: "launch picture given up"). Keep the camera
  screen's tree the same with and without the model (always a Stack at the
  root, LiveFace always present, parts registered on WholeBody), or the
  viewfinder restarts at the hand-over. Anything that changes how the
  model draws at rest must be in `LaunchPicture.wantOf` or the poses.
  MainActivity preloads FFmpegKitConfig (its native libraries) on a thread
  at onCreate; Launch Timing breaks down the time before main. Launch
  curtain: 0.3 s minimum, 100 ms after the camera opens, then ready for
  200 ms in a row, 550 ms fade.
- Slower phones: the camera reopens only after a panel's exit animation
  (`_settled`), the live viewfinder isn't built under a held still, and
  the cork wall's shader tiles are cached (`CorkTiles`, warmed at start).
  Impeller redraws everything every frame (no raster cache): avoid live
  blurs on big areas or under 3D transforms; use `SoftShadow` (baked) /
  `softStroke` (core/theme/soft_shadow.dart) or gradients. Setting
  **Performance mode** (`GlobalSettings.performance`, `FilmUniforms.lite`):
  viewfinder halation off, the body swaps as one picture (`_dragFace`).
- Setting **Fancy graphics** (was "3D cameras"; `GlobalSettings.controls3d`, on by default; the
  tour no longer asks): on = the photoreal bodies (below), controls turn
  with the body. Mid-swap the viewfinder is a still and the camera's
  stream stops until the camera lands (2.0.15, `_startMoving` /
  `_pausedForSwipe`: a running camera holds a Pixel's screen at 60 Hz and
  costs slow GPUs most frames). Debug > Live Viewfinder in Swipes brings
  back the live way (the picture runs under a still of itself retaken flat
  each frame, as the look shader can't run under the 3D turn). Off = **performance mode**
  (`GlobalSettings.performance` is just `!controls3d` since 1.5.1): the
  classic drawn bodies, one frozen viewfinder still, the body swapped as
  one picture, no halation, and 60 Hz on Android (else the screen's
  fastest rate: `darkroom/display`, MainActivity `refreshRate`).
- **Live 3D bodies (1.6.2, Flutter Scene)**: each camera is a real 3D model
  drawn live (`flutter_scene` on Flutter GPU; enabled in the Android
  manifest meta-data `EnableFlutterGPU` and iOS Info.plist
  `FLTEnableFlutterGPU`). Made in Blender by
  `tool/render/blender/export_glb.py` from the same build as the renders
  (`whole_body.py` LAYOUT, `parts.py`, `kit.py`): the procedural Cycles
  materials baked into two atlases (static body / moving pieces: base
  colour x AO, metal-rough, normal), every moving piece its own node
  (`parts.py` `moving()`: `mv.<part>.<press|turn|slide|rock|lever>`), each
  placed part `part.<name>` (Super 8 RUN / camcorder REC = `part.shutteralt`),
  the static body cut into `body.top` / `body.mid` / `body.bot` (the middle
  piece, inside the viewfinder, squeezes or stretches to the phone's
  height). `--env` writes the studio (`studio.hdr`, the renders' soft boxes,
  plus a separate diffuse SH like the renders' dark world).
  `bundle_live.py OUT assets/body3d` copies them in with `manifest.json`.
  Roughness/metal and normal maps go into the .glb as lossless PNG
  (`glb_maps.py`, after the glTF export): JPEG blocks showed as square
  patches in the shine.
  `hook/build.dart` turns the .glb files into Flutter Scene packages at
  build time (`flutter_scene_generated/`, not committed; textures GPU-
  compressed; ~25 MB in the app for both bodies, adds ~4 min to a
  build). App: `whole_body.dart` (`WholeArt.load`: manifest, studio,
  models (`scenes: false` = layout only, for tests); `LiveBody`: one scene
  per body, `fit` (middle piece), `pose` (a screen-space Matrix4, the same
  one the face's widgets are drawn under with `DesignFit.camera`),
  `setPart`; `LiveBodyView`: an unticked SceneView, repaints only on change).
  The build-time importer turns glTF's z round: the face looks down -z,
  the camera sits at -dist. `whole_face.dart` lays the usual control widgets
  on the face (design dp); their parts are `LivePart`s (photo_body.dart
  `BodySprite`), which draw nothing and report their transform (slides,
  turns, presses read off the control's own animation) to the model.
  `SwapBody` (body_swap.dart) always draws the model under the face (same
  tree at rest and mid-swap, so nothing remounts); mid-swap the face is
  drawn under `camera x pose`, the strap from the projected lug. Snapshots
  for the other camera (`_lastLook`) are of the face's widgets only
  (`WholeFace.overlayKey`). Only with Fancy graphics on (`_want3dProvider`:
  on at launch or switched on since; then kept): the camera in hand loads
  (and warms its shaders) behind the launch curtain, alongside the camera
  opening (main.dart, `WholeArt.load(first:)`), the other right after
  (`loadRest`). Until it's in (`WholeArt.isReady`), a toss doesn't move the
  body and a snackbar says "Putting in SD card…" / "Loading film…"
  (camera_screen `_otherReady`); shortcuts wait for it. Switching Fancy
  graphics on shows "Loading cameras…" behind the veil if it lasts. No Flutter GPU (old phones, tests): the
  classic drawn bodies. Desktop check without a phone:
  `tool/live3d/preview.dart` (see its header; Linux + software Vulkan/GL
  under Xvfb). Tests: `whole_face_test` (layout on phone sizes),
  `photo_body_test` (bundled, 3D off = classic, taps).
  Each moving node moves only its own way (`setPart`: slide / turn / lever
  / press (in + 0.93 scale) / rock). Labels on a key's top ride up with
  `OnTop(BodyArt.topOf(part))` (a z-lift under the pose) so they stay on
  the cap at an angle. Never put an opacity (or any compositing) layer
  inside an `OnTop` (Flutter flattens the lift) or round one below 1.0
  (its bounds are flat and crop the lifted label): fade a label's ink
  colour instead (`_AspectDial` / `inked`). The face overlay isn't
  clipped (a flat clip cut off lifted labels near the top edge). The video/photo shutter swap sinks one and raises
  the other (`showShutter`, 420 ms). Digital finishes (silver, grip,
  gunmetal, champagne, two-tone) are baked as `finish.<key>.*` nodes
  (`export_glb.py` FINISHES['digital']); the film body has its own
  (FINISHES['film']: classic, black, brassed, red, tan, green, mint,
  cream: leatherette, shell, plates and plate ink). Skins
  (`core/skins/camera_skins.dart`: catalogue, `cameraSkinProvider` per
  body in `PrefKeys.bodyFinish` / `filmFinish`, `unlockedSkinsProvider`)
  are picked in the Camera Exchange (Settings > Camera Shop,
  `features/skins/presentation/camera_shop_screen.dart`); one choice drives
  the 3D model and the drawn body (`RetroPalette.skinned` via `BodySkins`).
  Locked skins are won in the Win98 games: each has a `SkinUnlock` (game,
  goal, `SkinStats` stat, target); the games call `awardSkins(context,
  stat)` (`win98/games/skin_awards.dart`: counts in `skinProgressProvider`,
  `PrefKeys.skinProgress`, unlocks and shows a "you won" box). Shop icons
  are `SkinCameraPainter`; its labels pick dark/light ink by the colour
  under them. Debug > Unlock All Skins. The film format dial's label turns
  with its top: the old one away, the new one in (`_AspectDial`). Key
  labels stay well inside the cap (turned, its near edge shows). The
  memo card's text keeps its size in the holder (shrinks evenly only if
  it can't fit). Changing stock slides the cards through the holder's
  window as one strip (`_MemoHolder`: old card out, new in, from the side
  the new stock is on in the catalog; a fixed `_PlasticGlare` on top;
  `memo_slide_test`).
  Ruined shots show a darkroom excuse + Copy error report (`errorReport`).
- `AppInfo.version` must match pubspec (test/app_info_test.dart).
- Tablets / wide screens: with the 3D bodies the held body is fitted to the
  screen height (`SwapStage.bodyWidth`, design aspect 412 / (968 x 0.9))
  and centred, its rounded ends on the desk at the sides; phones keep the
  full width. Drag travel uses the same width.
- Accessibility: system text size is honoured up to 1.3x (`app.dart`,
  `MediaQuery.withClampedTextScaling`); Darkroom 98 ignores it (fixed pixel
  font, `Win98Scale`). The camera's controls carry `Semantics` labels; keep
  that for new buttons. `onboarding_screens_test` runs at 1.0x and 1.3x.
- Camera session: "inactive" does NOT close the camera (Android sends it on
  any focus blip; closing made the Pixel's viewfinder flap). Only hidden /
  paused do. `CameraLog` keeps recent session events: Win98 Help > Debug.
  It's kept in a file across launches (Copy pastes it). "Ready" isn't
  "live": `PreviewProbe` compares two tiny reads of the raw preview texture
  after each open and every 6 s, logs frozen pictures and reopens (three times
  at most; the third after a 1.5 s rest with the camera list read afresh:
  2.3.17 report, a picture frozen through two reopens after a resume)). A swipe's still only drops when no finger is down (`_dropWhenIdle`
  waits for it).
- Film lenses (`LensKind`, the tray in the viewfinder's top-left corner):
  `shaders/lens.frag` over the viewfinder (uCrop = the frame, so the lens
  sits on what's photographed), `LensRenderer` in the photo before the film
  (and `finish` after it: the fish-eye's black is unexposed film, no grain,
  rim and halo redrawn). The fish-eye's numbers (`FISH_*` / `fish*`) must
  match; a test checks. Wide only where the back has an ultra-wide
  (`ultraWideProvider`; Android: zoom below 1x, iPhone: listed), and wide /
  fish-eye are the only way to it. TELE (2.3.23, `LensKind.tele`, last in
  the enum so no uLens moves; `plain`: no shader branch, nothing drawn)
  the only way to the telephoto, offered only where there is one
  (`teleProvider`): iPhone opens the listed telephoto camera (`_Config.tele`);
  Android's back camera is one logical camera that changes lens by zoom, so
  `MainActivity.teleInfo` reads its physical lenses (35 mm equivalents, main
  = nearest 25 mm, tele = longest if 1.8x+; Camera Log "back lenses") and
  ZoomController puts TELE at 1.04x that ratio and caps every other lens at
  0.9x it (the fallback). Pinned (2.3.23, `packages/camera_android_camerax`,
  DARKROOM.md): the lenses' physical ids too (`Tele.mainId/wideId/teleId`,
  read before the camera first opens), `_Config.physical` per lens and
  `pinLens` before each open, so every stream comes from one physical lens
  (CameraX `setPhysicalCameraId`): no switching at all (zoom, low light,
  close focus). Each lens zooms from 1x; a lens change restarts the camera
  behind the viewfinder's shut (`lensChangeRestarts`). Refused at open, or
  frozen twice running, it unpins for the session (Camera Log says so). Tilt-shift is off the
  lens lists (kept in code and shader). A lens change shuts the viewfinder
  (`LensChange` -> `_changeLens`), waits for the camera's zoom / switch,
  then opens. A new camera of the same kind whose viewfinder differs
  (shape, sensor mode) holds the old layout while it shuts
  (`heldLayoutProvider`) and opens on the new. `_checkStuck` puts right a
  stopped camera or a held still left behind at rest (logged "unstuck").
- Colour filter lens (2.5.22, `LensKind.colorFilter`, after tele so no
  uLens moves; on every camera's list): five glasses (`FilterGlass`, per
  camera in `filterGlassProvider`, kept with the lens as `remember.glass`).
  Coloured glass in front of the film (the owner: not a flat tint; colours
  shifting through the frame, mostly in the light tones; real filters as
  the model). `FilterGlass`: each glass a transmission curve 400-700 nm;
  RGB split Smits-style into white + cyan/magenta/yellow + red/green/blue
  smooth spectra, and each film layer (Gaussian sensitivities) takes what
  the glass passes of each: 12 log transmissions, worked out once
  (`middle`; `edge` = the curve moved `shift` nm along the spectrum and
  x1.3 denser, like a coated filter at an angle). Per pixel: density by
  lightness (`lightFrom`..`lightTo`: shadows untouched), greys keep about
  their brightness (`keep`, the meter through the glass), the middle's and
  the edge's glass mixed by radius (`edgeMix`), then a glow of what's above
  `glowFrom` in the glass's colour (`tint`), screen. Same everywhere:
  viewfinder `lens.frag` branch 11 (uniforms 7-34 = `FilterGlass.uniforms`,
  `GLASS_*` defines = the Dart constants; a 17-tap glow) drawn by
  `GlassPreview` UNDER the look shader (LensPreview passes it); photo
  `FilterGlass.apply` in `_exposures` right after the lens, before the film
  (33³ tables mixed by radius, a blur on a ~200 px map; ~1.4 s for 12 MP);
  video `VideoLens` with `front` (two lut3d + a radial mask PNG via
  alphamerge/overlay (maskedmerge can't stop on a looped input), lutrgb +
  gblur + colorchannelmixer glow, screen), put by `VideoFilters._head`
  between the crop and the look. Tests: cube = grade, shadows clean, edge
  differs, viewfinder shader = photo (`glass_viewfinder_test`, < 3 levels),
  video = photo checked at < 1 level when made. Skia fallback: `colorMatrix`.
  `LensRenderer` does nothing for it. Film: the filter wheel down the left
  edge (`FilmDials._wheel`: drag up/down, one filter per 54 px, drawn with
  detents (`_detents`), a click and the change as each passes halfway,
  settles with a spring into the filter a flick carries it to; each glass
  a screw-in filter, `glassSwatch`; at rest it dims and the names fade
  out completely, the rim and glasses stay). Digital:
  the OSD colour menu (`_FilterReel`: a pixel-font reel, jumps a filter per
  30 px swipe or tap above / below, opens to show the list, folds after
  1.4 s). Tuned with the owner on sample sheets (option G of several:
  real glass on the highlights + glow; then starker, plus the centre-out
  turn): Honey amber, Sunset orange with pink-lavender skies, Rose pink,
  Lilac lavender to magenta corners, Lagoon aqua to teal.
- Specials (`CameraSpecial`): one per camera, the film viewfinder's
  top-right chip / the digital OSD's key (`CameraSpecials.press/chip`).
  ME has its own controller (the first exposure is held with its lens and
  queued with the second, `PhotoJob.firstPath/firstLens`; the pipeline draws
  each lens before adding them). A queued shot gets a quick preview (lens and
  exposures, no film, `PhotoJob.previewPathOf`) for the darkroom trays; the rest step `specialProvider` (per camera,
  0 = off). LEAK and FX change the photo (`Specials`, PhotoJob.leak /
  colorFx), FADE the video graph (VideoJob.fade), SELF the shutter
  (`CaptureController`, `countdown`). Digital cameras get lenses too
  (`DigitalKeys`); cine cameras none yet.
  While the camera is closed the viewport keeps the last stream's aspect
  (`_lastPreviewAspect`), so the frozen still never squashes.
- App icon shortcuts (`core/device/app_shortcuts.dart`, quick_actions):
  Corkboard, Darkroom 98, the last film and last digital camera (titled
  after them, refreshed when the selection changes). Taps and notification
  taps are `pendingRouteProvider` routes; camera_screen `_follow` closes
  what's open, sets the mode and pushes the screen (also read once after
  the first frame, for a cold launch).
- Store rating prompt (`core/review/review_prompt.dart`, in_app_review):
  our own sheet first ("Give us a shoutout!", `features/review/rating_sheet.dart`,
  No thanks / Yea!; Yea! opens the store's prompt; shown via `appNavigatorKey`),
  asked once, after the 5th launch and the 10th developed print, 3 s after
  a print comes out (`PrefKeys.launches` / `developed` / `reviewAsked`);
  Debug > Rating Prompt. A print coming out in the app also plays a soft
  tick (`Sfx.keyUp`) and a light haptic with the banner.
- Swipe up on the camera opens the film/camera carousel; swipe down closes it.
- Phone gestures win at the edges (`core/device/system_gestures.dart`): our
  drags (the camera toss too) ignore touches that start in the home strip (bottom ~56dp), the
  notification strip (top) and the back strips (sides), except level with
  the peeking camera, where `MainActivity.kt` (kept in the repo; channel
  `darkroom/gestures`) asks Android 10+ to keep its back gesture off both
  edges. The camera screen releases those strips while another screen is
  on top.
  Carousel works in landscape. In the carousel, sideways swipes work anywhere
  on screen; closing needs a clearly downward swipe (deadzone).
- On the camera screen, swiping sideways on the stock name or the film box
  steps to the next/previous stock without opening the carousel.
- Zoomed-in photos pan; swiping to the next photo only works at normal zoom.
  The film print viewer uses `PhotoPager` (`viewer/presentation/zoomable.dart`,
  raw pointer handling, PageView physics off): a swipe needs 24 dp clearly
  sideways, a second finger always turns it into a pinch, double tap zooms
  2.5x / back out, double tap + slide zooms gradually (down = in), a swipe
  up or down puts the print away, a single tap (after 300 ms) off the print
  closes it. Tested in `photo_pager_test`.

## First run

- Permissions still off after the tour (`missingPermissionsProvider`,
  `core/device/permissions.dart`, channel `darkroom/permissions`: granted /
  request / openSettings): camera = the viewfinder's "Allow camera" (asks,
  or the app's settings page once the phone won't); mic / photos = a small
  note at the foot of the frame (`_PermissionNote`), one tap. Notifications
  are optional, never nagged. Rechecked on resume; a mic allowed later
  reopens the camera with sound.
- Camera presets: every stills body opens with `max`, every video body
  with `veryHigh` (`presetFor`), so changing stock / camera only reopens the
  camera between stills and video.

- How it works (`features/help/`): looping drawn gesture demos
  (`GestureDemo`, CustomPaint, `GestureGrid`) + three facts; Settings top,
  Darkroom 98 Help, the tour's gestures page, and a one-time "New here?"
  snackbar (8 s, X) after a tour skipped before that page (`PrefKeys.tourSkipped`;
  Skip asks "Are you sure?"). "FLIP" is engraved under the lens dial
  (`LensFlipCaption`: the skin's ink on the 3D bodies, from the palette on
  the drawn ones; the classic top bar has 12 dp under it for it).
  Pages with them never settle: tests pump, not pumpAndSettle.
- `OnboardingScreen` (features, gestures, name, permissions with reasons,
  one Allow all) shows once (`PrefKeys.onboarded`); Win98 Help > Welcome
  Tour replays it. Camera + mic are asked by opening a CameraController
  once (the camera plugin has no request call). The name
  (`userNameProvider`) goes on the print backs' lab stamp and in Tip of the
  Day; change it in Win98 Start > User Profile.

## iPhone widgets (2.4.14)

- `ios/DarkroomWidgets/DarkroomWidgets.swift`: one widget (`DarkroomDeveloping`)
  in five families (lock: circular, rectangular, inline; home: small,
  medium) + an iOS 18 `ControlWidget` (lock screen corner / Control Center:
  controls draw only symbols, so the rabbit is a custom symbol,
  `Rabbit-eyeless.symbolset` from `tool/icon/make_symbols.py`).
- A custom symbol for a control needs the three masters SF Symbols exports
  (Ultralight-S, Regular-S, Black-S). With one master it compiles and draws
  in the app, but the control is a blank circle everywhere (2.5.4 to
  2.5.11: five blind tries). Anything on the lock screen / Control Center
  that can't be seen from here: `tool/ios/lab` (a tiny app + widgets + a UI
  test that opens Control Center's gallery on a simulator; run the "Symbol
  lab" workflow on the branch, screenshots in its `labshots` artifact).
  Look there before sending him a build to try.
- Not in the repo's Xcode project (there is none): `tool/ios/add_widgets.rb`
  (xcodeproj gem) adds the target after `flutter create` in build-apk.yml,
  with the app's version/build, embedded before Flutter's Thin Binary.
- Data: `WidgetBridge` -> AppDelegate `darkroom/widgets` -> one keychain item
  in group `$(AppIdentifierPrefix)com.dingo.darkroom.shared` (both
  entitlements; prefix read from Info.plist `DarkroomKeychainPrefix`). An App
  Group needs a manual portal step the API key can't do ("Authentication
  failed" at export), hence the keychain. The archive is unsigned, so the
  workflow ad-hoc signs it with the expanded entitlements before export, or
  the export drops them. Branch check: dispatch build-apk with `sign_check`.
- Taps: `darkroom://open/corkboard`, `/camera/<id>`, `/` (Flutter deep
  linking on; `_Links` observer handles them first; `onGenerateInitialRoutes`
  keeps the camera as the first page).
- Pictures: `make_icons.py widget_assets()` (Glyph-* template, Mark-* colour,
  per look, rabbit centred on its face).

## Android widget, tile, camera app (2.4.16)

- `DarkroomWidget.kt` (AppWidgetProvider, RemoteViews `layout[-v26]/widget_small|medium.xml`,
  fonts only from v26): wide when the min width is 250 dp or more. Data:
  `darkroom_widget` prefs + `files/widget/<id>.png`, written by MainActivity
  `darkroom/widgets` from `WidgetBridge`. An inexact alarm at the next ready
  time redraws it; the "Next ready in" line is a counting-down Chronometer.
- Flippers (the count's roll, the photo widget's crossfade): a ViewFlipper
  replays its in-animation whenever `setDisplayedChild` is sent, even for
  the side it already shows, and the widgets redraw often. So
  `setDisplayedChild` only goes out when the number or photo changed; an
  unchanged redraw puts the same content on both sides and leaves the
  flipper alone (`animateFirstView="false"` too, for a launcher re-inflate).
- Party Roll on the widget: big number, "photos · N yours", the party's name
  and hours (one line each). `Fit` measures the fonts against the widget's
  real height and drops the name, then the hours, rather than running off
  the bottom.
- `DarkroomTile.kt`: TileService; locked: `unlockAndRun`.
- Camera app: the camera intents on all four launcher entries (only the
  enabled one resolves). Secure (lock screen): `setShowWhenLocked` +
  `requestDismissKeyguard`, closed if not unlocked: prints stay private.
  IMAGE_CAPTURE (returning a photo to another app) left out: it would skip
  developing. The Pixel's double-press-power always opens Google Camera.

## Haptics (2.6.2)

The profile and how to tune it: **docs/HAPTICS.md**. Code:

- `Haptics.cue(name, sound:, variant:, scale:)` (lib/core/device/haptics.dart) is the only way
  the app asks for a haptic. The profile (`assets/haptics/profile.json`, `HapticProfile`) maps
  the cue to a moment, a preset or nothing. With a sound, `Sfx.play(started:)` says when the
  player really started (after its seek and play calls), then `sync` (per phone) + the cue's
  delay. A cue's `gap` drops repeats closer than that.
- iPhone: `DarkroomHaptics` in AppDelegate.swift, Core Haptics; each play builds its pattern
  (so `scale` works); hums ramp intensity and sharpness by control curves. Auto-shutdown
  engine, `warm()` from the camera screen.
- Android: `DarkroomHaptics.kt`. Android 12+ with the primitives: a composition (each primitive
  at its time or right after the previous ends, real durations from the phone). Else a waveform
  (taps 10/18 ms pulses, hums 20 ms steps), else predefined clicks. USAGE_TOUCH, so the phone's
  touch feedback setting applies (as with the presets).
- The shutter press's haptic used to play twice (the controller and the button); now only the
  button's cue (the self-timer's shot has `timer.fire`). Recording likewise (`record.start`
  at the press; `record.started` / `record.saved` when the phone confirms, off by default).
- Debug > Haptics Lab: events (with their sounds) and patterns; strength and sync sliders; old
  presets to compare; test dial; loads the `speed-plan` branch's profile over the app's and can
  keep it for the whole app (SharedPreferences `haptics.profile`).
- Possible next: Android 16 envelope effects (`BasicEnvelopeBuilder`, real hums on Pixels),
  random jitter per play, Settings > Haptics Off / Subtle / Full (a global scale).

## Art

- App icon: an RGB-split rabbit with X'd-out eyes on near-black. Generated by
  `tool/icon/make_icons.py` (Pillow + numpy): Android adaptive + monochrome
  (themed icons), legacy round, notification glyph, iOS 1024
  default/dark/tinted, and the GitHub social preview `docs/social_preview.png`
  (the owner sets it by hand: repo Settings > General > Social preview).
- **App icon picker (2.4.11)** — `lib/core/brand/app_look.dart`: Original,
  eyeless rabbit, Instant, Lens. Promise to the owner: once anything but
  Original is picked, the X-eyed rabbit never shows again, anywhere (store
  listings aside, and the pickers' Original tile, which keeps its eyes). So every rabbit asks `Look.eyes` (`RabbitMark`,
  `DarkroomMarkPainter`'s default, `PixelIcon.rabbit`, `CameraSpec.artwork`
  → `assets/artwork/eyeless/` copies made by `tool/icon/eyeless_artwork.py`;
  re-run it after re-rendering artwork), and `test/app_look_test.dart` fails
  on any rabbit that skips it. Android: one launcher activity per icon
  (`MainActivity` + `LookEyeless/Instant/Lens` subclasses, same manifest
  attributes — keep in step; `LaunchTheme.Eyeless` splash), swapped in
  `onStop` (`Looks.kt`); the pick is in `darkroom_look.xml`, the only file
  Android backup keeps (`res/xml/*rules.xml`). iPhone: alternate icons
  (`AppIcon{Eyeless,Instant,Lens}`, listed by build-apk.yml's perl line) and
  the keychain (survives a reinstall); the launch screen is plain dark for
  everyone. Icons: `make_icons.py` (`EYES` switch) + `camera_looks.py`.
- The rabbit in the app, used sparingly: `DarkroomMark`
  (`core/theme/darkroom_mark.dart`) pressed into the camera
  bodies' lens-flip cap and on the lab stamp on the back of prints; the
  shutdown screen's `PixelRabbit`; the 16x16
  `PixelIcon.rabbit` on the Win98 Start button, Start menu banner and About box.
- Film boxes / camera pictures (`assets/artwork/*.webp`, 1024 px) are 3D
  renders made with `tool/render/` (three.js r185 + three-gpu-pathtracer in
  headless Chromium; see its README). They say **DARKROOM**, with the rabbit
  (`lib/logo.js`) on the film boxes, Super 8 cartridge and instant camera.

## Backlog

1. Tidier camcorder viewfinder in its artwork.
2. (The viewfinder must match the saved photo: CCD bodies that save small
   set `LookSpec.pixels`, jpegPixel `lowRes` = the long edge; checked by
   `viewfinder_match_test`, `SRC=photo SHOTS=dir`.) Digital camera looks: tune against reference photos when the owner sends them
   (1999 Floppy Cam done in 1.6.8, 2003 CCD Compact in 1.6.10, Y2K Flip Phone in
   1.6.14: 480 px square, soft lens via negative `sharpen`, 16 levels; Toy Pixel Cam (1.9.7) after the
   Game Boy Camera: 160 px, edge enhancement, 4x4 Bayer `dither`; `CAMERA=id dart run tool/look_preview.dart
   outdir photos...` renders photos through a digital body's still pipeline).
3. First iOS run: the CI .ipa builds (build 19); still to try it on the owner's iPhone.
4. (Done 2026-10-07, build 35: CI uploads to Play internal testing.) If
   the owner drops the Cloud project, delete the secret; builds then go up by hand.
