# Exposure and light: how film behaved, and how to simulate it

Research notes for the film engine (December 2026). Numbers marked *(calc)* are
worked out here from the sourced specs; numbers marked *(proposal)* are
suggestions for the engine, not measured film data. Source numbers [n] refer
to the list at the end.

## 1. Exposure latitude by film type

**Colour negative (C-41) is lopsided: it takes overexposure well and underexposure badly.**

- Kodak's official figure for Gold 200 is "two stops underexposure to three
  stops overexposure" [1]. Portra 800 and UltraMax 400 sell "best-in-class
  underexposure latitude" and "fewer underexposures" (UltraMax: "better low-light
  picture quality... reduced impact of camera shake") [2][3].
- Portra 400 bracket tests: almost no change from 0 to +3; +4 still usable;
  things "quickly degrade even with a single stop of underexposure" [4][5].
  Dehancer's −3…+7 series: −1 acceptable, with highlights leaning **red** and
  shadows slightly **cold**. Overexposure keeps shadow detail, but past +3
  highlights go **yellow-green** and shadows **cyan**. At +6 the highlights
  still hold, with "slightly shifted" colour. Their acceptable window is −1…+3 [6].
- At extreme overexposure (+7 to +9) a frame is still usable but flatter: lower
  contrast, dull grey highlights and more grain, because the lab pulls the
  density down to save the midtones [7][8]. Mild overexposure (+1/+2) gives *more* saturation and
  "colour contrast" [8].
- Underexposure: the negative is thin. Scans and prints come out "dark, very
  grainy, low contrast and muddy-looking colour shifts" [7]. Patchy grain
  appears in the shadows, and the shadows sit in the toe and print as muddy grey, not black [9][10].
  Forum consensus: −1 is fine on most stocks. Past that, quality "drops off sharply" [11].
- Cine negative is similar. VISION3 200T puts a 3 % black card 2⅔ stops below
  normal, with "at least 2½ stops" of latitude below that [12].

**Slide (E-6)**: the usable window is about ±½ stop. Slight underexposure gives
denser, more saturated slides. −1 is "unacceptably dull". Overexposure blows
the highlights to clear film with no recovery. The scene range is about 4–5
stops (Velvia) [13][14]. Provia and E100 are more forgiving than Velvia [13].

**B&W**: Tri-X is often quoted at "+3 / −1" [15]. HP5+ is marketed at EI 400–3200
with matching development [16]. HP5 pushed 3 stops gives "evident grain, overall
pleasing", and 5 stops gives "gritty sandpaper" [17]. Underexposed B&W loses its
shadows to clear film. Overexposed B&W goes flat and dense but holds detail [18].

**Instant**: there is almost no latitude ("essentially no exposure latitude"; it
is best to give slightly *less* exposure) [19]. Overexposure gives a pale,
washed-out, flat print. Underexposure gives a dark, muddy print. Cold (below
~13 °C / 55 °F) gives light prints with weak colour. Polaroid's working range is
13–28 °C [19][20]. The SX-70 lighten/darken wheel moves about ±1.5 stops in
½-stop marks. Instax has only lighten/darken [19]. SX-70 film is ISO 160 and 600
film is ISO 640 [20].

**Push/pull**: a 1-stop push of C-41 gives "very little downside". A 2-stop push
(Portra 400 at 1600) gives a slight shadow colour shift, an occasional yellowish cast, and more
contrast and grain. Pushed colour negative tends to a crossover: **reddish-yellow highlights,
cyan-blue shadows** [21][22]. Pushing adds contrast, not real shadow speed [22].
A minilab ran every C-41 roll the same way, whatever the box speed [23].

**Reciprocity failure**: Kodak needs no correction for Gold, Portra and UltraMax
from 1/10 000 s to 1 s [1][2]. E100 holds to 10 s, with CC filtration
around 120 s [24]. Rule of thumb for colour negative: +1 stop for 1–30 s, +2 stops beyond.
A common model is `Tc = Tm^1.3` (Portra/Ektar/Velvia), HP5 1.31 and Delta 400
1.41 [25][26]. Superia 100 needs nothing to 2 s and +1 at 64 s [26]. Long exposures
also *raise contrast* and give stock-specific colour shifts. Shifts on negative show past ~20 s and
on slide past ~5 s, strongest on Velvia [26][27].

## 2. How consumer cameras actually exposed

