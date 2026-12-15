# Clean capture input: research notes (Dec 2026)

Goal: get the least-processed, most repeatable pixels out of each phone so the film engine
(`lib/core/processing/film/`) starts from the same kind of input everywhere. High-end phones should
give us more (RAW, wider range), and low-end phones should still give us a usable plain JPEG.

Context in this repo: the Android plugin fork pins **CameraX 1.6.2** (`camera_android_camerax`
0.7.6+1, minSdk 23, ZSL capture mode already used). The iOS fork is `camera_avfoundation` 0.11.1.
Film stills are developed on the CPU in an isolate, output capped at 8192 px. `flutter_gpu` is
already in the build through our `flutter_scene` copy.

Confidence labels: **[doc]** official docs, **[eng]** a Google or Apple engineer in a forum,
**[dev]** a third-party developer report, **[est]** my estimate.

---

## 1. Android

### 1.1 Getting request keys onto the still, not only the preview

- Up to 1.6, options set through `Camera2Interop.Extender` on `ImageCapture` go into the
  **repeating request**. A CameraX engineer put it this way: "CameraX doesn't support setting camera2
  parameters only for still capture" **[eng]**. Turning NR/edge off therefore also changed the
  preview.
- **CameraX 1.7.0 (stable 18 Nov 2026)** stabilises Camera2Interop V2 and adds
  `ImageCaptureCamera2Interop`, created with `Camera2Interop.forImageCapture()` and applied with
  `ImageCapture.Builder.setInterop()`. It has `setStillCaptureRequestOption(key, value)`,
  `setStillCaptureRequestTemplateType()` and `setStillCaptureCallback()`. A still request copies all
  repeating keys, then applies the still keys over them **[doc]**. This is the clean hook we need,
  and the callback hands us the still's `TotalCaptureResult`, so we can **check what the HAL actually
  applied**. V1 `Extender`/`Camera2CameraControl` are deprecated **[doc]**.
- 1.7 targets Java 11 and may need desugaring. The Compose artifacts need compileSdk 37, but the core
  libraries no longer do **[doc]**.

**Action:** in the fork, bump to 1.7.0 and patch `ImageCaptureProxyApi` with still-only keys plus a
still capture callback that reports the result keys back to Dart.

### 1.2 Which keys matter, and whether they stick

| Key | "Clean" value | Support |
|---|---|---|
| `NOISE_REDUCTION_MODE` | `OFF`, or `MINIMAL` if OFF is missing | FULL devices must list OFF and FAST **[doc]**. LIMITED devices may list only FAST/HQ. Check `NOISE_REDUCTION_AVAILABLE_NOISE_REDUCTION_MODES`. |
| `EDGE_MODE` | `OFF` | Check `EDGE_AVAILABLE_EDGE_MODES`. `ZERO_SHUTTER_LAG` (3) sharpens only low-res streams. |
| `TONEMAP_MODE` | leave `HIGH_QUALITY`/`FAST`, or `CONTRAST_CURVE`/`GAMMA_VALUE` for a known curve | Devices with `MANUAL_POST_PROCESSING` must support `CONTRAST_CURVE` + `FAST` **[doc]**. Samsung bug (Galaxy M51): the curve applied only to green **[dev]**. Gamma changes sometimes do nothing **[dev]**. |
| `COLOR_CORRECTION_MODE` + `COLOR_CORRECTION_GAINS`/`TRANSFORM`, `CONTROL_AWB_MODE_OFF` | fixed gains | Requires `MANUAL_POST_PROCESSING`. |
| `COLOR_CORRECTION_MODE_CCT` + `COLOR_CORRECTION_COLOR_TEMPERATURE`/`_TINT` | fixed kelvin | **API 36 (Android 16)**, behind a capability. The range key is null when unsupported, and the keys are ignored unless AWB is OFF **[doc]**. |
| `CONTROL_AWB_LOCK` | lock after convergence | Broadly supported. Cheapest way to keep a roll consistent. |
| `CONTROL_AE_EXPOSURE_COMPENSATION` / CameraX `setExposureCompensationIndex` | metered value | On some Pixels HDR+ **overrides** EV comp on stills (see below) **[eng]**. |
| `CONTROL_AE_PRIORITY_MODE` | ISO or shutter priority | API 36 hybrid AE **[doc]**. |
| `COLOR_CORRECTION_ABERRATION_MODE` | `FAST`/`OFF` | Also switches off HDR+ on Pixel **[eng]**. |
| `STATISTICS_LENS_SHADING_MAP_MODE` | `ON` (RAW develop only) | Gives the 4×N×M gain map. |

