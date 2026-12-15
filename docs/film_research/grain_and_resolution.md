# Grain and resolution: research notes for the film engine

Research done 2026-12-15 (≈45 sources, listed at the end). It targets our two
biggest giveaways: grain that looks laid on top of the picture, and fine
digital detail that film would never have held. Numbers marked *(chart)* were
read off datasheet graphs by eye, so treat them as ±10%. Lines marked
*(derived)* are worked out from sourced formulas, not quoted from a source.

## 1. What the datasheets say

### RMS granularity (diffuse, ×1000, 48 µm aperture, net density 1.0)

| Class | Stock (datasheet) | RMS | Resolving power, lines/mm (1.6:1 / 1000:1) |
|---|---|---|---|
| ISO 50 slide | Velvia 50 (Fuji) | 9 | 80 / 160 |
| ISO 100 slide | Velvia 100F, Provia 100F, Ektachrome 100G | 8 | 60–80 / 140–160 |
| ISO 400 slide | Provia 400X / 400F | 11 / 13 | 55 / 135 |
| ISO 1600 slide | Provia 1600 | 25 | 40 / 100 |
| 100–200 neg | Superia 100/200, Pro 160S/C, NPL | 3–4 | 50–63 / 125 |
| 400 neg | Superia X-TRA 400, Pro 400H, Press 400 | 4–5 | 50 / 125 |
| 800 neg | Pro 800Z, Superia 800 | 4–5 | 50–63 / 125 |
| 1600 neg | Superia 1600 | ~7 | 50 / 125 |
| 400 B&W | Tri-X 400 / T-Max 400 | 17 / 10 | 50 / 100–125 |
| 100 B&W | T-Max 100 | 8 | 63 / 200 |

- **Negative RMS can't be compared with slide RMS.** A negative has a gamma of
  only ~0.55–0.65 and is printed at high contrast, which amplifies its grain.
  For this reason Kodak dropped RMS for still colour negative film. It now
  quotes the **Print Grain Index** (PGI): 25 is the threshold of visibility and
  4 units are one just-noticeable step. Viewing distance is 14 in.
  - **Portra 400** from 35 mm: 37 at 4×6 (4.4×), 59 at 8×10 (8.8×), 89 at
    16×20 (17.8×). From 120 at 2.6×, 25.
  - **Portra 800:** 48 / 70 / 99.
  - **Ektar 100:** <25 / 38 / 66.
  - **Gold 200:** 44 at 4×6.
  - **UltraMax 400:** 44–46 at 4×6.
- **The PGI depends only on magnification.** Portra 400 scores 37 at 4.4×
  from either 35 mm or 120. Each doubling of magnification adds about 22–30
  PGI. That matches Bartleson's relation G = 80·log10(σ) − 28.6 if visible σ
  roughly doubles with each doubling of magnification, which is Selwyn's law
  seen at a fixed eye aperture *(derived)*.
- **Tungsten 800 cine (Vision3 500T, the base of the common "800T" stocks).**
  Kodak gives granularity per layer against exposure *(chart)*:
  - **Blue:** σD ≈ 0.025–0.03 in the toe, 0.02 in the mids, 0.01 at the top.
    It is 2–3× noisier than green and red.
  - **Green:** peaks at ≈0.012 about 1–1.5 stops above the toe, then falls to
    ≈0.007 through the mids and ≈0.006 in the highlights.
  - **Red:** peaks at ≈0.010, then falls to ≈0.006.
  - **What it means:** granularity in density peaks just above the toe, where
    the fast, coarse sub-emulsion does all the work, then drops as the
    fine-grained slow emulsions take over.
- **Instant film:** I found no granularity or MTF data (gap). Fuji's guide
  gives none for its peel-apart films.

### Film MTF (sine-wave response)

- **Portra 400** *(chart)*: ~105–110% at 8–20 c/mm. 50% falls at **R ≈ 35,
  G ≈ 65, B ≈ 75 c/mm**; red is 21% at 80 c/mm.
