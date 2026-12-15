# Film colour: research notes (Dec 2026)

Why our looks read "off" overall, and what to model. Figures marked
*(measured)* were computed here from the spektrafilm profile JSONs. Figures
marked *(estimate)* are my own inference, not from a source.

## 1. The short diagnosis

The colour impression of a film photo is not a curve and a tint. It comes
from four stages, each with its own colour signature:

1. **Spectral capture.** Film's three layers see the scene through narrow
   sensitivities that differ from a phone sensor's.
2. **Negative development.** DIR/interimage coupling and the masking
   couplers raise saturation and set hue.
3. **Print or scan.** A high-gamma paper or print-film curve and dye set,
   or a lab scanner's own curve and colour.
4. **Per-frame lab balance.** The lab only partly neutralises the light
   source. The leftover cast is the part people recognise as "film".

Our engine runs from an already white-balanced, tone-mapped phone JPEG,
through one 3D LUT, with a fixed look per stock. That skips stage 4 and
flattens stages 1–3. The most likely causes of the "off" impression:

- **We never see the light source.** Phone auto white balance removes the
  illuminant before we start. Real daylight film under tungsten, LED or
  sodium light records a strong cast, and the lab removes only part of it.
- **Saturation is applied additively.** Film saturation comes from dye
  density, so saturated colours get darker. A digital saturation boost
  makes them brighter, which reads as "neon".
- **Double tone mapping.** We put a film curve on top of a phone curve
  that already has a shoulder and local tone mapping.
- **Clipping in output space.** Per-channel clipping moves hues (skin goes
  orange-yellow, skies cyan) instead of compressing them toward the gamut.

## 2. Published data usable for modelling

### Where the curves are

- **Manufacturer datasheets** carry, for each stock: characteristic curves
  (Status M for negatives, Status A for prints and slides), spectral
  sensitivity (log sensitivity at a stated density, e.g. "0.2 > Dmin"),
  spectral dye density (peak-normalised CMY dyes plus a midscale neutral),
  MTF, and granularity or Print Grain Index.
  - Kodak: Portra 400 E-4050, Portra 160 E-4051, VISION3 500T H-1-5219/7219,
    2383 H-1-2383.
  - Fujifilm: Velvia 50 and 100F sheets, and the Professional Film Data
    Guide.
  - The juneleung "filmdoc" mirror holds many old sheets.
- **spektrafilm** (formerly agx-emulsion, same author; the old URL now
  points to it) has 28 profiles in `src/spektrafilm/data/profiles/`.
  - Negatives: Portra 160/400/800 (+push1/2), Ektar 100, Gold 200,
    UltraMax 400, VISION3 50D/200T/250D/500T, Fuji C200, Pro 400H,
    Superia X-TRA 400, Verita 200D.
  - Slides: Velvia 100, Provia 100F, Ektachrome 100, Kodachrome 64.
  - Papers: Portra/Supra/Ultra Endura, Endura Premier, Ektacolor Edge,
    Crystal Archive II.
  - Print films: 2383, 2393.
  - Each profile has 81-sample (380–780 nm) log sensitivity, CMY dye
    density, 256-point density curves per layer, and the densitometer and
    illuminant used. The author notes Fuji data is "less self-consistent"
    than Kodak's.
- **spectral_film_lut** (Jan Lohse) digitised about 100 stocks as Python
  data modules.
  - Negatives: Portra, Ektar, Gold, UltraMax, Vision/EXR 52xx, Fuji Pro
    160S/160C/400H, Superia Reala/X-TRA, Natura 1600, Eterna 500, Agfa
    Vista 100, Aerocolor.
  - Slides and instant: Velvia 50, Provia 100F, Ektachrome 100D,
    Kodachrome 64, **FP-100C, Instax Color**.
  - B&W: Tri-X, 5222, Polymax, 2302.
  - Prints: 2383/2393/5384, Endura, Crystal Archive, Fujiflex,
    Technicolor.