**OEM behaviour:**

- **Pixel:** stills taken with the STILL_CAPTURE intent can run HDR+, which ignores EV
  compensation. Google's workaround: `NOISE_REDUCTION_MODE_OFF` (or `EDGE_MODE_FAST`, or
  `COLOR_CORRECTION_ABERRATION_MODE_FAST`) disables HDR+, applied on the affected models only
  **[eng]**. For us this is a good thing: NR OFF gives one frame, a real EV, and no multi-frame merge.
  Pixels also expose unbinned quad-Bayer RAW to third-party apps **[dev]**.
- **Samsung:** users widely report heavy NR and sharpening that can't be switched off. Open Camera
  with NR OFF is the workaround they cite **[dev]**. Camera2 is often LIMITED on A-series phones and
  hides the ultra-wide, macro and front cameras. 200 MP is not available through Camera2/CameraX
  ("Samsung does not provide this kind of API") **[dev]**. On the S25 Ultra, MotionCam RAW10 failed
  until RAW_SENSOR was chosen **[dev]**.
- **Xiaomi / OnePlus / Oppo:** extra lenses are often hidden from Camera2 (Mi 11 Lite: only the main
  camera in Open Camera) **[dev]**. OnePlus 12 was OnePlus's first phone with Camera2/CameraX vendor
  extensions **[dev]**.
- **Every OEM:** the levels are reported per camera (main can be LEVEL_3 while the ultra-wide is
  LIMITED). No public statistics on how common each level is exist. camera2probe-style databases are
  self-selected samples. Treat `REQUEST_AVAILABLE_CAPABILITIES_RAW` + FULL as "most flagships and
  upper mid-range since about 2019" **[est]**.

**Verify, don't trust:** read `CaptureResult.NOISE_REDUCTION_MODE`, `EDGE_MODE`, `TONEMAP_MODE`,
`COLOR_CORRECTION_GAINS`, `SENSOR_SENSITIVITY` and `SENSOR_EXPOSURE_TIME` from the still callback,
and log them per model, for example in a Speed Test probe.

**ZSL caveat:** with `CAPTURE_MODE_ZERO_SHUTTER_LAG` the still comes from a 3-frame ring buffer
through PRIVATE reprocessing. NR/edge are applied at reprocess time, and the
`*_ZERO_SHUTTER_LAG` modes exist exactly so that the buffered high-res frames stay unfiltered
**[doc]**. Request keys set for the still may not reach a frame that was already buffered. ZSL is
also turned off with flash ON/AUTO and with extensions, and it cropped unexpectedly on Pixel 8 Pro
**[doc][dev]**. **Use `MINIMIZE_LATENCY` whenever "clean mode" keys are set**, and keep ZSL for the
fast, processed path.

### 1.3 Things to avoid for clean input

- **CameraX Extensions** (`ExtensionMode.AUTO/HDR/NIGHT/BOKEH/FACE_RETOUCH`) are OEM multi-frame
  processing by design. They are the opposite of clean.
- **Low Light Boost** (`CONTROL_AE_MODE_ON_LOW_LIGHT_BOOST_BRIGHTNESS_PRIORITY`, Android 15+;
  `enableLowLightBoostAsync` in CameraX) brightens the frames. Leave it off for film.

### 1.4 RAW / DNG via CameraX

- **CameraX 1.5+:** `ImageCapture.getImageCaptureCapabilities(cameraInfo).supportedOutputFormats`
  contains `OUTPUT_FORMAT_RAW` (DNG) and/or `OUTPUT_FORMAT_RAW_JPEG` (both together). Use the
  two-`OutputFileOptions` `takePicture`, whose callback fires twice **[doc]**. Our 1.6.2 already has
  this. Fixed bugs: RAW was wrongly reported as supported on some devices (1.5.0-beta02), and an
  in-memory RAW_JPEG crash (1.6.0-beta02) **[doc]**.
- CameraX writes the DNG through `DngCreator`. The file carries `ColorMatrix1/2`,
  `ForwardMatrix1/2`, `CameraCalibration`, `AsShotNeutral` (the per-shot white balance), black and
  white levels, and the lens shading map as a **GainMap opcode in OpcodeList2** (before demosaic)
  **[doc][dev]**. If `SENSOR_INFO_LENS_SHADING_APPLIED` is true, the map is only the *remaining*
  correction **[doc]**.