- **Ektar 100** *(chart)*: ~110–115% peak near 10 c/mm. 50% at **R ≈ 38,
  G ≈ 55, B ≈ 60 c/mm**; red is 15% at 80.
- **Vision3 500T** *(chart)*: flat ~100% to ~15 c/mm with no bump. 50% at
  ≈35–45 c/mm, blue the lowest.
- **Koren's MTF50 list** (lp/mm):
  - **Colour negative:** Gold 100 ≈55 (with a 40% adjacency boost),
    Superia 100 ≈63, UC100 ≈72, NPH 400 / NHG 800 ≈45.
  - **Slide:** E100VS 40 (10% at 120), Velvia 45 (peaks at ~125% near
    10 lp/mm), E200 34.
  - **B&W:** T-Max 100 125, T-Max 400 100, P3200 85.
- **Colour film's MTF overshoots 100%** at 5–20 c/mm. This is the adjacency /
  DIR-coupler edge effect: development inhibitors diffuse sideways and raise
  edge contrast. Patents also credit DIR couplers with lower granularity.
- **Detail stops before the grain does.** Visible "grain" is clusters of dye
  clouds, 10–30 µm across. Single dye clouds are 1–10 µm and silver crystals
  0.2–2 µm; a colour film has up to 9 dye sub-layers. The resolved detail
  limit is ~8 µm (80 lp/mm). Perceived grain is a clustering effect, not
  single crystals.

## 2. System resolution: lens × film × scanner

- **System MTF is the product of the parts**, and so is resolving power:
  1/R = 1/R1 + 1/R2 (Fuji). Koren's models:
  - **Film:** MTF(f) = 1/(1+(f/f50)²), a Lorentzian. With the adjacency bump
    it becomes k/(1+((f−fb)/f50a)²), with fb < f50/2.
  - **Lens:** MTF(f) = 1/(1+|f/flens|^n), usually n = 2.
  - **Scanner:** MTF ≈ |sinc(f/d)|³, where d is pixels per mm. It is 0.26 at
    Nyquist.
- **Disposable / plastic lens.** The Fuji single-use patent asks for a
  single-element 25.6 mm plastic lens at f/11 with **MTF 0.47–0.73 at
  20 lp/mm**, paired with film whose MTF is >1.1 at 5–10 lp/mm.
  - A lens with 0.8 needed three or more elements, which was too costly.
  - On a Lorentzian, that means a lens MTF50 of ≈19–33 lp/mm *(derived)*.
  - A user test of a single-element meniscus lens found it "uniformly blurry
    across the field". Low contrast was a bigger problem than softness, with
    veiling flare, colour fringing and warm cast.
  - Typical bodies: ~30–32 mm at f/9–f/10, 1/100–1/140 s.
- **Worked system numbers** (Lorentzian product) *(derived)*:
  - **Disposable:** lens f50 ≈ 24 and 400-speed film f50 ≈ 50 give a system
    **MTF50 ≈ 21 c/mm and MTF10 ≈ 49 c/mm**. That is ≈500 / 1200 cycles per
    picture height (24 mm).
  - **Decent compact:** lens 45 and film 60 give **MTF50 ≈ 33 c/mm**
    (≈800 cy/PH).
  - **After a 2000 × 3000 lab scan** (sinc³): MTF50 drops to ≈17 and ≈22 c/mm.
    That is ≈400–530 cy/PH, or **0.2–0.27 cycles per scan pixel**. A phone
    image is detailed out to ~0.35–0.5 cy/px at 3000+ px, which is why it
    reads digital.
- **Effective megapixels.** Clark: Velvia 10–16 MP, Provia 100 ~7 MP.
- **Lab scanners.**
  - **Noritsu HS-1800:** 35 mm standard ≈3000 × 2000 (6 MP); XL
    6500 × 4250–6774 × 4492 (30 MP, ≈4750 dpi).
  - **Common lab tiers:** 1037 × 1565 (1.6 MP), 2075 × 3130 (6.5 MP),
    4492 × 6774.
  - **Frontier large:** 5444 × 3649.
  - **Look:** the Frontier applies grain suppression and heavy tone mapping,
    so grain is smooth. The Noritsu shows sharper, more visible grain.