- **No published curves found for integral instant film (Polaroid 600).**
  Reviews describe rich colour with unpredictable casts, ISO 640.

### Numbers from the data

**Gamma** *(measured: steepest slope over 0.8 log E, R/G/B)*:

| Material | Gamma |
|---|---|
| Consumer and portrait negatives | 0.5–0.6 (Portra 400: 0.59/0.51/0.60; Gold 200: 0.55/0.51/0.60; Ektar: 0.61/0.55/0.62) |
| Fuji C200 and X-TRA | higher, 0.6–0.79, with blue steepest |
| Cine VISION3 | 0.43–0.53, the flattest |
| Pro 400H | 0.49/0.49/0.61 |
| Colour papers | 1.85–2.7 (Portra Endura: 2.30/1.85/1.88) |
| 2383 print film | about 2.7–3.4 |
| Slides | 1.2–2.6 (Velvia green 2.6, Provia about 1.5) |

The paper's red-channel gamma is noticeably higher than its green and blue.
That is one source of print warmth and red saturation.

**Spectral peaks** *(measured)*:

- **Negative red layers peak at 645–655 nm and are narrow.** Pro 400H is
  the exception at about 610 nm. Phone sensors' red peaks sit nearer
  600 nm and are broad.
- Green layers peak at 545–555 nm.
- Negative dye peaks (C/M/Y): about 690/540/450 nm.
- Paper red sensitivity peaks at about 705 nm, tuned to the cyan dye.

A Fuji PICS-99 paper explains why film needs interlayer effects. The red
colour-matching function has a negative lobe that film cannot record, so
designers fake it: interlayer inhibition from green into red, and Fuji's
fourth, cyan-sensitive layer. They also note that only about 25% of 550 nm
light gets past the green layer.

**Exposure aims (Portra 400 datasheet):**

- Grey card on the negative: red density 0.77–0.87 (Status M).
- Lightest step of a paper grey scale: 1.13–1.23.

**Light sources (Portra 400 datasheet).** The filters needed show the raw
cast that the lab would otherwise have to remove. A CC value of 40 means
0.40 density, about 1⅓ stops.

| Light source | Filters needed | Exposure change |
|---|---|---|
| Tungsten 3200 K | 80A | 400 → ISO 100 (−2 stops) |
| Cool white fluorescent | 30B | +1 stop |
| Warm white fluorescent | 40B + 40C | +2 stops |
| Daylight fluorescent | 20R + 5M | not noted |
| High-pressure sodium | 50B + 70C (red about −1.2 D, green −0.5 D vs blue) | +2⅔ stops |
| Metal halide | 5C + 10M | not noted |
| Mercury vapour without phosphor | 80R | not noted |

VISION3 500T is balanced for 3200 K and rated EI 320 with an 85 filter in
daylight.

## 3. How negative + print/scan makes the colour

- **Orange mask.** The cyan dye absorbs some green and blue; the magenta
  dye absorbs some blue. Coloured couplers are yellow in the magenta layer
  and salmon in the cyan layer. They are destroyed in proportion to the dye
  formed, so the unwanted absorption becomes a constant that the printer or
  scanner removes. Without a mask, greens and reds come out less saturated.
  **Model it as a crosstalk-unmixing matrix in density space**, not as an
  orange tint.
- **DIR and interimage coupling.** Exposure in one layer suppresses dye in
  the others. This raises saturation and contrast, and adds edge effects
  when the inhibitor diffuses. spektrafilm's fitted negative defaults
  (donor row → receiver column, in log-exposure units per unit density):
  - Same layer: R 0.336, G 0.319, B 0.273.
  - R → G 0.353, R → B 0.302.
  - G → R 0.154, G → B 0.353.
  - B → R 0.168, B → G 0.226.
  - Diffusion 20 µm, with a 200 µm tail at weight 0.06.
  - Fitted against skin, forest and colour-checker blues. Slides use about
    a third of these values.
  - spectral_film_lut uses a flat 0.15/γ matrix (0.2/γ for slides).