- RAW on Android is the **binned** sensor output (12–12.5 MP on most 50 MP main cameras). Full
  quad-Bayer needs `SENSOR_PIXEL_MODE_MAXIMUM_RESOLUTION` and the `ULTRA_HIGH_RESOLUTION_SENSOR`
  capability (API 31). CameraX exposes this only through `addSensorPixelModeUsed` on the output
  interop. It is rarely available to third-party apps **[doc][dev]**, and the mosaic would need a
  quad-Bayer demosaic.
- Data seen in the wild: Open Camera DNGs on a Pixel 6 Pro had white level 1023 (10-bit)
  **[dev]**.

### 1.5 10-bit / HDR stills

- `OUTPUT_FORMAT_JPEG_ULTRA_HDR` (JPEG_R: an SDR base plus a gain map) works in CameraX 1.4+ and in
  extensions since 1.5. Android 15 performance class requires Ultra HDR on the main cameras
  **[doc]**. The **SDR base is still fully processed**, so it only helps a later HDR export.
- Camera2 `ImageFormat.YCBCR_P010` (10-bit YUV) and `HEIC_ULTRAHDR` (API 36, ISO 21496-1 gain map)
  exist **[doc]**. P010 stills from the `DYNAMIC_RANGE_TEN_BIT` capability are the only 10-bit
  non-RAW still on Android. They are not exposed by CameraX `ImageCapture`.

---

## 2. iOS

### 2.1 Quality prioritization is the main processing switch

- `.speed`: "lightly processed photos with only some noise reduction". `.balanced` (the default):
  fast fusion. `.quality`: Deep Fusion / Smart HDR depending on the scene **[doc WWDC21]**.
- **Manual exposure and ISO are honoured only with `.speed`.** `.balanced` and `.quality` capture
  multiple exposures and override them, so the final exposure can't be predicted **[eng WWDC26 lab]**.
- `.speed` also starts the session faster, because `.quality` makes heavier allocations up front
  **[eng]**.
- No public API switches off Smart HDR or Deep Fusion individually. `.speed` is the switch.
- **iOS 27 betas applied Photographic Styles to third-party captures.** The only reported escape was
  `.speed` (FB23632714) **[dev]**. Another reason to use `.speed` for film.
- Resolution: 48 MP single-frame needs `.balanced` or `.quality`, and 24 MP needs `.quality` (it is a
  fusion of 12 MP HDR and 48 MP) **[doc WWDC26 304]**. So on iOS, **"least processed" means 12 MP**
  unless we use ProRAW.
- Set `maxPhotoDimensions` on **both** the output and each `AVCapturePhotoSettings` (otherwise you
  silently get 12 MP) **[dev]**. Set `maxPhotoQualityPrioritization` before
  `commitConfiguration`, and call `setPreparedPhotoSettingsArray` to preallocate **[doc]**.

### 2.2 RAW options

- **Bayer RAW:** `availableRawPhotoPixelFormatTypes` filtered with
  `AVCapturePhotoOutput.isBayerRAWPixelFormat(_:)`. It requires `.speed`, zoom factor 1.0, and a
  single physical camera (not a virtual/fusion device). On 48 MP quad-pixel sensors it is **binned to
  12 MP** **[eng]**. It "bypasses the advanced processing" **[doc]**. Capture takes as little as about
  50 ms **[dev Lux]**. Example levels on a 12 Pro main camera: black 528, white 4095 **[dev]**.
  Quad-Bayer full-resolution DNG is not offered. Apple asks for Feedback (FB25352517 is open)
  **[eng]**.
- **ProRAW:** `isAppleProRAWSupported` → `isAppleProRAWEnabled` before the session starts. It is
  demosaiced, *linear, scene-referred* DNG (BlackLevel 0, WhiteLevel 65535), 12-bit (10-bit
  optional), with local tone mapping stored separately as a Profile Gain Table Map. Deep Fusion's NR
  is **baked in** **[doc][dev]**. It is the only route to 48 MP. Cost: iPhone 16 Pro 48 MP `.balanced`
  took 1.2–1.6 s from shutter to file plus 0.8–1 s in `CIRAWFilter` **[dev]**. Lux measured 2–3 s per
  shot, with the shutter stalling after about 3 rapid shots. Files are about 25 MB at 12 MP
  **[dev]**. Pro models only.
- Halide's **Process Zero** = single-frame Bayer RAW plus its own develop, 12 MP only, no 2× crop. Its
  **Mark III** "Process Zero II" adds HDR and RAW **[dev]**. This is the closest existing analogue to
  what Darkroom wants.
