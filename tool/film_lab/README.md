# Film Lab

A desktop mock-up of **Film Engine 2** (plan: `docs/film_research/PLAN.md`).
It renders real phone and camera photos through a physically based chain
(Python + numpy + OpenCV) and measures the results. Nothing here ships. It is
for deciding the design before the GPU port.

## Running

```
cd tool/film_lab
python3 run.py [--stocks soft400,neon800t] [--only 07,13]   # -> out_new/<photo>_<stock>.jpg
python3 checks.py [--stocks a,b] [--quick] [--glass]        # tone, colour, grain, sharpness, latitude, speed, glass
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
3. **glass** (`fe2/glass.py`, only with the Colour filter lens): the five
   glasses (Honey, Sunset, Rose, Lilac, Lagoon) filter the scene light
   before the film, with the app's transmission curves. Denser and shifted
   along the spectrum towards the corners; bright parts glow in its colour.
4. **lens**: vignette, veiling glare, glow, lateral colour, distortion, lens
   MTF from centre to edge (camera bodies in `fe2/stocks.py`).
5. **exposure**: the camera's meter and shutter/aperture limits. A fixed
   disposable under-exposes at night, as the real one does, and behind a
   glass (auto cameras open up for it).
6. **halation**: red-fed, linear light; huge on remjet-free cine film.
7. **sharpness**: film MTF per layer (two Gaussians fitted to f50 in lp/mm).
   This removes the phone's fine detail before grain.
8. **layer_exposure**: spectral overlap (a matrix with positive terms only),
   then interlayer (DIR) effects in log exposure. One median-anchored
   saturation term, plus pairwise inhibition between layers.
9. **curve**: per-layer characteristic curves (toe, gamma, shoulder).
10. **grain**: in density, before the print. Two crystal populations, with
   Poisson variance following developed density. Correlated between layers.
   Normalised to the stock's RMS granularity at grey. On negatives the big
   toe grains keep the shadows about as grainy as mid-tones (as on a real
   lab scan); clear film below the toe stays clean, and only the dense slow
   grains clump, so shadows read as soft mottle, not salt.
11. **adjacency**: development edge effects.
12. **view**: negatives are printed. The lab's printer lights read the frame
    and take out most of the exposure error and part of the colour cast:
    65% of a warm cast, 85% of a cool one, and 40% of a glass's colour
    (`lab_glass`). Paper has a toe and shoulder.
    Slides and instants are viewed directly.
13. **scan**: scanner MTF and light sharpening in density. Black point from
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
Blacks ~7 sRGB; Soft 400 is 32 and Instant 30, by design (faded blacks).

| Stock | Signature | Grain σ at grey (×1000 sRGB) |
|---|---|---|
| Sunny 100 | vivid, punchy colour, hard paper | 12 |
| Soft 400 | washed-out pastels, soft contrast, lifted blacks | 19 |
| Summer 200 | golden warmth, warm light left warm | 13 |
| Neon 800T | red halos round lights, stays cool in daylight, coarse grain | 36 |
| Postcard 50 | slide: deep, saturated, unforgiving exposure | 6 |
| Noir 400 | gritty black and white, hard print | 54 |
| Instant Square | creamy, soft, faded blacks, fall-off, mottle | 3 |
| Snapshot 27 | consumer 400: lime greens, creamy whites; heavy vignette, flare | 23 |

Grain is visible but 200 and slower stocks only just (the owner: noticeable,
yet 200s very subtle and the single-use camera lighter). Snapshot 27 is
tuned to a real consumer 400 lab scan the owner sent (greens towards yellow,
pale cyan sky, creamy whites, grain in the shadows).

**Glass × stock.** The stock sets the baseline (grain, vignette, halation,
colour); the glass changes the light the film sees, so each stock reacts
its own way: the lab prints out part of a negative's cast, slides and
instant film keep it (a little lighter), the single-use camera
under-exposes behind it (grainier), Neon's halos follow the red that gets
through (bigger with Honey and Sunset, smaller with Lagoon).

Rose is a colour enhancer (like a didymium filter: a narrow cut in the
yellow), so pinks bloom while greens stay green and skies blue; Lilac is a
cool violet that also trims red. On Noir 400 each glass is a real black and
white filter with its own paper grade and darkroom toner, plus a touch
more: Honey a yellow filter and sepia; Sunset a deep red filter (dark
skies, hard grade, cold blacks); Rose a magenta filter with soft focus and
a rose tone; Lilac a blue filter like old orthochromatic plates (white
skies, dark skin) with a cyanotype-blue tone; Lagoon a deep green filter
with an infrared nod (grass and leaves glow white) and a cool green-grey
print. The glass check keeps every pair visible but not wild (mean ΔE 5–26
against no glass, 4+ on black and white) and every glass at least 4 apart
from the others on every stock. Sharpness (MTF50
0.18–0.33 cy/px) matches lab scans; a phone photo measures 0.4–0.5. Skin, sky,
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
  capture metadata (exposure; the phone's white balance, `WhiteBalance`).
  Flash (`Shot.flash`): the subject in daylight, exposed as the camera means.
- Noir 400's toners, soft focus and infrared glow go beyond a real filter
  on purpose, so each glass is worth switching to.

## The app port (`lib/core/processing/fe2/`)

The lab is the reference; the app runs the same chain on the GPU and the CPU.
For that the lab uses only operations both can repeat exactly (`fe2/ops.py`):
blurs (exact Gaussian under σ 3, else box-down by a power of two, Gaussian,
bilinear up), a fixed 1024² noise tile from an integer hash with per-field
offsets, bilinear remap, and a meter run on a small copy (`measure`: the
chain at ~384 px short side without grain gives the median, the lens's mean
light and the scan's white for the full frame).

- `python3 bake.py` writes the compiled stocks and glasses to
  `assets/film_engine/fe2.json` (its `source` hash is the lab files';
  `test/fe2_contract_test.dart` fails if they drift). `--fixtures` also
  writes `test/fixtures/fe2/` (10 synthetic shots, lab output).
- `test/fe2_parity_test.dart` (CPU) and `test/fe2_gpu_test.dart` (GPU, needs
  `flutter test --enable-impeller`; CI runs it) hold the app within 1 level
  of the lab on every fixture.
- Change the engine here, re-bake with `--fixtures`, and port the change to
  `fe2_program.dart` / `shaders/fe2/` until both tests pass.