- **Subtractive density.** Every saturated colour on a print means more
  dye, so it is darker. "Subtractive saturation" is grading jargon for
  this. Hue also bends with density because the dyes are not pure.
- **Print stage.**
  - The enlarger light is set so that a neutral 18% grey prints neutral
    (spektrafilm: TH-KG3 lamp, neutral filtration about Y55 M65 CC).
  - The paper's gamma of about 2, times the negative's 0.55, gives a total
    of about 1.1–1.5 in the mid-tones, with a soft toe and shoulder.
  - darktable: push processing adds about 15% contrast per stop.
- **Exposure-dependent colour (crossover).** The three layers reach their
  toe at different exposures. In a Portra 400 bracket scanned on a Noritsu
  with one fixed balance (Dehancer):
  - Usable from −1 to +3 EV.
  - Under: highlights red, shadows cold.
  - Over: highlights yellow-green, shadows cyan.
  - −2 EV and below: shadow loss and defects.
- **Lab scanner families.** The sources are anecdotal but agree:
  - **Frontier:** more contrast and saturation, golden skin, cyan/blue
    shadows (a yellow–blue emphasis), greens leaning blue, highlights
    compressed by HyperTone, very rich blacks.
  - **Noritsu:** flatter and closer to raw, peach/pink skin, more neutral
    shadows, a magenta–green emphasis, gentle highlight roll-off, and green
    blacks when underexposed.
- **Per-frame auto balance.** Printers since the 1940s integrate the frame
  to grey (US2566264), using large-area transmission density. About 70% of
  prints come out right this way. "Subject failures", such as a big red rug
  making the baby print cyan, need suppression logic or an operator
  (US4168120). Lab scanners balance each frame automatically, then the
  operator nudges it. The open-source NegPy inverter's "cast removal"
  defaults to 0.5, i.e. it removes only half of the frame's cast.
- **Stock families:**
  - **Kodak consumer (Gold, UltraMax):** warm, yellow-red, saturated;
    "sour" when underexposed.
  - **Portra:** neutral-warm, low saturation, protects skin.
  - **Ektar:** high saturation, so skin goes ruddy. The cause is saturation,
    not white balance.
  - **Fuji:** cooler, blue-green, with the cyan fourth layer (Reala 1989,
    later Superia, Pro 400H). It gave near-neutral prints under fluorescent
    light where other stocks needed heavy magenta filtration.
  - **VISION3:** low gamma, 250D the most contrasty of the four. The T
    stocks are balanced for 3200 K and go blue/cyan in daylight without an
    85 filter.
- **Mixed and odd light** *(estimate, from the data above)*:
  - The lab balances the whole frame, so tungsten areas stay orange and
    daylight areas go blue-cyan.
  - Sodium light is nearly a single 589 nm line between the green and red
    layers. There is no blue to recover, so it stays orange-yellow after
    balancing.
  - Low-R9 LEDs fall off before film's 650 nm red peak, so skin can go
    sallow after balancing.
  - Daylight film under tungsten underexposes the blue layer by about
    2 stops. After correction, shadows are muddy and low in saturation,
    with heavier blue-layer grain.

## 4. Fitting an emulation to film

- **Commercial methods:**
  - **Dehancer:** prints targets on paper rather than scanning, because it
    found scans unrepeatable. Shoots at −2/0/+2 EV under the stock's design
    illuminant, measures the prints with a spectrophotometer, and fits a
    proprietary non-linear (Hunt-inspired) interpolation. It warns that a
    1-unit sampling error becomes about 10 units after correction.
  - **Filmbox:** a chip chart over 20 stops in half-stop steps, shot on
    VISION3 next to digital cinema cameras. 250D is contact-printed to 2383
    and read with a broad-spectrum scanner rig. Works internally in ACEScct
    AP1; other stocks are offsets from 250D.
  - **FilmConvert:** one transform per camera and stock (135 camera
    profiles × 19 stocks), from charts shot on film.
  - **RNI:** side-by-side film and digital shots, delivered as Adobe camera
    profiles.
  - **Steve Yedlin:** tone mapping, plus smooth 3D reshaping of the colour
    volume, plus scattered-data interpolation between measured film and
    digital chart datasets. Viewers in a blind test could not beat chance.