- **What scanning adds.**
  - **Sharpening:** Koren's simple sharpening is
    MTF = (1 − k·cos 2πfV)/(1 − k), with its peak at d/(2R). It "increases grain
    and other defects more than image detail".
  - **Diminishing returns:** a 4000 dpi scan of Velvia + lens keeps MTF50 at
    32.7 lp/mm against 36.8 for the film; 2400 dpi gives 27.9. 8000 dpi
    unsharpened adds almost nothing.
  - **Grain aliasing:** at 2000–4000 dpi, grain clusters are near pixel size.
    They beat with the sampling grid and look harsher, and over-sharpening
    makes it worse.
  - **Light source:** PGI assumes diffuse light; condenser light is harsher.

## 3. Why our grain looks "baked on"

The sources agree on these causes:

1. **One pattern, only its amplitude varied by tone.** Resolve-style grain
   uses a single plate with shadow / mid / highlight gains. Real grain
   *changes structure* with exposure, so one approach builds a separate grain
   plate per exposure step (0, ±3, ±5 EV). In the Boolean model this falls out
   of the maths:
   - **Covariance:** C(d) = (1−p)²(e^{λ·A∩(d)} − 1), with coverage
     p = 1 − e^{−λπr²} and A∩ the overlap of two disks.
   - **Variance** is p(1−p), largest at p = ½.
   - **Correlation width** is about one grain disk where grains are sparse
     (low λ). Where they are dense it becomes much *narrower*.
   - **Result:** thin negative areas (scene shadows) show discrete clumpy
     specks; dense areas (highlights) show finer, mushier grain.
2. **Grain on top of detail finer than the grain.** "The image itself entirely
   consists of grain", and the smallest film detail is not finer than the
   grain (Dehancer). Dehancer pairs grain size with a Film Resolution blur for
   this reason. Vitale: grain "obscures detail rather than defines it". If
   phone micro-detail survives under the grain, the grain reads as an overlay.
3. **Added in display space after the curve.** For negatives, grain belongs
   before the print/viewing curve, so the curve shapes it. For slides and
   prints it goes at the end. Grain is a density fluctuation, i.e. it
   multiplies transmittance and adds in log exposure.
   - **Nutting/Poisson:** D = 0.434·N·ā/A, so σD² = 0.434·ā·D/A and σD grows
     as √D *(derived)*.
   - **Selwyn:** σD·√A is constant for apertures larger than the grain.
   - **AV1 (Netflix) caveat:** finished masters were often not purely
     multiplicative after colour transforms and chroma subsampling. A free
     piecewise-linear strength curve f(Y) is more robust than a fixed law.
4. **Independent RGB noise looks too saturated.** Each dye layer's grain is
   physically independent: correlation between colour scans comes from the
   scanner reading several layers. But the eye does not see colour at grain
   scale (Kodak H-1), and Bartleson found graininess independent of image
   colour. Per-channel Newson grain looks too colourful and has to be
   desaturated. AV1 models chroma grain with an extra luma→chroma coefficient.
5. **The wrong spectrum.**
   - **Not white:** real grain is spatially correlated, wider than a pixel and
     clumpy. Its Wiener spectrum rises fastest at *low* frequencies as
     graininess grows, and large dye clouds from diffusing couplers add
     low-frequency power.
   - **Not Gaussian at pixel scale:** at the 48 µm measuring aperture density
     values are near-normal, but at pixel scale the binary Boolean structure
     gives skewed values.
   - **A blurred white noise has neither property.**
