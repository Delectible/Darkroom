# Film-emulation engines and optics: research notes

Research survey, Dec 2026. Covers how complete film engines are built (open and commercial), halation and bloom in depth, cheap-lens optics, and what this means for a phone GPU engine. Numbers come from source code where it could be read (spektrafilm, vkdt). Elsewhere they come from manuals. Brand names appear here only as research references. They must not go into the app.

## 1. Open-source engines

### spektrafilm (formerly agx-emulsion), the reference model
- **What it is:** Andrea Volpato's Python spectral simulation. It is the "reference implementation" that vkdt, darktable, ART, an OFX plugin and a Rust port all follow. It went through rapid API churn and the history was squashed in May 2026.
- **Pipeline (from `runtime/pipeline.py`):** a tap-based node list. The taps are `RGB_IN → RGB_PRE → LOG_E_FILM → CMY_FILM → (LOG_E_PRINT → CMY_PRINT) → RGB_OUT`. A slide, or "scan the film", simply skips the two print nodes. Negative, positive and B&W all run the same code with different data.
- **Expose stage, in order:** spectral upsampling of RGB (`hanatos2025` sigmoid tables), camera EV, highlight boost, diffusion filter, lens blur, scatter, then halation. The result goes to `log10`.
- **Develop stage:** per-layer density curves, DIR couplers, then grain on density.
- **Print stage:** enlarger with Y/M filtration (Kodak CC units) and optional preflash, then the paper curves. The scan stage adds a gamut compressor (OkLCh), unsharp mask (0.7, 0.7) and viewing glare.
- **Data:** each profile comes from manufacturer datasheets. It holds per-layer log spectral sensitivity, log-exposure→density curves, and dye spectra (min and mid). Masking couplers are modelled as negative absorption, which produces the orange base. Profile tags are `type` negative|positive, `support` film|paper, `use` still|cine, `antihalation` strong|weak|no, and `channel_model` color|bw.
- **Halation model (`model/diffusion.py`):**
  - **Scatter:** E1 = (1−s)E0 + s[(1−w)·G(σc)E0 + w·Exp(λt)E0]. Defaults are core σc = (2.2, 2.0, 1.6) µm, tail λt ≈ 9.3–9.7 µm and tail weight 0.65–0.78.
  - **Halation:** E2 = E1 + a·Σk ρ^(k−1)/Σρ · G(σh·√k)·E1, then renormalised by /(1+a). Defaults are N = 3 bounces and ρ = 0.5.
  - **σh** is set by the base: still film (triacetate, 120–140 µm thick) uses 65 µm; cine film (PET, 95–125 µm) uses 50 µm.
  - **Strength (R, G, B)** is set by the anti-halation layer: strong 0.015/0.005/0; weak 0.08/0.02/0; none (remjet removed) 0.30/0.10/0.015.
  - The code comments give the physical first-bounce ranges: strong a₁ᴿ ≈ 0.005–0.02, weak 0.02–0.08, none 0.08–0.25.
- **DIR couplers:** same-layer gammas ≈ 0.27–0.34 and inter-layer ≈ 0.15–0.36. Spread is 20 µm, plus a 200 µm exponential tail at 6% weight. Slide stocks get much lower values, e.g. a Velvia-type stock at 0.05–0.11.
- **Grain:** a Poisson-binomial particle model per layer and sublayer. Particle area is 0.2 µm² with scale (1.6, 1.6, 3.2). Uniformity is ≈ 0.97–0.99. Blur is 0.65 px, plus 1 µm dye clouds and lognormal "micro-structure" clumping.
- **Diffusion filters:** four families, each a core+halo+bloom sum of 2D exponentials. The bloom approximates a power-law tail r^−α (α 2.5–3.5). Example, pro-mist: λ = 14 / 150 / 650 µm with weights 0.28 / 0.42 / 0.30. A warmth term pushes R to the outer halo and B to the inner, conserving energy.
- **Performance:** about 10 s for 6 MP on a laptop CPU. Full-res export is "very slow".
- **LUT export:** `spektrafilm-lut` writes 1- to 4-LUT topologies as `.cube`, `.3dl` or Hald PNG, with an optional OCIO config. Spatial effects are switched off in LUT mode (`lut_mode`).
- **Licence (decides what we may use):**
  - Code is GPLv3. The author also claims that "directly inspired" works must be open, a claim that goes beyond what the GPL normally covers.
  - Profiles are CC BY-SA 4.0.
  - Exported LUTs carry a custom licence: commercial use allowed, resale not.
  - **Treat the code as off-limits for this app. Re-derive the physics from datasheets and papers instead.** The numbers above are physical priors, not code.