**Disposables (fixed everything)**

| Camera | Lens | Shutter | Film | Flash range |
|---|---|---|---|---|
| Fujifilm QuickSnap (current) | 32 mm f/10 | 1/140 | ISO 400 | 1–3 m [28] |
| QuickSnap Flash 400 (older) | f/10 | 1/100 | ISO 400 | ~3 m [29] |
| QuickSnap Waterproof 800 | 32 mm f/10 | 1/125 | ISO 800 | none [29] |
| Kodak FunSaver | 30 mm f/10 | ~1/100 | ISO 800 | 1.2–3.5 m [30][31] |
| Ilford HP5 single-use | f/9.5 | 1/100 | ISO 400 B&W | ~3 m, 15 s recharge [32] |

*(calc)* f/10 at 1/125 on ISO 400 is correct for a scene of about EV100 11.6.
With ISO 800 at 1/100 it is about EV100 10.3. Full sun (EV100 ≈ 15) is therefore
**+3½ to +4½ stops over**, which lands inside the negative's overexposure
latitude and gives dense, saturated negatives. Overcast is about +1/+2 and open shade
about 0/+1. A lit living room (EV100 5–7) is **−4 to −6 stops**, and a night street
is worse. This explains the reviews: outdoors "acceptable in all scenarios from
sun to deep shade". Indoors without flash is "very underexposed, even under fairly bright
ambient light", except for near flash shots [32]. Labs name dark party and
wedding frames as their most common complaint [33].

Flash: *(calc)* FunSaver's 3.5 m at f/10 on ISO 800 gives GN ≈ 35, which is ≈ 12 at
ISO 100. QuickSnap's 3 m at f/10 on ISO 400 gives GN 15 at ISO 100. These are
weak xenon flashes. Direct flash follows the inverse square law: twice the distance is
−2 EV. A subject at 2.5 m with the wall at 5 m leaves the wall 2 stops under [34].
That gives the classic look: a bright, flat-lit face against a falling-to-black room.
Close to the camera (under ~1 m) faces blow out and are also out of focus. Focus is fixed at 1 m–∞
[28][31]. *(calc)* A 30 mm f/10 lens has a hyperfocal distance of ≈ 3 m (CoC 0.03 mm), so things are
strictly sharp only from ≈ 1.5 m, and makers accept softer focus at 1 m [35].
1/100–1/140 s freezes walking people but not fast action [31].

**Point-and-shoots (program AE + auto flash).** The Canon Sure Shot 38–120 is a
representative 1990s spec sheet [36]:
- The program runs from 1/770 at f/15.5 to 1/38 at f/4.5 with flash on auto. With flash
  off or slow-sync it runs down to 2 s, and night mode to 4 s. Metering covers EV 3.5–18.5.
- It adds **+1.5 stops automatically when it detects backlight**, and has ±1.5 manual compensation.
- Flash GN 11 (ISO 100) with a quoted range of 0.6–4.1 m. *(calc)* GN 11 at f/4.5 is
  correct only to ~2.4 m, so the maker counts about 1½ stops of film underexposure
  latitude as "in range".
- *(calc)* Auto flash fires when the ambient light would need slower than
  ~1/38 at f/4.5: below ~EV100 9.6, or ~EV 7.6 for ISO 400 film.
- Active IR AF, normal range 0.6 m–∞.

The Olympus mju-II (35 mm f/2.8, 4 s–1/1000) has auto, red-eye pre-flash,
fill-in, night-scene slow-sync and flash-off modes. Flash-off "forces a slower
shutter" [37]. Auto flash fires in low light **or backlight**. Fill-flash fires
always and is used to clear shadows on backlit faces [38]. DX coding sets ISO. With
non-DX film most compacts fall back to ISO 100, and some to ISO 25 [39]. The mju-II
reads full stops only (100–3200) [37].

**Instant.** The Instax mini 12 has a 60 mm f/12.7 lens, 1/2–1/250 s, an AE range of
LV 5–14.5 at ISO 800, a flash that fires on every shot, and a flash range of ~0.3–2.2 m [40].
Older Instax models used a fixed 1/60 shutter with an aperture dial [41].

**Red-eye** came from a flash near the lens axis in dim light (wide-open pupils).
Pre-flash lamps fired 0.2–0.6 s early and only partly helped [42][43].