6. **Fixed scale and repetition.**
   - **Scale:** grain must be fixed in film millimetres, not screen pixels.
     AV1 signals grain for the display resolution.
   - **Repetition:** tiled stored plates repeat (Yedlin). AV1 picks random
     32 × 32 offsets from a 64 × 64 template, which can show seams.
7. **The lab chain is missing.** Lab-scan grain is shaped by scanner MTF
   (sinc³), sharpening (Noritsu) or grain suppression (Frontier), plus
   aliasing. Our reference scans contain all of these.

## 4. Grain models in the literature

- **Newson et al. 2017 (IPOL / CGF / LNCS).** An inhomogeneous Boolean model.
  - **Grains:** disks with log-normal radii (µr ≈ 0.025–0.3 input pixels)
    whose centres follow a Poisson process with
    **λ(y) = log(1/(1−u(y))) / (π(µr²+σr²))**. That is Nutting's law in
    disguise: D ∝ λπr².
  - **Filter:** a Gaussian of σ = 0.8 output px (eye + printing), evaluated
    by Monte Carlo.
  - **Colour:** grain is made per channel independently.
  - **Speed:** 2.4 s for 512² on a parallel CPU, too slow for us.
  - **Known weakness:** dark areas with few grains look unrealistic.
- **Zhang, Wang, Tian, Pappas 2023 (ACM TOG 42(4)).** Closed-form mean and
  covariance of the *filtered* Boolean model allow real-time rendering as a
  Gaussian texture: about 10⁶× faster than Monte Carlo. It also estimates the
  parameters from scans.
  - **Limits:** grain radius is constant, the image is assumed locally
    homogeneous, and it fails where single grains are visible.
- **AV1 (Norkin & Birkbeck, DCC 2018).** AR grain, lag L ≤ 3, so 2L(L+1) = 24
  luma coefficients plus one luma→chroma term per chroma plane.
  - **Templates:** 64×64 luma and 32×32 chroma.
  - **Application:** Y′ = Y + f(Y)·G, with f a piecewise-linear lookup per
    plane. Chroma strength is indexed by u = b·Cb + d·Yavg + h.
  - **Blocks:** 32×32, optionally overlapped.
- **H.264/HEVC/VVC FGC SEI / SMPTE RDD 5.**
  - **Pattern:** a 64×64 block of DCT-domain random numbers, low-passed by
    horizontal and vertical cut-offs (13×13 pattern database).
  - **Application:** per intensity interval, with a scale and its own
    cut-offs, in 8×8 blocks; additive or multiplicative blending.
  - **Takeaway:** grain *shape* can vary by intensity band, which matches
    point 1 above.
- **Commercial.**
  - **Dehancer:** procedural volumetric granules in clusters, composited "as
    part of the negative" and then through a print simulation. Amount maps to
    density; a separate Film Resolution blur.
  - **Filmbox:** grain mapped to the emulated negative's density, with
    per-channel mix and saturation, Roughness (clumping), Softness (size) and
    Streaks (mottle).
  - **agx-photo (open source):** a shared field plus per-channel fields
    (chromatic split 0.05–0.15), additive in the shadows going to
    multiplicative from the mids, size tied to a 2000 px reference.

## 5. Recommended model for our GPU / isolate pipeline

Ordered as the light travels. Where a step matches what we already do
(`grain_formation`, crystal part in log exposure, two crystal sizes), the
note is a calibration target, not a rewrite.

1. **Work in film millimetres.** Short side = 24 mm (35 mm). One formation
   pixel = 24/H mm. Choose H so its Nyquist ≈ system MTF10: 2·MTF10·24 gives
   **H ≈ 2400 (disposable) to 3600 (good compact)**. Our frameHeight values
   (2200–4600) are in range. Downsample with an area or Lanczos prefilter;
   bring the result back up with a smooth B-spline or bicubic, not Lanczos,
   which would re-sharpen.
