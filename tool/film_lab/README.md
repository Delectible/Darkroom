# Film Lab

A desktop mock-up of **Film Engine 2** (plan: `docs/film_research/PLAN.md`).
It renders real phone and camera photos through a physically based chain
(Python + numpy + OpenCV) and measures the results. Nothing here ships. It is
for deciding the design before the GPU port.

## Running

```
cd tool/film_lab
python3 run.py [--stocks soft400,neon800t] [--only 07,13]   # -> out_new/<photo>_<stock>.jpg
python3 checks.py [--stocks a,b] [--quick]                  # tone, colour, grain, sharpness, latitude, speed
python3 sheet.py 12 [--cur]                                 # one photo, every stock
python3 sheet.py --stock soft400 [--photos 12,07,13]        # one stock: phone / now / new engine
dart run tool/film_lab/current.dart <out> <scenes.json> <photo>...   # same photos through today's engine
```

Needs numpy, Pillow and OpenCV (`opencv-python`). A 5 MP frame takes 3–7 s
on a laptop CPU, single-threaded. `run.py` uses 4 processes.

**Photos and renders stay local.** `samples/` (the owner's test photos) and
every `out*/` folder are git-ignored: this repo is public. `scenes.json`
holds each photo's estimated light level (EV), light source and source
(phone or camera). With no metadata those are guesses; the app has the real
ones.

## The chain (`fe2/engine.py`)

One chain for every film type. Sizes are in micrometres on the film.

1. **undo_phone**: brings back highlights the phone rolled off; only clipped
   areas get the big lift. Saturated clipped colours get their missing
   channel back, from a smoothed copy so JPEG colour blocks don't band. Phone
   shots also get their squeezed large-scale contrast back.
2. **light_cast**: puts back the colour of the light that the phone's white
   balance removed (`phone_keep`: share it left in).
3. **lens**: vignette, veiling glare, glow, lateral colour, distortion, lens
   MTF from centre to edge (camera bodies in `fe2/stocks.py`).
4. **exposure**: the camera's meter and shutter/aperture limits. A fixed
   disposable under-exposes at night, as the real one does.
5. **halation**: red-fed, linear light; huge on remjet-free cine film.
6. **sharpness**: film MTF per layer (two Gaussians fitted to f50 in lp/mm).
   This removes the phone's fine detail before grain.
7. **layer_exposure**: spectral overlap (a matrix with positive terms only),
   then interlayer (DIR) effects in log exposure. One median-anchored
   saturation term, plus pairwise inhibition between layers.
8. **curve**: per-layer characteristic curves (toe, gamma, shoulder).
9. **grain**: in density, before the print. Two crystal populations, with
   Poisson variance following developed density. Correlated between layers.
   Normalised to the stock's RMS granularity at grey.
10. **adjacency**: development edge effects.
11. **view**: negatives are printed. The lab's printer lights read the frame
    and take out most of the exposure error and part of the colour cast:
    65% of a warm cast, 85% of a cool one. Paper has a toe and shoulder.
    Slides and instants are viewed directly.
12. **scan**: scanner MTF and light sharpening in density. Black point from
    this frame's unexposed film (dmin/dmax), like a lab scanner. Auto white
    for frames whose brightest part prints grey.

## The stock compiler (`compile_stock`, `fe2/calib.py`)

A stock is written as a few readable numbers: ISO, curves, grain RMS,
f50, `saturation` (chart chroma ratio) and optional signature `hues`
(degrees of OKLab hue on named chart colours). The compiler solves the rest
once, cached per stock:

- negatives: nothing to solve for tone. Positives: curves shifted so grey
  sits at `mid` density.
- colour: a small bounded Levenberg–Marquardt fit of the crosstalk matrix,
  interimage and pairwise inhibition. It targets the stock's saturation and
  signature hues, and every other colour holds its hue at normal exposure
  and +1 stop. The fit is done under the stock's own light (tungsten for
  Neon 800T).

Physical limits stop the fit from inventing a look that breaks on real
photos:

- crosstalk only adds light, and the blue layer sees no red;
- interimage stays in 0–1.6 and inhibition in 0–0.4, both in log exposure,
  so a bright pure colour can't starve a layer;
- extra hold colours outside the chart (a paper lantern, a red light) keep
  bright saturated lights from turning magenta.

## Measured (`checks.py`)

All 8 stocks pass. Tone is monotonic and neutral (grey RGB within ±2).
Blacks ~7 sRGB; Soft 400 is 14 and Instant 30, by design.

| Stock | Grain σ at grey (×1000 sRGB, target) | MTF50 (cy/px) | Hue error rms / worst |
|---|---|---|---|
| Sunny 100 | 8.7 (8) | 0.30 | 5.5° / cyan +17 |
| Soft 400 | 12.9 (12) | 0.28 | 3.7° / bluish green +8 |
| Summer 200 | 14.0 (13) | 0.28 | 4.6° / cyan +10 |
| Neon 800T | 19.3 (18) | 0.24 | 3.6° / yellow green −8 |
| Postcard 50 | 6.9 (7) | 0.33 | 8.5° / cyan +28 |
| Noir 400 | 34.3 (32) | 0.30 | — |
| Instant Square | 2.4 (3) | 0.18 | 5.5° / cyan +14 |
| Snapshot 27 | 15.7 (16) | 0.24 | 4.7° / bluish green +11 |

Lab scans measure 0.20–0.30 cy/px; a phone photo 0.4–0.5. Skin, sky,
foliage and bright lights hold within 10° on every negative. The test photos
agree: paper lanterns under tungsten keep their hue within ±4° on every
negative stock.

Negatives hold exposure from −3 to +3 stops (mean brightness 66–100). Slides
swing as slides do. Renders are deterministic per seed, and the grain
changes with the seed.

## Known limits

- **Cyan goes toward blue** on vivid stocks (chart cyan +10 to +28°). This
  is what real film does, and the fit can only stop it by giving up
  saturation and other colours.
- **Postcard 50 (slide) under tungsten** turns lanterns deep red-orange.
  There is no lab correction for slides, so that is expected.
- **Neon 800T in daylight**: the lab takes out 85% of the blue cast. The
  result is only slightly cool, not the strong teal some scans show.
- **Instant** night shots have lifted blue-grey blacks (by design, from the
  film's own black).
- `scenes.json` EV and light are estimates; in the app they come from the
  capture metadata (exposure, white-balance gains). Flash is not modelled
  yet.
- CPU only; the GPU port (same stages, per-pixel apart from the blurs and
  the grain noise fields) is the next step.