- **Paired-image and learned methods:**
  - Zeng et al. (TPAMI 2020): 33³ LUTs, 3 basis LUTs.
    - Smoothness: squared total variation, λ = 1e-4.
    - Monotonicity: hinge penalty, λ = 10.
    - Results on FiveK: ΔE 7.6, PSNR 25.2.
    - AdaInt later reuses the same regularisers.
  - Mackenzie et al. 2024: 38 aligned digital/800T pairs. Alignment by ORB
    and a RANSAC homography, then Lab histogram matching of luminance.
    MSE + VGG loss gave the best colour; a single-image fit overstated the
    gains.
  - Deep Analog (2026): open-set LUT prediction from one reference frame.
    22 dB PSNR, 5 ms at 1080p.
  - **FilmSet** (IJCAI 2023, about 5,000 images) is digital film
    *simulations* (Cinema, Classic Negative, Velvia recipes), not real
    film. Do not use it as ground truth.
  - No "filmsim-cam" repository was found.
  - Simple paired-image LUT fitters exist: oiao/clut,
    darktable-lut-generator.
- **Metrics:**
  - Use ΔE00 on chart patches. About 1.0 is the threshold of perception
    and about 1.8–2.7 is acceptable (dental-panel data). Observers are most
    sensitive to hue.
  - For emissive displays, ΔICtCp fits perception better.
  - Report per-region errors (skin, foliage, sky, neutrals), not just the
    mean. Confirm with A/B viewing on the phone itself.

## 5. Phone-specific pitfalls

- **Double tone mapping.** Phone HEIC/JPEG output is a fused, locally
  tone-mapped image, with semantic skin and sky adjustments on iPhone.
  Even Apple Log is denoised and tone-mapped. Putting a film curve on top
  doubles the shoulder and flattens contrast twice.
- **Gamut.**
  - Android 14+ can capture Display P3 JPEGs (`setColorSpace`), but it is
    optional per device.
  - Flutter/Impeller renders P3 on iOS (BGR10_XR).
  - Print dyes reach dark saturated cyans, teals and reds outside sRGB.
  - Clipping per channel shifts hue. Use a soft compressor instead, e.g.
    ACES RGC: thresholds C/M/Y 0.815/0.803/0.880, limits
    1.147/1.264/1.312, power 1.2.
- **Skin.**
  - Preferred skin is about a\*b\* (21, 24), hue about 49° (D50). It is
    more chromatic than real skin.
  - Observers tolerate chroma changes much more than hue changes.
  - Keep skin hue within a few degrees across stocks. Let chroma and
    lightness vary.

## 6. Recommended modelling approach

1. **Build an offline spectral reference per stock** from spektrafilm or
   spectral_film_lut data, as a Dart tool:
   - Phone linear RGB → spectrum (Jakob–Hanika sigmoid upsampling).
   - × illuminant → film log sensitivity → per-layer D-logE.
   - Apply the DIR matrix above (no spatial term in the LUT).
   - Negative dyes plus mask unmixing → printing density.
   - Print through the paper or 2383 dyes under D50, then → XYZ → P3.
2. **Split the runtime LUT into two stages** so the lab balance sits in
   the right place:
   - **Stage A:** scene → negative printing density (3D LUT).
   - **Per-frame printer lights:** 3 additive density offsets.
   - **Stage B:** print and scan (3D LUT, or per-channel curves plus a
     3×3).
   - One 33³ LUT cannot represent a per-frame balance applied between the
     negative and the print.