2. **Optics and emulsion blur in linear light, MTF-shaped, not one
   Gaussian.**
   - **Shape:** a single Gaussian with the same MTF50 keeps only 6% at 2×f50
     and 0.2% at 3×f50, against 20% and 10% for film. Detail goes
     "out-of-focus mushy" instead of soft-but-present.
   - **Fit:** the Lorentzian is matched within 0.02 by
     **0.38·G(σ = 0.085/f50) + 0.62·G(σ = 0.26/f50)** (σ in mm, f50 in
     c/mm) *(derived, least-squares)*. In pixels: σpx = s·H/(24·f50).
   - **Which f50:** the lens × film system, e.g. 21 c/mm for the plastic
     lens. Use per-channel f50 for colour film (red softest on Portra and
     Ektar, blue on 500T). The plastic lens also needs lower contrast and
     flare veil, not just blur.
3. **Desharpening comes mostly for free.** Phone sharpening (radius 1–2 px)
   peaks at 0.25–0.5 cy/px. That lies far above a 0.2 cy/px system MTF50,
   where the step-2 filter is already <0.1, so the step-2 blur removes most
   of it. What survives is wide halos from local tone mapping. An optional
   fix is a de-halo clamp: limit each pixel to the min/max of a slightly
   blurred neighbourhood around strong edges. This is my suggestion; I found
   no source for it.
4. **Negative density per layer, then grain *as* the image.** Keep formation
   for all stocks, with λ from local density (Nutting) and two crystal
   populations: few large fast grains and many small slow ones.
   - **Toe peak:** the fast population supplies most of the density in the
     first 1–1.5 stops above the toe. That reproduces the 500T granularity
     peak and the clumpy, discrete shadows.
   - **Calibration:** layer amplitudes in density B ≈ 2–3× G ≈ R for cine
     and Portra-like stocks, before inversion.
   - **Viewfinder:** stay Zhang-style. Precomputed Gaussian-texture plates
     whose amplitude comes from p(1−p) and whose correlation width narrows
     with density. Blend 2–3 plates by density instead of one plate scaled
     by tone.
5. **Adjacency (DIR) in density, after grain.**
   - **Filter:** an unsharp mask with σ ≈ 15–25 µm and gain 0.1–0.2. That
     gives the 105–115% bump at 8–20 c/mm (Portra / Ektar), ~25% for Velvia,
     none for 500T.
   - **Why after grain:** it sharpens edges without adding sub-grain detail.
6. **Colour coupling.** Generate independent layer fields, then let the
   inversion/print matrix mix them. Clamp the final chroma grain to ~20–40%
   of luma grain (a shared component of 60–80%). The current "mostly shared"
   is right.
7. **Scan stage (optional per "lab").** Apply sinc³ at the lab pitch
   (2000 × 3000), then either Noritsu-style sharpening
   (k ≈ 0.3–0.6, R = 1) or Frontier-style grain smoothing. Sharpen *after*
   grain so it acts on grain. This also explains reference scans whose grain
   is crisper than film alone predicts.
8. **Amplitude sanity check** *(derived)*.
   - **Selwyn scaling:** σ_pixel = (RMS/1000)·√(A48/Apx), with
     A48 = 1810 µm². The factor is 3.5 at 12 µm, 5.3 at 8 µm, 7.1 at 6 µm,
     saturating once pixels shrink below the ~10–20 µm clusters.
   - **Portra-like neg, RMS ≈ 4, 2000 px scan (12 µm):** σD ≈ 0.014. Divided
     by neg gamma 0.57 that is ≈0.025 log10 exposure (≈0.08 stop).
   - **On screen:** with print contrast ~1.5, display σ at mid-grey ≈ 0.018.
     Our calibrated 0.02–0.034 for Portra scans is the same order; the rest is
     scanner noise and sharpening.
   - **Tri-X (RMS 17, gamma ≈ 0.65):** ≈0.09 log10, 3–4× Portra 400.
   - **Velvia (RMS 9, gamma ≈ 1.7):** ≈0.019 log10.