### vkdt `filmsim`: the GPU port (GLSL compute, BSD-2)
- **Stock data:** one LUT texture with three 256-wide rows per stock: log sensitivity, dye density, and a parametric density-curve model. Papers follow the films in the same texture. A mono stock replicates its sensitivity across RGB and uses one dye channel.
- **Spectral upsampling:** a 192·9 × 192·9 texture built for hardware bilinear filtering.
- **Pass graph (`main.c`):**
  - The fast path is `setup → fast`: one full-res dispatch doing expose, develop and finish when couplers and halation are off.
  - The full path is `dirlut → setup → expose → [coupler blur] → halin → scatter (core + 3 tails, ≈1.9/5/14/26 µm) → N halation blurs (σ·√(k+1), independent, max 6) → halout`.
- **Halation compositing:** `halout` adds hs·hal to exposure and divides by (1+hs). It suppresses midtones with hs = base·2^(−g·mids/(ε+0.01x²)), where x is the summed RGB of the halation buffer.
- **Defaults:** radius 65 µm, 3 bounces, decay 0.5, scatter 0.2, coupler radius 20 µm.
- **Grain:** replaced with a cheaper model "for efficiency". Each layer has three sublayers, and particles are 0.2–2 µm across.
- **Lesson:** a pixel-local fast path plus a few blurs makes the full spectral film model interactive on a GPU.

### darktable `spektrafilm` (dt 5.8, OpenCL)
- **Data:** a native port that reads a data pack (`spectra_lut.f32`, shape 192×192×81).
- **Physical scale:** a **Format** preset (half-frame, 35 mm, 6×6, …, Super 8, 16 mm, IMAX, or custom long edge in mm) sets the physical scale of grain, scatter, halation, diffusion and DIR spread. This is the right abstraction for "camera format".
- **Tabs and controls:** Film / Print / Grain / Halation / Scanner.
- **Push/pull:** ±1 stop changes development contrast by about 15%.
- **Halation by stock:** consumer stocks glow about **5× more** than Portra-, Ektar- or Vision3-type stocks.
- **Highlight boost:** acts before spreading, so clipped sources still feed halation and diffusion.
- **Performance:** "near-instant" on a mid-range desktop GPU.

### Other open tools
- **ART:** runs spektrafilm as an external script that bakes a CLUT. No grain or halation is in the LUT; grain is ART's separate noise tool.
- **Filmulator (GPLv3):** simulates developer depletion and diffusion. About 12 iterations of grain growth and developer consumption alternate with a reservoir exchange, with agitation halfway through.
  - "Drama" sets the reservoir diffusion. "Film area" sets the lateral blur radius, later done with IIR two-pass filters.
  - It gives highlight compression and local contrast without halos. This is the same idea as DIR couplers and developer exhaustion.
- **RawTherapee / G'MIC:** 3D HaldCLUTs only. Level 12 (1728²) has "no visual loss". There is no spatial modelling.
- **flim (AGPL-3.0):** log2 shaper over [−10, 10] followed by a 3D LUT (`.spi3d`). There is a Shadertoy GLSL port.
- **Nuke Grain:** per-channel size and irregularity, with presets from Kodak 2K scans. F_ReGrain samples a grain-vs-luminance response curve.
- **Blender:** the Glare "Bloom" mode (4.2) is EEVEE's mip-chain bloom, much faster than "Fog Glow", which is the convolution version.
- **libplacebo/mpv:** AV1 and H.274 grain synthesis as compute or fragment shaders. AV1 uses an autoregressive grain template plus a piecewise-linear intensity→amplitude LUT (up to 14 luma points), with 32×32 patches taken from a 64×64 template.