**Typical failures**: indoor shots without flash were dark and blurry [31][33].
Subjects beyond flash range fell off into darkness. Backlit faces went dark on
disposables and naive AE. P&S cameras fixed this with backlight +1.5 or fill flash.
Flash too close blew out. Fingers covered the lens.

## 3. The lab: why bad exposures still gave prints

- **Optical printers** (1970s–90s) read large-area transmission density in R, G
  and B and **"integrate to grey"**: they assume each frame averages to neutral
  and set exposure and colour to match [44]. That rescues density errors and
  removes much of a global cast. It fails on "subject failures": dark subjects in
  bright scenes, snow and beach, or one dominant colour. Printers added
  heuristics such as subject-density buttons +0…+9, snow/beach −0…−3, and
  skipping correction for backlit and landscape scenes. First-run saleable-print
  yield was only **79–86.5 %** [44].
- **Correction was deliberately partial.** Full density correction turns every
  frame mid-grey: "dark gray with an 'over' negative, light gray with an 'under'
  negative". The slope constants traded density correction against colour correction [45].
  A "lowered correction" was preferred for colour-biased scenes [44]. Tungsten and fluorescent negatives were known to come out
  badly balanced [46]. **In practice a cast was reduced, not removed.**
- **Digital minilabs** (Fuji Frontier from 1996 [47]) used Kodak-style "scene
  balance" algorithms that estimate grey-card density and RGB balance per frame.
  For underexposures they apply an **under-exposure gamma boost to the toe**,
  set at a fraction (e.g. 0.5) of the full correction to limit noise [48].
  The patent describes optical prints of underexposures as "low in contrast and
  maximum density, the more under-exposed the lower the quality" [48].
- **What the lab could not fix**: missing shadow detail and grain. The print looks
  flat, with grey (not black) blacks, coarse grain, and a **green or muddy cast with
  low contrast** [49][50]. Mostly-dark frames confused the machine. Night skies came
  back green, red, brown or grey from frame to frame, and some starfields were taken for blank
  frames [51]. Operators had density and Y/M/C keys, but at volume most frames
  were printed on auto [52][53].
- **Resulting signature**: underexposed frames come back *brightened*, not
  black: lifted, grainy, desaturated and colour-shifted. Overexposed frames come
  back normal or slightly flat and pastel. Exposure errors are traded for texture
  and colour, not for darkness.

## 4. Light sources on daylight film

Kodak's own filter tables show how big each cast is. These are the corrections needed
"without special printing" [1][2]:

| Source | Filter needed | Exposure cost | Cast on film if unfiltered |
|---|---|---|---|
| Tungsten 3200 K | 80A (ISO 200→50) | 2 stops | strong orange |
| Photolamp 3400 K | 80B | ~1⅔ stops | orange |
| Cool White fluorescent | 30M | +⅔ | green (~30 CC) |
| White fluorescent | 20C+30M | +1 | green-yellow |
| Warm White fluorescent | 40B | +1 | yellow |
| Daylight fluorescent | 40R | +⅔ | cyan-blue |
| Unknown tube | 10C+20M | +⅔ | green |
| High-pressure sodium | 70B+50C | **+3** | deep orange, almost monochrome |
| Mercury (no phosphor) | 80R | +1⅔ | blue-green |
| Metal halide | 10R+20M | +⅔ | slight green |

- **Tungsten**: daylight film records it faithfully orange, because our eyes adapt and the film does not [54].
  Integrate-to-grey pulls much of it back, but scanners "add blue/cyan" and the
  shadows go blue. A printer's start is about 30Y+15M [55]. *(proposal)* Leave
  ~35–50 % of the cast: warm but not orange soup.
- **Fluorescent**: green, from the mercury line. Printing a 3-layer film shot under tubes takes "a
  massive amount of magenta". Fuji's 4th-layer stocks (Reala, early Superia) needed
  only slight filtration, and later Superias dropped the layer [56][57]. Mixed with
  underexposure, the scan comes out hazy and green [50].
- **Sodium vapour**: a narrow spectrum. Filtering cannot restore colours the lamp
  does not emit. Sodium-lit scenes stay orange-monochrome after any lab work, which also costs
  ~3 stops [1][58].
- **LED**: spiky spectra. A CCT match can still give casts. A CRI 96 5600 K LED gave a
  "massive red cast" on cine negative versus HMI, and cheap LEDs hurt skin tones [59].