- To get **linear** output from ProRAW in Core Image: `baselineExposure = 0`, `shadowBias = 0`,
  `boostAmount = 0`, `localToneMapAmount = 0`, `isGamutMappingEnabled = false` **[eng WWDC21]**.
- **RAW 9 (iOS 27):** a CoreML demosaic and denoise in `CIRAWFilter`, opt-in through
  `decoderVersion = .version9`. It also works for iPhone DNGs but is slower (the model runs hundreds
  of times per image). `colorNoiseReductionAmount`, `detailAmount` and `moireReductionAmount` don't
  apply. For export, set `memoryLimit` to 512–1024 MB (the default is 256 MB) and
  `cacheIntermediates=false`. For previews, use `scaleFactor` **[doc WWDC26 305]**. Draft mode trades
  quality for speed **[eng]**.

### 2.3 Consistency controls

- **White balance:** `setWhiteBalanceModeLocked(with: gains)` or
  `deviceWhiteBalanceGains(for: TemperatureAndTintValues)`. Gains must be within
  1…`maxWhiteBalanceGain` **[doc]**. Lock per roll, or per frame from our own meter.
- **Local tone mapping:** setting `AVCaptureDevice.isGlobalToneMappingEnabled = true` suppresses
  scene-adaptive local TM in the stream. Reports say it can revert after an exposure-mode change, so
  re-apply it **[dev]**.
- **Constant Color** (`isConstantColorEnabled`, WWDC24) needs the flash plus a pre-flash, can take
  seconds, and works badly in sunlight. Not useful for us **[doc]**.
- **Deferred processing** (`isAutoDeferredPhotoDeliveryEnabled`, iOS 17) returns a proxy that must
  go into the Photos library before you can get the final image **[eng]**. Not compatible with our
  in-app develop, so leave it off. Use `isResponsiveCaptureEnabled` and fast capture prioritization
  instead.
- **Gain maps:** read with `CIImage(data:, options: [.auxiliaryHDRGainMap: true])` **[eng]**. ISO
  21496-1 read/write since iOS 18. HEIC→JPEG conversion may turn an ISO gain map into Apple's own
  format **[dev]**. Like Android Ultra HDR, the gain map only matters for HDR export.

---

## 3. Developing RAW on the phone

- **Pipeline** (as in DNG and Brooks et al.): subtract black level and normalise → apply the
  GainMap (lens shading) → white balance (`AsShotNeutral` or our own gains) → demosaic → camera→XYZ
  via `ForwardMatrix` interpolated between the two illuminants by CCT (the DNG SDK's
  `dng_color_spec`) → working space (linear Rec.2020/ProPhoto) → our log shaper and 33³ film LUT.
  Film modelling wants **linear scene-referred** input, which RAW gives for free.
- **Demosaic:** Malvar-He-Cutler (a 5×5 linear filter) is the usual GPU choice. McGuire's optimised
  GLSL ran at 280 Mpix/s on 2008 desktop GPUs. libcamera's `bayer_8.frag` is a GLES port of it.
  Quality: MHC 29.7 dB vs bilinear 29.5 dB PSNR. Sharper than bilinear, below Hamilton-Adams
  **[doc]**. On a current phone GPU, 12 MP MHC should take roughly 10–40 ms **[est]**. CPU is
  roughly 0.3–1 s in a Dart isolate **[est]**. Film grain hides demosaic artefacts, so MHC is
  enough.
- **Noise:** single-frame RAW is noisy above about ISO 800–1600 (Process Zero advises staying below
  1600) **[dev]**. Our grain model can partly *absorb* that noise. A light chroma-only denoise is
  enough.