### Academic work
- **Particle grain:** Newson et al. 2017 (IPOL; CGF) use a Boolean disc model rendered by Monte Carlo. It works at any resolution but is slow.
- **Analytic grain:** Zhang et al. (TOG 2023) derive the grain statistics analytically from that model. They report a 10⁶× speed-up, real-time when single grains aren't visible, plus parameter estimation from scans.
- **Neural:**
  - CNN emulation of a remjet-free tungsten stock (2024): colour was fine and grain weak, and it produced **no halation**.
  - FilmSet (IJCAI 2023): 5,285 images.
  - ProMist-5K (2026): 20k pairs built from six Gaussian layers in scene-linear.
  - Deep Analog (2026): predicts a 3D LUT from one reference frame, plus a physics grain/halation renderer. The colour path takes 5.2 ms at 1080p.
- **Takeaway:** neural methods learn colour; spatial effects still have to be modelled.

## 2. Commercial engines (documented designs)

- **Dehancer** (OFX manual, 2023): the tool order follows the analogue chain.
  - **Order:** Input (camera profile, exposure/WB comp, defringe) → Film profile (push/pull) → Film Developer (contrast, gamma, colour separation, colour boost) → **Film Compression** → Expand (black/white points) → Print medium (linear, Cineon, 2383, 3513, Endura) → print settings → CMY colour head and toning → Grain → Halation → Bloom → Film Damage → Vignette → Breath → Gate Weave → Total Impact.
  - **Film profiles:** shot at −2, 0 and +2 EV and interpolated, lit at 5300 K (daylight) or 3200 K (tungsten). They are optically printed to paper, scanned, then fitted with a proprietary non-linear model into LUTs.
  - **Film Compression:** a highlight shoulder with a white point of 50–120 and a "colour density" setting: 0 gives negative-like desaturated highlights, 100 gives slide-like ones.
  - **Grain:** profiles for 8, 16, 35 and 65 mm × ISO 50/250/500. It comes in negative (more grain in highlights) and positive types. "Film Resolution" softens detail down to grain size.
  - **Halation:** 8 profiles, each with a "No Remjet" variant. Controls are a source threshold, background gain, smoothness (large vs point sources), local/global diffusion, amplify (shifts toward yellow), and hue (green-layer sensitivity: 0 = red, 50 = orange at edges).
  - **Bloom:** a threshold that starts around 50% luminance, a "Details" setting (point vs large sources), and "Save Lights" to stop sources clipping.
  - **Other tools:** Breath (exposure, contrast and colour fluctuation over N frames), damage (dust, hairs, scratches, white/black ratio, period), and **LUT export at 17³ or 33³ with all spatial effects excluded**.
- **Resolve Film Look Creator:** base look → exposure, contrast, highlights, fade → saturation, richness, skin bias → split tone → halation → bloom → grain → flicker → gate weave → film gate. There are three blends: look, colour, and effects. A "3D LUT compatible" switch strips anything a LUT can't hold.
- **Genesis (Cullen Kelly):** negative → printer points → print. Its halation follows Yedlin's model, edge-selective and contrast-dependent rather than an orange bloom.
- **Yedlin's display-prep demo:** treats the "film look" as four separable parts: colour rendition, grain, halation, gate weave.
- **FilmConvert Nitrate:** one transform per camera and picture profile × stock (19 stocks, 100+ camera packs). It works in log. Grain is from 6K ArriScan scans and is modulated by image colour and exposure.
- **Filmbox:** grade in log before it. Halation is amber with a "radius" control and an "aura" second scale. Grain is mapped to negative density.
- **Fujifilm in-camera:** a fixed simulation, then parameters: DR 100/200/400, tone curve H/S, colour, Colour Chrome (OFF/WEAK/STRONG, plus a blue-only variant), grain roughness × size, clarity, and WB shift. "Recipes" are just saved parameter sets.
- **Leica Looks:** named colour presets, applied at capture or later in edit without touching the RAW.
- **VSCO and RNI:** profiles measured on real film, VSCO with over- and under-exposure brackets so exposure "character" is part of the profile.

## 3. Halation and bloom

- **Physics:** light passes the emulsion, reflects off the base back (and off the pressure plate in still cameras), and re-exposes from behind.
  - The red layer is deepest, so halation is red. Strong sources also reach green, which shifts it to **orange near the source and red further out**.
  - Cine film has remjet. A remjet-removed tungsten stock is the classic strong halation; ECN-2 processing removes the remjet.