- **Mixed light** (window plus lamps, flash plus tungsten): the lab can balance only
  one source. Windows go blue and interiors stay orange. Behind a flash-lit face the
  tungsten-lit room stays warm [53][55].
- **Dusk and blue hour**: needs long exposures. Reciprocity adds density loss and
  contrast with a stock-dependent shift. Fluorescent-green urban dusk was the classic look.
  Blue-hour shooters give about 2× the metered time on Portra and 400H [27].
- **Tungsten stock in daylight** (CineStill 800T, from VISION3 500T): unfiltered
  it is cold blue or teal, strongest on greens and browns, weaker on reds. Scanning removes much
  of it, the rest stays "slight", and many shooters like it. Extra exposure (+1–2)
  helps [60][61].

## 5. Blur and focus in low light

- Fixed-shutter cameras (disposables, 1/100–1/140) **never blur from shake**. In
  dim light they underexpose instead. Program AE cameras blur: flash-off or night
  modes run to 2–4 s [36][37], and slow sync blurs the background behind a sharp
  flash-lit subject [38].
- Handheld rule: 1/focal length is safe. Stabilisers buy 3–6 stops, but film
  cameras had none [62].
- Practical simulation: model blur as a camera *rotation*. Integrate the phone's
  gyro over the simulated shutter time and warp with the homography
  `H = K·R(t)·K⁻¹`, averaging sub-frames. Or use a tremor-based kernel whose size
  is set by exposure time alone [63].
- Focus: fixed-focus cameras soften anything closer than ~1–1.5 m [28][35]. P&S
  AF cameras could focus from 0.35–0.6 m, but missed on low-contrast subjects
  and a gap between two people [36][37].

## 6. How film-camera apps handle it (and how people react)

