# Darkroom change log

Running list of requested changes and when each one landed.

**How to read it**

- `[ ]` planned · `[~]` in progress · `[x]` done · `[-]` dropped
- Done items end with `→ version · date · commit`.
- Item numbers (e.g. **3.2**) stay fixed, so you can say "do 3.2 next".
- New requests go at the bottom of the current revision, or into a new
  revision section.

---

Finished items live in `docs/CHANGELOG-archive.md`.

## Revision v0.2 (requested 2026-10-06)

Ships as app version **1.3.x**, one patch number per batch:
A = 1.3.0 (quick fixes), B = 1.3.1 (pipeline, Polaroid, zoom),
C1 = 1.3.2 (Win98, reels, landscape, feedback), C2 = 1.3.3 (mode switch,
darkroom, corkboard, ambience).

### 1. Carousel & navigation


### 0. Feedback on 1.3.1 (build 13)



### 2. Photo & video previews (film & digital)

- [ ] **2.5 Share sheet preview:** sharing a video on Android shows only the
  file name. Pass a thumbnail to the share sheet.
  Tried in 1.3.0 (build 11): a provider that serves a first-frame thumbnail.
  The owner confirmed the sheet still shows no thumbnail. Low priority; revisit.
  2.6.15: see 306.

### 3. Camera UI & viewfinder

- [~] **3.1 Mode transition:** replace the Film ↔ Digital fade with a large
  slide: the whole camera slides off and the other slides in. Possibly add a
  "swap device" sound. Remove the slider switch and add another obvious
  control for swapping. *Build a demo first for approval.* → 1.3.3 · 2026-10-06 · 3cd4a8f (build 15)
  Demo: the other camera peeks in from the screen edge; tap or pull it in and the bodies slide past each other with a swap sound. Tell me if you like it.
  Feedback on build 15: wants real physicality (tossing one camera aside, grabbing
  the other, seeing the rest of the body pass by). Brainstorming before rebuilding.
  Chosen: thumb toss + real camera body. Rebuilt: drag the body sideways (it
  follows the thumb, tips away in perspective) and flick or drag far enough
  to toss it; the other body comes in on the same motion and settles with a
  spring. Each body runs past the screen: rounded end, side wall with strap
  lug, neck strap (film) / wrist cord (digital). Tap the peek still works.
  → 1.3.6 · 2026-10-06 · 41bebd1 (build 21, first private-key build)

### 4. Windows 98 mode & darkroom


### 5. Performance & general


### 6. New feature: Polaroid camera (Film mode)


### 7. New stock / camera pipeline


### 8. Look quality (requested 2026-10-06)

- [~] **8.1 Film and digital looks:** the looks don't yet behave like the real
  formats and can read as a cheap filter. Plan to iterate (see chat): reference
  contact sheets per look, an on-phone tuning screen, then fixes per stock.
  - [x] Ektar 100 against the owner's 5 reference scans: azure skies (not navy),
    warm true reds, golden yellows, deep greens, deep slightly warm blacks,
    clean highlights, less halation. → 1.3.8 · 2026-10-06 · c9b7554 (build 23)
  - [x] Grain rebuilt for every stock: real grain structure (crisp, clumpy,
    mostly luminance) instead of soft blurred noise; strength sets amount and
    size (weak barely there, strong obviously film). Ektar Normal matches the
    scans. → 1.3.8 · 2026-10-06 · c9b7554 (build 23)
  - [x] Portra 400 against the owner's 5 reference scans, as the stock that reads
    most obviously as film: green-teal shadows, warm cream highlights, soft
    contrast, peachy skin, visible grain matched to the scans.
    → 1.3.9 · 2026-10-06 · 1c9e691 (build 24)
  - [x] HP5 400 against the owner's 4 reference scans: neutral, deep blacks,
    stronger contrast, crisp heavy grain that builds toward the highlights
    (as B&W negatives do), grey (not orange) glow round lamps.
    → 1.3.10 · 2026-10-06 · 286ae6f (build 25)
  - [x] Polaroid 600 against the owner's 5 reference scans: washed-out cream
    highlights (never white), navy-teal shadows, very compressed colour;
    frequent instant-film flaws (sparkles, roller streaks, a ragged
    undeveloped edge, a fogged corner); the frame everywhere in the app is
    now off-white with an embossed texture instead of flat white.
    → 1.3.11 · 2026-10-06 · a085f1e (build 26)
  - [x] Super 8 against the owner's 4 reference scans: always landscape (a
    landscape slice when the phone is upright); reels are full-gate scans
    with the sprocket hole on the left and slivers of the neighbouring frames,
    in the viewfinder too (rotates with the phone); faded colour (lifted
    blacks, soft highlights, olive mids), soft focus, clearly visible
    flicker, more dust / hairs / scratches and the odd warm flare.
    → 1.3.12 · 2026-10-06 · 667a263 (build 27)
  - [ ] The digital bodies: waiting on reference photos.

### 9. Distribution (requested 2026-10-06)

- [~] **9.2 Proper signing + Play Store:** a private upload key (GitHub
  secrets) replaces the public test key; CI also builds an .aab for the Play
  Console internal testing track, so installs come from Play with no
  warning. Signing → 2026-10-06 · cc84d67 (secrets added; first private-key
  build is the next push). Play Console waits on the owner's ID check; later, CI
  uploads each build to Play by itself.

### 10. Requested 2026-10-06 (after build 27)


### 11. Requested 2026-10-06 (after build 31)


### 12. Requested 2026-10-07 (after build 38)


### 13. Requested 2026-10-07 (after build 39)


### 14. Requested 2026-10-07 (after build 40)


### 15. Requested 2026-10-07 (after build 41)


## 18. Darkroom close-up, quieter, settings, tape audio (2026-10-07)

- [-] **18.6 Logo eyes:** blue X on the left, red X on the right (opposite
  their fringe colours). Sample sent; Owner: keep the old logo for now.

## 20. Big batch: Win98 swipe, crash reports, close-up, volume (2026-10-07)

Answers: 3D buttons pre-rendered; crash reports on the phone only; Win98
comes in with a CRT power-on; start screen also asks for a name; Win98
swipe is LEFT in digital mode (right still swaps to film).


## 21. Real 3D shutters, monitor slide, profile, battery (2026-10-08)

Answers: turntable renders, no 2D/3D switch.


## 23. CRT switch-off, steady LCD, SD Empty, 3D shutters on (2026-10-08)

- Monetization: parked until the app is further along (owner).
  → 21.1, 23.1-23.4: 1.4.1 · 2026-10-08 · 562cea4

## 24. Polish toward a public release (2026-10-08)

- [ ] **24.3 3D buttons** "pretty bogus": answered (cost of full 3D);
  decision pending, tracked in docs/RELEASE.md.

## 26. 3D controls, debug window, steady still (2026-10-08)

- [~] **26.1 3D controls** (24.3 decided: worth it; the live preview read as
  "budget", so a path-traced film body is being tried:
  `tool/render/items/filmback.js`, first test render lost its textures;
  parked for 27): every control (shutter,
  flash, zoom, flip, gallery) a 3D object turning with the body; body stays
  2D. First a live three.js preview page to tune the look
  (`tool/preview3d/index.html`, published as an artifact), then renders.

## 29. 1.5 on-device fixes (2026-10-08)

- [ ] **29.9 More 3D depth**: options shown (taller parts, stronger tilt,
  deeper shadows); parked for now.

## 47. Before production (2026-10-15)

12 closed testers opted in by 2026-10-14; production access can be applied
for from 2026-10-28 (reminder set for 2026-10-29).

- [~] **47.1 Monetization**: built in 1.7.0 (48.x); Play product still to create
- [ ] **47.2 Bug fixes and cleanup**
- [ ] **47.3 Store page**: finish the listing, take new screenshots
- [ ] **47.6 Google's publishing info**: the Play Console forms needed to
  publish (App content, production access questionnaire)

## 56. Skins, tablets, low graphics (2026-10-22)

- [ ] **56.7** Tablet swap frame rate: needs the tablet's model and a
  Performance Recorder report.
- [~] **56.11** Landing in landscape (Darkroom 98, corkboard): the page
  flickered upright for a frame as the app really turned. Android's
  jump-cut showed the last portrait frame turned; now seamless rotation.
  To confirm on the Pixel.
- [~] **56.12** Smoother: Android asks for the screen's fastest refresh
  rate (MainActivity `preferredDisplayModeId`; it ran at 60 Hz on the 90/120
  Hz Pixel); performance mode (Fancy graphics off) asks for 60 Hz
  (channel `darkroom/display`). To confirm on the Pixel.

## 57. Stocks (2026-10-25)

- [ ] **57.3** Owner tunes the new looks on the phone.
- [ ] **57.4** Owner fine-tunes the current film stocks (Vivid, Portrait,
  Classic, Instant, Super 8).
- [ ] **57.5** Real artwork for the new stocks and cameras (placeholders now
  reuse existing renders): 3 canisters, a disposable, a 70mm can, webcam,
  DSLR, toy cam, MiniDV camcorder.

## 58. Ideas after 2.0 (2026-11-02)

- [ ] **58.1 Request the film from the lab** (Pro only): every print belongs to
  its roll; in the print viewer "Request film from lab" offers:
  - **One strip:** the 6 frames of the roll's quarter the print is in
    (1-6, 7-12, 13-18, 19-24).
  - **The whole roll:** all 24 frames on a contact sheet (rows of strips,
    the photos keeping their shape; more practical than one long strip).
  Either as **negatives** (inverted, orange mask for colour, frame numbers
  and edge print along the rebate) or as the **corrected scan** (the prints
  as developed). Comes back as one image, made for sharing.
  - 35 mm first. Instant: not a roll, so something else, maybe a collage
    of the pack (could overlap a built-in collage feature, 58.2: decide
    together). Video stocks (Super 8, Epic 70): to figure out later.
- [ ] **58.2 Collage** (idea): a built-in collage of prints; may cover the
  instant-pack case of 58.1.
- [ ] **58.3 More camera settings** (idea): aperture / manual controls where
  the phone allows; pick a specific lens on multi-camera phones.
- [ ] **58.4 Fish-eye lens attachment** (idea).
- [ ] **58.5 Digital camera effects** (idea): filters and other in-camera
  effects of the era.
- [ ] **58.6 Double exposure** (idea) and other physical film camera tricks.

## 59. Smoothness and memory (2026-11-04)

- [x] **59.1** → 2.0.7 · Swap hiccup: the 3D model drew a frame behind its keys
  (parts reported while painting, after the model). `LiveBody.syncParts`
  reads every `LivePart` right before the model paints (`_SyncParts`).
- [x] **59.2** → 2.0.7 · RAM: `DeviceMemory` (channel `darkroom/device`) sizes
  prints developing at once (≤3.2 GB: 1, ≤4.5: 2, ≤6.5: 3, else cores/2 ≤ 4)
  and the image cache (40 / 64 / 100 MB). RAM shown in Debug > Development Stats.
- [x] **59.3** → 2.0.7 · 3D textures: `slim_glb.py` (run by bundle_live.py)
  splits each body into a base (one skin, body maps 2048, 9 maps), `_hd`
  (dropped later, 59.8) and
  `_skin_<k>` swatches (base colour + only the maps that differ). The app
  swaps a swatch's textures onto the one set of finish panels
  (`LiveBody.wear`) and releases each scene template after loading.
  Measured (desktop preview): film 96 MB hd / 48 MB normal, was ~208 MB.
  Download: 3D packages 61 → 43.5 MB.
- [x] **59.4** → 2.0.7 · Print viewer decodes at the screen's long edge;
  full size only for the print in view while zoomed (4096 cap on low RAM).
- [x] **59.5** → 2.0.7 · Low RAM (≤ 3.2 GB) is chosen for automatically:
  halation off, 60 Hz, 3D adaptive render quality (min 0.5) and ≤ 1080 px
  wide, studio light built at 512. Debug > Memory Report.
- [x] **59.6** → 2.0.7 · Six long, untimed sounds ship as AAC (.m4a): sfx 2.0 →
  1.1 MB. The slowest phones (≤ 2.2 GB, or ≤ 3.2 GB with ≤ 4 cores:
  `DeviceMemory.lowest`) start their first run with Fancy graphics off and a
  note after the tour (`PrefKeys.lowGraphicsNote`); Settings' Fancy graphics
  says effects are reduced on low-RAM phones.
- [x] **59.8** → 2.0.7 · Sharp (4096) body maps dropped after a side-by-side at
  Pixel size (only brushed-metal streaks a touch crisper): the `_hd`
  files are gone (3D packages ~34.6 MB). Screens >= 1100 px draw the 3D
  body at 90% (`renderScale`; labels and controls are on top, full
  sharpness). Artwork re-saved at 800 px (1.46 → 0.86 MB).
- [x] **59.9** → 2.0.7 · Low-RAM 3D quality is steered by our own `BodyQuality`
  (Flutter Scene's adaptive mode judged frame periods, so at 60 Hz it could
  never step back up): during swaps, 30-frame windows of build/raster time;
  6+ frames over 16.7 ms = 15% step down (then 2 windows' pause), no late
  frame and mean < 10 ms = 15% step up. Floor 60%, and never under 648 px
  wide. FLIP and the format dial's label soften with the body (`_soft`,
  a paint mask blur: no layer, keeps the OnTop lift).
- [x] **59.10** → 2.0.7 · Debug > Performance > 3D Quality Stats (`BodyQuality.report`:
  screen, normal / lowest / current draw width, time and frame times at
  each level, swaps, every step); steps marked in the Performance
  Recorder, a summary line in its report (`PerfRecorder.extras`).
- [ ] **59.7** Not done: a patched 3D loader skipping mip 0 (two-size files
  do the same), drawn cameras by default for existing low-end installs.


## 60. Smoothness, part two (2026-11-04)

- [x] **60.1** → 2.0.8 · Debug window: a long tool description scrolls
  (Win98 scrollbar; starts at the top for each pick).
- [x] **60.2** → 2.0.8 · Pixel 9 Pro sat near 60 Hz: the display mode alone
  doesn't hold an adaptive (LTPO) screen up. MainActivity now also sets
  `preferredRefreshRate`, votes the rate on Flutter's SurfaceView
  (`Surface.setFrameRate`, CHANGE_FRAME_RATE_ALWAYS, again when the surface
  is made) and, on Android 15+, asks every view for the HIGH frame-rate
  category (NORMAL in performance mode / low RAM). Performance Report: "slow"
  is now UI or GPU over budget (the old total span counted frames that were
  only late, not dropped), and each activity shows its real fps.