- **Light source:** incandescent light gives strong halation; LEDs with little red give weak halation. A physical engine gets this for free by feeding halation from the **red-layer exposure**, not luminance.
- **Linear vs threshold:** spektrafilm and vkdt add halation **linearly in exposure** before the characteristic curve. The toe and shoulder then hide it except around bright sources on dark ground. Dehancer and Resolve use thresholds and masks, which is an artistic shortcut.
  - Phone images clip, so a **highlight boost** that reconstructs pre-clip energy above about 4 EV over mid-grey is needed first.
- **Radius vs format:** σ is fixed in µm, so relative size scales with 1/format. 16 mm glows more than 35 mm, which glows more than 65 mm (Dehancer; darktable's format scaling).
  - At 35 mm (36 mm across), a 4032-px image has 8.9 µm/px, so σ = 65 µm ≈ 7.3 px, with bounces at ≈ 10.3 and 12.6 px.
  - For a 1080-px preview it is ≈ 2 px.
  - Half-frame: ×1.5 relative size. Super 8 (≈ 5.8 mm): ≈ ×6.
- **Bloom** (lens and emulsion scatter): a heavy-tailed PSF. A sum of exponentials or Gaussians over scales of about 15 µm to 1 mm reproduces mist and glow filters (spektrafilm values above).
- **GPU implementations:**
  - **Mip-chain bloom** (Jimenez, CoD AW 2014): a 13-tap downsample with a Karis average on the first level, a 3×3 tent upsample, 5–6 mips, no threshold, mixed in at about 0.04.
  - **Dual filter** (Bjørge, SIGGRAPH 2015): 4 down + 4 up passes, about 7% of the bandwidth of naive sampling and under half of Kawase, fastest on Mali. ARM reports 14× faster than Gaussian at 1080p.
  - **Unreal "Gaussian sum":** 6 levels from ½ to 1/64 resolution, each with its own size **and tint**.
  - **Halation itself** needs only σ√1–√3, i.e. about 7–13 px at full res. One separable blur at ¼ res, or two mip levels, is enough.

## 4. Lens optics (cheap cameras)

- **Vignetting:**
  - Natural falloff is ≈ cos⁴θ (about 39% corner illumination at a 75° field of view), but real lenses deviate; Goldman 2005 fits a polynomial in r.
  - Optical vignetting shrinks when stopped down; natural vignetting does not.
  - Phone ISPs correct lens shading, so the input is flat and we must add vignetting ourselves.
  - Simple fixed f/11 meniscus disposables vignette only mildly.
- **Veiling glare:** stray light lifts blacks.
  - Imatest measures 0.29–0.63% for coated DSLR lenses at f/8 (a 1991 zoom is worst) and about 0.88% for a compact.
  - Reflection per air-glass surface: about 4% uncoated, 1–2% single-coated, 0.2–0.5% multicoated. The number of secondary paths grows as n(n−1)/2 over the components.
  - McCann and Rizzi: glare caps the usable scene range to about 25:1 at the film plane in severe scenes.
- **Old-lens glow:** under-corrected spherical aberration plus single or no coating gives a halo round highlights and lower contrast wide open. It is gone by about f/4–5.6, and the ghosts come out warm on gold single coats.
- **Cheap flare model:** veil = g·(a·mean(L) + b·blur_huge(L)). Take blur_huge from the 1/32–1/64 mip of the bloom chain. Use g ≈ 0.003 for modern optics, 0.01–0.03 for plastic or uncoated lenses, and lift the far mips for a "wide veil". It costs nothing because the bloom pyramid already exists.

## 5. Architecture lessons

1. **Taps, not code paths.** Every stock type is one topology with a few named data boundaries: RGB → log E (film) → density → [log E (print) → density] → output. A slide, instant or B&W stock skips or swaps stages through profile **data and tags**. It needs no new shader.
2. **LUT sandwich.** Everything per-pixel goes into textures: 1D curves per layer, a 3D LUT for density→output (print + scan + gamut). Spatial stages (halation, couplers, grain) run on 3-channel images *between* the LUTs. This is how spektrafilm's taps and vkdt's fast/full split work, and why Dehancer and Resolve LUT exports drop spatial effects.
3. **Physical units.** Every radius is in µm on the negative, and the format (frame long edge in mm) converts it to pixels. This gives one setting for 110, half-frame, 35 mm and 6×7.
4. **Stock tags drive priors.** Antihalation strong/weak/none, base still/cine, negative/positive and colour/B&W seed the halation, coupler and print defaults. User sliders are multipliers around 1.0 (darktable: "1.0 = film").
5. **Format-keyed tool profiles** (Dehancer's 8/16/35/65 mm presets for grain, halation, bloom, damage, breath, weave) are a good UI layer over physical parameters.
6. **Energy conservation.** Scatter and diffusion are mixtures normalised to 1; halation is renormalised by 1/(1+a). This avoids brightness drift between stocks.

## 6. Recommended choices for our GPU engine

- **Order** (scene-linear in, display out):
  - (1) linearise and white-balance;
  - (2) highlight boost above about +4 EV;
  - (3) camera optics: vignette (multiply), lens glow or diffusion (energy-preserving pyramid), veiling glare (add a mip-based veil);
  - (4) film exposure: 3×3 or spectral-fit matrix into layer exposures;
  - (5) scatter and halation, added linearly per layer, fed from red-layer exposure, √k-spaced Gaussians from one ¼-res pyramid;
  - (6) optional DIR couplers: a blurred density of about 20 µm feeding back into log E;
  - (7) per-layer characteristic-curve 1D LUTs (push/pull = gamma and offset);
  - (8) grain on density, with AV1-style amplitude-vs-density LUTs and a tileable blue-noise or analytic-Boolean texture whose size is in µm;
  - (9) print and scan as one 33³ or 65³ 3D LUT per stock and paper (identity-skip for slide, instant and B&W reversal);
  - (10) output.
- **Halation numbers to start from:** σ = 65 µm (still) or 50 µm (cine); 3 bounces, decay 0.5. Strength R/G/B: 0.015/0.005/0 for modern stocks, ~0.08/0.02/0 for older consumer stocks, 0.3/0.1/0.015 for remjet-removed. Bounce tints: inner bounce orange, outer red.
- **Bloom and glow:** one shared dual-filter mip chain (5–6 levels, fp16 or R11G11B10). Per-level weights and tints give halation, lens glow and veil from the same pyramid. Karis-average the first downsample to stop sparkle.
- **Keep the per-pixel parts in LUT textures** so one "uber" fragment shader serves every stock. Stock and paper data go in one atlas, vkdt-style.
- **Live preview:** run spatial passes at preview resolution with µm→px scaling so the look matches the full-res capture.

## Sources

1. https://github.com/andreavolpato/spektrafilm — spektrafilm README: pipeline, parameters, licence, LUT export, performance.
2. https://github.com/andreavolpato/spektrafilm/blob/main/src/spektrafilm/model/diffusion.py — halation, scatter and diffusion-filter equations and kernel values.
3. https://github.com/andreavolpato/spektrafilm/blob/main/src/spektrafilm/runtime/params_schema.py — default grain, halation, DIR and glare parameters.
4. https://github.com/andreavolpato/spektrafilm/blob/main/src/spektrafilm/runtime/params_builder.py — halation presets by base and antihalation, and stock overrides.
5. https://github.com/andreavolpato/spektrafilm/blob/main/src/spektrafilm/runtime/topology.py — tap and node dispatcher design.
6. https://github.com/andreavolpato/spektrafilm/blob/main/src/spektrafilm/model/grain.py — Poisson-binomial grain model.
7. https://docs.darktable.org/usermanual/development/en/module-reference/processing-modules/spektrafilm/ — darktable module: tabs, format scaling, halation 5× for consumer stocks.
8. https://discuss.pixls.us/t/spektrafilm-darktable-module-implementation-discussion/58744 — darktable OpenCL port, data-pack layout.
9. https://raw.githubusercontent.com/hanatos/vkdt/master/src/pipe/modules/filmsim/readme.md — vkdt filmsim parameters, LUT layout, grain model.
10. https://raw.githubusercontent.com/hanatos/vkdt/master/src/pipe/modules/filmsim/main.c — vkdt pass graph (fast vs full path, blur schedule).
11. https://raw.githubusercontent.com/hanatos/vkdt/master/src/pipe/modules/filmsim/halation.glsl — halation compositing and midtone suppression.
12. https://raw.githubusercontent.com/hanatos/vkdt/master/src/pipe/modules/filmsim/params — vkdt default values.
13. https://github.com/hanatos/vkdt — vkdt project, BSD-2 licence.
14. https://discuss.pixls.us/t/spectral-film-simulations-from-scratch/48209 — origin thread of agx-emulsion; vkdt port discussion.
15. https://discuss.pixls.us/t/spektrafilm-tech-discussions/57512 — spectral upsampling (hanatos2025), skin-tone error estimates.
16. https://discuss.pixls.us/t/example-node-graph-for-filmsim-in-vkdt/51166 — vkdt filmsim input must be scene-linear.
17. https://art.pixls.us/AgXEmulsionLutHowto — ART integration via a LUT script.
18. https://discuss.pixls.us/t/spectral-film-simulations-in-art/48442 — ART CLUT approach, no grain in the LUT.
19. https://github.com/CarVac/filmulator-gui/wiki — Filmulator concept: developer depletion and diffusion.
20. https://discuss.pixls.us/t/filmulator-algorithm-in-other-editors/1033/20 — Filmulator iteration loop and controls.
21. https://rawpedia.rawtherapee.com/Film_Simulation — RawTherapee HaldCLUT film simulation, level 12.
22. https://github.com/bean-mhm/flim — flim: log shaper plus 3D LUT, AGPL, Shadertoy port.
23. https://learn.foundry.com/nuke/content/reference_guide/draw_nodes/grain.html — Nuke Grain: per-channel grain with scanned-stock presets.
24. https://learn.foundry.com/nuke/content/furnacecore/regrain_parameters.html — F_ReGrain luminance response sampling.
25. https://docs.blender.org/manual/en/latest/compositing/types/filter/glare.html — Blender Glare: Bloom vs Fog Glow.
26. https://devtalk.blender.org/t/real-time-compositor-feedback-and-discussion/25018/537 — Blender Bloom on CPU/GPU, modelled on EEVEE.
27. https://github.com/plexinc/libplacebo — libplacebo AV1/H.274 GPU grain synthesis.
28. https://norkin.org/research/film_grain/ — AV1 film grain: AR model and piecewise intensity scaling.
29. https://ffmpeg.org/doxygen/7.0/structAVFilmGrainAOMParams.html — AV1 grain parameter limits (14 luma points).
30. https://www.ipol.im/pub/art/2017/192 — Newson et al., Realistic Film Grain Rendering (Boolean model).
31. https://diglib.eg.org:443/handle/10.1111/cgf13159 — Newson et al., resolution-independent stochastic grain (CGF 2017).
32. https://history.siggraph.org/?p=132288 — Zhang et al., Film Grain Rendering and Parameter Estimation (TOG 2023).
33. https://arxiv.org/abs/2411.15967 — CNNs for digital-to-film style transfer; no halation learned.
34. https://arxiv.org/pdf/2301.08880 — FilmSet dataset (IJCAI 2023).
35. https://arxiv.org/html/2601.19295v1 — ProMist-5K diffusion-filter dataset and six-layer model.
36. https://arxiv.org/abs/2608.14702 — Deep Analog: reference-conditioned 3D LUTs plus grain/halation renderer.
37. https://cdn-files.dehancer.com/71275f09-e1d9-435a-a155-70b24357f9b6_Dehancer+OFX+Plugin+Quick+Guide.pdf — Dehancer manual: every tool, order, ranges, LUT export.
38. https://blog.dehancer.com/articles/halation/ — Dehancer halation physics and controls.
39. https://www.dehancer.com/learn/articles/bloom-how-it-works — Dehancer bloom causes and controls.
40. https://blog.dehancer.com/articles/how-we-build-film-profiles/ — Dehancer profiling: 3 exposures, optical print, scan, non-linear fit.
41. https://blog.dehancer.com/articles/separate-plugins/ — Dehancer node order for separate bloom, halation and grain.
42. https://filmconvert.com/nitrate — FilmConvert Nitrate: camera-specific profiles, grain.
43. https://www.provideocoalition.com/in-depth-look-filmconvert-nitrate/ — Nitrate method and 6K scanned grain.
44. https://videovillage.com/learn/filmbox-looks/full-guide/grading — Filmbox workflow, halation and grain controls.
45. https://mixinglight.com/color-grading-tutorials/deep-dive-cullen-kelly-genesis-plugin/ — Genesis plugin overview.
46. https://www.provideocoalition.com/review-genesis-film-emulation-plugin/ — Genesis halation after Yedlin's model.
47. https://davinciresolveclub.com/davinci-resolve-film-look-creator.md — Resolve Film Look Creator parameters and blends.
48. https://mixinglight.com/color-grading-tutorials/film-look-creator-resolvefx-overview-workflow/ — Film Look Creator section order.
49. https://www.yedlin.net/DisplayPrepDemo/ — Yedlin display-prep demo: the look as separable parts.
50. https://fujifilm-x.com/en-gb/learning-centre/color-chrome-and-film-grain-effects — Fujifilm Colour Chrome and Grain Effect.
51. https://www.fujifilm-x.com/en-gb/learning-centre/make-your-own-film-simulation-recipe — Fujifilm recipe parameters.
52. https://leica-camera.com/en-US/photography/leica-apps/leica-lux — Leica LUX Looks.
53. https://apps.apple.com/us/story/id1445632852 — VSCO imaging lab story.
54. https://reallyniceimages.com/ — RNI film profiles.
55. https://blog.dehancer.com/articles/modern-motion-picture-color-negative-films/ — cine negative and remjet context.
56. https://www.wikipedia.org/wiki/Remjet — anti-halation backing (remjet).
57. https://www.wikipedia.org/wiki/Cinestill — remjet-removed cine stock, red halation.
58. https://www.kodak.com/content/products-brochures/Film/VISION3-500T-Color-Negative-Film-7219-TECHNICAL-DATA.pdf — cine stock datasheet (MTF, granularity).
59. https://www.iryoku.com/next-generation-post-processing-in-call-of-duty-advanced-warfare/ — Jimenez mip-chain bloom (SIGGRAPH 2014).
60. https://learnopengl.com/Guest-Articles/2022/Phys.-Based-Bloom — 13-tap / tent bloom with weights and Karis average.
61. https://community.arm.com/cfs-file/__key/communityserver-blogs-components-weblogfiles/00-00-00-20-66/siggraph2015_2D00_mmg_2D00_marius_2D00_notes.pdf — Bjørge dual filter: passes, bandwidth, Mali timings.
62. https://developer.arm.com/community/arm-community-blogs/b/mobile-graphics-and-gaming-blog/posts/post-processing-effects-on-mobile-optimization-and-alternatives — mobile bloom: dual filtering 14×, R8 bandwidth.
63. https://blog.frost.kiwi/dual-kawase/ — interactive explainer of box, Gaussian, Kawase and dual Kawase.
64. https://www.intel.com/content/www/us/en/developer/videos/improving-real-time-gpu-based-image-blur-algorithms-kawase-blur-and-moving-box-averages.html — Kawase blur origin (GDC 2003).
65. https://dev.epicgames.com/documentation/en-us/unreal-engine/bloom-in-unreal-engine — Unreal 6-level Gaussian-sum bloom with tints; FFT bloom.
66. https://en-cg-web.coecis.cornell.edu/pubs/1995/SSZG95.html — Spencer et al. 1995, physically-based glare PSF.
67. https://docs.imatest.com/docs/veilingglare — veiling glare definition and measured percentages.
68. https://air.unimi.it/retrieve/d80ff9e3-3050-4371-bbe9-eb5407ae7b74/Camera_Dynamic_Range_Measurement_The_Role_of_Lenses_and_Target_Spatial_Distribution.pdf — McCann/Rizzi line: glare limits camera dynamic range.
69. https://www.iso.org/standard/17042.html — ISO 9358 veiling glare index.
70. https://www.lensrentals.com/blog/2011/12/reflections-on-reflections-the-most-important-part-of-your-lens/ — coatings and per-surface reflection.
71. https://www.americanrifleman.org/articles/2011/4/8/optical-coatings — 4–6% uncoated, 1.5–2% single, 0.2% multi-coated.
72. https://www.35mmc.com/29/04/2020/the-magic-of-the-pre-war-zeiss-jenna-5cm-sonnars-by-brian-sweeney/ — uncoated-lens glow and low contrast wide open.
73. https://en.wikipedia.org/wiki/Vignetting — natural, optical and mechanical vignetting; cos⁴.
74. https://grail.cs.washington.edu/projects/vignette/vign.iccv05.pdf — Goldman & Chen: vignetting model beyond cos⁴.
75. https://www.35mmc.com/?p=74527 — single-element plastic meniscus lens (f/11 fixed) character.
