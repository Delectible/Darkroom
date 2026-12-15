# Film Engine 2: plan

Status: research done; desktop mock-up of the whole chain built and checked
(`tool/film_lab/`, README.md there). Everything stays sandboxed until the
results beat the current engine on real photos. Next: the GPU port.

## Goals (owner's principles)

- Foolproof: no settings to understand; the camera and stock decide.
- Accurate enough that someone who shoots film is happy with the results.
- Works on every phone, but uses better hardware (RAW, GPU) where present.
- Circumstances show (dark, bright, tungsten, flash) but a shot is never
  unusable: the simulated lab rescues it the way minilabs did.

## What is wrong today, and why

| Giveaway | Cause | Fix |
|---|---|---|
| Grain looks laid on | The phone's micro-detail survives under the grain (no film sharpness stage on 35 mm); grain is one pattern scaled by tone; chroma grain too strong | Film MTF stage before grain; two grain populations so the grain's shape changes with density; grain in density before the print; chroma grain 20-40% of luma |
| Too much fine detail | Phone image holds detail to ~0.5 cycles/px; a lab scan chain keeps 50% contrast only to ~0.2-0.27 | Two-Gaussian MTF fitted to the lens x film x scan chain, at film resolution (formation H 2400-3600 for 35 mm); this also removes most phone sharpening |
| Colour off | AWB removes the light before we see it; saturation boost brightens saturated colours (film darkens them); film curve on top of the phone's curve; per-channel clipping shifts hues | Put the light back, lab removes only part per frame; subtractive density; undo the phone curve; gamut compression |

## Pipeline (one chain for every film type)

All sizes in micrometres on the film, converted to pixels from the format.

0. **Capture tier** (automatic)
   - A, RAW: Android RAW capability via CameraX 1.5+ DNG; iPhone Bayer RAW
     (12 MP, needs `.speed`). Own GPU demosaic and develop. Later phase.
   - B, cleaned photo (default): Android via CameraX 1.7
     `ImageCaptureCamera2Interop.setStillCaptureRequestOption` (photo only,
     preview untouched): EDGE_MODE OFF, NOISE_REDUCTION_MODE OFF/MINIMAL
     (on Pixel this also turns HDR+ off), minimise-latency instead of ZSL for
     these shots, read back the CaptureResult. iPhone: `.speed`
     prioritisation (also the only mode honouring manual exposure).
     Both: about -1/3 EV to protect highlights.
   - C, as today: whatever the phone gives.
   - Record tier and applied settings in the shot's metadata.
1. **Undo the phone.** Inverse sRGB + measured inverse tone curve per
   platform/tier, highlight rebuild above a knee (gives halation real
   energy), optional de-halo clamp for local tone mapping halos. Recover the
   light's colour from the phone's white-balance gains (Android
   COLOR_CORRECTION_GAINS, iPhone deviceWhiteBalanceGains), or lock the
   white balance to daylight where reliable. Decide which in the Film Lab
   on real phone files.
2. **Lens** (camera body data): vignette, lateral colour, veiling glare
   (0.3-0.9% good lens, 1-3% cheap), lens glow; all from one dual-filter
   blur pyramid, in linear light.
3. **Exposure**: existing meter/ISO model, plus real camera behaviour
   (fixed shutter/aperture bodies, auto flash below ~1/40 s, backlight
   +1.5 stops). Halation here: fed by red, linear, 65 um on still film,
   50 um on cine; strength by anti-halation class (about 1.5/0.5/0% strong,
   8/2/0% weak, 30/10/1.5% remjet removed), 3 bounces, decay 0.5.
4. **Negative** (LUT 1, log exposure -> layer densities): per-layer curves
   (negative gamma 0.5-0.6), interlayer/DIR matrix in log, latitude
   (-2..+3 stops colour negative, +-0.5 slide, near zero instant).
5. **Film sharpness and grain, in density**
   - Resample to formation height H; MTF filter
     0.38 G(0.085/f50) + 0.62 G(0.26/f50), per-layer f50 (red softest on
     portrait/vivid negatives, blue on cine).
   - Grain formation with two crystal populations (few large fast, many
     small slow), lambda from local density, independent layer fields;
     the fast population dominates 1-1.5 stops above the toe (clumpy
     shadows). Layer amplitude B ~2-3x G ~ R for cine/portrait types.
   - Adjacency (DIR) unsharp mask after grain: sigma 15-25 um, gain
     0.1-0.2 (none for cine, more for slide).
6. **Lab** (per frame "printer lights": three density offsets): correct
   exposure and colour partly (casts 60-80% removed, sodium stays orange),
   underexposure capped at -3 stops visible, coming back grainy, flat and
   slightly green rather than black.
7. **Print / scan** (LUT 2, densities -> display): print curve (paper gamma
   1.85-2.7, deep blacks) or scan look per stock, highlight desaturation,
   subtractive darkening of saturated colours, gamut compression (no
   per-channel clipping); scan stage: lab pitch sampling then sharpening
   after grain (crisp lab) or smoothing (soft lab).
8. **Output** at film resolution (about 3600x2400 to 5400x3600 for 35 mm),
   JPEG with 4:4:4 chroma, then dates/borders/defects as now.

Viewfinder: same LUTs and lab; grain from 2-3 precomputed plates blended by
density (Zhang-style), MTF at preview scale, cheap halation from the
pyramid.

## Stocks as data

FilmStock: type (negative, slide, mono, instant, cine), ISO, latitude,
layer curves + interlayer matrix (or a spectral source), granularity per
layer + two populations, f50 per layer, adjacency, anti-halation class,
format, lab/print profile. A stock compiler turns it into LUT 1, LUT 2,
grain plates and uniforms; CPU reference, GPU path, preview and video all
read the compiler's output. Data sources: MIT-licensed spectral_film_lut
curves and published datasheets; spektrafilm only as an offline comparison,
never copied. No brand names in the app.

## Runtime

- GPU: `flutter_gpu` (already a dependency via flutter_scene), half-float
  render targets, tiles of 4096 px or less. Needs Impeller on Vulkan or
  Metal; phones on the GL renderer use the CPU path.
- CPU isolate: reference implementation and fallback; tests compare GPU
  against it.
- Rendering at film resolution instead of sensor resolution cuts work 2-6x.

## Steps

1. Research library (done; gaps: mixed lighting, shadow colour shifts,
   instant film grain/MTF, the 2023 real-time grain paper).
2. Test material from the owner: ~20 originals per phone in mixed light,
   RAW where easy, any real film scans.
3. Film Lab: desktop Dart tool running the new engine on a folder of photos,
   making sheets: current / new / reference.
4. First proof: MTF + resampling + grain changes alone on current stocks
   (cheapest test of the two biggest giveaways).
5. Full chain on two stocks (colour negative 400, mono 400), calibrated:
   colour error, grain spectrum, MTF.
6. All stocks; owner review.
7. GPU port with parity tests; then one build with Engine 2 behind a Debug
   switch; capture tier B switches in the same build.
8. Viewfinder parity, RAW tier, video.

## Risks

- Phone processing can only be partly undone; OEMs (Samsung, Xiaomi,
  OnePlus) ignore some request keys: log per model.
- CameraX 1.7 bump in our patched fork (lens pin patch must move over).
- flutter_gpu is experimental; GL-renderer phones need the CPU path.
- Memory: 12 MP fp16 RGBA ~96 MB per buffer; tile.
- Licences as above.
- Looks change for existing users; stock names and character stay.