- [x] **60.3** → 2.0.8 · Keys jittering on the body mid-swipe: Flutter Scene
  re-showed the last body frame whenever one frame of GPU work was still
  running (`maxGpuFramesInFlight` 1, now 0), and renders into a ring of only
  two textures, so with the UI thread ahead of the GPU a frame could show a
  later body. `_BodyScene` (whole_body.dart) renders, copies each frame
  into its own ring of three, and draws that (falls back to the library's
  picture if a backend can't copy).

## 61. Speed on every phone, faster launch (2026-11-04)

Measure first. Already done: 59.x (low RAM, slim 3D, prints at screen
size, BodyQuality, AAC sounds), 60.x (full refresh rate, no 3D pacing).

- [x] **61.1** → 2.0.8 · Measuring build: time before Dart's main (Android
  `Process.getStartUptimeMillis`, iOS process start), Launch Timing marks
  for each 3D step (static resources, studio light, model, skin, shader
  warm-up). (Flutter Scene's own frame stats: not yet.)
- [x] **61.2** → 2.0.8 · Debug > Speed Tests switches (`SpeedTests`), marked in the recorder:
  3D anti-aliasing (auto = MSAA / FXAA / none), 3D render scale, viewfinder
  look off, halation off, CRT bulge off, Quick Launch (saved; 0.3 s
  floor, 150 + 0 ms holds, 300 ms fade). Frames get a "[...]" tag. (3D
  anti-aliasing: FXAA vs auto; 3D scale: 70%.)
- [ ] **61.3** Launch without waiting for the 3D body: open on the drawn
  body, cross-fade to the 3D one when it lands (visible: show first).
- [ ] **61.4** Studio light baked offline instead of built from studio.hdr
  each launch (if Flutter Scene loads prefiltered maps).
- [ ] **61.5** Settings by measured speed (a first-run GPU probe or the
  first swaps' frame times), not just RAM: 3D scale, AA, halation, rate.
  Covers mid-range phones, GLES-only phones (S10+) and tablets (#62).
- [ ] **61.6** (Owner's 4 fps at rest was the FPS counter's own redraw.)
  Darkroom 98 at rest: find what redraws (FPS counter > 0 with
  nothing moving re-runs the full-screen CRT filter each frame).
- [x] **61.7** → 2.0.8 · Debug tidied: one Performance Report (phone +
  frames + launches + 3D quality + memory, Clear / Copy), the recorder
  always on (15,000 frames); gone: Performance Recorder, 3D Quality Stats,
  Memory Report, Launch Timing, System Info (all in the report), Frame
  Timing Graphs (FPS Counter + report). Folders: Darkroom, Pro & Unlocks,
  Performance, Speed Tests, Diagnostics, First Run & Prompts.
- Owner's numbers (2.0.7, Pixel 9 Pro): launch 1.6-1.9 s; 3D in ~1.0 s and
  camera open ~1.1-1.4 s side by side, then the 450 ms hold. Camera at rest
  ~40 fps (film grain ticks at 24, camera 30, unsynced: idea, tick the grain
  on camera frames).
- Owner's Speed Tests (2.0.8, Pixel 9 Pro): Quick Launch 0.96-1.26 s (was
  1.6-1.9); the 3D model read (0.23-0.9 s) + skin (~0.17 s) is now the long
  pole, camera open ~0.35-0.64 s. 3D 70% / FXAA: no visible loss, little
  GPU change (swaps are UI-thread bound: UI 6-8 ms vs GPU 4-6). No CRT:
  no change in Win98 GPU (~8-9 ms): the cost is elsewhere. Memory: each 3D
  body 192 MB of textures = RGBA8 sizes (ASTC would be ~50): the compressed
  textures likely fall back to uncompressed on the Pixel. Render targets
  138 MB.
- [x] **61.8** → 2.0.9 · Quick Launch is the launch: curtain 0.3 s minimum,
  150 ms after the camera opens, 300 ms fade (was 1 s / 450 + 200 ms / 600 ms).
- [x] **61.9** → 2.0.9 · Low RAM: the 3D body uses FXAA (no multisampled
  render targets). The 70% switch made no visible difference on the Pixel:
  BodyQuality already steers low-RAM sizes, so not applied.
- [x] **61.10** → 2.0.9 · Performance Report memory: each 3D body's texture
  formats and the GPU's reported compression support (ASTC / BC / ETC2), to
  see why the Pixel holds 192 MB of rgba8 per body.
- [x] **61.11** → 2.0.9 · Speed Tests round 2 (one table in debug_menu
  `_speedTests`): grain at 12 fps, still viewfinder in swipes (the live one
  is `toImageSync` every frame), no strap; Darkroom 98 scan lines, glass,
  colour filter, square screen. Dropped: CRT bulge, halation, Quick Launch.
- [ ] **61.12** Grain on the camera's frames: not possible from Dart (a
  camera frame re-rasters without a framework frame); 12 fps grain is the
  test instead.
- [x] **61.13** → 2.0.10 · Debug > Performance > Run Speed Test (top of the
  Debug window, Performance open by default; `speed_test_run.dart`): ~4 min
  hands-off. Camera: base, each switch alone, "light" (all camera switches),
  classic bodies (Fancy graphics off, restored after); each 5 s rest + 4
  tosses + 2 half swipes (synthetic pointers through GestureBinding).
  Corkboard: rest + scrolls. Darkroom 98: base, each 98 switch, all off,
  redrawing every frame (`SpeedTestPulse`). Live panel on top (step, stage,
  countdown, last second's fps / UI / GPU, progress; refreshes once a
  second; tap stops). Result: one compact monospace text (device, screen,
  RAM, 3D texture formats + GPU compression, last launch in one line, then
  per step: fps, UI and GPU avg/p90, late %), shown at the end with Copy to
  Clipboard; "Last Result" from the same dialog. Old switches folder kept
  as "Speed Test Switches" for manual checks.
- Owner's first Run Speed Test (2.0.10, Pixel 9 Pro): swipes 53-58 fps, UI
  5-7 ms is the limit; no strap = UI 5.3, late 19% (base 32%). Camera at
  rest: 25-30 fps (the camera's rate), GPU 9-12 ms because the GPU clocks
  down (no look / 3D 70% didn't lower it): not a problem. Corkboard at rest
  61 fps (developing trays animating at full rate). Darkroom 98 redraws at
  117 fps; its switches changed nothing. GPU reports no texture compression
  at all (ASTC/BC/ETC2 no): 3D maps load as rgba8, 192 MB a body.
- [x] **61.14** → 2.0.11 · Strap: stitches and the cord's weave drawn as one
  path each (were ~190 / ~110 draw calls a frame).
- [x] **61.15** → 2.0.11 · Corkboard: the trays' rock and the tank's turn
  step 30 times a second (`SlowLoop`, a timer, off when covered) instead of
  every refresh.
- [x] **61.16** → 2.0.11 · Speed test: Darkroom 98 switches removed (no
  effect; code reverted), one Darkroom 98 step kept; "late" only for moving
  phases.
- [ ] **61.17** 3D maps on phones without GPU texture compression (the
  Pixel's Vulkan reports none): smaller maps there? Ask the owner (visual).
- [x] **61.18** → 2.0.11 · Speed test, generic: part one goes round the app
  (camera rest + swipes, picker open/close, settings open/close, corkboard
  slide in / scroll / slide out, Darkroom 98 slide in / redraw / slide out),
  part two swipes again with each switch, all of them, and the drawn bodies.
  Moving phases are judged on frames drawn while something moved
  (PerfRecorder tags each frame: a ticker running or a finger down, matched
  by vsync time): fps while moving and "drop" = refreshes with no new frame.
  The first run's swipe "55 fps" mixed in the still frames between swipes.
  3D/s: 3D camera renders a second (`PerfRecorder.scene3d`).
- Owner's speed test 2 (2.0.11, Pixel 9 Pro): everything with the camera
  closed moves at 104-116 fps (picker, corkboard, Darkroom 98); the camera
  swipe at 55 fps / 54% dropped with UI 5.9 and GPU 5.1 ms (both under the
  8.3 ms budget), drawn bodies the same: a 60 Hz cap while the camera runs,
  not drawing cost. Darkroom 98 slide-in 77 fps (the camera closing during
  it). Settings: the sheet recorded no motion (didn't open?).
- [x] **61.19** → 2.0.12 · Speed test: "disp Hz" (the display's rate read
  from Android during each step, `darkroom/display` displayHz), a "camera
  off" swipe (stream stopped), PROBLEMS lines (a screen that won't open).
- [x] **61.20** → 2.0.12 · Speed test header: battery saver, thermal status,
  Smooth display min-peak, free RAM at start and end (`deviceState`), the
  camera stream size. Variant "strong 120 ask": the SurfaceView's vote as
  FRAME_RATE_COMPATIBILITY_FIXED_SOURCE during the swipe (`strongVote`).
- [x] **61.21** → 2.0.12 · Speed test hardened for any phone: "max" (the
  fastest rate frames arrived while moving, from the gaps: 60 on a 120 Hz
  screen = held to 60, any phone incl. iPhone), "disp" now Android's render
  rate where it says (reflection `getRenderFrameRate`) else the mode's,
  "a%" at rest (frames with an animation running: should be 0). Swipes are
  a fixed number of evenly stamped moves (the same gesture whatever the
  frame rate; a stall no longer reads as no toss). A failing step is noted
  under PROBLEMS and the run goes on. Start dialog: portrait, battery saver off.
- [x] **61.22** → 2.0.13 · Speed test didn't start on the owner's Pixel (2.0.12:
  Start, then nothing). The run now shows its panel before anything else;
  the phone-state and header steps (new in 2.0.12, before the panel) and
  every Android request have a 3 s limit; any error ends the run with
  results and a PROBLEMS line instead of silently. Test: a run shows its
  panel at once and a stopped run still gives results.
- [x] **61.23** → 2.0.14 · The real cause (Crash Reports): Pixels store
  Smooth display's peak_refresh_rate as Infinity; `.round()` threw in the
  phone-state line, the second time in the results step, so no results.
  `stateLine` shows "max", every Android number is checked finite, the
  screen rate falls back to 60 if odd, and building the results can't
  throw (a failure still ends with text to send). Test with Infinity/NaN.
- Owner's tablet (Galaxy Tab, SM-X218U, 3.3 GB, 90 Hz, 2.0.14): GPU-bound
  (UI 1-5 ms, GPU 20-48 ms with the camera live); camera swipe 30 fps / 66%
  dropped, settings 18 fps / 80%; with the camera's stream stopped the swipe
  ran 84 fps / 7%. ~540 MB free RAM. ASTC works there (3D 48 MB a body).
  2.2 s before Dart's main (Pixel 0.1-0.25).
- [x] **61.24** → 2.0.15 · Settings stops the camera's stream while it's open
  (as the picker; a still in its place). `_openSettings`.
- [x] **61.25** → 2.0.15 · Swipes on every phone: a still viewfinder, the
  camera's stream stopped until the camera lands (owner's choice after the
  Pixel run: with the camera running Android held the screen at 60 Hz,
  107 fps with it stopped; tablet 30 vs 84). Debug switch "Live Viewfinder
  in Swipes" and speed test step "live vf" for the old way. Dropped:
  "Still Viewfinder in Swipes", the "camera off" step (both superseded).
- [x] **61.26** → 2.0.15 · Low RAM cutoff 3.2 → 4.2 GB (`DeviceMemory.lowGb`).
- [x] **61.27** → 2.0.15 · Start-up investigation: FFmpegKit's plugin loads
  FFmpeg's native libraries in `registerGlobalCallbacks` (FFmpegKitConfig's
  static init) on the main thread before Dart starts. MainActivity now
  starts that class loading on its own thread first (`videoLibMs`), and
  Launch Timing breaks the time before Dart's main down: Android to the
  activity, onCreate, plugin registration, video library (alongside).
- [x] **61.28** → 2.0.15 · Quality manager (`core/performance/quality.dart`):
  two ladders, judged on moving frames (PerfRecorder feeds every frame) in
  48-frame windows: GPU (cheap 3D edges, no halation, 3D 90%, 80%, 60 Hz,
  70%) and UI (simple strap, grain 12 fps, 60 Hz). Two bad windows (over a
  fifth of refreshes dropped with our own work a real part of a frame) =
  one step down the bottleneck's ladder; six clean = the last step back up;
  a step up that goes wrong = settled for the run. Frames that are cheap but
  come slow (Android holding 60 Hz) are judged at the rate they can come.
  Saved per install; a first start on low RAM begins at GPU step 2 (the
  slowest at 5). Replaces low-RAM's fixed 60 Hz / halation / FXAA and
  BodyQuality's own low-RAM steering (BodyQuality follows `scale3d` on every
  phone, labels soften to match). The slow prompt only once every step is
  taken (`Quality.exhausted`). Debug > Performance > Quality Manager (steps,
  verdicts, by hand, auto off, reset); in the Performance Report and the
  speed test header (paused during a run).
- [x] **61.29** → 2.0.15 · Launch picture (`launch_picture.dart`): a PNG of
  exactly what the 3D model in hand draws (its box), saved when it has been
  redrawn and stood still 2 s, with what it shows (body, skin, camera,
  video shutter, GPU step, app version). At launch, if it matches, the 3D
  loader returns the layout at once (`WholeArt.load(early:)`) and loads the
  model behind it: the curtain lifts on the live face and viewfinder over
  the picture (only if it is exactly the box's size), and the model fades in
  over it (320 ms, from the frame after the model has drawn) when it lands.
  The curtain lifts on it only with the moving parts (flash tab, dials,
  nothing pressed) where they were in it. Touches and the volume keys wait
  meanwhile (trying anything shows the note); given up after 10 s. Failure:
  picture off, the provider reloads as before.
  LivePart registration moved from LiveBody to WholeBody and the face is
  always wrapped in LiveFace, so nothing rebuilds when the model arrives.
- [x] **61.30** → 2.0.15 · "Loading film…" / "Putting in SD card…": a dark
  box over the viewfinder (`CameraNote`) that fades in and out, only when you
  try to use a camera that's still loading (was a snackbar).
- [x] **61.31** → 2.0.15 · Launch curtain: lifts 200 ms after everything is
  ready (the first slow frames under it drawn: on the tablet the fade ran on
  them and read as a cut), fade 550 ms ease-in-out (was 300).
- [x] **61.32** → 2.0.15 · Corkboard slide-in shadow: a gradient strip, not a
  full-height blur. Viewfinder / body stills at the screen's resolution
  (were 60%; 80% on the slowest phones).

- [x] **61.33** → 2.1.0 · A quick flick toward the other camera while its
  3D model is still loading no longer tosses to a camera with no body (the
  note shows, the camera stays). 3D quality report: stale low-RAM wording.
- [x] **61.34** → 2.1.0 · Settings on slow tablets (44 fps, half the
  refreshes dropped): the camera screen under the sheet was drawn again
  every frame, all its layers. Now it's one picture of itself while the
  sheet is up (`_coverScreen`, taken as it opens: the same pixels), dropped
  at once if a setting changes the camera so the change shows.
- [x] **61.35** → 2.1.0 · The viewfinder shuts while the camera is off
  (swipes, Settings, the picker) instead of holding a still: film = mirror
  up (dark from the edges, the focusing screen's etched circle left),
  digital = LCD sleep (bigger pixels as the backlight goes). Opens over the
  live picture when the camera's back (`viewfinder_shut.dart`; mockups of
  six ideas, F3 and D2 picked). The focusing screen's etched circle and
  split line stay on the film viewfinder all the time (not in photos).

## 62. Ideas (2026-11-05)

- [ ] **62.1** Zoom on the film cameras (as the digital rocker).
- [ ] **62.2** iPhone Camera Control: slide to zoom, press to shoot (needs our
  own copy of the camera plugin's iPhone session; was the "slide to zoom"
  checklist item).

## 63. 2.1: UI and design (2026-11-05)

- [x] **63.1** → 2.1.1 · Launch onto a shut viewfinder: the curtain no
  longer waits for the camera or its look (it lifts once the face and the
  3D body or launch picture are in); the viewfinder opens like a camera
  powering up once the picture is live with its look loaded. Same after
  any restart (back from the background, a new stock: no plain picture
  first). The shutter while starting shows "Winding on…" / "Warming up…";
  so does a camera still not up 3 s after the curtain. No spinner under it.
  Launch Timing records camera open / look loaded / viewfinder opens after
  the curtain (`LaunchTimer.after`).
- [x] **63.2** → 2.1.1 · One look for messages (`core/theme/note_box.dart`:
  `NoteBox`, `Notes.show(text, action:)`), the camera's dark box. Trial on
  the print viewer's Saved notes and the corkboard's shake note; the other
  snackbars wait for a yes.
- [x] **63.3** → 2.1.1 · Frames (trial): Classic, Borderless, Deckle,
  Darkroom (filed carrier, frame number in the edge). Frame button in the
  print viewer opens a row of the print in each; per print, in prefs
  (`print.frames`). Viewer only for now (not the board, not saved files).
- [x] **63.5** → 2.1.1 · Frames go out with the print: Share and Save draw
  the chosen frame into the file (`exportFramedPrint`; a print never given
  a frame leaves bare as before), and the board shows it. Instant prints
  get papers: Classic, Black, Vintage, Sky, Blush, Mint, Stripes, each with
  its own ink so the note always reads (`InstantStyle`). One store for
  both (`PrintFrames`, prefs `print.frames`).
- [x] **63.6** → 2.1.1 · Every message in the new box (`Notes`); a tap on it
  closes it (the missing-prints note then stays away, as its X did).
- [x] **63.7** → 2.1.1 · Once saved, always saved: a print whose copy left
  the phone (deleted, or Google Photos' Free up space) stays saved, so Save
  all never saves it twice; the viewer offers Save again (PrefKeys.
  galleryGone), the note says it may be in the cloud backup. Prints an
  older version unmarked and the user waved off are marked saved again.
  Same on C: (Copy to Photos works on any file there).
- [x] **63.8** → 2.1.1 · Swaps: the new body's camera starts 150 ms after
  the toss is committed, not once it lands; a body nearly in (85%) can be
  caught by the next swipe (it lands at once); a swipe back before the
  camera starts cancels it, so spamming swipes queues nothing.
- [x] **63.9** → 2.1.1 · Digital viewfinder waking: big pixels shrinking
  as the LCD comes on (over a still of the first live picture), not a
  plain fade.
- [x] **63.4** → 2.1.1 · Sample prints on a new corkboard (`sample_prints.dart`,
  assets/samples, 0.7 MB): the owner's photos developed through the app's
  own pipeline: an instant print "Sydney Trip '26", Portrait 400, Golden 200
  in the darkroom frame. Put up once per install (existing ones too), after
  the launch. Count as saved, never offered Save or Share, skipped by the
  photo library check; thrown away like any print. Ids `sample-*`.
- [x] **63.10** → 2.1.1 · Half-size 3D textures where they can't be
  compressed (Pixel 9 Pro: 192 -> ~48 MB a camera): our own copy of
  flutter_scene 0.24.3 in packages/flutter_scene with one patch in its rgba8
  fallback (DARKROOM.md). iPhones and the tablet (ASTC) untouched. Check
  pub.dev for updates now and then (CLAUDE.md).

## 64. Camera controls, film first (2026-11-05)

- [x] **64.1** → 2.1.2 · Zoom ring on the film viewfinder (`film_dials.dart`):
  the top of a lens barrel along the bottom edge, marked in mm, dragged
  sideways; faint at rest, lit while in use, clicks (haptics) at each mark,
  coasts and bounces off the lens's ends. Every stock zooms, its own range
  (`ZoomSpec.wideMm`, `max`: 35 mm 28-70, single-use 32-48, instant
  116-175, Super 8 9-36, Epic 70 50-100), drives the phone zoom.
- [x] **64.2** → 2.1.2 · Exposure scale up the right edge (`ExposureSpec`:
  thirds; Super 8 halves; single-use whole stops; instant D • L). Moves the
  phone's exposure (`exposureCompProvider`, per camera, 0 each launch); the
  shot carries it (`PhotoJob.exposureComp`) so the film reads the scene's
  real brightness (lab notes too).
- [x] **64.6** → 2.1.3 · Switching stock keeps the focal length when the new
  lens reaches it, else the nearest end (`ZoomController._filmMm`).
- [x] **64.3** → 2.1.3 · The changing button: a chip in the film viewfinder's
  top-right corner (owner's pick over a 3D button). `CameraSpec.special`;
  blank ring where a camera has none. ME (35 mm stills): armed, the next shot
  is held (no frame used, `multi_exposure_controller.dart`), the second is
  blended onto it (`MultiExposure.blend`: light added, each ~2/3 stop under,
  soft shoulder) before queueing, so processing sees one frame. Super 8 FADE
  still to do.
- [x] **64.7** → 2.1.3 · The picker's ^ arrow is gone: film has the memo
  holder's thumb notch above the box end, digital an SD card-door tab
  (`PickerCaret`).
- [x] **64.4** → 2.1.4 · Lenses on the film stills cameras (`LensKind`,
  `CameraSpec.lenses`): wide, fish-eye, plastic, soft focus, swirl,
  tilt-shift, star filter, anamorphic, pinhole. Soft focus only where the
  plastic lens isn't (instant gets soft, 35 mm and single-use plastic). Lens
  ring top-left in the viewfinder opens a tray of caps; the viewfinder shows
  it (shaders/lens.frag via `LensPreview`), the photo gets it in Dart
  (`LensRenderer`, before the film look; blurs/streaks on a <=1024 px copy).
  Per camera while the app runs. Cine cameras (video): later.
- [x] **64.5** → 2.1.6 · The same for the digital cameras (64.26).
- [x] **64.8** → 2.1.4 · Zoom carries across stocks as the zoom level itself
  (not the mm), clamped to the new lens. Picker notch / SD tab removed (the
  tour explains the picker). Message box: 64 dp in from each side, at most
  340 wide. ME: the second exposure goes to the darkroom at once; the first
  is blended into it in the queue before it develops (`enqueuePhoto(prepare:)`).
- [x] **64.9** → 2.1.4 · Focus mark (`_FocusMark` in viewport.dart): film, a
  microprism ring tightening to an amber dot; digital, AF brackets that snap
  in, blink and go green. Replaces the square.
- [x] **64.10** → 2.1.4 · Focus marks wait for the camera: they hunt until
  setFocusPoint/ExposurePoint complete, then lock (green / amber dot); no
  answer in 1.5 s or unsupported: they fade without locking.
- [x] **64.11** → 2.1.4 · Android, upright: the status bar stays hidden but
  the gesture navigation bar stays active (transparent), so one swipe goes
  home (immersive sticky needed two or three). Turned: immersive as before
  (`UprightApp.applySystemUi`).
- [x] **64.12** → 2.1.5 · Wide and fish-eye take the phone's widest camera:
  the film zoom reaches below 1x (the phone's logical camera switches to its
  ultra-wide itself, e.g. a Pixel's 0.5x); another lens returns to the zoom
  before. Phones whose camera starts at 1x (the iPhone with today's camera
  plugin) keep the main camera.
- [x] **64.13** → 2.1.5 · iPhone: wide and fish-eye open the ultra-wide
  camera (the plugin lists it apart; `_Config.ultraWide`), the viewfinder
  shutter covering the switch; the main camera is picked by lens type, never
  an ultra-wide/tele by accident. Camera Control press: already the shutter
  since 2.0 (AVCaptureEventInteraction, AppDelegate.captureButtons); it comes
  in as volume-down, so with "volume zoom" on a digital body it zooms.
- [ ] **64.14** Camera Control slide-to-zoom (needs our copy of
  camera_avfoundation for AVCaptureSlider).
- [x] **64.15** → 2.1.5 · iPhones with the Camera Control: detected at launch
  (`AVCaptureSession().supportsControls`, iOS 18+; `CameraControl.present`);
  there the volume buttons are only ever the shutter (the Camera Control's
  press arrives as volume-down) and "Volume buttons zoom" is hidden.

- [x] **64.16** → 2.1.5 · Frozen viewfinder (Pixel 9 Pro). The still shown
  during a swipe dropped once, ~0.35 s after "ready", and only if nothing
  was touching: a touch at that moment left it up until the next swipe. Now
  it waits for the finger and drops then (`_dropWhenIdle`). And "ready" only
  means the camera opened: `PreviewProbe` reads two 64 px pictures of the
  raw preview texture a moment apart (identical twice = frozen), after each
  open and every 6 s; a frozen picture is logged and the camera reopened
  (twice at most until frames come back).
- [x] **64.17** → 2.1.5 · Camera Log: kept in a file across launches (150
  lines, a "launch" marker between runs), Copy (with version and system)
  and Clear; logs the lens on open, frames ok / frozen, and a still held
  over a ready camera.
- [x] **64.18** → 2.1.5 · Crash as the app closes ("FlutterJNI is not
  attached to native", Pixel): the camera handed Flutter's ImageReader
  texture a frame after the engine had gone. From the activity's
  onDestroy the main loop runs inside `LateFrameGuard`, which drops only
  that throw.
- [x] **64.19** → 2.1.6 · Viewfinder stuck on the other body's still over a
  stopped camera after quick swipes on resume (Pixel, log ended on "screen
  covered"): `_checkStuck` at rest restarts the camera / drops the still /
  lands a toss that never landed after 3 s, and logs "unstuck: …".
- [x] **64.20** → 2.1.6 · Fish-eye after the owner's references: an
  equisolid 180° circle filling 96% of the short side, the picture bent to
  fill it, light falling off to the rim, colour fringe, a blue coating line
  and a faint halo outside; the black is unexposed (no grain or fade after
  the film, `LensRenderer.finish`). The lens sits on the frame, not the
  whole preview (uCrop). Then after a second reference: the glass bevel
  (the last 7% jogs the picture back, lines curl at the edge), a soft
  edge, stronger fringes there, and a faint rainbow outside where the rim
  is bright (in place of the blue halo).
- [x] **64.21** → 2.1.6 · Star filter and anamorphic removed.
- [x] **64.22** → 2.1.6 · Wide lens only where there's an ultra-wide (the
  only way to reach it, with the fish-eye).
- [x] **64.23** → 2.1.6 · Changing lens shuts the viewfinder (the shutter
  animation), puts the lens on, waits for the camera's zoom / ultra-wide
  switch, then opens: lens and camera arrive together.
- [x] **64.24** → 2.1.6 · Another stock / camera whose viewfinder differs
  (film <-> movie, photo <-> video): the old shape is held while it shuts,
  the new one laid out in the dark, and it opens on the new picture.
- [x] **64.25** → 2.1.6 · Specials on every camera (`CameraSpecial`,
  `specialProvider`, `CameraSpecials`): Single-Use LEAK (a warm light leak
  from one edge, different each frame, before the film; `Specials`),
  Instant SELF (self-timer: 10 s, ticking, the chip counts down, pressed
  again it stops), Super 8 / Epic 70 / camcorders FADE (picture and sound
  fade in and out, 0.8 s or a third of a short take).
- [x] **64.26** → 2.1.6 · Digital stills: conversion lenses (standard,
  wide, fish-eye, soft, swirl, tilt-shift) and FX (colour, B&W, sepia; the
  viewfinder shows it, the photo gets it after the look). OSD keys in the
  pixel font (`DigitalKeys`): lens under the flash readout, FX top right
  (hidden while recording); the same tray of caps as film. Wide and
  fish-eye reach the ultra-wide on digital too.
- [x] **64.27** → 2.1.7 · An instant print developing showed the photo as
  taken, without its lens (fine once developed): the print's lens (from its
  queued job) now goes over it, the viewfinder's shader (`LensFilter`).
- [x] **64.28** → 2.1.7 · Super 8 shoots the way it's held: upright a
  portrait frame with the sprocket holes along the top (the strip turned,
  `CameraViewport.stripTurns`; the export lays the frame in on its side and
  turns the strip back, `stripPortrait`), sideways landscape with them on
  the left as before. No swing any more (the frame keeps its shape).
- [x] **64.29** → 2.1.7 · Photo <-> video camera: the old viewfinder is held
  until it has shut even though the new sensor mode has already stopped
  the camera (the session hears of the change first; `_canHoldForChange`).
- [x] **64.30** → 2.1.7 · The focusing screen's marks keep one size (the
  smaller, video one: `ViewfinderShutter.markSide` from the viewport's
  space, not the stream's box). Single-Use 27: no zoom, no exposure scale.
  The message over the viewfinder (`CameraNote`) is held well in from the
  frame's edges (at most 300 wide, 72% of the frame); 64.8 had only fixed
  the app-wide one.
- [x] **64.31** → 2.1.7 · Win98 player: a clip run to its end, wound back
  and played again sat still (Android's player stuck "ended"): it reopens at
  that spot; and any play that hasn't moved after 1.2 s reopens there.
- [x] **64.32** → 2.1.7 · Camcorder tape hiss halved.
- [x] **64.33** → 2.1.7 · A new ratio: the frame's edges glide to it (280 ms;
  a new camera's change happens behind the shutter).
- [x] **64.34** → 2.1.7 · Movie lenses on every video camera: fish-eye, mist,
  anamorphic (`LensKind.mist/anamorphic`, lens.frag 8/9; in the video,
  `VideoLens`: fish-eye by remap with written maps on a doubled picture plus
  an overlay, mist and anamorphic by LGPL filters; before the strip / OSD).
- [x] **64.35** → 2.1.7 · Lens caps redrawn, each its own lens (knurled
  standard, petal-hood wide, fish-eye dome, red toy, hazy soft, brass
  Petzval swirl, shifted tilt-shift with knobs, pinhole body cap, frosted
  mist filter, oval anamorphic).
- [x] **64.36** → 2.1.7 · Native crash reports read the tombstone: signal,
  cause, the crashing thread's frames, the last log lines (`Tombstone`;
  the readable-strings dump stays as a fallback). After a background crash
  on the tablet (SIGSEGV, null pointer, camera + video player open) whose
  report was cut short.
- [x] **64.37** → 2.1.7 · SLOW replaces FADE on every movie camera: the take
  plays at half speed (`setpts` + `framerate` blending the frames between),
  the sound stretched (`atempo=0.5`); cue marks, OSD and zoom bar follow
  the longer take. FADE removed.
- [x] **64.38** → 2.1.7 · The movie lenses checked on all four video cameras
  (FFmpeg test, Epic 70 included). On a 16:9 frame the fish-eye's circle is
  15% wider than the short side (cropped top and bottom: a small dot in
  black looked odd; `FISH_FILL_WIDE`, `LensRenderer.fishRadius`).
- [ ] **64.39** Tablet / squarer screens: a bigger viewfinder. The 3D body
  only stretches in height (body.top / mid / bot split at cutY); widening
  the viewfinder needs a column split too (export_glb.py `split_band` in x)
  and a re-export of both bodies in Blender, then the app stretching the
  middle column on wide screens and moving the lower controls in.
- [x] **64.40** → 2.1.8 · Win98 windows (the viewer, dialogs) closed as if
  they'd vanished: only a thin outline shrank. Now the window itself
  shrinks back to the file it opened from and fades, outline with it (220
  ms); and it stays built while it opens (`Win98ZoomTransition`, its state
  kept under a GlobalKey; it used to be rebuilt as the zoom ended).
- [x] **64.41** → 2.1.8 · Held sideways / upside down, the viewfinder's
  controls and readouts stay in place and turn upright (film: lens ring,
  special chip, zoom ring and exposure labels, lens caps, counter, date;
  digital: flash readout, keys, REC, zoom readout, date; the message box).
  The HUD used to be laid out again for the viewer (UprightBox), which put
  the shots-left counter under the lens ring. Digital's lens key steps
  beside the flash readout when sideways. `viewfinder_turn_screens_test`
  (SHOTS=dir: each mode, each way round).
- [x] **64.42** → 2.1.8 · Settings redressed per camera (owner's pick from
  three mockups): film, the owner's manual (printed paper, numbered
  sections, inked option boxes, tick boxes, a printed sound scale; Dial
  face for headings); digital, the camera's menu screen (dot-matrix W98
  face, CAMERA / SOUND / SETUP / PRO tabs, < > values, the touched row
  inverted, today's battery as a meter). Same settings; per-camera ones for
  any film / camera through < name > arrows. `settings_screens_test`.
- [x] **64.43** → 2.1.9 · Owner's manual: its text in Barlow Semi Condensed
  Medium (bundled, family `Manual`, beside the dial's Barlow Condensed);
  volume-buttons zoom only in the digital menu; weak grain inks dark blue,
  strong dark orange; sound in steps of 10%.
- [x] **64.44** → 2.1.9 · "Film Settings" / "Digital Settings". Film: the
  stock's specs under its name (badge · exposures · develop time), Pro a
  line at the back. Digital: Sound merged into Setup (three tabs). Clearer
  names (frame shape, film grain, vibrate on taps, 3D camera bodies, print
  ready alerts...). New: keep lens and special after closing the app
  (`GlobalSettings.rememberLens`, `Remembered` in the key store), save to
  Photos automatically (`autoSaveSince`, `autoSaveProvider`: film prints as
  they develop, digital photos when ready (to C:), only what finishes after
  it went on). Grid lines (`gridLines`, `_GridPainter`) built but not in
  Settings until the owner picks it from the mock.
- [x] **64.45** → 2.1.9 · Swapping to a stock with the same camera setup
  but another frame shape glides the frame (as a ratio change does) instead
  of fading out and in; the fade stays for a real camera restart.
- [x] **64.46** → 2.1.9 · Turning the phone: the readouts (shots left, flash,
  REC, date, keys, notes) fade round to the new way instead of snapping, and
  the dial labels swing round. The zoom ring's "mm" readout sits clear of the
  ring's numbers however the labels read. Digital Settings: sound effects as
  an old TV's volume bar (ten glowing boxes, slide or tap, - and +).
- [x] **64.47** → 2.1.9 · Grid lines: tried, not wanted; taken out.
- [x] **64.48** → 2.1.10 · Digital keys (lens, FX) turned smoothly then
  jumped into place: the turn's box grew to hold both ways round and shrank
  back when the old one had gone. The box is now the new way round's from
  the start (the lens caps had the same jump), each key turning from its
  own corner. test/turn_fade_test.dart.
- [x] **64.49** → 2.1.10 · Super 8's lamp by the RUN button jumped
  sideways as a swap went from it to a film release: the whole shutter
  widget moved by the release's hub offset at once, while the RUN face (and
  its lamp) were still fading out. The offset is now per face inside the
  button (ShutterButton.hubOf), so the face going out stays put. Seen and
  checked in the desktop 3D preview (SWITCH=, frame by frame).
- [x] **64.50** → 2.1.10 · RUN button less like a toy, no re-render: the
  press mesh gets its own copy of the parts material (before the scene takes
  the model), x(0.86, 0.80, 0.72) and roughness x3.2: satin, a warmer red,
  cream lettering (option D of four shown).
- [x] **64.51** → 2.1.10 · 3D quality: the body drawn at full size on all
  but low-RAM phones (was 90% on big screens). The quality manager stepped
  the Pixel all the way down: a 120 Hz screen held to 60 by Android with the
  camera on was judged against 120 unless frames were under ~6 ms. Now
  never judged against more than 60 a second; three bad windows in a row
  to step down (was two); steps saved under the old judging dropped (new
  keys).
- [x] **64.52** → 2.1.11 · 2.1.10 failed to start ("storage: quality.v2.gpu
  is not included in the PreferencesFilter allowlist"): the quality
  manager's new keys weren't in PrefKeys.all. Added (old ones too, so they
  can be removed); test/pref_keys_test.dart checks Quality's keys are there.
- [x] **64.53** → 2.1.12 · The film counter ("FRAME 12" -> "3 LEFT") faded
  across, then shifted: the switcher centred both words in the longer one's
  width and shrank once the old had gone. Lined up on their left now.
- [x] **64.54** → 2.1.12 · Front flash: on the front camera the screen
  lights warm white at full brightness (darkroom/display "brightness" on
  Android, darkroom/device on iPhone), 420 ms to settle, then the shot;
  flash on: always; auto: when the live picture is dark (PreviewProbe
  brightness < 0.22). Photos only. lib/core/device/screen_flash.dart.
- [x] **64.55** → 2.1.12 · Digital Settings: the whole sheet is the LCD (no
  screen set in a grey panel); How it works / Camera Shop / Feedback /
  Privacy out of Setup, a 2x2 of keys at the foot under every tab (a row
  of four sideways). Pull down to close, only a pull that starts with the
  list at the top (test/settings_swipe_test.dart).
- [x] **64.56** → 2.2.0 · Zoom ring numbers ran together (a lens's own end,
  34, beside the 35 mark; 48 by 50): the bigger one stays, each kept clear
  of the others (upright and sideways).
- [x] **64.57** → 2.2.0 · Version 2.2.0: main, the App Store (from 2.0.3) and
  Play closed testing.
- [x] **64.58** → 2.2.1 · ANR on 2.2.0 (Pixel 9 Pro, 2026-11-08 11:32): a
  SLOW clip finished in the Win98 player, the screen went black and the app
  stopped answering; leaving it, the main thread waited 5 s in
  FlutterJNI.nativeSurfaceChanged on the raster thread. The raster thread's
  stack wasn't in the report (cut at 8000 characters): now the head plus
  Flutter's and the camera's threads (MainActivity.anrDigest). SLOW files
  are clean (video 4.004 s, audio 4.013 s). Likely Android's player
  reaching the end of a file (cf. 64.31): both players (Win98, projector)
  now pause 200 ms short of the end, and every seek (slider, fast-forward,
  shuttle, reopen) is kept out of that last stretch (StopShort.safe), so
  nothing runs out (test/stop_short_test.dart). If it comes back, the next report shows the
  raster thread.
- [x] **64.59** → 2.2.2 · Prints as real paper (PaperWear,
  lib/core/processing/paper_wear.dart): corners a touch round, edges
  wandering a hair, the sheet bowed (light falling off across it), a cut
  edge catching the light, a shadow from its own outline lifted more at one
  end. Instant prints: the picture sunk below the frame, its corners round,
  the developer's uneven pale edge along the top. Age: fresh out of the
  darkroom, handled by three weeks (a little yellowing, a worn corner, a
  faint thumbprint). Board, viewer and saved files alike (a saved copy is
  remade as it ages). New frames: Mat (cream board, bevel-cut window) and
  Snapshot (round corners, glossy). Taped not taken.
- [x] **64.60** → 2.2.3 · The "frozen viewfinder" (Pixel, the digital OSD
  stuck over a film camera, a flip or new stock didn't clear it): the
  digital screen's waking still (ViewfinderShutter.waking) was dropped only
  when the opening finished (`whenComplete`); cut short (a toss, a flip,
  `_shutter.value = 1`) it stayed, and the film branch of the shutter draws
  its still even open. Dropped on complete or cancel, on every toss and
  every close, drawn only while the digital screen wakes, and _checkStuck
  drops one left up ("unstuck: a waking still left up").
- [x] **64.61** → 2.2.3 · 2D: the stock label's swipe took the whole row
  (the label is drawn at its left, narrower): only the label now.
- [x] **64.62** → 2.2.3 · Quality manager too lenient (a tablet only a few
  steps down): a refresh counted missed past 30% late (rounding let a
  jittery 40-45 fps pass as none missed); a very bad window (a third
  missed) steps down twice; two bad windows a step, as before 2.1.10.
- [x] **64.63** → 2.2.3 · A stock change that moves to or from the
  ultra-wide (wide, fish-eye on one and not the other) shuts the
  viewfinder over the camera change (takesWidest).
- [x] **64.64** → 2.2.3 · Win98 × closed suddenly: the close moved the live
  viewer into a scaled, faded layer, whose first frames ate the 220 ms on
  a phone. It shrinks a picture of the window now (toImageSync at the
  start of the close).
- [x] **64.65** → 2.2.3 · Turning the phone with a window open over a Win98
  page: the fade was per page, the window stayed up. The fade covers the
  whole app (UprightApp) while it turns.
- [x] **64.66** → 2.2.3 · Flipping front/back held the last picture: the
  flip shuts the viewfinder over the restart (CameraFlip, like a lens).
- [x] **64.67** → 2.2.3 · The corkboard's "no longer on your phone" note
  lingered over the camera after sliding back: notes can belong to a
  screen (Notes.show context) and go with it; swiped away or closed with
  their × (notes with an action). Win98's is a message box (closes with its
  buttons, can't be slid away).

## 65. App inspiration: Toned (2026-11-06)

Toned: Halation & Darkroom (iPhone, Aug 2026; an editor for library
photos, not a camera): expose, push/pull, negative, enlarger onto paper
(grades, 5 papers), dodge and burn, toners; 13 films, half frame to 4x5;
free tier + $14.99 once, "TONED" in the edge print on free exports. No
reviews yet. Ideas kept (on the checklist under App Inspiration):

- [ ] **65.1** Push / pull a roll at the lab (Pro), the lab note says what changed.
- [ ] **65.2** The negative as part of the story (lab film strips; hold a print to see its negative).
- [ ] **65.3** Paper per film (glossy, matte, warmtone fibre) and toners for B&W prints, shown on the corkboard.
- [ ] **65.4** Halation only from blown highlights, per stock; grain thinner in deep shadows / highlights: side-by-side check.
- [ ] **65.5** "DARKROOM" in the edge print on free lab exports instead of a watermark.
- [ ] **65.6** Hold a print to compare with the phone's original (where kept).
- [ ] **65.7** More formats: half frame, medium format 6x6 / 6x7.
- [ ] **65.8** Pro price vs theirs; translated store listings.

## 66. Tooling (2026-11-12)

- [x] **66.1** → 2.2.3 · CI pinned to Flutter 3.47.9: stable 3.50 broke the
  build (material.dart deprecated, analyze failed; test_api moved, the
  locked pub get failed).
- [ ] **66.2** Move up to Flutter 3.50: `material_ui` imports, refresh
  `pubspec.lock`, drop the pin (on the checklist under Speed).

## 67. After 2.2.3 (2026-11-12)

- [x] **67.1** → 2.2.4 · Win98 × still closed suddenly (video): the CRT
  bulge (CrtWarp) put a still of the screen over everything while its
  route went back, so the window sat frozen for the 220 ms, then vanished.
  The viewer's monitor stays put (ExplorerMonitor inPlace): the live bulge
  stays on and the shrink shows. Tests have no shader filter, so missed it.
- [x] **67.2** → 2.2.4 · Photo viewer: "Send To" is "Send", room round
  "13 of 53", a Close button at the bottom right.
- [x] **67.3** → 2.2.4 · The explorer's × shuts its window (shrinking to the
  taskbar) and leaves the desktop; Start > My Pictures opens it again;
  leaving Darkroom 98 and coming back opens it as before.
- [ ] **67.4** 2D: a flip still holds the last picture (2.2.3's shut over
  the flip doesn't happen). Not found by reading: 2.2.4 logs why in
  Debug > Camera Log ("flip, not shut: …" / "flip: no still to shut
  over"); waiting on that line from the phone.
- [x] **67.5** → 2.2.4 · The viewfinder's dark screen fills its whole space
  all the time; the camera's picture is scaled so the frame is as big as
  the space allows, centred (it was boxed to the stream's shape, which
  jumped between stocks and wasted room). A ratio change glides the frame;
  the screen's edges never move.
- [x] **67.6** → 2.2.5 · 67.4's cause: no "flip" line at all in the Camera
  Log. A rebuilt camera screen set CameraFlip.handler, then the old one's
  dispose cleared it, so flips fell back to a plain toggle. Cleared only if
  still its own (as LensChange already was).
- [x] **67.7** → 2.2.5 · Digital flash feel (a digicam's bang-and-done):
  Debug > Digital Flash picks Phone (the phone's pre-flash sequence),
  Locked (focus and exposure locked first) or Torch (the light on, the
  picture at once, preview exposure held). Camera Log: "photo: N ms press
  to capture (…)" for every photo. Next: pick one from the numbers; a
  digicam flash look in processing could go with the torch.
- [x] **67.8** → 2.2.5 · Late prints: the darkroom note is just "The lab has
  requested more time on these N photos." with an ⓘ: why (Darkroom only
  develops while it's open), and "Play a game", which slides Darkroom 98 in
  over the board and opens a random game (ExplorerScreen.slideIn(playGame)).
- [x] **67.9** → 2.2.5 · Developing prints sometimes showed no picture: the
  tray waited for the finished thumbnail, so a print still being made (big
  frame, slow phone) stayed blank. It shows the photo as taken meanwhile
  (monochrome under the safelight, as instant prints already did).
- [x] **67.10** → 2.2.5 · Debug > Darkroom Development off: the trays count
  up (how long each print takes to process), show the picture in full from
  the start, and never say "extra time".
- [x] **67.11** → 2.2.6 · Debug > Digital Flash showed nothing on the phone
  (its pick-one box never came up). Now two switches in a Camera folder,
  Flash: Lock First and Flash: Torch Pulse (one on at a time; both off =
  the phone's flash), showing Turn On / Turn Off like the others. Kept
  until the app restarts.
- [x] **67.12** → 2.2.7 · 3D swap, film: the live picture overlapped the
  polished ring (it filled the screen box, a hair bigger than the ring's
  opening, with tighter corners: whole_body.py), seen as the body turned.
  The film picture now fills the opening exactly (0.65 in, corner 7.35),
  and the turn's side clip (_RimClip, rim height x tan yaw, both sides:
  near rim edge and far wall) keeps the window's round corners. A first
  try in 2.2.6 rounded and inset it by eye; replaced.
- [x] **67.13** 2D flip still doesn't shut (2.2.5): see 67.15.
- [x] **67.14** → 2.2.7 · Launch splash: the rabbit was centred on its
  picture (the ears lean right), so its face sat left. Face centred
  (LaunchCurtain.faceShift = 27.5/384 of its width) on the curtain and
  Android's splash images; iOS's launch image is now the same rabbit (it
  was the bust with shoulders), face centred. The line below was centred
  already.
- [x] **67.15** → 2.2.7 · 67.13's real cause (the owner's "camera flip" is
  the swipe to the other body, not front/back; the Camera Log had no
  flips): in 2D the dragged body is one picture (_dragFace) taken as the
  drag starts, before the viewfinder begins to shut, so the shut ran
  unseen under it. The viewfinder's shutter is drawn over the picture now
  (_pictureShutting, at the viewfinder's place in it), and stays shut on
  the leaving body after the commit.
- [x] **67.16** → 2.2.8 · Flash test done (Pixel 9 Pro, digital, Camera
  Log): phone flash ~2.1 s press to capture, lock first 1.8-2.7 s (no
  help), torch pulse 1.2-1.3 s (and much dimmer). The test switches are
  gone; the press-to-capture time stays in the Camera Log.
- [x] **67.17** → 2.2.8 · Digital photos at once, like a 2000s digicam:
  - Android, flash On (back camera): our copy of the camera plugin
    (packages/camera_android_camerax, DARKROOM.md) builds the photo capture
    with the flash fired on the still frame itself (Camera2Interop
    FLASH_MODE_SINGLE, AE on), CameraX's flash and its pre-flash off, the
    lowest-latency capture mode (FastFlash arms it, rebuilds the capture
    through setJpegImageQuality; disarmed before every camera opens).
    Auto keeps the phone's flash.
  - iPhone, back camera: the photo is the live picture's next frame
    (PreviewSnap), lit by the torch for a flash, where the frame holds the
    camera's real resolution (lowResLongEdge ?? maxLongEdge after the crop;
    the 2008 DSLR keeps the photo capture). Front camera unchanged.
  - Camera Log says which: "fast flash", "preview frame[, torch]".
  - Not done (owner): saving the low-res cameras at their real size
    (phone galleries smooth small images).
- [x] **67.18** → 2.2.9 · Fast flash on the Pixel: 450-650 ms press to
  capture (was ~2.1 s), but shots about a second apart went off without
  the flash. Not the charge (the phone's own flash fires once a second, the
  owner checked): each fast-flash still now logs what the camera says it
  did (DarkroomFastFlash.report: flash mode asked, FLASH_STATE, AE state,
  "fast flash: …" in the Camera Log) and the gap since the last.
- [x] **67.19** → 2.2.10 · The log (2.2.9) showed why: the interop options
  reached every preview frame (a line every ~40 ms), so FLASH_MODE_SINGLE
  fired the flash on the preview just after arming and the photos showed
  READY (not fired). Now AE ON_ALWAYS_FLASH (the camera fires it for still
  captures only), and only the still's line is logged.
- [x] **67.20** → 2.2.11 · ON_ALWAYS_FLASH without a pre-flash: the Pixel
  never fired (flash READY on every still). Back to FLASH_MODE_SINGLE on
  the still, with the preview's repeating requests set to FLASH_MODE_OFF
  through Camera2CameraControl before the first photo (it overrides the
  session's options for repeating requests, not the still's own: checked
  in CameraX 1.6.2's CaptureConfigAdapter / UseCaseCameraRequestControl).
  Cleared again when the fast flash goes off or a camera opens.
- [x] **67.21** → 2.2.12 · Fast flash worked (2.2.11: lit, ~0.5 s) but
  without metering close scenes came out far too bright. The owner chose
  the phone's metered flash and its ~2 s again: our copy of
  camera_android_camerax, FastFlash and the iPhone's preview-frame shot
  (PreviewSnap) are removed; back to the hosted plugin and the normal photo
  capture on both. The press-to-capture time stays in the Camera Log.
  (Android 15's flash strength level was the one middle way left: one
  fixed strength, not tried.)
- [x] **67.22** → 2.2.13 · Flutter 3.50.0 (Dart 3.14): Material from
  `material_ui` 1.11 (`dart fix --code=migrate_design_widgets`, 100 files),
  SDK constraints 3.14 / 3.50, CI pinned to 3.50.0 (AGP 9.3.1, Gradle 9.5
  from flutter create; our build.gradle.kts already matches the template).
  Packages up: camera 0.12.2 (CameraX 0.7.6+1: video length fix;
  avfoundation 0.11.1: crash switching camera while recording fixed), gal
  3.0 (renames via dart fix), flutter_local_notifications 22.3.3 (iOS 27
  permission errors), Riverpod 3.5, image 4.12, sqflite 2.4.6 and the rest.
  Held: shared_preferences_android 2.4.28 (dependency_overrides), and
  flutter_local_notifications 23 (needs compileSdk 37; later). flutter_scene
  0.24.3 is still the newest (our copy stays).
  Taken up: zero shutter lag (camera 0.12.2; Android, iOS 17+), on for every
  camera except phones low on RAM: a no-flash photo is the frame at the
  press (the phone turns it off for a flash). Free with 3.50: a frame less
  touch latency on iPhone, a quicker first frame on Android with OpenGL.
- [x] **67.23** → 2.2.13 · Save to Photos automatically on: the SD card and
  floppy say "Auto Transfer is Enabled" under their "no files" line
  (ExplorerFilePane.emptyNote).
- [x] **67.24** → 2.2.13 · Darkroom 98's desktop (seen with the explorer
  window shut): My Pictures (opens the window on C:), Camera (back out),
  Games, Settings (Options). Games is a folder window with each game and
  High Scores as big icons (games_folder.dart; new pixel icons: cards,
  mine, bricks, pinball, trophy, joystick, settings, also on the games'
  own windows). High Scores (HighScores, in shared prefs): Solitaire's
  fastest win and wins, Minefield's best times, Bricks' and Pinball's high
  scores, Pinball's best rank; kept from now on.
- [x] **67.25** → 2.2.13 · First 3.50 build: Android failed in lint
  (AGP 9.3.1's lint calls List.removeLast, Java 21; CI ran Java 17). CI
  builds Android with Java 21 now (the app's jvmTarget stays 17). iOS built
  and went to TestFlight.
- [x] **67.26** → 2.3.0 · High Scores came up as a blank box: the prefs
  cache only allows keys in PrefKeys.all, and the hs.* keys weren't there
  (reads threw; no score was ever kept). Keys added (PrefKeys.highScores),
  reads and writes made safe. Desktop and Games folder icons: a tap selects
  (the 9x highlight), a second tap or a double tap opens (IconGroup).
- 2.3.0 released to main, Play closed testing and the App Store.

## 68. The Studio (2026-11-13)

- [x] **68.1** → 2.4.0 (renamed 2.3.2: the owner wanted no minor bump) · The Studio, off the corkboard (lib/features/studio):
  - The way in: a Studio button in the board's header, badged with the prints
    waiting there (mockups: artifact Darkroom Studio Mockups, option A).
  - Prints go in from the print viewer (Add to Studio); their spot on the
    board keeps its pin, a dashed outline and an "In studio" note; a tap
    asks to bring it back (StudioSpot). Kept in prefs (PrefKeys.studioItems).
    Photos only, no reels.
  - Inside, on a wooden work table: the prints in a tray (tap: back to the
    board), "Return all to the board", and four cards that say how many
    prints each takes: Photo Strip 3-4, Collage 2/4/6/9, Scrapbook 1-8,
    Flip Book 4-24 (StudioNeeds); too many or a collage's count off: pick
    which (PickPrints). After making one: "Send the photos back to the
    corkboard? Send them / Keep them".
  - Photo Strip: booth paper (black, white, cream), date stamp, slightly
    uneven gaps. Collage: Grid, Edge to edge, Loose (turned bordered prints,
    a little overlap), on white, black, cream or kraft. Every photo cropped
    to the piece's own shape (4:3 windows, squares), so formats mix. Strips
    and collages drop the prints' frames; the scrapbook keeps them.
  - Scrapbook: drag, pinch to size and turn each print, writing (double-tap
    to change it), a title, a page colour; saved 2400 px across.
  - Flip Book: snap cuts, a white flash and a small handheld shake each
    page (~0.4 s), a 4:5 MP4 (the app's MPEG-4 encoder), for Instagram.
  - The book (studio/book.json in app support): strips and collages share
    pages, a scrapbook fills one; tap one for Save to Photos (album
    "Darkroom Studio"), Share, Remove. All free for now.
- 68.1 Studio feedback (2026-11-13)
  - Corkboard header: a labelled "Studio" button (icon, badge of prints
    waiting); Save all moved under the title as a tappable line.
  - Scrapbook: pieces keyed (lifting one reordered the pile and the
    gestures went to the wrong print); one page gesture picks the piece on
    top under your finger, pinching beside the picked one still works.
    Size slider for the picked piece; six pen colours for writing.
  - Kraft is textured everywhere (mottling, fibres, flecks: paintPaper /
    StudioPaperView), in the previews and the saved pieces.
  - Flip Book: speed slider (0.15-0.9 s a page); the white flash covers
    only the print, not the paper round it, in the preview and the video.
- 68.2 The book as an album, the page turn, flip books as booklets (2026-11-13)
  - Style A (approved from mockups): cream grained pages in a stitched
    leather cover, page edges beneath, the spine's shadow, "— n —" in serif.
  - Page turn (studio_page_turn.dart): drag anywhere, the page folds along
    the line under the finger (the corner reflected across it), its back
    showing, shadows in the fold and beneath; past halfway or a flick goes
    over; ‹ › turn it for you. Save page to Photos.
  - Packing (studio_layout.dart): pages are 3:4; for each page every split
    of the next pieces (up to 6) into rows or columns is tried, scored on
    paper covered and pieces placed, none under a third or over two thirds
    of the page; then each is turned and nudged a little by its id. Strips
    are taped, collages held by photo corners.
  - A scrapbook is its page: the picture edge to edge.
  - Flip books keep their photos (flipbook_<id>/) with paper and speed; on
    the page a clipped booklet that riffles now and then; tapped, it's held
    big, flicking through at a speed slider, Replay, Share / Save video
    (made again at the new speed). Older ones show their video.
  - Corkboard: dog-ear cut out so the cork shows under the fold, no tick;
    Studio house icon; Save all and Return all without underlines.
- 68.3 Studio round 3 (2026-11-14), 2.3.3
  - Print viewer (option A): Share, Save, Studio, Frame; Write sits under
    the frames for instant prints (and on the print's border); Throw away
    is a red-ringed bin at the top right.
  - Flip book speed: the slider changes the pace, not the page (position
    kept in pages, moved on at the current speed), in the maker and the
    book's viewer.
  - Scrapbook (studio_scrapbook.dart): prints drawn live in a frame chosen
    for the page only, instant writing editable there; writing in Hand,
    Typewriter, Marker, Serif and Label (fonts added: Special Elite,
    Permanent Marker, Libre Baskerville); Remove; stickers (star, heart,
    arrow, sticky note with words, washi tape, flower: studio_stickers.dart);
    the page is the biggest 3:4 that fits and the tools below keep one
    height; prints laid out in an even grid to start.
  - Studio: a green felt tray in a wooden rim, bigger prints, hold to
    reorder; tap a print for a "Send Back" bubble under it; open-album Book
    button; images fade in; the book decodes its pictures before showing.
  - Making something: white flash, the maker closes under it, the piece
    held up then dropped onto the table, settles and fades (studio_snapshot).
  - Book viewer zooms over the whole screen. Corkboard Studio badge amber
    and bigger.

## 69. Photo Room in Darkroom 98 (2026-11-14), 2.3.4
- A wizard (option B, approved from mockups): welcome page with the five
  makes (Collage, Contact sheet, Greeting card or poster, Animated GIF,
  Photo booth strip), then Pick your photos (C:\My Pictures\Darkroom only;
  tap to pick in order, numbered; Select All up to the make's limit,
  Deselect All), then the look (backgrounds from the 98 palette, wide
  border; GIF speed slider and size; the card maker), Save, and Completing
  the wizard with "Open the Photo Room folder".
- Card maker: WordArt in Fire, Rainbow, Chrome, Ocean, Classic; pixel clip
  art (sun, balloon, cake, heart, star, flower, note, smiley, computer);
  photos; paper colours; drag, pinch, tap to pick, double-tap to edit.
- Saved to C:\My Pictures\Photo Room (its own folder in the explorer's
  tree, camera id `photoroom` from camera_catalog.dart), named 8.3 style
  (COLLG001.JPG, SHEET001.JPG, CARD0001.JPG, ANIM0001.GIF, STRIP001.JPG),
  and copied to the photo library like everything on C:.
- Opens from a desktop icon, Tools > Photo Room... and Start > Photo Room.
- 69.1 Photo Room strip, paint-program style (B, from mockups): a
  bucket-fill background (Lemon, Mint, Sky, Bubblegum, Lilac, Paper), shots
  outlined in black with a hard pixel shadow, doodles round the corners and
  in the gaps (the clip art, spray paint, sparkles, squiggles; never over a
  photo's middle), the caption in pixel letters with a shadow, the date.
  Caption..., Shuffle doodles (a new seed), Doodles and Date checkboxes.
- 69.2 Strip: Brown and Black fills (white outlines, bright inks, light
  date on them), a Crooked checkbox (each shot a little off true), the date
  as a PC writes it (11/14/26).
- Landscape pass over everything new: Studio cards in one row and a lower
  tray; the makers and the scrapbook put the piece on the left, options
  and Save on the right; the flip book viewer sizes the booklet to fit with
  its controls beside it; Photo Room puts previews beside their options
  when the window is wide. Studio and Photo Room screen tests now run
  upright and sideways (no overflow either way).
- 69.3 Studio lettering (studio_ui.dart): no stock app bars left. Makers
  and Pick prints get the spaced-capitals title (like FLIP BOOK) with a
  line saying what's being made; the scrapbook's title is handwritten and
  a touch tilted; a book piece shows its name and the day it was made.
  Option labels in small spaced capitals (STYLE, PAPER, PAGE, SPEED);
  choices are brass pills (the scrapbook's fonts each shown in their own
  lettering); dialogs and notes in the Studio's warm dark with brass
  buttons; bolder button lettering.
- 69.4 Photo Room fixes (2026-11-15), 2.3.5
  - Opening a Photo Room piece showed another picture: the explorer looked
    it up in the Darkroom folder's list (not found, so the first). Now each
    file opens in its own folder's list, and a file not found opens nothing.
  - The Photo Room folder sits first in C:\My Pictures\Darkroom (every
    view); Up from it goes back to C:.
  - Checkbox ticks in the window's ink (dark schemes showed black on black).
  - Win98Button keeps its size when pressed (the face shifts, the button
    doesn't grow): the 1-pixel jump when tapping Shuffle doodles, and
    anywhere else.
  - Wizard up to 820 tall; pinch to zoom the collage / strip preview;
    a stale preview from another make never shows while one draws.
  - Collage and contact sheet merged: 2 to 36 photos (short last rows
    centred), a "Contact sheet look" checkbox.
  - GIF changes: Cut, Fade, Circle, Slide, Dissolve, Blinds, in the preview
    and the file (5 in-between frames, 3 on long GIFs). The encoder now
    sends only bytes to its isolate (a closure had carried dart:ui images).
- 69.5 Photo Room and screens pass (2026-11-15), 2.3.6
  - Card save failed ("the card is not on screen") every time: the page
    changed to Saving before the card was captured. Captured first now;
    one save at a time.
  - Card maker: a paint-palette tool opens an Edit Colors panel (48 basic
    colours, Red/Green/Blue sliders) for any card colour; an Add a photo
    tool picks from the pictures on C:. Tools column scrolls on short
    windows.
  - GIF: slowest speed 2 s a photo (was 1 s; default still about 0.56 s);
    Blinds and Dissolve drawn in whole pixels with hard clip edges (no
    leftover lines).
  - Wizard sized like the explorer's window (desktop round it, room for
    the taskbar) and ignores the keyboard (showWin98Window avoidKeyboard);
    its own small dialogs still move up. Options scroll under the picture
    upright, so the preview keeps its room on small phones.
  - 98 glyphs (caption buttons, arrows) in the scheme's ink, so dark
    schemes show them; Win98Slider can have no ticks.
  - Help text: trimmed (flip book length line, pick hint, card hint);
    added "Hold a print to move it along" under the Studio tray.
  - Screens pass: Studio and Photo Room tests now run on a big phone and a
    small one (360 x 640), upright and sideways, with the keyboard up for
    the writing and caption boxes. Fixed what that found: Studio cards
    sideways (set height), scrapbook tools (scroll, page ignores the
    keyboard), flip book viewer buttons (shrink to fit the side panel).
  - Garbled strip thumbnails in the Photo Room folder (bits of other screens
    in them): the thumbnail was drawn from the on-screen picture's GPU
    texture. Now made on the CPU from the saved file; old ones redrawn from
    their files the first time the folder opens.
  - Card tools: a clearer paint palette (tan, colour dabs, thumb hole) and
    Add a photo as a picture with a green +.
- 68.4 Studio round 4 (2026-11-15), 2.3.7
  - Scrapbook (and the Photo Room card): a piece is picked the moment a
    finger lands (the double-tap recogniser made every tap wait ~0.3 s+);
    a second tap soon after edits it.
  - Stickers: bookmark tabs (yellow, pink, blue), short and wide, words
    along them, laid nearly flat.
  - Studio screens don't resize for the keyboard; only the text boxes move.
  - Book: arrives shut (front cover with gold lettering) and swings open
    once its pictures are decoded (no spinner); the left page shows (a
    strip upright, all of it sideways), the cover's red lining facing page
    one, page backs after. Page turn rewritten: the corner is bound to the
    spine (no folds off the page or perpendicular to it), the turned page
    lands on the left page, each page keeps its widgets through a turn
    (GlobalKeys: no reloads), the new page is set before the turn ends (no
    flashed frame), and arrow taps queue (later turns 300 ms). Pieces drift
    first-to-top-left, last-to-bottom-right; flip books loop on the page.
  - Flip books: studio_flip_frames.dart draws every frame for both the app
    and the video (keyframes: changes at 30 fps, still parts once), so they
    match. Styles: Page flip (spiral-bound booklet, page flicked over in
    perspective), Shutter (the old snap / flash / shake), Pile (each print
    dropped onto the last). No speed change after making (the viewer just
    plays; reflip removed).
  - Strip and collage makers: tap a photo to move and zoom it in its frame
    (PhotoCrop; stripCells / collageCells give the frames).
  - Corkboard sideways: a left swipe no longer puts the board away (only
    the pull down does, as the long side runs up/down).
- 68.5 Studio round 5 (2026-11-15), 2.3.8
  - Book: the cover swings up towards you (the rotation's sign was wrong:
    it sank into the table). Boards drawn once and uncovered as it opens;
    page blocks as leaf lines with the top page's shadow on them (the flat
    line under the book); no left block at page one. A turning page isn't
    clipped above or below the book; the spine-fold overlay (it showed on
    top of a turning page) is gone. Upright the book runs off the left of
    the screen; sideways both pages show, with room for the buttons.
  - Flip book, Page flip: a top-bound spiral pad on the table; the page
    lifts towards you, bows (14 strips, each tilted a little more), goes
    over the top onto the pages already turned. Loops (the last page flips
    to the first). Default 0.7 s a page, slowest 1.4 s.
  - Pile: every print drops in (the first too); at the end the pile is
    swept off to the left, top first, so it loops from a bare table.
  - No play badge on the book's flip books.
  - Scrapbook / card: only the first finger picks; a second finger
    anywhere sizes and turns the piece already held.
  - After making: no "send the photos back" question (they stay); the new
    piece drops onto the bare wooden table, then the Studio fades back in.
- 68.6 Photo strip options (2026-11-15), 2.3.9: Date (Printed,
  Handwritten in pen and a touch off level, None); Film holes (sprockets
  down both edges, frames a little narrower); Caption (your own words in
  place of DARKROOM, or none; bigger when there's no date).
- 68.7 Book rebuilt as a book; landscape (2026-11-15), 2.3.9
  - Landscape never worked on a phone: the Studio's routes weren't
    UprightApp.landscape / UprightPage like the corkboard's. All of them
    are now (Studio, pick prints, makers, book, viewers, the drop).
  - _OpenBook: a back board under the pages, a rounded leather spine with
    striped headbands, pages whose gutter corners dip (_PageShape) showing
    the dark of the gutter, and ONE front board hinged at the spine for the
    whole swing and after (it becomes the left board: nothing swaps as it
    lands, so no lining before there's a board, no stitches sliding, no
    red flash at page one). Left page and its block only once it's down.
  - Buttons woke only after a manual turn (opened was read outside the
    animation's builder): a status listener now.
  - Page drag: up/down counts for less and is capped (a wandering drag
    threw the corner across the page), and letting go lays the fold down
    over at least 260 ms (it could take 140 ms: a snap).
  - Book sideways: the heading stands in a column on the left, the page
    buttons and Save in one on the right, so the book takes the screen's
    whole height (about twice the size).
- 68.8 Book fixes; both pages filled sideways (2026-11-16), 2.3.11
  - Turning back to page one showed a page over the cover's lining until
    the turn ended: the left block of leaves was drawn whenever at > 0.
    Now _OpenBook gets a count of leaves lying on the left (one fewer while
    a page is lifted to come back: PageTurn.onTurning), the block only
    for leaves beneath the top one.
  - Headband half cut off until the board landed (the gutter's clip took
    it too): the clip is the gutter's only; the band comes out from under
    the board over the first half of the swing.
  - Valley shadows flickering when a part-turned page is let go: the last
    frames of the fall (fold all but flat) drew the page alone, without
    the left page. Same two pages now as when it's down.
  - Grey line under the page: the shadow on the leaves' edges was 45%
    black; now a light warm one.
  - Sideways both pages are filled, as a book's are: page 1 faces the
    lining, then 2-3, 4-5 (an even count ends on a left page facing a
    blank one). PageTurn's box is now both pages (the left one takes taps
    and drags), and a turning page's back is the left page it becomes
    (PageTurn.back is gone). Save takes the right page (the left if
    there's no right). Upright is as before.
- 68.9 Book polish, flip books, card save, clip art (2026-11-16), 2.3.12
  - Greeting cards saved as noise (Pixel 9 Pro): the card's picture was
    taken from the screen, then the page changed to Saving before its
    pixels were read, and the GPU had reused them. readStudioPixels reads
    them at once (through a plain 8-bit copy); keepOnC takes a width and
    height, not an image.
  - Book: left of the hinge the spine and headbands stay under the front
    board until it's nearly down (they drew over it in the air); the tail
    headband sits below the whole block of pages, not in the page's dip.
  - Page turn: its shadows scale with how far the page is off the pages
    (_Shade.lift), so nothing is left to vanish when it lands.
  - Studio: "Hold a print to move it along" 10 px lower, clear of the
    tray's shadow.
  - Flip book, Page flip: the wire coils are gone (drawn flat over the
    turning page). Pile: after the last print's time the pile is swept
    off (620 ms) and the table left bare (260 ms) before it loops
    (totalMs is longer by that for piles; the video too).
  - Photo Room clip art: confetti cannon in place of the cake; gift,
    crown, rocket, rainbow, lightning bolt added.
- 68.10 Darkroom 98: Multi-Select, menus and large text (2026-11-16), 2.3.12
  - Edit: Deselect All, and Multi-Select (checked while on): each tap
    adds a file to the selection or takes it out, nothing opens (no
    double tap or hold either, so taps land at once). A navy bar over the
    files says so, with Done. Off: a tap selects that one file alone.
  - Menus ran off the right of the screen (Tools at any resolution): the
    drop-down assumed 200 wide. _MenuPlace moves it left to fit; it stays
    under its title (never up over the bar, where a finger still down
    would pick from it) and scrolls if too tall for the room below.
  - 640 x 480 with large fonts, checked by running every Darkroom 98
    screen test with that as the default: the menu bar lost Help (titles
    now shrink to fit), the viewer's Send/Rename/Delete ran off (they
    shrink to fit), the Photo Room wizard's first page overflowed on
    short screens (it scrolls).
- 68.11 Book and Studio touches (2026-11-16), 2.3.12
  - The black notch above the tail headband was the gutter's dark wedge
    showing in the page's dip: right at the head, wrong at the tail (the
    pages below are there). Paper colour at the tail now.
  - Pieces kept clear of the page number: placed by their turned bounds
    (corners reach further than the box), bottom limit 0.125 page widths
    up, shrunk if they can't fit.
  - Flip books in the album: StapledFlipBook, a little book of prints
    stapled down its left edge, each page flicking up on the staples to
    show the next photo, at the book's own pace. Same for every style
    (the style plays when it's opened). No photos kept: the old booklet.
  - Studio: the tray's prints slide in from the right each time it's
    opened, staggered, after their thumbnails are decoded (1.2 s at most),
    so none is seen loading.
- 68.12 Scrambled saves, card limit, GIF changes, book (2026-11-16), 2.3.13
  - Still noise on the Pixel 9 Pro: a greeting card (every time), a flip
    book's cover and one of its pages. Reading pixels back from the GPU
    (toByteData) returns noise there now and then, whatever made the
    image. Not reproduced here; so every save now checks: looksScrambled
    (neighbouring pixels unlike all over a 5 x 5 grid of patches), and
    readStudioPixels reads again, later and by another route, up to 4
    times; drawStudioPixels draws afresh too. The card falls back to
    screen resolution, then says so (StudioScrambled) rather than save
    snow. GIF frames and the flip book's video frames (now PNGs encoded
    from the checked pixels, slower) go through it too. IF IT STILL
    HAPPENS: the card needs drawing on a canvas instead of from the screen.
  - Card: 1 to 8 photos (three across past four); Add a photo refuses a
    ninth (delete one first).
  - GIF: a change is a frame every 55 ms or so, 6 at least, eased, however
    many photos (long GIFs had 3 steps: read as a glitch).
  - New flip book's drop: the stapled book itself, shut (StapledFlipBook
    still), not its video's frame with the table in it.
  - Book: the front board's hinge moves 10 px out across the spine as it
    opens, and the spine and headbands show only up to it (uncovered by
    the board, not grown). Pages are straight at the foot (dip at the
    head only; no wedge there). The left block is leaves + 1 edges thick,
    5 like the right after four turns.
- 68.13 Snow: a cure tried, a test, and flip books at once (2026-11-16), 2.3.13
  - Nothing found on the Flutter tracker matching it. Best guess: a
    picture made off screen (Picture.toImage, a boundary's toImage) isn't
    certain to be finished by the GPU until a frame has gone through, and
    toByteData read sooner gets whatever was in that memory. settleGpu
    (schedule a frame, wait for it, 120 ms at most) now comes before
    every single save's read, and before every re-read. The check and
    retries of 68.12 stay as the fallback. NOT CONFIRMED on the phone.
  - Debug > Diagnostics > Picture Readback Test: 20 pictures each of four
    ways (read at once; after a frame; toImageSync; through a copy),
    counting scrambled ones and whether a second read cures them. Ask for
    its result before guessing again.
  - Flip book pages are copied on the CPU (copyStudioPhoto, image
    package, four at a time): no GPU, can't be snow.
  - Flip book at once: flipBook makes the pages and cover and returns;
    the MP4 (StudioMake.flipVideo) is made 5 s later in the background,
    or when Save/Share video first wants it ("Making video…"), or again
    from the kept pages if it was cut short. The book lists a flip book
    by its pages, not its video. Frames' PNGs are written on other cores,
    three at a time.
- 68.14 Readback test, round two (2026-11-16), 2.3.14
  - Pixel 9 Pro, 2.3.13: all four drawn-picture rows 0 of 20 scrambled.
    So a plain drawn picture reads back fine, at once or after a frame:
    the "read too soon" guess of 68.13 is not it (settleGpu is harmless,
    left in). What the test didn't cover and the failures all had: real
    photos (decoded files) and pictures taken from the screen
    (boundary.toImage, the card's). The test now adds: photo read at
    once; photo drawn into a picture; the screen as it is, at 1500
    across, and at 1500 after a frame (8 each). Next step depends on
    which row shows snow: photos -> decode them on the CPU; screen ->
    draw the card on a canvas.
- 68.15 Strip text colour; GIFs made side by side (2026-11-16), 2.3.14
  - 2.3.13 on the Pixel: new card, flip book and GIFs all fine (which of
    68.12/68.13's changes did it isn't known: the checked re-read, the
    frame's wait, or the pages off the GPU).
  - Strip: StripInk, the lettering's colour (Auto + 8), a row of swatches
    under Background. Auto is by the background alone now: it was drawn
    from the doodles' random run, so it changed with them.
  - GIF: each frame's 256 colours (NeuQuant + dither, the slow part) are
    found on 2 to 6 cores at once (_indexOff), then one pass writes the
    file (the encoder takes ready palette images as they are).
- 68.16 Book performance, first pass (2026-11-16), 2.3.14
  - The book's leather (up to 30,000 pits a board), paper (20,000 specks
    and 18 blurred blotches a page) and lining were CustomPainters: on
    Impeller, drawn in full every frame while the cover swung or a page
    turned. Baked (studio_ui.dart): painted once into a picture per size
    (at most 2x), one textured rect a frame after. Same look.
  - StapledFlipBook set state every tick: now only while a page is
    flicking, and once as it rests.
  - Pieces decoded at 640 wide (tall strips narrower, 240 at least), a
    scrapbook at 1000, not 900 / 1400; one table (_decodeWidths) for the
    page and the precache so they match.
  - Not measured on a phone yet: ask for Debug > Performance Report after
    using the corkboard, Studio and book, then do the corkboard from it.
- 68.17 Readback test, round two's result (2026-11-16)
  - Pixel 9 Pro, 2.3.14: every row 0 scrambled, photos and screen
    captures (as shown and at 1500) included. The test can't make the
    snow; cards, flip books and GIFs have been fine since 2.3.13. Cause
    still unknown (it needed something the test lacks: the wizard's page
    change mid-save, memory pressure, many reads in a row). The check and
    retries stay. If snow comes back: get the exact steps, and whether
    "The picture came out scrambled" was shown.
- 68.18 Corkboard performance from the report (2026-11-16), 2.3.15
  - Report (Pixel 9 Pro, 2.3.14, quality manager at all steps, 60 Hz):
    idle corkboard 2113 frames, 50 fps, GPU 8.8 avg / 16 p90 / 88 max,
    UI spikes ~20 ms; the board was drawing constantly while idle.
  - Whole board rebuilt every second (secondTickerProvider at the top of
    its build). Now built on a Timer for the next print's readyAt; only
    the darkroom strip keeps the per-second clock (a Consumer).
  - Each developing tray's SlowLoop had its own 30 fps timer, out of step:
    four trays asked for up to 120 frames a second, so the board redrew
    at the screen's full rate. One shared beat now.
  - Trays: Opacity + ColorFiltered (two offscreen layers a frame) merged
    into one ColorFiltered with the fade in its alpha row; the print
    image in a RepaintBoundary apart from the rocking tray.
  - Report labels: screens 'studio' and 'book'; marks 'book opening' and
    'book page turn' (the last report had no Studio/book lines at all).
  - Owner: thinks the quality manager steps down too readily. Next.
- 68.19 Quality manager tuned; makers labelled (2026-11-16), 2.3.16
  - 2.3.15 report: idle corkboard 149 frames (was 2113), scroll 105 fps,
    book turns 117 fps, quality full. Idle studio 96 fps / 243 slow: the
    makers and the drop were counted as the Studio.
  - Quality judged on the camera screen's frames only
    (PerfRecorder.screen == 'camera'): every step lightens the camera, so
    other screens stepping it down cost it for nothing (2.3.14: all steps
    taken, mostly from the idle corkboard).
  - Steps down: three bad windows of the last four (very bad counts
    twice), one step at a time (was two in a row, very bad = two steps).
  - Each launch starts one step above the saved steps (the side with
    more taken gives one back).
  - Report: makers as 'maker: strip/collage/scrapbook/flipbook', marks
    'studio drop' and 'studio prints slide in'.

## 70. Store pages and release words (2026-11-17)
- [x] 70.1 Play production access granted (2026-11-16): Google Play section
  taken off the checklist. "push" = internal testing + TestFlight;
  "publish" = Play production (`promote-production.yml`, straight from
  internal, no closed step) + App Store (`appstore-release.yml`).
  CLAUDE.md, NOTES.md, RELEASE.md updated.
- [ ] 70.2 Store videos and hero image: one ~25 s portrait clip recorded
  on the iPhone (shutter, develop, print, film swap, Win98) as the App
  Store preview (886×1920, 15–30 s, app footage only); the same on YouTube
  (unlisted, no ads, landscape canvas) as Play's promo video, which turns
  the 1024×500 feature graphic into the big banner at the top of the page.
  Optional: a fresh feature graphic / cover frame (2–3 options first).

## 71. Sounds in the Studio; flip book look (2026-11-17), 2.3.17
- [x] 71.1 Page turns in the Book: four recorded takes (CC0, OpenGameArt
  "80 CC0 RPG SFX" book_01..04), 8 players (each take pitched low and high), shuffled, so quick taps
  overlap; on each tap / queued turn, and when a dragged page goes over.
- [x] 71.2 Studio snapshot: an old shutter's cha-chunk (CC0, OpenGameArt
  "Camera") with the white flash after a strip / collage / scrapbook page
  / flip book is made.
- [x] 71.3 Owner picked page set 1 and shutter 1 (the ones built in).
- [ ] 71.4 Flip book: the stapled look as the default style, made more
  real. Mockups A (stiff swing, lit), B (page bows over from the free
  edge), C (corner first, like a thumb riffle): owner picked C; where
  the turned pages go is still open.
- [x] 71.5 Performance Report expanded (hitches, stalls, events, one clock).
- [x] 71.6 "Stapled" flip style, the new default (mockup 1d): corner-first
  turn pinned at the spine, pile on the left (half in frame), riffle back;
  stack edges a few px, timed to lift / land. Page sound once a turn, a
  riffle on the way back (in the video, mixed per page; in the Book as it
  plays). Album flip books stay shut until tapped.
- [x] 71.7 Flip book videos: quality-based MPEG-4 (was a fixed 6 Mbps) and
  each frame marked and checked on readback (the owner's videos had a frame
  of stale GPU memory and a black last frame).

## 72. Flip book follow-ups (2026-11-17), 2.3.18
- [x] 72.1 Riffle back: pages in the air drawn flattest first (the more
  upright one covers the flatter), not in the order they left the pile.
- [x] 72.2 Speaker button in the flip book maker (styles with sounds):
  off = the video has no sound track (`StudioWork.silent`). The Book still
  plays page sounds as it plays.
- [x] 72.3 Page flip style off the maker's list (`FlipStyle.offered`); old
  books in it still play.
- [x] 72.4 Framing a stapled flip book's photos: tap the preview for a
  strip of every photo at the page's shape; tap one for the crop sheet
  (as the strip / collage). The kept pages are saved cut to that framing
  (`copyStudioPhoto(aspect:, crop:)`), so the video and the Book need no
  more. Other styles show photos whole (a note says so).
- [x] 72.5 The speaker button also governs the maker's preview (page
  sounds as it plays when on) and the Book (a silent book plays silent).
- [x] 72.6 With flash on / auto (and the screen flash), the viewfinder's
  shutter blink waits for takePicture to return (the pre-flash metering
  made the blink at the press read as done). Without flash it stays at
  the press.
- [x] 72.7 Digital with Auto Transfer (`autoSave`) on: the gallery
  button's review screen shows C:'s newest picture; "STORAGE EMPTY" when
  C: has none (still "SD EMPTY" otherwise).
- [x] 72.8 From the owner's 2.3.17 report: the stapled page mesh built in
  typed lists (no objects a vertex), 30 x 28 cells, the pile's top drawn as
  one mirrored picture: ~4x less work a frame (maker preview was 40% slow,
  UI up to 80 ms). Report: gap hitches / hiccups only while something
  moves (idle Win98 showed seconds-long "gaps"); the second 3D camera's
  load logs each step's ms (it held the thread 485 ms at 2.8 s: the
  stutter after launch).
- [x] 72.9 A picture frozen through two reopens gets a third after a
  1.5 s rest (camera list read afresh). Flip maker photos at 640 px (was
  800), the Book's playing flip book at 800 (was 1000).
- [ ] 72.10 The stutter after launch (second 3D camera's load held the
  thread 485 ms): the next report's "3D ... loaded (ms)" event says which
  step; then move that step off the thread (owner chose this over loading
  it behind the curtain).

## 73. From the 2.3.18 report (2026-11-17), 2.3.19
- [x] 73.1 3D drawing buffers (~80 MB a camera; 157 MB with both) let go:
  a camera's own when no view draws it (put away after a swap), all of
  them 1.2 s after the camera screen is covered or the app leaves.
- [x] 73.2 Report: a mark repeated while it holds (a drag's every move) is
  one event (corkboard scroll flooded the 120 events, so the 3D load line
  scrolled off); each 3D load step logs its end; the steps are kept in
  the launch's times too.
- [x] 73.3 The stall after launch: the 2.3.19 report put it in the "read"
  step (flutter_scene's loadScene: 428 ms busy at 2.0 s of 856). Its
  realize builds every mesh at once, synchronously; our copy's preload now
  builds them first in ~6 ms slices, yielding between (second patch,
  packages/flutter_scene/DARKROOM.md), 2.3.20.
- [x] 73.4 2.3.19 report: buffers let go as planned (78 MB twice; render
  targets 0 MB in Win98).
- [x] 73.5 The Book's page blocks like the flip book's: thin edges (fine
  lines), each side as deep as its share of all the book's pages (full
  book 2.5-7 px), the side a page lifts from losing it at once, the side
  it lands on gaining it once down (`_turning`, both directions).
- [x] 73.6 Shut flip books on an album page no longer flash blank as the
  page opens: their first photo is decoded with the page's other pieces
  (`StapledFlipBook.warm`, kept for 24), drawn from the first frame; an
  old one's cover is precached.
- [ ] 73.7 2.3.20 report: the stall after launch is down to 342 ms (was
  428): still inside loadScene but not mostly the meshes. The loader now
  reports its steps (`darkroomTrace`: textures, each upload, materials,
  meshes with their ms, realize) into the report's events; next report says
  which.

## 74. Corkboard fast scroll (2026-11-17), 2.3.21
- [x] 74.1 Prints that hadn't decoded showed blank paper in a fast scroll.
  `BoardPhoto`: a 64 px copy of every print, decoded when the board opens
  (~25 KB each), shown under the sharp one until it's decoded; the sharp
  one decoded at the size shown (was always 420 px: ~1.7x the pixels a
  portrait phone's tile needs).

## 75. The stall after launch, found (2026-11-18), 2.3.22
- [x] 75.1 2.3.21 report: the 500 ms stall loading a 3D camera sat
  between "document read" and the first texture upload. Each texture's
  bytes were a view into the whole scene file, and sending a view to an
  isolate copies its whole buffer: nine ~50 MB copies on the UI thread.
  Now a `TransferableTypedData` of the texture alone (flutter_scene patch
  3). Measured on desktop: 9 sends 240-260 ms -> 22-30 ms. Same at launch
  (the 354 ms stall behind the curtain).
- [-] 75.2 Text over the controls in landscape: meant for another thread
  (not this app).
- [ ] 75.3 2.3.22 report: the stall is still there (403 ms at 1.9 s,
  around "document read" to the first upload), so the view copy wasn't the
  main cost (kept: it's cheaper). Isolate spawns ruled out (cheap with a big
  heap, tested). Finer trace now: asset in (size), handing it to the reader,
  reader done, preload start, texture loads started, each hand-over of 3 ms+.

## 76. Darkroom 98 thumbnails on a fast scroll (2026-11-18), 2.3.23
- [x] 76.1 As the corkboard (74.1): Large Icons thumbnails show a 32 px
  copy (blocky, fits the 9x look) at once, decoded for every file when the
  folder shows (`_Thumb.warm`), the real one over it once decoded; the grid
  builds 1.5 screens ahead.

## 77. Apple SDK deadline (2026-11-18)
- [x] 77.1 Apple's ITMS-90725 (on the owner's other app, Duel): from April
  2027 uploads need the iOS 27 SDK / Xcode 27. The `ios` job now prints its
  Xcode / SDK and warns while it's under 27; CLAUDE.md says to select
  Xcode 27 in that job before then. Passed on to the Duel, Roadie and
  Sisyphus sessions.
- [x] 77.2 The `ios` job selects Xcode 27 by itself once the runner has it
  (as Sisyphus did). Watch for the warning going away before April 2027.

## 78. Digital body shown undressed at launch (2026-11-18), 2.3.23
- [x] 78.1 The owner saw the digital body not fully drawn as the curtain
  lifted. `body.live` was set before the skin was on (digital skins take
  200-480 ms; film's classic none), and the screen draws any body whose
  `live` is set: a rebuild in that window (the camera opening) drew it
  undressed and the launch picture let go. The model is now kept local till
  dressed and warmed, then set in one go (a skin that fails to load no
  longer drops the body either).

## 79. Tele lens (2026-11-18), 2.3.23
- [x] 79.1 TELE after the fish-eye in every lens list, only where the back
  has a telephoto: the one way to it. iPhone: opens the telephoto camera.
  Android: the back camera's physical lenses read once (MainActivity
  `teleInfo`); TELE zooms to the telephoto's ratio (+4%), every other lens
  is capped at 90% of it, so the phone never changes camera by itself.
- [x] 79.2 Tilt-shift off the lens lists (enum, renderer and shader kept, so
  no lens index moves).
- [ ] 79.3 On the Pixel: Debug > Camera Log should say "back lenses: ...;
  tele at ~5x"; check TELE really is the telephoto (sharper far detail than
  a digital zoom), and a digital body's zoom stops before it.
- [x] 79.4 Reliable lens choice on Android: our copy of the CameraX camera
  plugin pins the back camera to one physical lens (CameraX
  `setPhysicalCameraId`), main for most lenses, ultra-wide for wide /
  fish-eye, telephoto for TELE: the phone never changes lens by itself.
  Lens changes restart the camera behind the viewfinder's shut. Falls back
  to the zoom limits if a phone refuses (at open, or frozen twice).
- [ ] 79.5 On the Pixel: Camera Log "back lenses: ... pinned: main ...", and
  "lens pinned: N" on each open; TELE sharp far away; WIDE wide; the zoom on
  a digital body still works on the main lens (pinned lenses zoom by crop).

## 80. From the 2.3.23 report (2026-11-18), 2.3.24
- [x] 80.1 Pinning works on the Pixel ("lens pinned: 9", frames ok). But it
  lists 6 back ids (12, 24, 25, 49, 110, 220 mm): crops of real lenses
  (same real focal length, less sensor). TELE took the 220 mm crop. Now
  only the uncropped id of each real focal length counts (Camera Log marks
  the crops).
- [x] 80.2 The stall after launch down to 279 ms (was 403); it starts as the
  nine texture workers start. They share the app's heap: run one at a time
  now (flutter_scene `_workerQueue`), so GC pauses come short and spread.
- [x] 81. Launch slower in 2.3.24 (one worker at a time: +1.4 s). Instead:
  textures kept on disk as transcoded for the GPU (`TextureCache`); only the
  first launch transcodes (three workers at a time), later ones upload from
  disk with no workers. Launch Timing says why the launch picture is unused.
- [x] 82. Lens pinning off on Android (the Pixel ignored it); zoom limits again.
- [x] 83. Shutter and pile flip books lie in The Book as a still pile.
- [x] 84. (2.4.1) Digital review screen: Photo Room pieces left out.
- [x] 85. Win98 viewer: "1 of #" no longer cut short upright.
- [x] 86. Photo Room WordArt default: "Happy Anniversary!".
- [x] 87. The Book sideways: Save left page / Save right page.
- [x] 88. Pile flip books warmed ahead: no flash as their page opens.
- [x] 89. (2.4.2) Book: each page keeps its own boundary (a flip book on it no longer changes picture when a turn ends).
- [x] 90. Page turns: a swipe begun mid-turn is ignored (or queued as a turn), no double flips.
- [x] 91. Save page sideways: one button, a Left Page / Right Page dialog.
- [x] 92. Page edge step capped (books of few pages grew too much a turn).
- [x] 93. Scrapbook pages show their page number, under their pieces (pieces saved as a layer; older pages: faint on top).
- [x] 94. The owner's name on The Book's cover, shrinks to fit.
- [x] 95. Empty book: the shut book and a handwritten lined card. Heading "Your Book"; cover "NAME'S".
- [x] 96. Studio: walnut boards under a lamp, a wooden photo box with brass corners, green felt.
- [x] 97. No zoom with the fish-eye.
- [x] 98. Corkboard dog-ears: each its own size, slant, curl and wear; the back shows the same corner.
- [x] 99. Corkboard: a pinned "back to top" tag past a screen down.
- [x] 100. (2.4.3) Dog-ear from behind: folded away (cut corner, crease edge), not a second flap.
- [x] 101. Studio prints slide in from off the right, one after another, settling with a little turn.
- [x] 102. Games folder: one-word icon names never wrap (shrink at big text), spaced three to a row.
- [x] 103. Pinball: launch no longer orbits into the wormhole (scoop takes only shots up into it, post breaks the orbit); rollover lane guides, BOOST bank, rubber posts, ball save; metal/lit look; Help.
- [x] 104. Solitaire: Restart (was Deal); cards dragged (runs too) instead of tapped; Help.
- [x] 105. Minefield: Help with high scores.
- [x] 106. Bricks: power-up capsules (wide, multi-ball, slow, extra ball, catch); Help.
- [x] 107. Store listing translated (19 languages, both stores; docs/STORES.md); What's new as one summary since the last publish, in every language.
- [x] 108. Read-only Europe availability check (listing workflow, check-europe).
- [x] 109. 2.4.3 published: Play production (build 238) and App Store review.
- [x] 110. (2.4.4) Support email: darkroomphotoapp@gmail.com.
- [x] 111. Settings CONTACT (was FEEDBACK): a sheet with email, Instagram (@dark.roomphotos), rate, privacy; Darkroom 98 Help: Instagram and Rate items.
- [ ] 112. Own website + domain: home, privacy, support, press kit (hosted off GitHub); app privacy URL and store URLs point there.
- [ ] 113. Email on the domain (forwarding to the Gmail, Gmail "Send as"); used in app, listings, policy.
- [ ] 114. Stores: developer name and public developer email checked; privacy/support/marketing URLs to the website.
- [x] 115. (2.4.5) Darkroom 98: icon highlight at once (no double-tap wait); Photo Room folder: tap selects, second tap opens.
- [x] 116. Privacy policy updated (Contact us email contents, Studio/Photo Room creations, ratings/links, Gmail contact); website darkroomcamera.app drafted (home, support, privacy, press).
- [x] 117. (2.4.6) Privacy and support link to darkroomcamera.app (Contact sheet: Help & support; Darkroom 98 Help: Support on the Web).
- [x] 118. What's new for 2.4.6 production (20 languages).
- [x] 119. Debug > Sample Viewfinder: viewers get a button that puts the picture in the viewfinder instead of the live feed (for recordings).
- [x] 120. (2.4.7) Film flaws: one at most per print, most prints clean, subtler (instant edge especially); slide film gets dust/scratches, not instant chemistry. Grain retuned (B&W, instant, Portrait, Single-Use, Night lighter; Golden 200 unchanged).
- [x] 121. Debug > Marketing (Sample Viewfinder, Hide Photos): a Hide button on the corkboard and in the Darkroom 98 toolbar to tap photos out of screenshots.
- [x] 122. (2.4.8) Audit fixes: About lists 2.4; Rate opens the store page; shop hints point to Games; long notes put their action underneath; Help > Contact Us. Corkboard filters (film, month) once a board has a dozen prints.
- [x] 123. (2.4.8) Favourites: star in the print viewer (and Favourite in the Darkroom 98 viewer); corkboard Favourites chip; Darkroom 98 View > Filters > (all, pictures, movies, favourites); Sort by. Switch-phones transfer added to the checklist.
- [x] 124. (2.4.8) Darkroom 98 resolution pixelates the whole screen (640 chunky, 800 soft, 1024 as made, the new default with the old default's size); menus, dialogs, Imaging and the copy dialog included; old setting reset.
- [x] 125. (2.4.8) Darkroom 98: Options is Settings everywhere, Start menu Settings icon matches the desktop, Tip of the Day readable in dark schemes. Favourite in the reel player. Notes: About updated on every 2.x bump; publish waits for his OK on What's new and a compliance check.
- [x] 126. (2.4.9) Multiple exposure through different lenses: each exposure gets its own lens (the first's is kept with it and drawn in the pipeline before the two are added; the fish-eye's black only where neither lit it). Developing prints and instant prints show a quick preview with the lens and both exposures (`PhotoJob.previewPathOf`). Darkroom 98 resolution: real pixel blocks through `shaders/win98_pixels.frag` (the two scale filters were merged away by the engine, so only the size changed).
- [x] 127. (2.4.9) Swiping Darkroom 98 away (or the phone's back) switches the monitor off with the CRT shut-off (0.65 s, with its click), then it slides out (`CrtSwitchOff`, `_SwipeToClose` + PopScope).
- [x] 128. (2.4.9) Corkboard lag (Pixel 9 Pro report: GPU-bound, ~1/3 of frames late at 120 Hz): print, instant, reel and worn-paper shadows pre-blurred once (`BakedShadow`, nine-patch) instead of a live blur per print per frame; the darkroom trays stop animating while scrolled off screen (`_OnScreen`); the board builds 6 prints a frame while it slides in (was a 130 ms stall).
- [x] 129. (2.4.10) Darkroom 98 viewer toolbar: the actions at full size. Wide (landscape): arrows, count and actions in one row; narrow (portrait, large fonts, 640): arrows and count on top, the actions in a row underneath sized to their labels (`_Toolbar`). Screens tested portrait, landscape, large fonts + 640.
- [x] 130. (2.4.10) Darkroom 98 resolution: 640 is the old 800 (pixel 1.7), 800 in between (0.9). Swiping away: the monitor slides at once while the CRT switch-off plays on (flat and live while it goes, `CrtWarp.flatExit`).
- [x] 131. (2.4.10) Darkroom 98 viewer in landscape: arrows, count and actions in a column on the left, the zoom as a tall trackbar with Reset and Close on the right, the picture full height between (`_SideLayout`); portrait keeps the rows.
- [x] 132. (2.4.11) App icon picker for anyone put off by the rabbit's X'd-out eyes: Original, the rabbit with no face, Instant (plain instant camera, no stripe) or Lens. "Want a different look?" on the first welcome page (sheet, applied at once), then Darkroom 98 > User Profile (applied with OK). Any pick but Original takes the eyes off every rabbit for good: home icon, Android splash (launch entry per icon, `Looks.kt`), notification glyph, `DarkroomMark`, `PixelIcon.rabbit`, the rabbit pictures, and the stock artwork's baked-in logos (`assets/artwork/eyeless/`). Kept through updates and, where the phone allows, a reinstall (Android: backed-up prefs file; iPhone: keychain). Instant and Lens get their own splash: the icon itself (Android `LaunchTheme.Instant/Lens`, and the launch curtain on both phones, `Look.splashIcon`). iPhone launch screen now plain dark for everyone (can't follow the pick); the curtain fades its picture in. Guarded by `test/app_look_test.dart`.
- [x] 133. (2.4.12) Icon pickers: the Original tile always shows the rabbit with its X eyes (the one exception to the eyeless promise, owner's call), even after another icon was picked.
- [x] 134. (2.4.12) Fix: 2.4.11 failed to start after picking another icon ("failed to start at: notifications", invalid_icon): release resource shrinking removed the new notification glyphs (named only from Dart). All four kept (`res/raw/keep.xml`, checked by `app_look_test`); notifications failing to set up can no longer stop the app starting.
- [x] 135. → 2.4.14 · iPhone widgets: home screen (photos developing + shortcuts to the top 3 cameras/stocks) and lock screen (developing count). WidgetKit extension + App Group.
- [x] 136. (2.4.13) Darkroom Pro sheet: "Have a code? Redeem it" (iPhone: Apple's code sheet in the app; Android: Play's redeem page); Pro arrives on the purchase stream like a purchase. Pro codes on demand: `pro-codes.yml` (count, days, pubkey) makes one-time offer codes on the "Free Pro" offer of `darkroom_pro` via the App Store Connect API (`tool/appstore/pro_codes.py`), encrypted to a one-off RSA key (public repo: never plain in logs/artifacts).
- [x] 137. (2.4.13) iPhone Camera Control: our copy of camera_avfoundation (`packages/camera_avfoundation`, `DarkroomControls.swift`) puts Zoom / Exposure sliders and a Lens picker on the button's light-press overlay, from the camera in hand (`CameraControlBridge`: its zoom limits, exposure steps, lenses; values go through the app's controllers). The press-to-shoot: every button event and overlay event now in Debug > Camera Log, to find where the press is lost (a TestFlight round on the owner's iPhone).
- [x] 138. (2.4.14) iPhone widgets built: WidgetKit extension `ios/DarkroomWidgets` (lock screen round / wide / inline, home small / medium with the 3 most-used cameras, iOS 18 corner / Control Center button), added to the generated Xcode project by `tool/ios/add_widgets.rb`; data from `WidgetBridge` (lib/core/device/widgets.dart) via a shared keychain item (no App Group: the API key can't set one up); taps = `darkroom://open/...` links -> routes. Marks follow the icon picked, rabbit centred on the face. Signing checked from a branch with `sign_check`.
- [x] 139. (2.4.15) A friend's iPhone (2.4.12, front camera): viewfinder sideways and squashed, i.e. the frames came landscape despite the portrait capture lock. Our camera_avfoundation patch now falls back to `videoOrientation` when a connection refuses the rotation angle, reports the frames' real shape (`CameraFrames`), and the viewfinder turns a landscape feed upright itself; lock failures and frame shape go to Debug > Camera Log. Photos from such a phone not verified.
- [x] 140. (2.4.16) Android: home screen widget `DarkroomWidget.kt` (2x2 small; wide = + the 3 most-used cameras; same design as iPhone; Chronometer countdown + an alarm at each ready time; data from `WidgetBridge` via MainActivity `darkroom/widgets`), Quick Settings tile `DarkroomTile.kt` (the picked icon's glyph; neutral lens icon in the edit panel), and a camera app: STILL_IMAGE_CAMERA / _SECURE / VIDEO_CAMERA on every launcher entry (secure: asks to unlock first, `cameraShortcut`). Widget taps = darkroom://open links (Flutter deep linking on). Widget pickers' previews show the faceless rabbit (iPhone: the icon picked), never the original's.
- [x] 141. (2.4.17) Widgets (both phones): nothing developing = the latest print, a little bordered photo tilted its own way (from its id, `WidgetBridge.tiltOf`; digital straight), "Developed / Took x minutes / hours / days ago"; the last print in the developer is sent ahead so the widget switches to it when it's out; no photo yet: "Nothing pinned yet, start shooting now!". The board count is gone; the left column is wider (no cut-off). Opening a camera from the widget: that camera is applied before anything loads (`applyLaunchLink`), not film first then digital.
- [x] 142. (2.4.17) Widget taps by state: the DARKROOM mark = just the app (Android both sizes, iPhone wide; small iPhone widgets have one tap); developing = Corkboard; latest print = that print opened on the Corkboard (film) or that photo opened in Darkroom 98 (digital) (`CorkboardScreen.openId`, `ExplorerScreen.openId`, routes `print:` / `photo:`); nothing yet = just the app.
- [~] 143. (2.4.18, preview) Darkroom Party Roll (was "Group Rolls"; plan and guiding principles in the Group Rolls doc). App side first, behind Debug > Party Roll (preview), with an on-phone fake server (`FakePartyServer`) and a test lab (`PartyLabScreen`: be invited by link / code / as a fresh install, pretend guests joining and shooting, made co-host or removed, the clock to the end / reveal / deletion, slow / flaky / offline network, dropped uploads), the shared board (`PartyBoardScreen`: filters, save one or all, report, remove): no accounts (an Ed25519 key per phone, `PartyIdentity`, kept in the keychain / Block Store + backed-up prefs, `PartyVault`); events of up to 3 rolls; QR + link + code invites (`PartyInvite`, darkroomcamera.app/p/<code>, darkroom://party/<code>) remembered across restarts and the tour; one join screen (first run: in place of the tour; How it works comes back to it); in the event the viewfinder gets a safelight-yellow edge and the event's chip (Leave), stepped out a dashed Rejoin chip in the same place (never on the body's controls); the picker shows only the event's rolls; event shots free, unlimited, Pro stocks allowed, kept apart (`party_shots` table, `PartyShots`) and uploaded one by one until confirmed (`PartyUploader`); event screen (in/out, rolls, QR invite, guests, co-hosts, close joining, end); Party Roll home (events, join by code, start one: host needs Pro); Corkboard panel; Darkroom 98 program. Server (Cloudflare) next, then App Links / universal links and the web gallery.
- [~] 144. (2.4.19, preview) Party Roll round 2: one set of words everywhere (`PartyText`: shots so far among people, open until, photos available, yours); Corkboard panel without face-down tiles, instant reveal shows yours developing (the darkroom's trays) then the photos out, "+n" past four; Studio and Party Roll buttons under the header, Save all back on the right; Corkboard filters as one button each for Film, Month and Taken by (prints saved from a Party Roll remember the event, DB v5 `origin`). Digital cameras in events (the toss keeps you in on the event's camera in that mode). Start and end times. Event Info by phase (open / ended with a big countdown, stats and guest list / developed: Congrats, big photos button, guest list, Leave Group with save-to-Corkboard), Leave Event, only the host makes co-hosts, guest actions show at once (toast if they fail), remove warning. Join screen in the website's format. Board redone (prints without pins, warm dark room, hero zoom, cached small versions, camera + person filters, Save to my Corkboard / Share / Download / Delete or Report).
- [~] 145. (2.4.19, preview) Party Roll reminders on the phone (`PartyReminders`: the party opening, the party over, the photos ready; a tap opens Event Info); joined before the start: an "opens in" chip on the viewfinder, OPENS SOON on the Corkboard, the camera switches over by itself at the opening (and on the next launch if the app was shut); shots only count for the event on its cameras. Lab: an invite that opens in 2 minutes. Before launch (checklist): block a person; privacy policy and store answers (nothing changes for anyone who never uses Party Roll).
- [x] 146. Debug: the password is asked once per phone, then the window opens straight away (remembered as the build's key, so a new password asks again).
- [~] 147. Party Roll server: `HttpPartyApi` (signed with the phone's key) and Debug > Party Roll: real server; the API itself in darkroom-site (branch party-api, api/): D1 + R2, reveal rules on the server, roles, checksummed idempotent uploads with the phone's own thumbnail, web gallery data, daily 30-day cleanup. Tested end to end locally (api/test.mjs, test/party_server_test.dart with PARTY_API). Live once the D1 database and R2 bucket exist.
- [x] 148. (2.4.20) Ships 146-147 (Debug password remembered; real-server client behind Debug) and the Party Roll handoff notes.
- [~] 149. (2.5.1, preview) Party Roll polish: server photos kept on the phone (`PartyFiles`: no reload flashes, quick second open, decoded at screen size); the photo viewer is a Corkboard print (frame / instant paper, swipe down, tap off, Event Info button; `party_viewer.dart`); Save to Corkboard (stays "On Corkboard"); saved prints named EVENT_014.JPG, remember the event and who took it (DB v6 `taken_by`): yellow pin, PARTY ROLL tag, the back's stamp, the viewer's line; board filters like the Corkboard (All / Film / Taken by), title beside the back arrow, Pin all; panel in one line (8 shots, 4 from you · 3 hrs left), taps open the board, square "+n"; Event Info: See the photos with instant develop, Step out yellow like Rejoin; chip sheet: Event Info first; viewfinder chip on the top edge as the phone turns; own shots on the board as soon as developed; Darkroom 98: the line, a photo strip, Photos….
- [x] 150. (2.5.1) Any page over the camera stops it (`CameraScreen.pages`; a running camera held a Pixel at 60 Hz under Event Info); leaving an event / joining goes back to the camera with one animation (`backToCamera`: screens between are taken away quietly).
- [x] 151. (2.5.1) Party Roll, lighter on battery, data and the server: the photo list asked for every minute while an instant party is on, every 10 min the day after, then never (before then: not at all), only with the app in front; refresh buttons and pull down on the board and Event Info; Event Info every 30 s (was 8; guests for hosts only); the server answers "not modified" (ETag, no photo rows read) and keeps the shot count (darkroom-site migration 0002); pictures signed only when fetched; the viewer fetches one ahead, not both sides; the phone's copies pruned (35 days, 400 MB); minute clock for the panel, Event Info and Darkroom 98 (seconds only in the countdowns and developing trays); developing shots wake on their ready time instead of a 5 s poll.
- [x] 152. (2.5.1) Party Roll uploads: photos as JPEG, at most 3840 px long at quality 85 (a JPEG already under 1.8 MB goes as it is), board copies 480 px JPEG (were 600 px PNG); made once per shot in a background isolate, deleted once sent (`PartyUploadFiles`).
- [x] 153. (2.5.1, preview) Widgets in a Party Roll (chip on the viewfinder: in, stepped out, or not open yet): its numbers (shots, yours, open till / opens) instead of the latest print, its cameras instead of the most-used, a yellow PARTY ROLL wordmark and tag; tap: Event Info. Redrawn when it opens and ends.
- [x] 154. (2.5.1) Design review (artifact "Darkroom Design Review"): Party Roll as its own warm room; Party Info as a contact sheet (C) with one amber action, stats (people opens the guest list), Invite in a sheet, host can't leave, End for everyone in red; viewer with the roll under the print (2); Party wording glossary (party, photos, Step out / Step back in, Save to Corkboard, Party Info); Darkroom 98 "..." back; Studio titles in caps; one-time "Your photos now go to" note; reveal as picture cards. Site: developing print in the hero, App Store first on iPhone. Launch privacy wording drafted in PARTY_ROLL.md.
- [x] 155. (2.5.3; confirmed by the TestFlight crash log: stopRunning threw inside the controls' beginConfiguration) iPhone (owner, 2.4.17 from the App Store): the welcome tour crashed at "Allow all" with no crash report: its permission check opened a second camera session next to the one behind the tour, and closing it while our Camera Control patch was attaching to it crashed. Now the camera behind the tour lets go while it asks, and the patch detaches a closing session first (`DarkroomControls.detach`). The next launch's viewfinder stayed frozen after a permission prompt (the frame check said "can't tell"): on iPhone, covered by a prompt for 1 s or more, the camera reopens.
- [x] 156. (2.5.3) First run: the camera opened (and iOS asked for it) before the welcome tour's first screen: the Camera Control bridge starts at launch and listens to zoom, which started the camera session. The camera is now held shut while the tour or an invite's join screen is up (`CameraSessionController.held`), so the tour's permission page is where it asks.
- [x] 157. (2.5.3) iPhone native crashes in Debug > Crash Reports: MetricKit's crash diagnostics (delivered on a later launch) saved by AppDelegate (`NativeCrashes`, darkroom/crash "exits": why, build, OS, the crashed thread's frames as binary + offset). Crashes in the camera plugin or other native code never reached the Dart log.
- [x] 158. (2.5.3) iPhone crash moving the zoom ring / lens with the Camera Control overlay attached (TestFlight crash logs, 2.4.17): the overlay's slider was moved from the controls' queue; AVCaptureSlider asserts its action queue (main). Now set on main.
- [x] 159. (2.5.3) Widgets: the Corkboard's sample prints are never the "latest print" (a new phone showed one as "Developed 30 days ago"); nothing yet says "Nothing taken yet. Start shooting now!". iPhone wide widget: the print keeps clear of the first camera tile.
- [x] 160. (2.5.3) iPhone lock screen / Control Center "Open Darkroom" button did nothing: it used OpenURLIntent; now an AppIntent that opens the app (`OpenDarkroomIntent`, the same type in the app and its widgets).
- [x] 161. (2.5.3) iPhone lock screen widgets: round = a live ring filling until the next print is out (count in the middle); in a Party Roll, the party popper with its photo count and a ring of how much of the party has gone ("soon" before it opens). Rectangular: "PARTY ROLL · name", photos · open till, and the developer underneath; else developing / next in. Inline: "Party Roll · name". Taps: Party Info / Corkboard.
- [x] 162. (2.5.4) Play crash reports: Motorola Edge 50 / Redmi Note 17 (OpenGL: the engine making a snapshot surface) and Redmi Note 13 (Adreno: a picture rasterised while the GPU was being torn down) both crashed reading a picture back from the GPU with the app in the background. The widgets' thumbnails are now made on the CPU (an isolate, the image package); the launch picture and the frame check skip it out of the front; instant prints' framed files wait for the app to come back (`GpuGate`).
- [x] 163. (2.5.4) Crash Reports, more thorough: each run keeps its last moments (`Crumbs`: screens, camera events, background / foreground, memory pressure; 60 lines, a file per run named by its process id, the version on top), attached to the system's report of that run (Android by process id, iOS by time); Android also reports "Failed to start", "Killed: too much CPU or memory" and, while on screen, "Killed: phone out of memory"; the last 24 exits read (was 10).
- [x] 164. (2.5.4, preview) Party board, instant develop: photos taken but not out yet show as face-down prints ("Developing", or "Ready 9:41pm" for your own) and the header counts them; Party Info's contact sheet edge says "4 DEVELOPING". The empty message no longer blinks on each refresh (the spinner only before the first answer).
- [x] 165. (2.5.4, preview) Party counts move at once: your shot raises the count the moment it's taken (kept up for a minute against older answers) and the server hears right away (`said`, before it's developed or sent); everyone's shots come back as a live count on the photo list (asked every minute while a party is on, morning-after ones too). Party Info's contact sheet shows only what's real (the photos out, or a face-down frame per shot taken; nothing taken, no sheet). Server: darkroom-site migration 0003.
- [~] 166. (2.5.4) Invite links and QR codes open the app when it's installed (iPhone Universal Links: associated domain applinks:darkroomcamera.app; Android verified App Links: https filters with autoVerify on each launcher entry), else the website as now. The site's Worker serves /.well-known/apple-app-site-association and assetlinks.json once wrangler.jsonc has APPLE_TEAM_ID and ANDROID_CERT_SHA256 (waiting on the owner).
- [x] 167. (2.5.4) iPhone lock screen / Control Center button: the rabbit instead of an aperture (custom symbols Rabbit-classic / Rabbit-eyeless from tool/icon/make_symbols.py; the X eyes only with the original icon), refreshed when the icon changes.
- [x] 168. (2.5.4) iPhone (video, 2.5.3): closing the Studio's book left its turned cover standing over the Studio for half a second. The book now fades in and out (no slide), and stops drawing the moment you leave.
- [x] 169. (2.5.4) iPhone Camera Control: the light press showed no overlay (sliders added, delegate never called). The controls and their delegate now go on before the session starts running, as Apple's sample does.
- [x] 170. (2.5.4) Android Live Update (`LiveUpdate.kt`; Android 16 promotes it to the lock screen and a status bar chip, older Android shows an ongoing notification): at a Party Roll, the party, its photos and time left (a bar of the party's time, yellow; chip "12 · 3h") with Party Info and View photos; else prints developing (a countdown, a bar filling till the next is out, red; chip "3 · 4m"). Gone when nothing's on. From the widgets' shared data; redrawn each minute while up.
- [x] 171. (2.5.4) Android: the Live Update can be switched off (Settings > The darkroom > "Show progress on the lock screen", and Darkroom 98's Settings), as well as by its own notification channel ("Developing and Party Roll").
- [x] 172. (2.5.4) Photo widget (iPhone + Android home screen): one of your photos, full bleed. Settings: New photo (Every hour / Every day / Random = after 1 to 24 hours), Photos from (Everything, Film prints, Digital photos, Favourites, Party Rolls), Style (Date stamp, default: an orange film-camera date bottom right; Print; Clean), Show the date. Tap opens that print or photo. From a pool of up to 16 photos the app shares (a few of each kind, picked afresh daily; sample prints never). Nothing yet: "Nothing taken yet. Start shooting now!"
- [x] 173. (2.5.4) Party Roll reports acted on: hidden for everyone after a host's or two guests' reports; a guest's report during the party asks the hosts (Remove them / Delete photo / Keep it); a host's own report offers to remove the person; Block a person (with Report); reported photos kept for review on a private page (/api/admin/<key>) past the cleanup. Privacy policy: Party Roll section (site + docs/PRIVACY.md).
- [x] 174. (2.5.4) Party Roll out of Debug: on for everyone with the real server, "(preview)" on Start a Party Roll. Test lab, Debug switches and the on-phone test server removed from the app (the test server kept for tests in test/support).
- [x] 175. (2.5.5) Party Roll label on saved prints moved to the bottom left (the fold covered it); the print viewer's buttons centred again (an empty Debug slot pushed them left); no blank contact sheet while a party's photos are face down.
- [x] 176. (2.5.5) Party Roll traffic (owner's stress test: ~500 requests in 10 min alone): photo + small copy in one upload; shots "said" gathered for 4 s into one request; Party Info's event + guest list in one request, not polled once it's over and out; own photos shown from the phone, never downloaded back. Server: one database trip for the event, membership and counts (was 4-5), batched writes per upload, guest counts in one grouped pass (index 0005), Smart Placement (the Worker runs next to D1).
- [x] 177. (2.5.5) Shutter only as fast as the camera really shoots: while a shot is still being taken (or a film camera's lever winding on, 650 ms) a press doesn't fire; it gives a soft tick and a little shake of the button instead, no shutter sound or stroke.
- [x] 178. (2.5.5) Widgets: in a Party Roll (picked, not stepped out) its own shots developing replace one's own; party block: PARTY PHOTOS, one big number, "14 yours", more room between lines. Main widget settings (iPhone Edit Widget; Android when added / long-press): Party Roll when you're at one, Cameras (Most used / Used last / None), When nothing's developing (Latest print / Board count). Camera tiles drawn square and shrinking both ways, three staggered, one or two filling the space. Android: widget layouts made by tool/android/widget_layouts.py (layout-v26 had lost the party tag), photo widget settings redone in the app's look with a live preview of the photo it shows.
- [x] 179. (2.5.5) Photo widget tap opened the first print on the Corkboard (the board's prints reload as new copies): opened by id now. Welcome tour: Skip goes to Getting around (no skip from there on). "Loading film…" note gone the moment that side has loaded.
- [x] 180. (2.5.5) Passing messages: label tape on the film side (camera, Corkboard), the camera's amber display on the digital side (camera, Darkroom 98).
- [x] 181. (2.5.5) A new Party Roll is on screen at once ("Working out the details…") while the server makes it; the phone's key and a connection are readied while the form is filled in.
- [x] 182. (2.5.5) Party Roll photo list as changes only (?since: new, newly developed, deleted, hidden); standby while nobody else is in a party (nothing downloaded, own shots held back till someone joins or it ends, a light check every few minutes); empty parties deleted from the server once over; parties planned up to 60 days ahead.
- [x] 183. (2.5.5) Moderator device: Debug > Party Roll Moderator enrolls the phone with the review page's key (checked once, never kept); Reports screen (Keep / Remove / Remove + out, test reports), also from Party Roll home and from the alert. Alerts by push through a private ntfy topic (the ntfy app), and a reminder every 6 h while a report waits over 6 h. The review page stays as a backup.
- [x] 184. (2.5.5) Party Roll rules (look A, rules list): agreed to once per phone before the first party started or joined; "Let's party" only once the box is ticked; Terms and privacy links to the policy's Party Roll section (rules added there too).
- [x] 185. (2.5.5) Sample prints: a grey SAMPLE tag (like the Party Roll one).
- [x] 186. (2.5.5) Photo widget: Android draws the whole widget as one picture, square or up to a little wider whatever its shape (max 4x4); a collage (three across, four in a grid) when it's big, with a setting on both phones; a crossfade when the photo changes (Android: a flipper; iPhone: transitions); empty states per source ("No favourites yet…"); Android widget picker preview image.
- [x] 187. (2.5.5) Main widget: up to two earlier prints stacked behind the latest (only as many as there are; samples never); captions "Developed 1h ago" and words that wrap instead of being cut; Android max 420x230 dp; the count rolls up when it changes (both phones). Android widget Kotlin now checked with a compile against the Android 16 library before pushing.
- [x] 188. (2.5.6) Widget camera shortcuts as a chevron band (slices of the same area split by lines leaning apart; one line for two cameras; the whole band for one), rounded, each camera centred in its slice's wide half and sized to it, long names wrapping/shrinking. Big square widget (iPhone large; Android once about 4x4): photo/count top left, up to four stats top right, the band across the bottom. Stats only when they mean something: at a party its guests/time left/photos out/opens; developing: when it's all ready (2+); free version only: today's roll (left / ready to load / out) and digital battery once used; board, this week, days in a row (2+), photos taken (20+); never zeros or duplicates.
- [x] 189. (2.5.6) Moderation in Darkroom 98 (Tools > Moderation…, on a moderator device): the website's review page look, with Reports (each report as on the site: state, time left of the day, who sees it, same person; Keep / Remove / Remove + take out, test report, alerts; tap a photo for full size) and Parties (the server: parties on now / coming / standby / face down / revealed, started today/this week; phones at a party now and in any; guests per party, biggest; photos stored, per party, average size, most in one, sent this hour/today; blocks, moderator phones; storage against the free plans with a verdict; cleanup). Counts and sizes only. The website's review page has the same two tabs.
- [x] 190. (2.5.6) Moderation made lean: each tab fetches only when opened or refreshed (nothing checks on its own; the push says when to look), thumbnails only until a photo is tapped; the Parties numbers counted by the server once an hour and kept (Recount for now). Server tools from the phone and the review page: Recount, Run cleanup now, Send a test alert, Remove test data, look up a party by code (counts only) and delete it.
- [x] 191. (2.5.6) Fat-pixel digital cameras (toy camera 6x, webcam 3x, flip phone, camcorder, MiniDV 2x) send Party Roll photos at their true size, not blown up (toy camera ~120 KB -> ~7 KB, no separate small copy); the app and the web gallery draw them up crisp, and saving one (Corkboard, web download/zip) blows it back up to the usual size.
- [x] 192. (2.5.6) Photo widget, photos with their own date stamp: the camera now notes in the file whether it burned the date in (EXIF comment); such photos are cropped from their bottom right corner (where every stamp sits) so it stays in view, and the widget adds no second stamp. Older photos go by the camera's date stamp setting now.
- [x] 193. (2.5.6) Party Roll: Start a Party Roll's Party name label no longer touches the title bar (Android); Party Info's Step out box is outlined in yellow while you're stepped in; alone at a party, "waiting to send" says they'll go up when someone else joins (not "once there's signal"); Info from a photo goes back to the Party Info underneath instead of stacking more screens for Back to walk through. Website invite: "The host has selected these film types / cameras / films and cameras for the event:" with each name, and "Download the Darkroom app to add photos to the Party Roll. No account, no sign-in needed."
- [x] 194. (2.5.6) Photo widget (and the prints stacked behind on the main widget): Photo Room makes (collages, cards, strips) left out; they don't fit a photo's frame. (Studio works were never in it.)
- [x] 195. (2.5.6) Party Roll home: "What are Party Rolls?" button top right opens a short explainer (what it is, how it works in five steps, Report/Block).
- [x] 196. (2.5.6) Party Roll sheet: shots still waiting for an earlier party are counted apart ("3 photos still waiting to upload to other parties"), not added onto this one's.
- [x] 197. (2.5.6) Start a Party Roll: a camera's name no longer rewraps when picked (the unpicked tile has a pixel more padding to match the wider yellow border).
- [x] 198. (2.5.6) One of your own parties open at a time: a new one that would be open at the same time as another you made is refused, kindly, in the app (with that party's name and when it closes) and on the server (409); plan as many as you like at other times. Party list in sections: Happening now, Coming up (calendar icon, soonest first), Ended (revealed first, then latest first).
- [x] 199. (2.5.7) Android widget camera shortcuts (owner's screenshots, every size): pictures were drawn see-through (the slice outline's faint colour left on the paint), now full strength; every camera centred the same way (picture and name as one block in the middle of its slice, same height in each) instead of high/low by the slice's wide half; pictures sized by the band's height, kept inside the slanted sides (were tiny in narrow slices); names break only between words ("Portra it 400" gone), shrinking first. Big widget stats: a long value shrinks to fit ("6 d…" gone), and the four boxes are the same height (a row matches its tallest; when any label needs two lines, all get two).
- [x] 200. (2.5.7) Moderation opens at once: both tabs' last answers kept on the phone and shown straight away; opening a tab sends the copy's tag and the server answers an empty 304 when nothing changed (the reports' tag: a cheap count of the review table plus the hour; the Parties tag: the hourly count's time), skipping the full list. Refresh / pull down fetches it whole. A moderator phone brings the reports' copy up to date quietly 20 s after launch. Countdowns worked out from when each report came in (right for a kept copy). Server: darkroom-site etags on /api/mod/reports and /api/mod/stats.
- [x] 201. (2.5.7) iPhone main widget (owner's screenshot, wide and big): the prints were as big as the photos themselves (a photo filling a frame of no set size), spilling over the stats and cameras and pushing the DARKROOM mark up against the top. Print cards are now 4:5, sized by the space they're given, with the caption below them; the stat boxes keep two lines for every label so they're all one height.
- [x] 202. (2.5.7) iPhone Camera Control light press seemed dead on iOS 27.2: it was switched off in the phone's own Settings (owner found it). The preview layer tried for it was taken out again.
- [x] 203. (2.5.7) A new party's Party Info: the guest list said "Loading…" until a manual refresh (the first refresh came while the server was still making the party, and was skipped). Now asked once, the moment the server has it.
- [x] 204. (2.5.7) Opening an invite link (cold start, owner's Pixel: 10+ s on the join screen): the party is asked about the moment the link arrives, while the app is still starting (phone key, connection and server warmed up in the same go), and the join screen picks up that same answer (kept a minute) instead of starting its own request after the camera screen is up.
- [x] 205. App links on the owner's Pixel showed "0 verified links" (box unticked). Google's check confirms the site links the Play app signing key (BF:4B…), so that phone's check most likely ran before the site served the file and wasn't retried; the next update re-checks. The upload key's fingerprint (AE:2B…, from the owner's upload_cert.der) added to the site too, for builds installed outside Play.
- [x] 206. (2.5.7) iPhone Camera Control swipe: zoom only. On a camera that can't zoom (a fisheye), the overlay offered the lens (or exposure) instead and the swipe changed that; now the overlay has just the Zoom slider, and nothing on cameras that can't zoom.
- [x] 207. (2.5.7) Android: Party Info opened from the Live Update ran near 30 fps. Closing a page (the Corkboard) to show it turned the camera back on underneath once that page had gone; now the camera stays off while another page is on top, and comes back when it goes.
- [x] 208. (2.5.7) Standby also covers parties people joined but nobody has shot in yet: phones only look at the party every few minutes (no photo list), and the server counts them as standby. Such a party, once over, is removed two hours after it ends (one nobody else joined: at once, as before). Server: darkroom-site cleanup and stats.
- [x] 209. (2.5.8) Android main widget: the prints stacked behind were cut off at the sides (the picture was sized to the front print alone; a wider print behind it ran past its edges). The picture now fits all of them as they lie, and the spread is a little narrower.
- [x] 210. (2.5.8) Photo widget: another photo now, from its settings (not a button on the widget). Android: "Show another photo" in the widget's settings, the widget and the preview change at once. iPhone (Edit Widget holds only settings): a "Show another photo" switch; flipping it either way picks a new one.
- [x] 211. (2.5.8) Android widget camera band: the first slice looked lighter than the others; the outline's faint colour left on the paint made slices 2 and 3 nearly see-through. All three now the same, as on the iPhone.
- [x] 212. (2.5.8) Big widget, tall: a gap above the stats. The stat boxes now share the column's height (both phones), numbers centred in them.
- [~] 213. (2.5.8) iPhone lock screen button (Control) showed no rabbit: the custom symbol files lacked the template's version tag that Xcode reads (tool/icon/make_symbols.py now writes it, with the artboard). To check on the phone.
- [x] 214. (2.5.8) iPhone lock screen widgets: the round one sometimes flicked to "nothing developing" for a few seconds and the text one caught up ~30 s late. Lock screen widgets now read the shared data without decoding any pictures (they show none, and get little memory). The wide one's "Nothing developing" shrinks a bit more instead of cutting off.
- [~] 215. (2.5.9) iPhone lock screen button still blank with the symbol's version tag (2.5.8). Next try: the rabbit symbol given as the Label's icon view (Label { } icon: { Image(..) }) instead of Label(_:image:). If still blank: a system symbol instead.
- [x] 216. (2.5.9) iPhone: tapping a party's photos on the Corkboard opened a blank screen with no way back when that party wasn't the one selected (the board shows the selected party). The strip now selects its party first, and the board never shows blank without a back button. Party photos also stay in memory 10 minutes after the last screen showing them closes, instead of being fetched again from nothing (the Corkboard strip vanished and See photos spun for 5-10 s).
- [x] 217. (2.5.9) Corkboard Party Roll strip: tapping one of the photos that are out opens it in the photo viewer (the "+n" one and the developing ones still open the board).
- [x] 218. (2.5.9) Corkboard darkroom close-up: a print that finishes developing while you watch goes straight into the print viewer, as if tapped (Save, Share and the rest). A tray print first fades into the plain print in the same place (0.6 s); an instant print already is one. Then the viewer lifts it from exactly where the close-up held it (its fly-in from the board, started from the close-up's spot), and going back puts it on its spot on the board. Reels unchanged.
- [x] 219. (2.5.9) Widget links to a print or a photo go straight there: the Corkboard (film) or Darkroom 98 (digital) is there at once, with no slide, whoosh or login chime, and the print viewer / photo window opens right away (faded in, not lifted off the board after it landed). The camera underneath stays off meanwhile, as for any page over it.
- [~] 220. (2.5.10) iPhone lock screen button still blank (2.5.9: the symbol as the Label's icon view). Third try: the rabbit symbols also in the app's own asset catalog (the system draws a control's symbol and may look in the app's bundle). If still blank: a system symbol (camera aperture) instead.
- [x] 221. (2.5.10) Main widget, wide and big (both phones): only the photo (or the developing count / Party Roll shown in its place) opens its print, the Corkboard or the party; tapping the stats or anywhere else just opens the app. The small widget is still one tap for all of it (iPhone allows no more there).
- [~] 222. (2.5.10) Invite (QR / link) still ~10 s to the party's details (owner, just after making the party). The server answers in well under a second (lookup, health and the public page: 0.2-0.6 s from here), so the wait is on the phone. Each step is now timed into Debug > Performance Report and the Crash Reports' last moments: "invite: link", "asking", "key ready", "answered", "join screen", "shown". Next: read them from the owner's phone.
- Note (2.5.10): CI's actool check shows both rabbits compile as proper symbols (Vector Glyph, plus the scaled images), so the files are fine. Likely the lock screen kept the blank look from when the button was first added: remove the button and add it again.
- [~] 223. (2.5.10) Lock screen button still blank after re-adding it (symbols compile fine). Now a plain control (no value provider reading the icon picked from the app), always the face-less rabbit, under a new kind (com.dingo.darkroom.open.v2: the old button has to be removed and this one added). If still blank: a system symbol.
- [x] 224. (2.5.11) Android main widget, narrow: the header's name now takes what's left and shrinks to fit (no party tag there), so the rabbit is never cut off. Tall and narrow (about 2x4 and up): the cameras underneath as three stacked chevron rows (the band turned on its side: slanted dividers, rounded slices, picture left and name beside it), each a tap to its camera; the rest as before above them.
- [x] 225. (2.5.11) Party Roll timing in Debug > Performance Report's events: the party screens opening (Party Info, board, photo viewer), each photo list fetch (ms, photos), each photo (download/read ms, decoded ms; small copies marked) and the invite steps, so a slow board or viewer shows where its wait goes.
- [~] 226. (2.5.11) Lock screen button, from research (Crunchy Bagel's working Control Center symbols; Apple forum thread 762618: a custom symbol's render mode fixed a blank ControlWidgetButton): the rabbit symbolsets now carry "symbol-rendering-intent": "template"; CI's actool check shows them compiled with a glyph rendering mode (1). Remove and re-add the button (and restart the phone if it's still blank).
- [x] 227. (2.5.12) Party Roll's 10-15 s waits found (owner's Performance Reports: "party list: 15845 ms, 3 photos", "invite: answered 15448 ms", on a fresh launch too): every read hung the full 15 s on darkroomcamera.app, then the workers.dev address answered at once. Reads (no body: they change nothing) now go to the address that last worked and, after 1.5 s without an answer, to the other too; the first answer wins and leads from then on (a failure fires the other at once). The check before a send (join, upload) races the same way instead of trying each address for 8 s.
- [x] 228. (2.5.12) Party Roll network, top to bottom (owner: be as lean and quick as possible at hundreds of parties of dozens). Server: photo files by ticket (`/api/f`, an HMAC per party per 12 h: no signature or database per picture, served from Cloudflare's cache; the public gallery too); a 1440 px view copy rides with each upload (the viewer shows it; 4K only to save); the party's state rides on every photo list (`x-dr-event`), as does the ticket (304s too); Party Info answers an empty 304 when nothing changed (no guest list made); the invite lookup is one query. App: the fastest address remembered across launches; picture downloads raced like reads (they waited on a held-up address up to 60 s); photo lists kept on the phone (instant board after a relaunch, then 304s / changes); the viewer preloads both neighbours (small now); the Corkboard's party panel preloads every thumb and the four shown photos' view copies; a phone at a party warms its connection as the app starts. Notes: docs/PARTY_ROLL.md, "Network". darkroom-site: 71 server checks.
- [x] 229. (2.5.12) Debug > Party Roll > Network Report: every Party Roll request as the phone saw it (which address, the race, ms to first byte and whole, data in and out, status, the server's own time and Cloudflare data center from its headers, HTTP/2 or 3, a reused connection on iPhone), errors in plain words then the network stack's own, per-request and per-address numbers, pictures from the phone vs fetched (and how long each took to show), preloads, tickets refused, the "Waiting on server" messages shown and how each wait ended, invite steps, the phone's connection right now (Wi-Fi or mobile, internet checked, sign-in page, VPN, Private DNS, Data Saver, Low Data Mode, proxy), and what's kept on the phone. The last three launches are kept. Party Roll's lines are out of the Performance Report (its screens still label frames there).
- [x] 230. (2.5.12) A Party Roll screen still loading after 2 s says what it's waiting on, specifically: "Waiting on server connection… Asked darkroomcamera.app 3 s ago for the party's photos, no answer yet.", "…hasn't answered in 2 s, so the backup server is being tried too.", "darkroomcamera.app couldn't be reached (address lookup failed). Trying the backup server…", "Connected to the backup server. Downloading the party's photos (84 KB so far)…", "This phone has no internet connection right now." / "This network is connected but has no internet (it may need a sign-in page).", then "slower than usual" (8 s), a Wi-Fi hint (12 s), "you can leave this screen" (20 s). On the invite, joining, the board, Party Info's guests, a new party, moderation, and a photo slow to come in the viewer.
- [x] 231. (2.5.12) More kept on the phone: Party Info's answer (guest list and its tag), so the guests show at once after a relaunch and the first ask is a 304; a party's kept lists are deleted once it's off the phone (they never were). Timed refreshes spread a few random seconds (no burst at a 9am reveal across hundreds of parties). Cronet asks for Brotli. The app sends back the server's database bookmark (below).
- [x] 232. (2.5.12) Party photo viewer: the buttons' box a little taller and every button the same height, so the circles line up (Save to Corkboard's two-line label had pushed its circle up).
- [x] 233. (2.5.12) Server (darkroom-site): Smart Placement off (it ran every request beside the database, so the photo cache was far from most phones); reads through D1 sessions (the nearest copy of the database once read replication is on: owner, D1 > party > Settings > Enable Read Replication) with a bookmark the app sends back; rate limits (invite codes per network, requests per phone); Workers Logs for errors only; Server-Timing (server's own ms, the phone's round trip) and photo cache hit/miss on every answer. 74 server checks. Owner: also Speed > Settings > Protocol Optimization: HTTP/3 and 0-RTT on; Workers Paid before launch (Free: 100k requests a day, every photo file counts).

- [x] 234. (2.5.12) Party Roll website gallery, the same rules: it already used photo tickets, screen-sized copies, lazy thumbnails and a short edge cache; now it says what it's waiting on after 2 s (offline, or "asked N s ago", slower than usual at 8 s, a Wi-Fi hint at 12 s) and gives up at 25 s saying why; the lightbox fetches the photos either side ahead; at the reveal open pages ask for the party again, spread over a few seconds, instead of all reloading in the same second; the edge copy of a party is keyed by whether its photos are out (it could show an empty gallery for 30 s after the reveal). Live 3 Dec 2026 with the server changes (233); checked: Server-Timing, D1 bookmarks, no placement, tickets.
- [~] 235. (2.5.12) iPhone lock screen / Control Center button blank, found: reproduced on an iPhone simulator in CI (a small app with the same button, a UI test opening Control Center's gallery, screenshots). Our hand-written rabbit symbol had one master (Regular-M); it drew in the app but a control asks for other weights and got nothing. The same rabbit with the three masters SF Symbols exports (Ultralight / Regular / Black, Small) draws in the gallery. `tool/icon/make_symbols.py` now writes that; CI's symbol check fails if the compiled symbols lack those weights. New kind (open.v3): remove the old button and add it again. To confirm on the phone.
- [x] 236. (2.5.13) A Party Roll deleted on the server (owner's W8R7WQTB22, deleted from moderation) stayed on the phone for good: nothing acted on the server's "That Party Roll is gone." and a host has no Leave while the party is on (End failed with the same answer). Any request that hears it now takes the party off the phone (`PartyGone`, heard in `HttpPartyApi._call`, `PartyNotifier` forgets it); an open Party Info goes back with a note.
- [x] 237. (2.5.13) Party Info's "End the party" said only "Couldn't end it. Try again." whatever the reason (owner, W8R7WQTB22): now the server's own reason (or "no answer in 15 s"); "ended already" catches the phone up.
- [x] 238. (2.5.13) Moderator devices have no one-party-at-a-time limit (app `_clash` and server `createEvent`; the 5-running cap stays).
- [x] 239. (2.5.13) Since 2.5.12 (the read race, 15ba1a8), a POST with no body went through the race and out as a GET, signed as a POST: the server refused it (401). Broken: End the party, Remove photo, Report photo, moderator Leave (owner's Network Report: "GET end ... HTTP 401"). Only GETs race now; `test/party_http_methods_test.dart`.
- [x] 240. (2.5.13) Android Live Update at a party, checked: the bar is the party's time gone (start to end, empty before it opens, full at the end) and was right, but the chip's time left only moved when the inexact minute alarm came (late while the phone sleeps) and rounded down to whole hours ("1h" for 1 h 59 m). Now a countdown to the end that ticks by itself, and the chip in hours and minutes under 10 h, minutes rounded up (`LiveUpdate.left`, `partyGone`).
- [x] 241. (2.5.13) Party Info: the lit status dot blinks slowly like a recording light (1.8 s, down to 15%, never out; still with reduced motion).
- [x] 242. (2.5.14) Corkboard stutters on the Pixel, smooth on iPhone (owner's 2.5.13 Performance Report: board scroll GPU-bound, GPU p99 21 ms, max 43 ms at 120 Hz, UI ~1.6 ms). Every print's dog-ear drew three live blurs every frame (Impeller redoes each offscreen): now drawn once into a small cached picture (`_BakedEar`, LRU 300). Prints lying flat skip the 3D flip transform; the reel's shadow is baked (`BakedBoxShadow`).
- [x] 243. (2.5.14) Run Speed Test, much longer (~10 min): the corkboard scrolled with each drawing cost taken off in turn (old live-blur dog-ears, no dog-ears, corner clip, paper wear, yellowing (a multiply blend per print), thumbprints, sheet clip, shadows, tilt, sheen, pins, photos, cork texture, wood frame, top strips; all-off combos) and Darkroom 98 browsed in each view, then with each screen cost off (bulge, pixel blocks, colour filter, scan lines, glass, screen clip, bezel, icons as pictures, no icons, no thumbnails; combos). A gpu p99 column. Every result is kept on the phone (last 12, Earlier Results), not lost when the window closes.
- [x] 244. (2.5.14) Darkroom 98: switching the file view (View > Details etc.) could break the scrollbar for a frame (two lists on one scroll for a moment).
- [x] 245. (2.5.15) From the owner's 2.5.14 Speed Test (Pixel): the paper's shading cost ~1.7 ms of 6.3 ms a frame on the board; the bow, light and worn corners are now drawn once into a small cached picture per print (`paintToneBaked`, LRU 240); the yellowing stays a live multiply (a picture of it would haze dark photos). Checked against the old drawing: same pixels (max 10/255). Speed Test switch "old paper" draws it live, as before.
- [x] 246. (2.5.15) Darkroom 98 pixel icons cost ~1.1 ms (small icons view worst, 67 fps): each icon drew up to 256 little squares every frame; now a 16x16 picture made once per icon, scaled with no smoothing. Speed Test switch "old icons" draws squares as before.
- [x] 247. (2.5.15) The Corkboard and Darkroom 98 slides dropped 11-44% of their frames (2.5.14 Speed Test, GPU p99 20-29 ms): the camera screen under the sliding panel was still drawn live every frame (desk, 3D body, face, ~5 ms on the Pixel). Now it's one still picture of itself while a panel slides over it and while it's up, as under Settings (`_coverScreen`); live again as the camera reopens.
- [x] 248. (2.5.16) Speed Test without a new build each round (the owner: too many build-and-test rounds). **Run Plan** (Debug > Run Speed Test) lists the test plans in `assets/speed_plans/*.json` as they are on the `speed-plan` branch (GitHub contents API; the app's own copies if offline), each a few minutes aimed at one thing (camera swipe, camera at rest, corkboard, Darkroom 98, picker and settings, quality steps, quick check). Changing or adding a plan is a push to that branch, not a release. Plans can: run named phases or ones with numbers (swipe/scroll distance, speed, count; rest; wait; tap or drag anywhere; open a screen; back; home), set any switch, the 3D scale, the quality manager's steps, Android's strong 120 Hz request, Fancy graphics off, repeat steps, and **hide any probe** by name. **Probes** (`Probe`, 27 of them: camera, swipe, face, viewfinder, 3D model, shadow, strap, corkboard parts, Darkroom 98 parts, picker, settings) time their own painting each frame (PROBES table) and can be hidden. Every run also gets a **TIMING** table: wait from vsync to the UI thread, span to the GPU thread done, late frames, the 3D render's UI-thread cost and time until the GPU had done it, and each skipped refresh put down to the UI thread, the GPU, or neither. New camera switches (built-in run too): no 3D, pace 3D, no copy, 3D half rate, no face, no desk shadow, 3D 50%.
- [x] 249. (2.5.17) Darkroom 98 message boxes: buttons that don't fit across wrap onto a second row (the Speed Test box's four ran off the side).
- [x] 250. (2.5.17) 2.5.16 broke the camera screen on phones (grey over it, no button working): the probe round the camera-switch tag on the screen's edge sat between the Stack and the tag's Positioned, which release builds turn into a grey error box over the screen. The probe now sits inside the Positioned. Also a safety net: the screen's still picture of itself (under Settings and the slides) is dropped if it's ever left up with nothing over the camera for 1.5 s, and the camera log says when it goes up and comes down.
- [x] 251. (2.5.18) The hanging strap cost 1.5-5.7 ms of the UI thread every frame of a camera swipe (2.5.17 Camera swipe pacing plan: the biggest piece after the 3D body, and swipes after a rest dropped frames on the UI thread). Its stitches, edges and buckle were placed by measuring a Path each frame, about a thousand calls into the engine; now the curve is sampled once in Dart and everything along it is looked up there, each stitch row and the cord's weave one draw. Looks the same. The 3D body's paint is now broken down in PROBES: `3d.render` (the library's whole encode), `3d.<pass>` (each render pass), `3d.copy` (the frame-ring copy), `3d.sync` (moving parts read off the face); the parts' poses are no longer turned into text every frame. Plan PROBES rows show 12 entries.
- [x] 252. (2.5.19) Camera swipe, from the 2.5.18 Camera swipe pacing run (the strap now 0.8-2.3 ms, down from 1.5-5.7; the 3D body 1.8-5.8 ms a frame, of it the library's encode 1.4-4.7 and our copy of each render 0.3-1.0): each 3D render was copied into a ring of our own textures so a frame never showed the body drawn for a later one. Now the library keeps four output textures instead of two (`Surface.swapchainDepth`, a patch in our copy) and each render's own texture is drawn: no copy, no extra GPU work, three fewer screen-sized textures per camera. The empty command buffer that timed the GPU is only sent while a speed test runs. The strap's shadow reuses the strap's own path (moved), and its curve is sampled without allocating per point. Looks the same. PROBES: `3d.copy` is now `3d.draw`; Speed Test "no copy" lets the library draw its own picture.
- [x] 253. (2.5.19) The screen no longer times out during a Speed Test run (the owner asked): the run keeps it on (Android FLAG_KEEP_SCREEN_ON, iPhone idle timer off, `keepAwake` on darkroom/display and darkroom/device) and lets it go when the run ends or is stopped.
- [x] 254. (2.5.19) Speed Test drop figure counted refreshes where nothing asked for a frame (2.5.18 Camera swap moments plan: with nothing drawn, a toss that springs back dropped 7-23% as much as a swap, almost all "?"). The test's finger holds still before the swipe takes (the drag's slop) and before a slow swipe lifts; no animation runs, nothing on screen changes, no frame is drawn, and each of those refreshes was a "drop". Now a gap after a frame with only a finger down (no animation had asked for the next frame) and on time on both threads isn't counted (fps, drop, and the TIMING drops column). Frames remember whether an animation had asked for the frame after.
- [x] 255. (2.5.20) Speed Test plans can have a **by hand** step (`{"by hand": {"seconds": 12, "say": "..."}}`): a 3 s countdown, then the banner says in big yellow letters what to do and for how long, and those seconds are measured like any other step. Why: the test's finger is Dart events, which get none of Android's touch boost (processor clocks up, screen held at its top rate on a real touch); the 2.5.19 Camera swipe pacing run's leftovers (swipes after a rest late on the UI thread, some at 60 Hz) may be the test's alone. New plan "Camera swipe by hand" compares the two. PROBES also lists `3d draws (count)`: the 3D bodies' draw calls a frame (a count in the ms column). New switch "strap half rate" (the strap redrawn every other frame); the by-hand plan tries it and "3D half rate" on real swipes, so this one build also says whether either is worth making the default. CLAUDE.md: as few builds as possible (the owner).
- [~] 256. Zero dropped frames in every animation on the Pixel 9 Pro (the owner): camera swipe, flip, shutter, dials, picker, settings, Corkboard and Darkroom 98 slides, prints opening. First a measurement: new plan "Every animation" (each once, the test's finger and by hand), no build. Not yet measured anywhere: the flip, the shutter, the dials, a camera change in the picker, a print or photo opening.
- [x] 257. (2.5.21) From the owner's 2.5.20 runs (Camera swipe by hand, Every animation): the Corkboard, Darkroom 98, Settings and the picker hitched on their first frame (one frame 25-38 ms on the GPU): the still of the camera screen (and of the viewfinder) they open over was taken on that same frame. Now both are taken just before, and the move starts once the GPU has drawn them (`_stillsFirst`; falls back to the old way after 250 ms). Speed Test rows get a **d60** column: drops counted against 60 Hz, so a step held at 60 Hz by the camera (flip, shutter, dials: "50%") shows whether it was smooth at that rate. Findings: with the camera running the Pixel is at 60 Hz and those are near 60 fps (flip 60, shutter and dials 55); swipe at 120 Hz is 2x over budget on both threads (3D); strap / 3D half rate didn't help real swipes; board scroll GPU-bound (p99 22 ms).
- [x] 258. (2.5.21) Corkboard first scroll plan (owner, 2.5.20): the board is clean once open (scroll 0-4%, nothing drawn at rest: the earlier a99% was photos loading in). Slide out dropped 7-11%: the camera screen's first live frame as the still went (3D encoded afresh, 13-17 ms UI, 17-21 ms GPU). Now the live screen is drawn under the still first, while nothing moves, and the still goes a frame later (`_uncoverSoftly`; also after Settings).
- [x] 259. (2.5.22) Android developing notification (the owner's screenshot: 0:53 left, bar a quarter full): the bar only moved on a once-a-minute alarm, which Android may deliver up to ~45 s late (an inexact alarm's leeway is ~3/4 of the wait), so it lagged the countdown. Now its own light tick (`DarkroomWidget.tickLive`, the notification only, no widgets redrawn) every 1/50th of the countdown, 5 s to 60 s apart; not a wake-up alarm, so nothing runs with the screen off. And the countdown no longer runs into overtime when the app hasn't finished the print in the background: the notification times out the moment it reaches zero (`setTimeoutAfter`; the party's at its end), and with more prints to come the tick at that moment posts it again for the next one.
- [x] 260. (2.5.22) Late prints (the owner: "late developments", countdowns running into overtime). Cause: shots develop in the app; Android freezes an app a few seconds after it leaves the screen, so a shot still developing then stopped until its ready time, when WorkManager's worker began it from scratch (and often the thawed app went on with it too). Now, leaving the app with shots developing starts a WorkManager task (`keepDeveloping`, expedited on Android 12+) whose running keeps the process awake until the app has finished them; the app says it's busy with a small heartbeat file (`DevelopHeartbeat`, rewritten every 2 s, gone when its queue is empty). If the app is killed, the task develops the film stills itself; the ready-time worker no longer develops a shot the app is still on. Also: the 1/50th bar ticks in 259 kept within Android's alarm ration (no limit while the app is "active", about an hour after use; then 6 min, 30 min, an hour apart; `tickAllowance`).
- [x] 261. (2.5.22) "Alarms & reminders" (Android 12+ exact alarms; off by default on 14+), optional, on the onboarding's permissions page (asked last, only with notifications on, as it opens a settings page) and in Settings > The darkroom ("Exact developing times"; Darkroom 98 too). With it: the bar's ticks are exact, and the next "finished developing" card is scheduled ahead as an exact alarm (`scheduleNextDeveloped`, id 4101), so it lands on the minute even while the phone dozes (WorkManager waits for doze to lift); the worker then re-posts it as the usual card. Not while the app is in front (it shows its own banner). iPhone has no such permission: its cards are already scheduled ahead. Found on the way: flutter_local_notifications' receivers were missing from the manifest, so no scheduled notification ever showed on Android (Party Roll reminders); now declared.
- [x] 262. (2.5.22) Grain (the owner: never that grainy; Night 800T caps it at ~28 overall, the rest below, the finest kept; look closer to real film). Formation grain now has two crystal sizes (`GrainFormation.clumps`: a share of big, fast crystals with bigger clouds and [clumpSize]² the dye, so shadows get soft clumps and light tones fine grain; `clumpTint` gives each stock's clumps a faint two-tone colour) and a strength per tone (`tone`: darks / mid-grey / light tones). Perceived grain dark/mid/sky (9x9 + 21x21 high-pass at 1600 px, `_grain_survey`): Chrome 50 6/7/7, Epic 70 9/7/8 (stills; clips unchanged), Vivid 100 10/8/9, Instant 600 18/12/13, Golden 200 20/13/15, Portrait 400 24/15/18, Single-Use 27 25/17/19, Classic 400 16/22/32, Night 800T 32/23/25. Viewfinder grain scaled to match. `grain_calibration_test` ranges moved with it.
- [x] 263. (2.5.22) Film speed review: Night 800T assumes a fast lens (f/2 at 1/30 s, `darkLimit` 6.9), so night streets expose fully and only near-darkness comes out thin; the lab note for the fastest film suggests the flash or a brighter spot (nothing faster to suggest). The others still make sense (full exposure down to: Chrome 50 EV 8.9, Vivid 100 7.9, Golden 200 6.9, 400s 5.9, Instant 7.0, Single-Use 10.6 with at most 1.5 stops under).
- [x] 264. (2.5.22) Film names and descriptions for lay people (the owner: several matched a competitor's; people didn't know which roll to pick): Vivid 100 → Sunny 100, Portrait 400 → Soft 400 (owner's pick over Peach), Classic 400 → Noir 400, Golden 200 → Summer 200, Night 800T → Neon 800T, Chrome 50 → Postcard 50, Single-Use 27 → Snapshot 27, Instant 600 → Instant Square; each subtitle says what it's for in plain words. Colour touches the owner chose: Postcard 50 deeper greens and blues, Neon 800T teal shadows and warmer lights, Summer 200 warmer and golder. Canisters, film backs and boxes re-rendered with the new words; website names too (its session branch).
- [x] 265. (2.5.22) Colour filter lens on every camera (the owner): five coloured glasses (Honey, Sunset, Rose, Lilac, Lagoon), bright and a little unreal. Film: a filter wheel down the left of the viewfinder, stepped and smooth like the zoom ring, the name in front big and legible. Digital: the OSD's colour menu, a pixel-font reel that jumps a filter at a time. Same grade in the viewfinder, photos and video (see NOTES).
- [x] 266. (2.5.22) Colour filters remade (the owner: no flat colour over everything; a subtler shift that varies through the frame, more advanced than a filter, imitating real coloured lenses). Researched real filters (absorption, graduated, coated/interference, Beer-Lambert edge density, scatter); five prototype sheets on the owner's beach photo, then his pick: real glass (each colour shifts its own way, from transmission curves through the film's three layers) working mostly on the light tones, a tinted glow, made starker, with the colour turning from the middle to the corners. It now sits in front of the film in the viewfinder, photos and video (see NOTES).
- [x] 267. (2.6.0) Release prep for 2.6 (the owner): version 2.6.0, Party Roll out of preview (the creator's title, the App Store review notes), What's new for everything since 2.5, full test sweep (two tests still used the old film names).
- [x] 268. (2.6.0) Store listing (the owner): "polaroid photos" → "instant photos", a Party Roll line in the features, and "nothing is collected unless you use Party Roll" (it said data is never collected); every language, uploaded to Play and the App Store. promote-production needs the build number when it sends notes (CLAUDE.md fixed).
- [x] 269. (2.6.1) Widgets (the owner): the party widget clipped at the bottom and "PARTY ROLL" over "PARTY PHOTOS" read as one line twice. Now: the number, "photos · 2 yours", the party's name and hours, one line each, dropping the name then the hours when there's no room (measured, `Fit`); iPhone the same labels. The photo widget blinked and the count faded on every redraw, even with nothing new: a ViewFlipper replays its animation whenever it's told a side; now only on a real change.
- [x] 270. (2.6.1) Filter wheel (the owner): the glasses drawn as screw-in filters (coloured glass in a thin knurled black mount, a glare band, a bright edge; picked from three looks); the ones not in the notch about 20% dimmer while turning; at rest the names, rim and other glasses fade out, leaving only the chosen glass. Colour filter moved right after Tele in every camera's lenses (after Fisheye where there's no telephoto).
- [x] 271. (2.6.2) Filter wheel at rest (the owner): only the names fade out completely; the ticks and the glasses stay (dimmed as before).
- [x] 272. (2.6.2) Darkroom 98 Help menu (the owner): Welcome Tour gone (still in Debug); Crash Reports added (the privacy policy points to Help > Crash Reports); separators like the Tools menu: help / contact / crash reports and debug / about.
- [x] 273. (2.6.2) Crash Reports (Help and Debug, one window): each crash its own entry (when, kind, the first line of the message), newest first, like the speed tests' earlier results; tapping one copies it. Clear stays.
- [x] 274. (2.6.2) Haptics, step 1 of 3 (the owner: make the haptics a highlight, as in the nicest camera apps). An engine for Darkroom's own patterns: named moments (`Haptics.play('shutter.slr')`) in `assets/haptics/moments.json`, played on Core Haptics (iPhone) and vibration primitives (Android 12+; a waveform or plain clicks on older phones; the old presets where neither works). Warmed up on the camera screen. Debug > Haptics Lab plays every moment, with a strength slider, the old presets for comparison and a test dial; it loads the file from the `speed-plan` branch so the patterns can be tuned without a build. Next: wire the moments into the app (shutters per body, film advance, dials, darkroom, corkboard, Darkroom 98), then the audit and Settings > Haptics Off / Subtle / Full.
- [x] 275. (2.6.2) Haptics, step 2 (the owner: how detailed can the profiles get; timings of the shutter, its blink, the sounds, buttons, all lined up even when a sound starts late; options for every event; easy to change later). Every haptic in the app is now a named event (108 cues) in one file, `assets/haptics/profile.json`, each set to a pattern, an old preset or nothing, with a delay, strength, minimum gap, per phone and per camera if wanted. A haptic with a sound waits for the sound to really start, plus a per-phone sync (Lab slider). Patterns follow the sounds' own clicks (measured: the film shutter's 0 / 25 ms and its wind-on ticks). Repeats, fades, sharpness ramps, iPhone-only beats. The shutter no longer plays two haptics at once. New optional events: the zoom ring's and exposure dial's end stops, flash capture, recording really started / saved, every Darkroom 98 click, game sounds, projector keys. docs/HAPTICS.md explains the file.
- [x] 276. (2.6.3) Developing notification (the owner): "Next one ready in" had no time after it (the countdown sat in the header). Now the text says it ("Next one ready in 4 min", "under a minute", "1 h 20 min"), redrawn with the bar; no clock in the header (a notification can't tick inside its text).
- [x] 277. (2.6.3) Studio book (the owner): a strip made after a scrapbook went on a new page after it, leaving a page with one piece. Now each piece goes on the first page with room (`layBook`: a page has room if everything still lays out with nothing too small, covering about as well), so existing books repack too. And pieces in a row step: three strips a low triangle (the middle one raised), two a step (mirrored on alternate pages), more an arch; a row of one sits off centre; rows sized on their own (nothing over two thirds of the page), the same shapes kept the same size, strips never end to end, nothing dwarfed. Laid out above the page number, checked over every mix of up to three pieces (`studio_layout_test`) and the larger ones by eye.
- [x] 278. (2.6.3) Landscape check of Party Roll and recent screens (the owner). Party screens were locked upright (opened from a sideways Corkboard they sat sideways in the hand); now they turn. Two panes sideways for Join, Party Info and the rules; invite QR beside its buttons; Home / Start / What are Party Rolls? in a centred column clear of the cutout; the board's film sheet scrolls on small phones; viewer buttons wrap into a second column on short screens and "n of 18" moves to the top line; Corkboard party strip shows up to eight prints sideways. Also the Haptics Lab (list beside the controls, full size) and the Studio table (cards were below the screen). `party_screens_test` runs every screen upright and at two landscape sizes with a cutout.
- [x] 279. (2.6.3) Rearranging the Studio book (the owner: drag pieces as described; dragging to a zone at the top zooms out to every page; smooth, intuitive, easy for a newbie). Hold a picture (a third of a second) and it lifts into your hand, a dashed outline where it was; the buttons give way to what letting go will do ("Let go to swap these two", "Let go to put it on this page", "No room on this page", "Hold to turn the page"). Over another picture: it shrinks aside, outlined, and they swap. Over another page: the page makes room, its pieces gliding apart around a dashed slot (or says it's full). At the book's edge a ring fills and the page turns. Up to the "All pages" pill: the book steps back and every page lies on the table, the piece still in hand, held at thumbnail size; drop it on any page or on "New page"; "Back to the book" returns. In All pages (also from the grid button by the page count) tap a page to open it, hold one to move it, the others sliding out of the way. Let go and it glides into place; a refused drop glides back. Pages arranged by hand are kept (`studio.pages`); new pieces still fill the first page with room. Haptics: book.lift / hover / drop / full / zoom (profile.json). A "Hold a picture to move it" hint shows for a few seconds until something's been moved.
- [x] 280. (2.6.3) Pro sheet (the owner): simpler, and it mentions Party Roll. "No daily limits, every film and camera, and your own Party Rolls", then four lines (host Party Rolls, guests join free; 9 more films and cameras; unlimited film and battery; change film mid-roll, full-length Super 8). "No ads" dropped (the free version has none either). The out-of-film sheet's Pro line mentions hosting too.
- [x] 281. (2.6.3) Picker (the owner): a locked Pro stock flew in from the camera screen bright and only darkened on landing. Now it darkens as it flies (and lightens on the way back).
- [ ] 282. Idea (the owner liked it, parked): Party Roll guest picture can only be a shot another guest took of you, never your own; a blank silhouette until someone catches you, revealed with the photos in the morning. On the checklist (Community).
- [x] 283. (2.6.4) Instant and disposable looks (the owner: the instant looked like a regular photo with a washy, splotchy filter over it, worse since the 2.5.22 grain change). Cause: the two-size grain gave the instant big clumps, formed at its low resolution and enlarged into splotches; it was too grainy even before; the picture under it stayed phone-sharp; and the fade was an even grey veil. Three directions each rendered; the owner's picks: Instant Square = smooth dye (barely any grain, no clumps, the dye image a touch soft: new `FilmProcess.dyeSoftness`, stills only, a light blur before the film; cream highlights, deeper blue-ish shadows, more colour in the mids) with a little of the "fresh pack" glow (bloom, halation). Snapshot 27 = fine, even grain (no clumps) with the "cheap scan" colour: cooler green-cyan, crushed blacks, harder contrast.
- [x] 284. 60 Hz with the camera on, found (adb on the owner's Pixel 9 Pro, 11 Dec): while any app has the camera open, Android adds an app-request render range capped at 60 Hz (Darkroom 30-60; Snapchat 60-60; the Pixel's own Camera app too, 30-60 in photo, 60-60 in video even at a 15-60 fps camera). Not from any window's settings; Darkroom votes 120 throughout. The camera's own rate doesn't lift it (tested with the Pixel's Camera at 60 fps), so the camera-fps switches tried here were dropped unshipped. Target on the camera screen: no drops at 60 Hz (d60), 120 elsewhere.
- [~] 285. Camera swipe at 60 Hz (owner's choice: a perfect 60 on the camera screen, 120 elsewhere). Perfetto trace of real swipes on the Pixel (11 Dec): every swipe closes and reopens the camera (~0.5-1 s of camera set-up on Android's main thread, started 150 ms into the toss); a 42 ms touch event and main-thread lock waits during it; the strap's accelerometer was registered and dropped on the main thread every swipe (62 ms once, a 91 ms hitch). Now one accelerometer listener for all straps, kept 30 s after the last (`_Gravity`). Speed Test switch "camera on landing" (the new camera starts once the body lands) and plan "Swipe at 60" to see if that clears the rest.
- [x] 286. (2.6.5) Camcorder W-T zoom bar (the owner): held sideways, the viewfinder's bar sat on the portrait top (a side of the picture as held); now centred 12% below the top edge as held, as long as the tape's (42% of the width), as the finished video has it.
- [x] 287. (2.6.5) Smoother video zoom (the owner: close, but smaller steps, like a smooth optical zoom). The motor now eases up to speed (0.22 s) and coasts to a stop (0.18 s) instead of jumping on and off, and the camera gets a new zoom level every frame (was ~30 a second, which left some frames without a step). The tape's zoom track keeps where it came to rest.
- [x] 288. (2.6.5) Darkroom 98 viewer (the owner: built for 16:9 clips sideways, the date shown, long camera names cut off, everything clean and intentional like Win98). Sideways, the clip or picture fills the window's height at its own shape and every control sits in one panel on the right: arrows and count, the actions two to a row, an etched line, then the seek bar, transport keys and status (or the zoom), and Close. The status bar shows size, camera and the date taken, each panel as wide as its words; when they don't fit (portrait) camera and date take a line of their own instead of being cut. Also: Darkroom 98 windows and message boxes were sized from the phone's unscaled width and ran out over the monitor's bezel in portrait; now they stay inside the glass.
- [~] 289. Film Engine 2 (the owner: the giveaways are baked-on grain, too much fine detail and colour that feels off; aim for the most accurate, efficient film engine, foolproof, many film types, little duplicated code; sandboxed until it shows real results). Research and plan in `docs/film_research/` (PLAN.md). Film Lab mock-up in `tool/film_lab/` (README.md): one physical chain for every stock (undo the phone's tone curve and white balance, lens, camera meter, halation, film sharpness, layer exposure with interlayer effects, curves, grain in density, lab printing or direct viewing, lab scan). A stock compiler fits each stock's colour from a few readable numbers, within physical limits. Checked on the owner's 19 photos against today's engine and on measured targets (grain, sharpness, tone, hue, latitude): all 8 stocks pass. Then (the owner, with a consumer 400 reference scan): single-use grain 25% lighter, 200 and slower stocks very subtle, shadows as grainy as mid-tones like a real scan; Snapshot 27 matched to the reference (lime greens, creamy whites); the five Colour filter glasses moved into the engine, in front of the film, so each stock reacts its own way (lab correction on negatives, metering, halation, black-and-white contrast filters on Noir), with a check that every stock × glass is visible but not wild. Then (the owner: Rose and Lilac too alike, every glass should matter on Noir): Rose became a colour enhancer (pinks bloom, greens and blue skies stay), Lilac a cool violet; on Noir each glass is its own filter, paper grade and toner (sepia yellow, dramatic red, soft-focus rose, antique blue, infrared-like green). Then (the owner: get the GPU working with its redundancies, avoid repeat builds; yes to reading the phone's white balance, a Debug switch only, video unchanged): ported to the app (`lib/core/processing/fe2/`, NOTES "Film Engine 2"): the lab rewritten on operations the GPU and CPU repeat exactly, a baked stock pack, a Dart CPU engine and 16 GPU shaders, both within 1 level of the lab on 10 fixtures (GPU test in CI under Impeller); in the photo pipeline behind Debug > Film Engine 2 with a GPU check per version, a per-shot check against the CPU's meter picture, timeout, CPU and old-engine fallbacks; the light from the phone's white balance (iPhone kelvin; Android gains through the sensor matrices). Viewfinder match still to do before it can be the default. Then (build 310 report: single frames of 384 ms at the end of the GPU stage): big passes drawn in ~1 MP bands and the picture read back in strips, a screen frame between each (identical output); the slowest GPU steps in each shot's note; Debug "Split" to compare. Then (build 311: split passes came out wrong on the Pixel, four prints at once still froze the screen; one at a time the worst frame was 66 ms): Split off by default, Engine 2 prints develop one at a time, blur weights worked out once per pass (cheaper blurs, same pictures). Then (build 312: still one 629 ms frame and the first shot slow): the report names what ran during each of the worst frames. Then (the owner: clean up what's lingering, take out unneeded options): Split, At once and the Size Test removed; Debug keeps the mode, Check GPU, the report and Copy. Then (build 313: the worst frames were all while a shot's GPU pictures were freed) big pictures freed one per screen frame; and (the owner: the print with the shortest time left develops first) Engine 2's one-at-a-time line takes the print due soonest, so an instant no longer waits behind a roll's frames. Then (build 314: one freed picture alone still froze 550-720 ms) a Debug Memory Test times making, reading and freeing GPU pictures by size and kind. Then (CPU-only reports smooth, GPU still 250-335 ms frames; the owner: make CPU the default, up to 4 at once by time left, finish Engine 2, viewfinder to match, full diagnostics, Debug item opens with "Open"): 2.6.8 Engine 2 on the CPU is the default, up to 4 prints at once (as the device allows), soonest due first; the viewfinder uses Engine 2's look per stock, glass and light; the light read as a colour temperature, not five names; the exposure dial kept within the camera's range and the lab's too-dark note on the same maths; Debug > Film Engine 2 opens with tabs (Shots log kept across restarts, Light, Engine, Frames) and Copy All. Then (the owner: real photos almost never show recognisable grain): grain halved on every stock but Postcard 50 and Instant (sheets by `tool/fe2_grain_sheet.dart`); Weak / Normal / Strong stay x0.6 / x1 / x1.6 on top, so Strong is a bit under the old Normal. Then (the owner: single grains too big for the picture's detail on Noir and Neon) grain size 0.6 of the old on those two, 0.7 on the rest. Then (2.6.8 report: four prints at once took ~5x as long each and the screen stuttered) 2.6.9: at most two at once. Then (the owner: what can be done ahead; iPhone crash loop in GPU mode, CPU fine at three at once): the front (decode, meter) done at capture with the preview, grain fields from a pre-blurred noise tile, a faster blur (same pictures), about a third off each print; the iPhone keeps three at once; a GPU print that takes the app down turns the GPU off instead of crashing again. Then (the owner: cut development time as far as possible at a 98% match, parallel threads, safe if the app closes at any point): a fast CPU way (`Fe2Fast`: row by row, tables for the curves, four floats at a time, wide blurs from smaller copies, the back half in strips on the spare cores), 5-8x faster on the test machine at 99.8%+ of values within one level of the plain passes, a third of the memory; the plain passes stay as the reference and the fallback; Debug switch Fast+strips / Fast / Plain. Then (the owner: the new capture decode as a Debug path, Android and iPhone, safe on a variety of devices): Debug "Decode: Phone" has the phone's own JPEG decoder (BitmapFactory / ImageIO, CPU only) decode captures at the size needed, asked straight from the isolate; any failure falls back to Dart's decode and says so in the shot's note; a Debug Decode Test times and compares both on the device. (2.6.10) Night 800T's halation stronger, wider and redder (the owner, from sheets on night photos: "B1"): 1.5 / 0.25 / 0 at 130 um, was 0.75 / 0.2 / 0.025 at 90. Not built, offered: halation from the brightest lights only (less lift of the whole frame), its tail's shape.
- [x] 290. (2.6.6) From the owner's prints: (1) a fine grid of dots on an instant print (Film Engine 2, but not from it: it was in the paper too). Flutter's gradients are dithered with a fixed 8x8 pattern (Impeller, about 2 levels either way); the paper's wear shading (bow, light, yellowing, worn corners, the picture's sunk edge) drew gradients over the whole print, so every saved print kept the pattern, which showed as dots once scaled on screen; the board's baked shading magnified it. Now drawn as meshes with a colour at each corner (`PaperWear._ramp`, `_grid`, `_disc`; no dither); same look. (2) In the print viewer, a print swiped to was rebuilt from scratch (it gained the fly-in wrapper) and flashed the board's small copy before the full one; the first zoom swapped the picture's source and flashed it too. The wrapper is always there now, and once a picture has shown the small copy never comes back (`_PrintPhoto`); the owner: the soft copy first is fine, the jump isn't, so the full one fades in over it (220 ms). (3) Android photo widget collage: one tap target for the whole picture, so every photo opened the first; now a clear cell over each photo (iPhone already had a link per tile).
- [x] 291. (2.6.7) The owner: still a slight resize when swiping between prints in the viewer. Framed (35 mm) prints sat in the frame switcher's loose stack, so the print took its picture's own size: smaller while the board's small copy showed, growing when the full picture came (instant prints were already fixed in place). The switcher now fills the print's shape.
- [x] 292. (2.6.10) The owner: Debug > Film Engine 2 froze behind a thin vertical line, and every photo failed ("debug.captureDecode is not included in the PreferencesFilter allowlist"; tablet and Pixel). 2.6.9's two new Debug switches weren't in `PrefKeys.all`, so reading them threw: in the window (the error box, squeezed to a line) and on every photo's way, which failed three times and lost its original. Both added; the switches can't throw any more; tests check every key and open the window with the app's own preferences. Shots lost on 2.6.9 can't be brought back.
- [x] 293. (2.6.11) Planner, keep a photo that fails to develop. Three failed tries deleted the original (how 2.6.9 lost photos). Now it's kept and the print is "stuck at the lab" on the corkboard: tried once more after each app update; tapping offers Try again, Save the original, Throw away, Copy error report. The same for digital files (Darkroom 98) and in the background worker. A photo that takes the app down each time is set aside after six starts instead of crashing every launch. `test/stuck_photos_test.dart` breaks the developer on purpose, with the real database.
- [x] 294. (2.6.11) Planner, go easier when the phone is hot. The phone's own heat reading before and after each print: warm = one fewer at once, hot = one at a time, and fewer cores with it (a lone print otherwise spreads over the cores the others left). The heat stands next to each photo in Debug > Film Engine 2.
- [x] 295. (2.6.11) Planner, "Ready in about 2 minutes" on the corkboard's darkroom strip: from the last five shots of each film on this phone, how many develop at once, and the film timers. Two or more in the line, or one running late; not for a few seconds; nothing until the phone has some history. Each photo's guess and real time are in Debug > Film Engine 2.
- [x] 296. (2.6.11) Planner bug: closing the frames under a print, the row vanished at once and an empty gap closed after it. It now fades while its room closes. The guest menu of a Party Roll slid up by up to 48 px near the bottom of the screen; it now opens where it ends up.
- [x] 297. (2.6.11) Found on the way: with a failed or late print in the darkroom, the corkboard redrew itself without a pause (its timer was set for a time already past).
- [~] 298. (no app version) Browser test page (the owner, by way of the hub, then "yes, build the test page" here): how good and how fast is Darkroom in a phone browser? A private Claude page: live view, shutter, one Soft 400 photo developed by Film Engine 2's own shaders in WebGL2, numbers to copy. `tool/web_test/`; its engine is within one level of the app's ten reference pictures, with 16-bit floats too. Waiting for his Pixel's and iPhone's numbers.
- [x] 299. (2.6.12) Planner bug: the "still waiting" note of a slow Party Roll screen went at once when the wait ended. Under the Join button and over a photo it now fades while its room closes; where the whole screen changes to its content, it still goes with the spinner.
- [x] 300. (2.6.12) Planner, One-tap Phone Check (Debug > Performance > Phone Check): the camera swipe and the corkboard, the Decode Test, then ten made-up photos through the film engine, in one report to copy. About three minutes; nothing lands on the board; Stop, or leaving the app, ends it with what was measured.
- [x] 301. (2.6.13) Phone Check never ended on the owner's iPhone (he stopped it, and no report was kept). With its window open, the closure that makes the sample photos took the window along into an isolate, which throws; nothing caught it, so the window stayed. Reproduced in a test with the window open. Now the isolates take only what they need, any failing step still ends in a report, it develops for half a minute (as many photos as fit, counting down), and Stop ends it at once.
- [x] 302. (2.6.13) From the owner's iPhone report: "Ready in about..." guessed 2-3 s where photos took 2-7. The guess left out the first half of the work (done at capture, one photo at a time); it now has its own history per film and its own line.
- [x] 303. (2.6.13) From the same report: one of eight photos had no light reading and was developed as if under tungsten. The phone gives none (or a late one) while a camera is being swapped or closed; the last reading, up to 10 s old, now stands in. Which of those it was that time isn't known.
- [x] 304. (2.6.14) An empty clip on the owner's iPhone, shown as "corrupt" (ffmpeg's "moov atom not found" with "low score of 1" = a file with nothing in it). The camera plugin called a take with no frames completed. Such a take now says "Nothing was recorded" and isn't filed; the likely long-take cause (the microphone's session not running, so no frame is written) starts it again or records without sound. Which cause it was that time isn't known; the Camera Log now notes each take's length and size.
- [x] 305. (2.6.15) Grain about 30% more noticeable on every photo film except the disposable (Snapshot 27); grain size unchanged. The movie cameras (Super 8, Epic 70) have their own grain and stay as they were.
- [~] 306. (2.6.15) Android share sheet: a picture for videos, second try. `ShareThumbnailProvider` could make one since 1.3.0, but the sheet only asks after `getStreamTypes` lists an image or `query` returns FLAG_SUPPORTS_THUMBNAIL (AOSP IntentResolver, PreviewDataProvider), and it answered neither. Both added; waits for a check on the Pixel.
- [~] 307. (2.6.15) Neon 800T's red glow comes mostly from the bright lights ("lets go with B", the halfway one of three): ordinary light feeds it at half strength, bright light in full, with a slightly tighter core and a longer tail. A new pass, `spill`, only for a stock with `halation_all` under 1; on the other films the same change was about a level or less on average, so they stay as they were.