- **Open implementations:** MotionCam (Halide-language generators in `libMotionCam/generators`,
  GPLv3 forks; the original source has been withdrawn, so **don't copy it**), libcamera shaders
  (LGPL), the Adobe DNG SDK (in AOSP `external/dng_sdk`, permissive), and Open Camera (GPL, so
  reference only). LibRaw is LGPL/CDDL, but we don't need it for phone DNGs.
- **iOS shortcut:** `CIRAWFilter` + `CIContext` (half-float working format) does the whole develop
  on the GPU. Apple's `heifRepresentation` can write 10-bit.

---

## 4. Undoing processing on JPEGs (fallback tier)

- **Tone curve:** phone JPEGs are an S-curve over sRGB gamma. Brooks et al. (CVPR 2019) invert a
  smoothstep, `x = 0.5 − sin(asin(1 − 2y)/3)`, then the gamma (`y^2.2`), then the colour matrix and
  WB. Radiometric-calibration papers (Nguyen & Brown CVPR 2016, Li CVPR 2017) show global curves can
  be recovered per device, but **local tone mapping and HDR merges can't be inverted** **[doc]**. For
  film the inverse curve still helps a lot: highlights stop being pre-compressed before our
  shoulder.
- **Per-device calibration [est]:** on Tier-A devices shoot RAW+JPEG once (`OUTPUT_FORMAT_RAW_JPEG`)
  and fit a 1D LUT per channel from the JPEG to the developed linear RAW (robust median per bin).
  Ship one LUT per model through the speed-plan/asset route, and use it on cheaper phones of the
  same family.
- **Desharpening [est]:** EDGE_MODE HQ is typically an unsharp mask with radius ~1–2 px. Estimate
  overshoot from the edge profile at step edges, then apply a matched Gaussian blur at that radius
  (a "reverse USM"). Our film blur and halation already soften edges, so a mild fixed 0.6–0.8 px blur
  on Tier C is a safe default.
- **Detect processing [est]:** CaptureResult modes (Android), `photoQualityPrioritization` and
  `AVCaptureResolvedSettings` (iOS), EXIF (`Software`, Apple MakerNote HDR flags), plus an
  image-statistics check (Laplacian kurtosis for sharpening, local-contrast variance for local TM).

---

## 5. Flutter-side processing at full resolution

- **`dart:ui` FragmentShader + `Picture.toImageSync`:** the output is 8-bit RGBA. `targetFormat`
  (`TargetPixelFormat.rgbaFloat32`/`rFloat32`) exists, but only for `decodeImageFromPixels` and
  `toImageSync`, and its Impeller support for float has been patchy (a test was disabled on Impeller)
  **[doc]**. Fine for the final 8-bit grade. Too coarse for chaining develop steps (banding).
- **Max texture size:** GLES `GL_MAX_TEXTURE_SIZE` ranges from 2048 to 16384 (ANGLE). The Vulkan
  floor is 4096 (8192 in the roadmap profiles). Adreno reports 16384. Old Metal families are 8192 and
  A9+ are 16384. Oversized `toImage` results come back **silently downscaled** or crash **[doc][dev]**.
  → **Tile at ≤4096** (with a 2–3 px apron for 5×5 kernels) and query the limit on the native side.
- **Memory [est]:** 48 MP = 194 MB as RGBA8, 387 MB as RGBA16F, 774 MB as RGBA32F. 12 MP is a
  quarter of that. Low-end Android phones (3–4 GB) and older iPhones get jetsammed above about
  1–1.5 GB. The iOS `com.apple.developer.kernel.increased-memory-limit` entitlement helps only on
  some models **[dev]**. Process in tiles, keep at most one full-res half-float buffer, and stream
  the output to the encoder.
- **`flutter_gpu`:** has `r16g16b16a16Float` and `r32g32b32a32Float` render targets, offscreen
  render passes, `Texture.asImage()` and `GpuImageSurface`. It **requires Impeller** and is still an
  "early preview" without API stability **[doc]**. Impeller runs on Metal (iOS) and Vulkan
  (Android API 29+ with Vulkan 1.1). Otherwise Android falls back to the legacy GL renderer, where
  flutter_gpu isn't usable **[doc]**. The GLES render-to-texture y-flip changed recently (a
  documented breaking change), which matters for our contract tests **[doc]**. We already depend on
  it through flutter_scene, so it is a realistic Tier-A/B path, with a CPU fallback.
- **Native alternatives:** iOS **Core Image** (the best fit: RAW decode, tiling, half-float, HEIF
  10-bit, the ANE for RAW 9). Android **GLES 3.1 compute or Vulkan on `HardwareBuffer`** (Google's
  stated RenderScript replacement), or the **RenderScript Intrinsics Replacement Toolkit** for CPU
  LUT/blur/YUV→RGB with NEON **[doc]**. A platform channel that takes a file path and returns a file
  path avoids copying 200 MB through Dart.

---

## 6. Recommended device-tier strategy

**Tier detection, once per camera, cached:** Android `INFO_SUPPORTED_HARDWARE_LEVEL`, capabilities
(RAW, MANUAL_POST_PROCESSING), `getImageCaptureCapabilities().supportedOutputFormats`, the NR/edge
mode lists, Impeller backend = Vulkan, max texture size, and total RAM. iOS:
`availableRawPhotoPixelFormatTypes` (Bayer present on the selected lens) and device RAM.