3. **Restore the illuminant before the film model.**
   - Read the phone's white-balance gains or CCT from capture metadata and
     multiply the cast back in.
   - Then run grey-world printer lights with partial strength: about
     0.6–0.8 of the cast removed *(estimate; NegPy's default is 0.5)*.
     Remove less on tungsten, and cap the correction for subject-colour
     failure.
   - This one change should do most for the "overall impression".
4. **Linearise the input.**
   - Prefer Camera2/CameraX minimal-processing modes or RAW where they are
     available.
   - Otherwise invert sRGB plus an estimated global phone tone curve
     before the film's log shaper.
5. **Keep saturation subtractive.** Saturation comes from the DIR matrix
   and dye density, never from an RGB saturation knob.
6. **Compress gamut, don't clip.** Work in linear P3 or Rec.2020, apply an
   RGC-style compressor, and export P3 where the device supports it.
7. **Choose a scanner flavour per stock**, as a final small LUT or curve:
   - Frontier-like for consumer and Fuji stocks.
   - Noritsu-like for Portra and slide.
8. **Validate.**
   - Render the ColorChecker under D55, 3200 K, cool white fluorescent and
     HPS.
   - Compare against datasheet expectations and the owner's reference
     scans, with ΔE00 per patch.
   - Fit only small residual corrections, with smoothness (λ about 1e-4)
     and monotonicity regularisers.

## 7. Licences

- **spektrafilm** (formerly agx-emulsion):
  - **Code:** GPL-3.0. The README also claims that software "directly
    inspired by its methods" counts as derivative. That goes beyond what
    the GPL covers, but it is the author's stated wish.
  - **Profiles and LUTs:** CC BY-SA 4.0 under `SPEKTRAFILM_LICENSE.txt`,
    preamble v1.1 of 2026-05-28. It requires credit to Andrea Volpato and
    the repo URL on every copy, including an app's About screen. Derived
    LUTs must stay CC BY-SA.
  - **Non-binding requests:** no resale of LUT packs, no training of
    commercial AI on the LUTs or their outputs, no use of the name in
    branding.
  - **For us:** baking its profiles into shipped LUTs is allowed with
    attribution, but those LUT files become CC BY-SA. Copying its code
    would make the app GPL.
- **spectral_film_lut:** MIT, © 2026 Jan Lohse, covering both code and
  data modules. This is the safest data source; keep the notice.
- **darktable** (has a spektrafilm module that downloads the data packs)
  and **ART:** GPL-3.0 *(not re-fetched)*.
- **vkdt:** BSD-2-Clause per its README, though some files are GPLv3.
- **NegPy:** licence not stated on the page; it bundles spektrafilm curves
  (CC BY-SA) and MIT code.
- **Datasheets:** © the manufacturers. Digitised curve values are factual
  data, and the open projects all rely on them.

## Sources

1. https://github.com/andreavolpato/spektrafilm — spectral film pipeline; profiles, DIR, enlarger and scanner defaults; licences (repo read directly)
2. https://github.com/andreavolpato/agx-emulsion — earlier name of spektrafilm
3. https://github.com/andreavolpato/spektrafilm/blob/main/SPEKTRAFILM_LICENSE.txt — CC BY-SA 4.0 profile/LUT licence and preamble
4. https://discuss.pixls.us/t/spectral-film-simulations-from-scratch/48209 — development thread, critiques
5. https://artraweditor.github.io/SpectralFilmSimHowto — ART integration via LUTs
6. https://docs.darktable.org/usermanual/development/en/module-reference/processing-modules/spektrafilm/ — darktable module, data packs, push 15%/stop
7. https://janlohse.github.io/spectral_film_lut/ — Spectral Film LUT docs
8. https://github.com/janlohse/spectral_film_lut — MIT data set of about 100 stocks (repo read)
9. https://github.com/hanatos/vkdt — vkdt, BSD-2/GPL-3 mix
10. https://www.freestylephoto.com/static/pdf/product_pdf/kodak/e4050_Kodak_Portra_400.pdf — Portra 400 datasheet (filters, aims)
11. https://www.kodakprofessional.com/sites/default/files/2025-07/e4051.pdf — Portra 160 datasheet
12. https://www.kodak.com/content/products-brochures/Film/VISION3-500T-Color-Negative-Film-7219-TECHNICAL-DATA.pdf — VISION3 500T data
13. https://www.kodak.com/content/products-brochures/motion-picture/KODAK-VISION3-500T-5219-7219-brochure.pdf — 500T brochure, dye density
14. https://www.kodak.com/content/products-brochures/Film/KODAK-VISION-Color-Print-Film-2383-3383-data-sheet.pdf — 2383 print film, LAD
15. https://andecfilm.de/wp-content/uploads/500T_DATASHEET.pdf — 2022 revision of the 5219 sheet
16. https://juneleung.github.io/filmdoc/Kodak/CrNeg/5219-Vision3-500T-tech.pdf — film datasheet mirror
17. https://asset.fujifilm.com/www/jp/files/2024-04/7d7888aab11c548b2acd50f0fee9e504/datasheet_velvia50_01.pdf — Velvia 50 datasheet
18. https://asset.fujifilm.com/www/ca/files/2020-04/9cdee030ab7fc76bbcfddbcd38650038/ProfessionalFilmDataGuide.pdf — Fujifilm pro film data
19. https://www.imaging.org/common/uploaded%20files/pdfs/Papers/1999/PICS-0-42/1024.pdf — Fuji 4th layer, interlayer, negative lobe
20. https://www.photrio.com/forum/threads/fujis-4th-color-layer.65739 — 4th layer discussion, Kodak vs Fuji sensitivities
21. https://www.photrio.com/forum/threads/how-good-is-the-4th-layer-under-fluorescents.26784 — fluorescent printing experience
22. https://www.35mmc.com/?p=123061 — orange mask explained
23. https://en.wikipedia.org/wiki/C-41_process — C-41 and the mask
24. https://patents.google.com/patent/US4729943 — interimage and saturation
25. https://patents.google.com/patent/US4830954 — colour negative DIR patent
26. https://patents.google.com/patent/US4168120 — printer subject-failure corrections, ~70% right
27. https://patents.google.com/patent/US2566264 — integrate-to-grey printing
28. https://patents.google.com/patent/US3051069 — grey-integrated print feedback
29. https://journal.smpte.org/periodicals/Journal%20of%20the%20SMPTE/65/4/7/ — automatic timing of colour negatives
30. https://carmencitafilmlab.com/?p=35292 — Frontier vs Noritsu, lab view
31. https://www.optik-oldschool.com/blogs/blog/why-we-prefer-frontier-scans-for-opticolour200 — Frontier vs Noritsu table
32. https://www.richardphotolab.com/blog/post/its-back-noritsu-vs-frontier — the lab's caveats
33. https://blog.dehancer.com/articles/how-we-build-film-profiles/ — Dehancer method
34. https://dehancer.com/learn/article/film-profiles — 3 exposures, design illuminant
35. https://blog.dehancer.com/articles/print-film-profiles-in-dehancer/ — why print, not scan
36. https://www.dehancer.com/learn/articles/Kodak-Portra-400-Exposure-test — exposure bracket colour shifts
37. https://blog.dehancer.com/articles/modern-motion-picture-color-negative-films/ — VISION3 contrast ranking
38. https://videovillage.com/filmbox/technical_faq — Filmbox characterisation
39. https://videovillage.com/blog/2023/07/17/new-print-color-science-filmbox — Filmbox print science
40. https://www.provideocoalition.com/achieve-that-film-look-with-digital-by-using-filmconvert/ — FilmConvert per-camera transforms
41. https://reallyniceimages.com/ — RNI approach
42. https://www.yedlin.net/NerdyFilmTechStuff/OnColorScience/ — measured mapping, scattered interpolation
43. https://theasc.com/news/yedlin-releases-display-prep-demo — Display Prep Demo
44. https://arxiv.org/abs/2009.14468 — image-adaptive 3D LUTs, regularisers
45. https://arxiv.org/pdf/2204.13983 — AdaInt
46. https://arxiv.org/abs/2301.08880 — FilmSet/FilmNet
47. https://arxiv.org/abs/2411.15967 — CNN digital→film paired dataset
48. https://arxiv.org/abs/2608.14702 — Deep Analog reference-conditioned LUTs
49. https://github.com/oiao/clut — CLUT fitting from image pairs
50. https://pypi.org/project/darktable-lut-generator/0.0.8/ — LUT estimation from camera JPEG pairs
51. https://raw.githubusercontent.com/marcinz606/NegPy/main/docs/PIPELINE.md — open inverter, cast removal 0.5
52. https://rgl.epfl.ch/publications/Jakob2019Spectral — spectral upsampling
53. https://infoscience.epfl.ch/record/182538 — camera spectral sensitivity space
54. https://en.wikipedia.org/wiki/Cineon — printing density, code values 95/685
55. https://www.kodak.com/content/products-brochures/Film/Users-Guide-and-Digital-Recorder-Calibration-and-Aims-H-387.pdf — printing density vs Status M
56. https://docs.acescentral.com/rgc/guides/rgc-implementation/ — gamut compression defaults
57. https://source.android.com/docs/core/camera/wide-gamut — Android P3 capture
58. https://docs.flutter.dev/release/breaking-changes/wide-gamut-framework — Flutter wide gamut
59. https://developer.apple.com/videos/play/wwdc2021/10160/ — ProRAW, semantic masks, baked HEIC
60. https://prolost.com/blog/tag/HDR — phone log is still tone-mapped
61. https://etheses.whiterose.ac.uk/2090/1/PreferredSkinColour_HuanzhaoZeng.pdf — preferred skin colour
62. https://ira.lib.polyu.edu.hk/bitstream/10397/114883/1/Huang_Acceptable_Color_Differences.pdf — acceptable colour differences
63. https://en.wikipedia.org/wiki/Color_difference — ΔE00, ΔICtCp notes
64. https://www.waveformlighting.com/film-photography/why-cri-r9-is-so-important-for-skin-tones-a-spectral-analysis — R9 and skin
65. https://en.wikipedia.org/wiki/High-CRI_LED_lighting — LED spectra vs film bandpasses
66. https://www.photrio.com/forum/threads/magenta-cast-in-the-shadows.86795 — crossover in underexposed scans
67. https://lowepost.com/forums/topic/7824-density/ — subtractive saturation / density
68. https://www.photrio.com/forum/threads/eliminating-cast-tungsten-light.45579 — daylight film under tungsten
69. https://en.wikipedia.org/wiki/Tungsten_film — tungsten film
70. https://cinematography.net/edited-pages/Street_Lighting.htm — HPS vs LPS colour
71. https://www.35mmc.com/31/03/2019/my-dark-side-night-photography-with-cinestill-800t-film-by-christian-schroeder/ — 800T at night
72. https://fstoppers.com/film/head-head-comparison-kodak-portra-400-versus-kodak-ektar-558477 — Portra vs Ektar
73. https://www.photrio.com/forum/threads/kodak-ektar-vs-the-portas.80372 — Ektar skin from saturation
74. https://www.shopmoment.com/articles/kodak-vs-fujifilm — warm Kodak vs cool Fuji
75. https://petapixel.com/2018/02/05/test-reveals-exposure-limits-kodak-portra-400-film/ — Portra latitude
76. https://petapixel.com/2026/11/20/the-impossible-comeback-modern-polaroid-600-film-is-better-than-you-think/ — Polaroid 600 colour/casts
