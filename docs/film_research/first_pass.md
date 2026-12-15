# Round 1 findings (summary)

## Photographers and colourists

The starting article (lifeunintended.com, "The film look in digital: what
I've learned so far") says presets only get "halfway there"; the look comes
mostly from capture: vintage lenses (glow around highlights, flare, softness),
missed focus, slow shutter (1/30 s), real high-ISO noise, editing with a
stock in mind. His recipes: warm WB shift (+2..+4 R, -4..-8 B, "the biggest
defining factor"), +1/3..+1 EV, sharpening 0..-4, clarity -2..-3, slight
shadow fade, weak grain.

Consensus, most important first:
1. Highlight roll-off: film graduates to white; saturation plateaus and falls
   in highlights (and shadows).
2. Hue-specific colour (reds to orange, greens to teal, blues to cyan), denser
   and less saturated overall.
3. Softness: digital is too sharp; soften before grain.
4. Halation (red-orange at contrast edges) and bloom (neutral haze) as two
   separate, layered effects; halation is the most noticeable ingredient.
5. Grain "inside the image, not on top"; strongest in midtones; red layer
   grainiest and softest; barely noticeable.
6. Capture habits (+2/3 stop on negative, diffusion filters, motion blur).

Overdone or wrong: strong grain, mono grain on colour, flat grey looks,
lifted blacks everywhere (prints have deep blacks; lifted is a scan/telecine
look), stylised casts, a LUT alone, fake light leaks.

Disagreements: whether roll-off matters most; real noise vs algorithmic
grain; lifted vs deep blacks; shadow vs highlight desaturation.

## Phone apps

Phone pipelines (multi-frame HDR, local tone mapping, sharpening, noise
reduction) give flat, crunchy input. Bayer RAW (Halide Process Zero,
Chromagraph) avoids it but is 12 MP on iPhone, no HDR merge, preview differs.
Unpro "deprocesses" JPEGs (desharpen, reverse tone mapping). Android exposes
EDGE_MODE / NOISE_REDUCTION_MODE / TONEMAP_MODE, honoured unevenly.
Authentic-feeling apps (RNI, Dehancer, Dazz) profile from real film scans.
Fake tells: tiled or tone-blind grain, identical artefacts every frame,
overlays, global saturation, lifted blacks, look stacked on sharpened input,
AWB left on for cast-defined stocks, halation as global glow, gain maps left
ungraded.

## Technical models

Film as stages: scene-linear input -> optics -> layer exposure (+ halation,
linear and additive, red-heavy) -> development (per-layer curves, DIR
couplers = negative off-diagonal in log + edge effects) -> grain in density
per layer -> print (S-curve, deep blacks, highlight desaturation, subtractive
darkening) -> scan (contrast, black point, sharpening). Bake colour into LUTs
(33-65^3, fp16, log input), spatial effects between them. Newson Monte Carlo
grain is too slow; Zhang 2023 analytic grain is real-time; AV1 grain scales
amplitude by a piecewise-linear intensity function.

## Our pipeline at the time (2.6.5)

Phone JPEG (8-bit sRGB, already tone-mapped, sharpened, AWB) -> CPU isolate:
lens, filter glass, leaks, meter/exposure, Hill-curve per channel + matrix +
OKLCh hue tweaks baked into a 33^3 LUT, grain formation (physical, resolution
aware) or texture grain, halation (hard 0.82 threshold, core + skirt), bloom,
defects, timestamp, JPEG q92. About 5 s for 8 MP. Preview: GPU shader with
LUT, 6-tap halation, texture grain; no meter, formation or defects. No
softening on 35 mm stocks (only instant/plastic lens), so phone micro-detail
survives under the grain.

## Main sources

- https://lifeunintended.com/articles/the-film-look-in-digital-what-ive-learned-so-far/
- https://noamkroll.com/how-to-make-your-digital-footage-look-like-film-in-post-production/
- https://blog.frame.io/2019/10/21/emulating-film-look/
- https://blog.frame.io/2023/05/29/35mm-film-look-lut/
- https://www.provideocoalition.com/film-look-two/
- https://www.35mmc.com/23/10/2026/a-film-look-is-one-piece-of-the-puzzle-that-is-why-it-never-quite-works/
- https://www.yedlin.net/NerdyFilmTechStuff/OnFilmGrainEmulation
- https://alikgriffin.com/how-to-edit-like-film/
- https://www.vsco.co/learn/halation-vs-bloom-vs-lens-flare
- https://lux.camera/introducing-process-zero-for-iphone
- https://developer.android.com/reference/android/hardware/camera2/CaptureRequest
- https://blog.dehancer.com/articles/halation/
- https://blog.dehancer.com/articles/how-does-film-grain-work-in-dehancer-ofx-plugin/
- https://github.com/andreavolpato/agx-emulsion
- https://www.ipol.im/pub/art/2017/192
- https://norkin.org/research/film_grain/
- https://www.ens-louis-lumiere.fr/wp-content/uploads/2024/02/ENSLL_PHOTO_MONTMEA_2023-English-Fev.pdf
- https://www.yedlin.net/NerdyFilmTechStuff/OnColorScience/