9. **Scale grain with viewing magnification.** Visible σ grows about linearly
   with enlargement, matching PGI's +22–30 per doubling. Preview and small
   exports should get proportionally weaker and finer grain. We already do
   this with `grainTexel`.

## Gaps

No instant-film granularity or MTF data turned up. I did not get the full
text of Zhang 2023 (paywalled; the patent PDF is image-only). I also found
nothing published on undoing ISP sharpening. The web-search budget ran out
before those leads could be chased, and they are worth a follow-up.

## Sources

1. https://asset.fujifilm.com/www/ca/files/2020-04/9cdee030ab7fc76bbcfddbcd38650038/ProfessionalFilmDataGuide.pdf: Fujifilm Professional Data Guide: RMS and resolving power per stock, RMS method, 1/R system rule.
2. https://www.kodak.com/content/products-brochures/Film/VISION3-500T-Color-Negative-Film-7219-TECHNICAL-DATA.pdf: Vision3 500T: per-layer rms granularity vs exposure, MTF.
3. https://www.kodak.com/content/products-brochures/motion-picture/KODAK-VISION3-500T-5219-7219-brochure.pdf: 500T brochure, granularity reading method.
4. https://www.freestylephoto.com/static/pdf/product_pdf/kodak/e4050_Kodak_Portra_400.pdf: Portra 400 E-4050: PGI table, MTF curves.
5. https://www.kodakprofessional.com/sites/default/files/2025-07/e4046.pdf: Ektar 100 E-4046: PGI, MTF.
6. https://www.freestylephoto.com/static/pdf/product_pdf/kodak/e4040_Kodak_Portra_800.pdf: Portra 800 E-4040: PGI.
7. https://kodakprofessional.com/sites/default/files/wysiwyg/film/f4017_trix_320400.pdf: Tri-X F-4017: RMS 17, measuring conditions.
8. https://125px.com/docs/unsorted/kodak/f4016.pdf: T-Max F-4016: RMS 8/10, resolving power.
9. https://www.cacreeks.com/films.htm: compiled RMS, resolution and PGI table across stocks.
10. https://petapixel.com/2026/08/14/the-excellent-kodak-ultramax-400-is-an-unfortunate-victim-of-bad-branding/: UltraMax 400 PGI 44 vs Portra 400 37 (search snippet).
11. https://cool.culturalheritage.org/videopreservation/library/film_grain_resolution_and_perception_v24.pdf: Vitale: dye cloud and grain-cluster sizes, grain vs resolution scales.
12. https://en.wikipedia.org/wiki/Film_grain: RMS and Selwyn granularity definitions, FGO, AV1 at Netflix.
13. https://patents.google.com/patent/US5629769A/en: Kodak grain ruler: Wiener spectra per channel, Bartleson graininess formula.
14. https://data.epo.org/gpi/EP0660591A2: dye-layer grain noise independent; cross-correlation from scanner crosstalk.
15. https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/5935767: fast/slow sub-emulsions, DIR couplers and granularity (search snippet).
16. https://www.ipol.im/pub/art/2017/192/article.pdf: Newson et al. IPOL: Boolean model algorithm, λ(u), parameters, timings.
17. https://diglib.eg.org:443/handle/10.1111/cgf13159: Newson et al. CGF 2017: resolution-free stochastic grain model.
18. https://link.springer.com/chapter/10.1007/978-3-319-58771-4_16: Newson et al. LNCS: mean/covariance of the grain model, Gaussian synthesis.
19. https://hal.archives-ouvertes.fr/hal-01494123/en: same analysis paper on HAL.
20. https://history.siggraph.org/?p=132288: Zhang et al. 2023 abstract (analytic real-time Boolean grain).
21. https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/12705810: Zhang patent: 10⁶× speed-up, constant-radius and homogeneity limits.
22. https://norkin.org/pdf/DCC_2018_AV1_film_grain.pdf: AV1 film grain paper: AR model, scaling function, block synthesis.
23. https://norkin.org/research/film_grain/: AV1 grain overview, chroma-from-luma, estimation.
24. https://ffmpeg.org/doxygen/7.1/film__grain__params_8h_source.html: AV1/H.274 grain parameter structures.
25. https://arxiv.org/pdf/2008.06091: AV1 technical overview, film grain section.
26. https://arxiv.org/pdf/2402.00622: VVC grain toolchain: RDD 5 frequency model, 13×13 patterns, 8×8 blocks.
27. https://pub.smpte.org/doc/rdd5/20060306-pub/rdd05-2006.pdf: SMPTE RDD 5 film grain technology spec.
28. https://code.videolan.org/videolan/libplacebo/-/merge_requests/178: libplacebo GPU AV1/H.274 grain shaders.
29. https://yedlin.net/NerdyFilmTechStuff/OnFilmGrainEmulation.html: Yedlin: model vs scanned plates, repetition, perceptual target.
30. https://www.yedlin.net/NerdyFilmTechStuff/RepliesToResDemoInquiries.html: Yedlin: real resolution, print chain losses.
31. https://innovative-production.com/production/production-headlines/yedlin-polygon-film-v-digital/: Yedlin avoids scanned grain loops (secondary).
32. https://blog.dehancer.com/articles/how-does-film-grain-work-in-dehancer-ofx-plugin/: Dehancer: procedural granules, density, print simulation.
33. https://www.dehancer.com/learn/article/grain: Dehancer: image consists of grain; Film Resolution vs grain size.
34. https://tarpon-apple-f3n2.squarespace.com/blog/advanced-grain-profiling-and-compositing: per-exposure grain plates, desaturate Newson colour grain, pre-LUT placement.
35. https://videovillage.com/learn/filmbox/full-guide/negative/grain: Filmbox grain controls (density-mapped, roughness, streaks).
36. https://docs.rs/crate/agx-photo/0.2.0/source/src/adjust/grain.md: open-source grain: shared and per-channel fields, additive→multiplicative.
37. https://github.com/mattdesl/glsl-film-grain: typical GLSL noise grain with a soft-light blend (overlay baseline).
38. https://www.normankoren.com/Tutorials/MTF1A.html: film and lens MTF models, MTF50 per stock, adjacency boost.
39. https://www.normankoren.com/Tutorials/MTF2.html: scanner sinc³ MTF, sharpening MTF, halos, grain amplification.
40. https://www.normankoren.com/Tutorials/Scan8000.html: 4000 vs 8000 dpi: detail and aliasing.
41. https://www.imatest.com/docs/sharpening/: sharpening and USM MTF formulas, oversharpening metric, halo radius signatures.
42. https://clarkvision.com/articles/film.vs.digital.summary1/: 35 mm film ≈ 10–16 MP (Velvia), ~7 MP (Provia 100).
43. https://patents.google.com/patent/US4758852A/en: Fuji single-use camera: lens MTF 0.47–0.73 at 20 lp/mm, 25.6 mm plastic lens.
44. https://www.35mmc.com/?p=74527: single-element plastic meniscus lens: uniform blur, low contrast, flare, CA.
45. https://www.kfconcept.com/blog/disposable-camera-comparison: disposable camera focal lengths, apertures, shutter speeds.
46. https://luckybox.substack.com/p/mini-deep-dive-the-noritsu-hs-1800: Noritsu HS-1800 35 mm scan sizes and dpi.
47. https://statefilm.helpscoutdocs.com/article/10-scan-sizes: lab scan tiers (3000×2000, 6500×4250).
48. https://carmencitafilmlab.com/?p=35292: Frontier vs Noritsu: grain suppression vs sharper grain.
49. https://ntphotoworks.com/resolution-revelation/: lab vs drum scan: pixel count is not definition.
50. https://www.photo.net/discuss/threads/grain-aliasing-when-drum-scanning-newer-iso-100-color-neg-film.397556/: grain aliasing near grain-pitch sampling (search snippet; page 403).