- Most apps do **not** simulate exposure. They apply random presets (curves,
  grain, leaks, dust) to a well-exposed phone frame. That is NOMO, Huji and Dazz [64][65][66].
  Reviewers love the *unpredictability* ("wildly unpredictable... the magic of
  film") [65]. Heavy-handed styling gets criticised: "far too overt" (1998 Cam) [67],
  and Huji's leak looks "not always genuine" [66].
- NOMO users complain that yellow indoor light gives a "strong yellow tint". Adding flash sometimes helps, but the result
  "can still be disappointing" [64]. In other words, a realistic cast gets read as a fault.
- Dispo exposes one control, flash on or off, and develops overnight [68]. Lapse defaults
  flash to Auto [69].
- Hardware "digital disposables" are the real-underexposure test case. Flashback
  ONE35 reviewers call low light without flash "terrible", with photos "ruined
  unless the scene is well lit". The flash is too strong for fill and blows out close
  subjects. Indoor files need shadows lifted, which gives "a soft, retro contrast" [70][71][72].
  **Takeaway: real darkness reads as broken, while the lab's lifted, grainy
  rescue reads as charm.**

## 7. Recommended behavioural model

**Step 1 — Light reading.** Get scene EV100 from the phone's own auto-exposure
(`EV100 = log2(N²/t) − log2(ISO/100)`), plus as-shot white balance (CCT and tint)
and, where available, depth or face size for flash distance.

**Step 2 — Camera decides, as the real one would.** Each camera profile gets:
- **Fixed** (disposable): `ΔE = EV_cam − EV100_scene`, with EV_cam ≈ 10.3–11.6 for 800/400
  film. No shake blur.
- **Program** (P&S/SLR): set a program line (f/2.8–f/16, 1/500 down to the slowest shutter).
  Auto flash fires below ~EV100 8–10 (scaled by film ISO). Backlit scenes get +1.5 EV
  when the centre is ≥ 2 EV darker than the frame. Flash-off or night mode trades
  underexposure for blur.
- **Instant**: a narrow AE window (LV 5–14.5), and flash on every shot.

**Step 3 — Flash.** Per pixel, `ΔE_flash = 2·log2(GN·√(ISO/100)/(N·d))`. Add the
flash light (≈5500 K) to the ambient part. Subjects under ~0.8 m clip toward white,
and the background follows the inverse square law. Red-eye is an optional low-probability
effect in dim light on faces under ~3 m.

**Step 4 — Film response (on ΔE, per region).** *(proposal; ΔE in stops)*

| ΔE | Negative | Slide | Instant |
|---|---|---|---|
| +3…+5 | normal, slightly flatter, pastel highlights, grain ×1.2, highlights to yellow-green | white, gone | washed out, near white |
| +1…+2 | richer colour, finest grain | highlights blown | light, faded |
| 0 | reference | reference | reference |
| −1 | slight: shadows cool, highlights warm, grain ×1.3 | dull, dense | dark, muddy |
| −2 | lifted blacks (+6–8 %), saturation −20 %, grain ×1.8, shadow cast (green/cyan or magenta by stock) | very dark | very dark |
| −3 and below | grey blacks (+12–15 %), contrast −30 %, grain ×2.5, strong cast, shadow detail gone (clip) | near black | near black |

**Step 5 — Lab rescue.** For negative stocks, normalise frame density toward
the target (scene balance) at **~80 % strength, clamped at ±3 stops**. Colour
balance on mixed scenes should run at ~50–65 % strength. Tungsten keeps ~40 % of its
cast, fluorescent ~40 % green (~15 % on "4th layer" stocks), sodium ~85 %, and
tungsten stock in daylight ~50 % blue. Slide and instant get **no** lab rescue
(what you shot is what you get), so give those cameras the gentler AE.

**Step 6 — Never unusable.** *(proposal)*
- Cap effective underexposure at −3 even when the real camera would be at −6.
  The worst case is then "grainy, flat, green but readable", never black. That
  matches what real labs returned and what reviewers accept.
- Treat a detected face as the lab operator would. Give it a "subject density"
  bump of up to +1, so faces never go dark against bright windows.
- For slide and instant, cap the error at about ±1.5 on rendering.
- Show the cameras' own hints rather than hiding them: a flash-ready or "use flash"
  LED when the scene is below the threshold, and a shake warning when the
  shutter is under 1/30. Use the period-correct UI rather than auto-fixing.
- Keep the clean capture so a frame can be "reprinted" (lab correction
  re-run) instead of lost.
- Blur only on cameras with slow shutters. Drive it from real gyro data, scaled by
  the simulated shutter time, capped at ~1–2 % of the frame width. Leave
  flash-lit subjects sharp and blur only the ambient part (slow-sync look).

**Gaps**: there were no hard numbers on Frontier and Noritsu correction ranges,
and no controlled stop-by-stop grain measurements. Many forum threads (Photrio)
were blocked, and the search budget ran out before the mixed-light and
underexposed-crossover queries. The grain multipliers, black lifts and
cast-retention percentages above are tuning starting points to check with
screenshot tests.

## Sources

1. https://www.kodakprofessional.com/sites/default/files/wysiwyg/pro/resources/E7022%20Gold%20tech%20sheet.pdf — Kodak Gold 200 datasheet: −2/+3 latitude, fluorescent/HID filter table, reciprocity.
2. https://www.freestylephoto.com/static/pdf/product_pdf/kodak/e4040_Kodak_Portra_800.pdf — Portra 800 datasheet: underexposure latitude, push curves, filter tables.
3. https://kodakprofessional.com/sites/default/files/wysiwyg/pro/resources/E7023_max_400.pdf — UltraMax 400 datasheet: "fewer underexposures", sunny table.
4. https://petapixel.com/2018/02/05/test-reveals-exposure-limits-kodak-portra-400-film/ — Portra 400 −3…+6 test (via search summary).
5. https://fstoppers.com/film/testing-limits-kodaks-portra-400-438727 — Portra 400 limits test.
6. https://www.dehancer.com/learn/articles/Kodak-Portra-400-Exposure-test — Portra 400 −3…+7 EV, colour drift per direction.
7. https://richardphotolab.com/blogs/post/how-read-your-film-exposures — Lab explains how under- and overexposed negatives scan.
8. https://www.35mmc.com/02/05/2016/overexposure-latitude — Portra overexposure to +9, saturation behaviour.
9. https://www.l-camera-forum.com/topic/274568-sunny-sixteen-question/page/2 — Patchy shadow grain in underexposed colour negative.
10. https://cinematography.net/edited-pages/Graininess.htm — Toe and grain discussion (via search summary).
11. https://www.uniquephoto.com/community/qa/why-are-my-self-developed-35mm-negatives-scanning-dark-grainy-and-noisy — Thin negatives and auto-correction raise grain.
12. https://www.kodak.com/content/pdfs/motion/KODAK-VISION3-200T-5213-7213-brochure.pdf — VISION3 underexposure latitude below black card.
13. https://emulsive.org/articles/effectively-shooting-fuji-velvia-50-and-other-slide-films — Velvia latitude, slight overexposure preferred.
14. https://www.photrio.com/forum/threads/exposure-for-slides.106616 — Slide underexposure dull, overexposure blows highlights.
15. https://www.l-camera-forum.com/topic/206016-exposure-latitude-in-film — Tri-X "+3/−1" claim.
16. https://ilfordphoto.com/film-review-ilford-hp5-plus-emulsive — HP5+ wide exposure range.
17. https://shootitwithfilm.com/ilford-hp5-pushed-5-stops/ — HP5 pushed 3–5 stops, grain.
18. https://filmfiasco.substack.com/p/testing-hp5-exposure-latitude — HP5 over/under-development observations.
19. https://www.rangefinderforum.com/goto/post?id=4808966 — Instant film latitude, SX-70 dial in ½ stops.
20. https://brooklynfilmcamera.com/pages/sx-70-tips-tricks — SX-70/600 ISO, cold-development and exposure faults.
21. https://www.35mmc.com/21/03/2019/pushing-kodak-portra-400-to-1600-by-simon-king/ — Portra 400 at 1600: shadow shift, yellow cast.
22. https://glass.photo/photography-terms/push-processing — Push raises contrast and grain (with Photrio crossover notes via search).
23. https://fstoppers.com/film/what-it-was-work-one-hour-photo-lab-703167 — One-hour lab practice (labelled fiction, with a real-lab commenter).
24. https://125px.com/docs/unsorted/kodak/e164.pdf — Ektachrome long-exposure correction.
25. https://vurtnec.github.io/filmmeter-website/guides/reciprocity — Power-law reciprocity factors per stock.
26. https://www.photrio.com/forum/threads/kodak-portra-reciprocity.130314/unread — +1 for 1–30 s, +2 beyond; Superia 100 data (via search).
27. https://emulsive.org/articles/long-exposure-film-tests-part-three-kodak-professional-ektar-100-portra-160-portra-400-portra-800-and-fujifilm-pro-400h-by-toni-skokovic — Blue-hour long-exposure tests.
28. https://quicksnap.fujifilm.com/en/spec.html — QuickSnap: 32 mm f/10, 1/140, ISO 400, flash 1–3 m.
29. https://www.fujifilm.com/ca/en/consumer/films/quicksnap-waterproof/specification — QuickSnap Waterproof 800: f/10, 1/125.
30. https://www.digitalcameraworld.com/reviews/kodak-funsaver-single-use-camera-review — FunSaver 30 mm f/10, flash 1.2–3.5 m.
31. https://www.uniquephoto.com/community/qa/when-should-i-use-the-flash-on-a-kodak-funsaver-disposable-camera — When disposables need flash; 1 m–∞ focus.
32. https://www.digitalcameraworld.com/reviews/ilford-hp5-plus-bandw-single-use-camera — f/9.5, 1/100; fine outdoors, very underexposed indoors.
33. https://analoguewonderland.co.uk/blogs/film-photography-blog/10-tips-for-capturing-amazing-photos-with-disposable-cameras — Underexposed party shots are a top lab complaint.
34. https://scantips.com/lights/flashbasics1.html — Inverse square numbers, dark background behind flash subjects.
35. https://en.wikipedia.org/wiki/Fixed-focus_lens — Fixed focus at hyperfocal; no close-ups.
36. https://global.canon/en/c-museum/product/film216.html — Canon compact: program line, flash GN/range, backlight +1.5, EV range.
37. https://en.wikipedia.org/wiki/Olympus_Stylus_Epic — mju-II specs, flash modes, DX full stops.
38. https://www.manualslib.com/manual/114046/Olympus-C-150.html?page=87 — Auto flash in low light or backlight; fill-in.
39. https://www.manualslib.com/manual/54799/Fujifilm-100.html?page=23 — Non-DX film defaults to ISO 100 (Chinon: ISO 25).
40. https://fujifilm.com/ph/en/consumer/instax/cameras/mini12/specifications — Instax mini 12: f/12.7, 1/2–1/250, LV 5–14.5, flash always.
41. https://instax.co.uk/faq/why-are-my-photos-coming-out-too-dark-too-bright-mini-8-mini-9/ — Instax fixed 1/60, dial-set aperture.
42. https://en.wikipedia.org/wiki/Red-eye_effect — Red-eye cause and pre-flash.
43. https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/4285588 — Red-eye and flash–lens spacing; pre-flash delay drawbacks (via search).
44. https://patents.google.com/patent/US4168120A/en — Integrate-to-grey printers, subject failure, correction buttons, 79–86.5 % yield.
45. https://patents.google.com/patent/US4344708 — Fuji slope control: density versus colour correction trade-off.
46. https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/5017014 — Printer exposure determination; non-daylight negatives misbalance (via search).
47. https://en.wikipedia.org/wiki/Minilab — Minilab history (Frontier 1996), DX channels, operator adjustments.
48. https://patents.google.com/patent/US6097471 — Kodak under-exposure toe gamma boost plus scene balance.
49. https://www.uniquephoto.com/community/qa/why-did-my-film-photos-come-back-green-low-contrast-and-very-grainy — Thin negatives printed down give green, flat, grainy prints.
50. https://www.uniquephoto.com/community/qa/why-did-some-photos-from-my-fuji-disposable-camera-come-back-green-hazy-and-unusable — Disposable frames: hazy, green, fixed-focus blur.
51. https://astropix.com/html/film/prints.html — How auto printers mishandle mostly-dark frames.
52. https://dofmaster.com/courses/basic/photographycourse-323.html — Minilab keyboard, channels, limits.
53. https://tpub.com/photography1/ph209248.htm — Printer density and colour keys (Navy manual).
54. https://en.wikipedia.org/wiki/Tungsten_film — Tungsten vs daylight balance; blue cast in daylight.
55. https://www.photrio.com/forum/threads/color-cast-help.161652/post-2103662 — Printing out a tungsten cast (30Y+15M), blue shadows (via search).
56. https://en.wikipedia.org/wiki/Fujifilm_Superia — 4th colour layer and fluorescent green.
57. https://www.photrio.com/forum/threads/fujis-4th-color-layer.65739 — Magenta needed for 3-layer vs 4-layer under tubes (via search).
58. https://www.photo.net/forums/topic/253521-proper-filter-for-street-lights/ — Sodium light can't be filtered back to full colour (via search).
59. https://theasc.com/articles/color-fidelity-in-led-volumes — LED spectral spikes, skin tones, metamerism.
60. https://help.cinestillfilm.com/hc/en-us/articles/360029186431-Should-I-use-a-filter-on-800Tungsten-in-daylight — 800T in daylight, filter optional.
61. https://www.shopmoment.com/articles/cinestill-800t-first-impressions — 800T daylight blue/teal look.
62. https://www.digitalcameraworld.com/features/what-is-camera-shake-and-why-does-it-happen — 1/focal-length rule, stabiliser stops.
63. https://arxiv.org/html/2402.06854v1 — Gyro-driven rotational blur synthesis (homography).
64. https://apps.apple.com/app/id1362548649 — NOMO CAM listing and reviews (yellow light complaint).
65. https://www.digitalcameraworld.com/au/tech/apps/this-free-disposable-camera-app-is-wildly-unpredictable-but-thats-100-percent-why-its-my-favorite-way-to-take-photos-on-my-phone — Huji review: randomness praised.
66. https://www.autostraddle.com/dazz-cam-app-review/ — Dazz praised as "organic"; Huji leaks "not always genuine".
67. https://gizmodo.com/photo-apps-iphone-mood-huji-kamon-1851436284 — 1998 Cam "far too overt".
68. https://www.axios.com/2021/02/16/retro-photo-app-is-winning-buzz — Dispo: flash on/off is the only control.
69. https://www.thephoblographer.com/?p=241369 — Lapse flash Off/On/Auto.
70. https://www.techradar.com/cameras/compact-cameras/i-tested-the-flashback-one35-re-disposable-camera-and-its-a-novel-idea-let-down-by-a-shoddy-app — Digital disposable: "terrible" low light without flash (via search).
71. https://petapixel.com/2026/02/20/flashback-one35-v2-review-this-non-disposable-digital-camera-is-chaotic-fun — ONE35 V2: weak low light, washed-out flash indoors.
72. https://amateurphotographer.com/review/flashback-one35-v2-camera-review-a-fun-digital-twist-on-the-disposable-camera/ — Lifted indoor shadows give soft retro contrast (via search).