| Tier | Who | Capture | Develop |
|---|---|---|---|
| **A: RAW** | Android FULL/LEVEL_3 with `OUTPUT_FORMAT_RAW`, Vulkan, ≥6 GB RAM. iPhones with Bayer RAW (incl. non-Pro) | Single-frame Bayer DNG (Android: `MINIMIZE_LATENCY`, AWB lock/fixed gains. iOS: `.speed`, locked WB gains, 1.0× on a physical lens). Optional `RAW_JPEG` for a quick preview and per-model LUT fitting | GPU: black/shading/WB → MHC → ForwardMatrix → linear → film LUT, half-float tiles (flutter_gpu or native Core Image/Vulkan). 12 MP, which suits a film look |
| **B: clean JPEG** | Android FULL without usable RAW, or when the user wants speed | JPEG through still-only keys (CameraX 1.7): NR `OFF`/`MINIMAL`, EDGE `OFF`, AWB lock or CCT (API 36), `MINIMIZE_LATENCY`. Verify through CaptureResult. iOS fallback = `.speed` HEIC/JPEG | Inverse tone curve (per-model LUT, or a generic smoothstep⁻¹ + sRGB⁻¹) → film LUT. GPU 8-bit is acceptable |
| **C: legacy** | LIMITED/LEGACY, GL-only Impeller fallback, ≤4 GB | Default JPEG, ZSL for speed. Cap processing at 12 MP | CPU isolate (today's path), generic inverse curve + a mild 0.7 px desharpen, smaller grain kernel |

**ProRAW (48 MP)** is an opt-in "max detail" setting for Pro iPhones only. Warn about 2–3 s per shot.
Use the linear-ProRAW CIRAWFilter settings.

**Cheapest next steps (one build, plus speed plans):**

1. Bump the fork to CameraX 1.7.0 and patch `setStillCaptureRequestOption` and the still capture
   callback.
2. Add a debug probe that captures the same scene as JPEG(default), JPEG(clean keys) and DNG, and
   logs the result keys.
3. On iOS, a `.speed` + Bayer RAW toggle.
4. Measure develop time per tier with `Probe('develop.raw')`.

---

## Sources

**Android / CameraX**
1. https://developer.android.com/blog/posts/introducing-camera-x-powerful-video-recording-and-pro-level-image-capture: CameraX 1.5, `OUTPUT_FORMAT_RAW/RAW_JPEG`, Ultra HDR with extensions, SessionConfig.
2. https://developer.android.com/jetpack/androidx/releases/camera: release notes (1.7.0 stable, Interop V2, RAW fixes, CameraPipe, LLB, minSdk).
3. https://developer.android.com/reference/androidx/camera/camera2/interop/ImageCaptureCamera2Interop: still-only request options, template and callback (1.7.0).
4. https://developer.android.com/media/camera/camerax/take-photo/zsl: ZSL requirements, ring buffer, flash/extension limits.
5. https://groups.google.com/a/android.com/g/camerax-developers/c/ZziaYoXvle4: interop on ImageCapture hits the repeating request (pre-1.7).
6. https://groups.google.com/a/android.com/g/camerax-developers/c/K59xe88Z5BU: Pixel HDR+ overrides EV comp, and NR OFF disables it.
7. https://groups.google.com/a/android.com/g/camerax-developers/c/Ip8pRuEMePY: ZSL cropping on Pixel 8 Pro.
8. https://developer.android.com/reference/android/hardware/camera2/CaptureRequest: request key semantics.
9. https://android.googlesource.com/platform/system/media/+/30bf75b/camera/docs/metadata_properties.xml: tonemap and NR mode requirements per capability.
10. https://developer.android.com/reference/android/hardware/camera2/params/TonemapCurve: contrast-curve format and max points.
11. https://forum.developer.samsung.com/t/bug-report-tonemap-curves-doesnt-work-and-questions-about-camera2-api-galaxy-m51/10564: Samsung tonemap curve applied to green only.
12. https://developer.android.com/sdk/api_diff/36/changes/android.hardware.camera2.CameraMetadata: API 36 CCT white balance, AE priority, night indicator.
13. https://android-developers.googleblog.com/2025/02/second-beta-android16.html: Android 16 hybrid AE.
14. https://developer.android.com/media/camera/camera2/low-light-boost: Low Light Boost AE mode.
15. https://developer.android.com/media/camera/camerax/extensions-api: CameraX extension modes and availability.
16. https://source.android.com/docs/core/camera/ultra-hdr: JPEG_R capture, HAL vs framework composite.
17. https://developer.android.com/media/platform/hdr-image-format: Ultra HDR format spec.
18. https://androidauthority.com/android-15-performance-class-ultra-hdr-3480620: performance class 15 requires Ultra HDR.
19. https://developer.android.com/reference/android/graphics/ImageFormat: `YCBCR_P010`, `HEIC_ULTRAHDR`.
20. https://source.android.com/docs/core/camera/versioning: hardware levels (LIMITED/FULL/LEVEL_3).
21. https://blinqdroid.com/guides/check-camera2-support-android/: hardware level reported per lens.
22. https://opencamera.org.uk/help.html: Open Camera NR/edge mode options, Pixel HDR+ conditions, RAW caveats.
23. https://sourceforge.net/p/opencamera/tickets/1015/: Open Camera DNG white level 1023 on Pixel 6 Pro.
24. https://sourceforge.net/p/opencamera/tickets/1058: Xiaomi hides lenses from Camera2.
25. https://www.androidauthority.com/samsung-default-app-open-camera-comparison-3726024/: Samsung processing vs Open Camera (S25, A16).
26. https://eu.community.samsung.com/t5/galaxy-s22-series/too-much-noise-reduction-and-sharpness-photos-look-like/td-p/5890196: Samsung NR complaints, Open Camera workaround.
27. https://forum.developer.samsung.com/t/capturing-200mp-photos-programmatically-on-s23/38376: no 200 MP through Camera2/CameraX.
28. https://us.community.samsung.com/t5/Galaxy-S25/Main-camera-doesn-t-work-with-3rd-party-apps/m-p/3127038/highlight/true: S25 third-party RAW10 vs RAW_SENSOR.
29. https://www.androidpolice.com/why-third-party-android-camera-apps-awful/: OEMs expose limited features to Camera2.
30. https://piunikaweb.com/2024/01/26/oneplus-12-joins-google-pixel-with-camera2-camerax-support: OnePlus 12 extensions.
31. https://discuss.pixls.us/t/quad-bayer-demosaic-support/54436: Pixel exposes unbinned quad-Bayer RAW.
32. https://developer.android.com/reference/android/hardware/camera2/DngCreator: DNG writer and CFA layout.
33. https://developer.android.com/reference/kotlin/android/hardware/camera2/params/LensShadingMap: 4×N×M shading gains.
34. https://discuss.pixls.us/t/smartphone-dngs-and-lens-shading/24858: GainMap in OpcodeList2/3 in phone DNGs.
35. https://android.googlesource.com/platform/cts/+/01f2172/apps/CameraITS/pymodules/its/dng.py: which DNG matrices change per shot.
36. https://android.googlesource.com/platform/external/dng_sdk/+/e26fa7d/source/dng_color_spec.cpp: matrix interpolation by temperature.
37. https://developer.android.com/guide/topics/renderscript/migrate: RenderScript Toolkit and Vulkan/GLES compute.
38. https://github.com/v6p/motioncam: MotionCam fork (Halide generators, licence caveat).

**iOS / Apple**

39. https://developer.apple.com/videos/play/wwdc2026/304: high-resolution capture, prioritization limits per resolution, prepared settings.
40. https://developer.apple.com/videos/play/wwdc2026/8018/: lab notes (manual exposure only with `.speed`, binned Bayer RAW, ProRAW 48 MP).
41. https://developer.apple.com/videos/play/wwdc2026/305/: RAW 9 CIRAWFilter, memoryLimit, scaleFactor, tiling.
42. https://developer.apple.com/videos/play/wwdc2021/10247: photo quality prioritization levels.
43. https://developer.apple.com/videos/play/wwdc2023/10105/: deferred processing, responsive capture.
44. https://developer.apple.com/videos/play/wwdc2024/10162/: Constant Color.
45. https://developer.apple.com/documentation/avfoundation/capturing-photos-in-raw-and-apple-proraw-formats: RAW/ProRAW capture setup.
46. https://developer.apple.com/documentation/avfoundation/avcapturedevice/setwhitebalancemodelocked(with:completionhandler:): WB lock with gains.
47. https://developer.apple.com/forums/thread/853978: quad-Bayer RAW request, Bayer levels.
48. https://developer.apple.com/forums/thread/825883: Bayer RAW restrictions, ProRAW linear settings.
49. https://developer.apple.com/forums/thread/715452: 48 MP ProRAW configuration.
50. https://developer.apple.com/forums/thread/776538: 48 MP ProRAW capture and decode timings.
51. https://developer.apple.com/forums/thread/837436: iOS 27 Styles applied to third-party captures.
52. https://developer.apple.com/forums/thread/772498: reading the gain map from AVCapturePhoto.
53. https://developer.apple.com/forums/thread/791283: gain map conversion when transcoding.
54. https://developer.apple.com/forums/thread/130735: `isGlobalToneMappingEnabled` behaviour.
55. https://developer.apple.com/forums/thread/851397: CIRAWFilter memory and scaleFactor for 48 MP.
56. https://developer.apple.com/forums/thread/792999: deferred proxy needs the Photos library.
57. https://lux.camera/understanding-proraw/: ProRAW internals, file sizes, 50 ms vs 2–3 s.
58. https://lux.camera/process-zero-manual: Process Zero limits (12 MP, single frame).
59. https://www.notebookcheck.net/Halide-Mark-III-for-iPhone-promises-better-picture-quality-and-more-realistic-RAW.1214462.0.html: Process Zero II.
60. https://macworld.com/article/3264217/halide-mark-iii-vs-apples-new-iphone-18-pro-camera-app.html: Styles limited to the Camera app.
61. https://gregbenzphotography.com/hdr-photos/iso-21496-1-gain-maps-share-hdr-photos: ISO 21496-1 support.
62. https://developer.apple.com/tutorials/data/documentation/bundleresources/entitlements/com.apple.developer.kernel.increased-memory-limit.md: memory entitlement.

**Demosaic / unprocessing**

63. https://casual-effects.com/research/McGuire2009Bayer/bayer-jgt09.pdf: GPU Malvar-He-Cutler.
64. https://git.libcamera.org/libcamera/libcamera.git/tree/src/qcam/assets/shader/bayer_8.frag?h=v0.0.1: GLES Bayer shader.
65. https://ipol.im/pub/art/2011/g_mhcd/revisions/2011-08-14/article.pdf: MHC quality comparison.
66. https://openaccess.thecvf.com/content_CVPR_2019/papers/Brooks_Unprocessing_Images_for_Learned_Raw_Denoising_CVPR_2019_paper.pdf: inverse ISP steps.
67. https://github.com/timothybrooks/unprocessing: reference code for the inverse tone curve and WB.
68. https://openaccess.thecvf.com/content_cvpr_2016/papers/Nguyen_RAW_Image_Reconstruction_CVPR_2016_paper.pdf: RAW reconstruction from JPEG.
69. https://openaccess.thecvf.com/content_cvpr_2017/papers/Li_Radiometric_Calibration_From_CVPR_2017_paper.pdf: radiometric calibration.
70. https://people.csail.mit.edu/fredo/comp-photo-book/22-appendices-13-dng-the-digital-negative.html: DNG colour model.

**Flutter / GPU**

71. https://docs.flutter.dev/perf/impeller: Impeller defaults, Vulkan API 29+, GL fallback.
72. https://flutter.googlesource.com/mirrors/engine/+/refs/heads/main/impeller/docs/android.md: Vulkan 1.1 requirement.
73. https://flutter.googlesource.com/mirrors/flutter/+show/HEAD/docs/engine/impeller/Flutter-GPU.md: flutter_gpu preview status.
74. https://api.flutter.dev/flutter/flutter_gpu/PixelFormat.html: float16 and float32 formats.
75. https://api.flutter.dev/flutter/flutter_gpu/GpuImageSurface-class.html: render-to-ui.Image surface.
76. https://api.flutter.dev/flutter/dart-ui/Picture/toImageSync.html and https://api.flutter.dev/flutter/dart-ui/TargetPixelFormat.html: target formats.
77. https://github.com/flutter/engine/pull/51748: iOS 10-bit layer format, toImage caveats.
78. https://docs.flutter.dev/release/breaking-changes/opengles-render-to-texture-top-down: GLES RTT orientation.
79. https://pub.dev/packages/mural: silent downscaling above the max texture size, tiling.
80. https://android.googlesource.com/platform/external/angle/+/f6e73131c5/doc/ResourceLimits.md: GLES texture limits range.
81. https://docs.vulkan.org/refpages/latest/refpages/source/Required_Limits.html: Vulkan `maxImageDimension2D` minimum.
82. https://developer.apple.com/forums/thread/721046: Metal 8192 texture limit crash.
