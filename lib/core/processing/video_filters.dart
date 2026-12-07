import 'dart:math' as math;

import '../../features/cameras/domain/camera_spec.dart';
import 'cine_strip.dart';
import 'crop_math.dart';
import 'specials.dart';
import 'film/film_profile.dart';
import 'film/grain_plates.dart';
import 'look_spec.dart';

/// Per-camera video encode settings.
class VideoProfile {
  const VideoProfile({
    required this.longEdge,
    required this.fps,
    required this.bitrateKbps,
    this.upscale = 1,
    this.audioArgs = const ['-c:a', 'aac', '-b:a', '128k'],
    this.audioFilter,
  });

  final int longEdge;
  final String fps;
  final int bitrateKbps;

  /// Nearest-neighbour upscale in a second pass (keeps fat pixels crisp).
  final int upscale;
  final List<String> audioArgs;
  final String? audioFilter;

  /// Super 8 sound film (a magnetic stripe beside the picture): mono, thin
  /// (no deep bass, no crisp top), gently squashed, a slow wow and a faster
  /// flutter from the transport, and a faint hiss.
  ///
  /// The chains start and end with [_clean]: a Super 8 take failed on the
  /// phone (FFmpeg 8) with "Input contains (near) NaN/+-Inf" at the AAC
  /// encoder, so no bad sample gets into the IIR filters or out to AAC.
  static const super8Audio =
      'aformat=sample_fmts=dbl:channel_layouts=mono,$_clean,'
      'highpass=f=120,lowpass=f=6000,lowpass=f=7500,'
      'acompressor=threshold=0.1:ratio=3:attack=15:release=250:makeup=2,'
      'vibrato=f=0.7:d=0.25,vibrato=f=6.5:d=0.012,'
      "aeval=exprs='val(0)+0.0025*(random(0)*2-1)',$_clean";

  /// 90s camcorder tape: mono, a little muffled, tape hiss (half what it
  /// was in 2.1.6: it was too loud) that the
  /// automatic level control pumps up in the quiet bits (hiss goes in before
  /// the compressor), a slight wow, and a click as the heads engage.
  static const camcorderAudio =
      'aformat=sample_fmts=dbl:channel_layouts=mono,$_clean,'
      'highpass=f=90,lowpass=f=8000,lowpass=f=9500,'
      "aeval=exprs='val(0)+0.002*(random(0)*2-1)+if(lt(t,0.012),0.15*(random(1)*2-1)*(1-t/0.012),0)',"
      'acompressor=threshold=0.05:ratio=6:attack=5:release=400:makeup=3,'
      'vibrato=f=0.5:d=0.1,$_clean';

  /// NaN -> silence, anything out of range clipped to full scale.
  static const _clean = "aeval=exprs='if(isnan(val(0)),0,clip(val(0),-1,1))'";

  static VideoProfile forSpec(CameraSpec spec) {
    if (spec.film case final f? when f.gate == 0) {
      // Big-screen cine film (Epic 70): 24 fps, clean stereo sound.
      return const VideoProfile(longEdge: 1280, fps: '24', bitrateKbps: 8000);
    }
    if (spec.film != null) {
      // Super 8: 18 fps, sound-camera style mono audio.
      return const VideoProfile(
        longEdge: 720,
        fps: '18',
        bitrateKbps: 4500, // grain is expensive to encode; starve it and it smears
        audioArgs: ['-c:a', 'aac', '-b:a', '80k', '-ac', '1', '-ar', '32000'],
        audioFilter: super8Audio,
      );
    }
    return switch (spec.look!.kind) {
      // 2003 compacts: 640x480 movie mode at 15 fps, mono audio.
      ShaderKind.ccd || ShaderKind.film => const VideoProfile(
        longEdge: 640,
        fps: '15',
        bitrateKbps: 2500,
        audioArgs: ['-c:a', 'aac', '-b:a', '64k', '-ac', '1'],
        audioFilter: '$_clean,highpass=f=150,lowpass=f=7000,$_clean',
      ),
      // QCIF-class phone video, 12 fps, 8 kHz voice-band audio.
      ShaderKind.jpegPixel => const VideoProfile(
        longEdge: 176,
        fps: '12',
        bitrateKbps: 96,
        upscale: 3,
        audioArgs: ['-c:a', 'aac', '-b:a', '24k', '-ac', '1', '-ar', '8000'],
        audioFilter: '$_clean,highpass=f=300,lowpass=f=3400,$_clean',
      ),
      ShaderKind.vhs => const VideoProfile(
        longEdge: 640,
        fps: '30000/1001',
        bitrateKbps: 1800,
        audioArgs: ['-c:a', 'aac', '-b:a', '96k', '-ac', '1'],
        audioFilter: camcorderAudio,
      ),
    };
  }
}

/// Builds FFmpeg filtergraphs that reproduce each look, using only filters
/// compiled into the LGPL "min" FFmpegKit build (no GPL filters such as
/// boxblur / eq / hqdn3d, no libfreetype). test/video_filters_lgpl_test.dart
/// fails the build if a GPL-only filter sneaks back in.
class VideoFilters {
  const VideoFilters._();

  static String _f(double v) => v.toStringAsFixed(5);

  /// lutrgb expression for one channel: offset, exposure, clip, gamma,
  /// S-curve, black/white points, optional posterise.
  static String toneExpr(LookSpec look, double offset, {double posterize = 0}) {
    final p = _f(look.pivot), k = _f(look.contrast), g = _f(look.gamma);
    final b = _f(look.black), w = _f(look.white - look.black);
    final x = 'st(0,pow(clip((val/255+${_f(offset)})*${_f(look.exposure)},0,1),$g))';
    final s = 'if(lt(ld(0),$p),$p*pow(ld(0)/$p,$k),1-(1-$p)*pow((1-ld(0))/(1-$p),$k))';
    final y = '($b+$w*$s)';
    final out = posterize > 1
        ? 'round(clip($y,0,1)*${_f(posterize)})/${_f(posterize)}*255'
        : 'clip($y,0,1)*255';
    return '$x;$out';
  }

  static String colorMatrix(LookSpec look) {
    final m = look.combinedMatrix();
    return 'colorchannelmixer='
        'rr=${_f(m[0])}:rg=${_f(m[1])}:rb=${_f(m[2])}:'
        'gr=${_f(m[3])}:gg=${_f(m[4])}:gb=${_f(m[5])}:'
        'br=${_f(m[6])}:bg=${_f(m[7])}:bb=${_f(m[8])}';
  }

  static String lut(LookSpec look, {double posterize = 0}) {
    final o = look.combinedOffset();
    return "lutrgb=r='${toneExpr(look, o[0], posterize: posterize)}'"
        ":g='${toneExpr(look, o[1], posterize: posterize)}'"
        ":b='${toneExpr(look, o[2], posterize: posterize)}'";
  }

  /// Even output size for an oriented crop.
  static (int, int) outputSize(PixelRect crop, VideoProfile profile) {
    final (w, h) = CropMath.fitLongEdge(crop.width, crop.height, profile.longEdge);
    return (math.max(2, w - w % 2), math.max(2, h - h % 2));
  }

  static List<String> _geometry(
    PixelRect crop,
    int rotateTurns,
    int outW,
    int outH,
    VideoProfile profile, {
    bool slow = false,
  }) => [
    'crop=${crop.width}:${crop.height}:${crop.x}:${crop.y}',
    ...switch (rotateTurns % 4) {
      1 => ['transpose=1'],
      2 => ['hflip', 'vflip'],
      3 => ['transpose=2'],
      _ => const <String>[],
    },
    'scale=$outW:$outH:flags=area',
    // SLOW: half speed, the frames between blended (not doubled).
    if (slow) ...[
      'setpts=${Specials.slowFactor}*PTS',
      'framerate=fps=${profile.fps}',
    ] else
      'fps=${profile.fps}',
    'setsar=1',
  ];

  /// Digital looks. Inputs: [0:v] camera clip, [1:v] scanline PNG (VHS only,
  /// looped), [N:v] timestamp PNG sequence (if [hasOsd]). Output: [vout].
  static String graph({
    required LookSpec look,
    required PixelRect crop,
    required int outW,
    required int outH,
    required VideoProfile profile,
    required bool hasOsd,
    required int osdInputIndex,
    required int osdW,
    required int osdH,
    int rotateTurns = 0,
    List<String> extraOverlays = const [],
    List<String> tapeOverlays = const [],
    String Function(String from, String to)? lens,
    String Function(String from, String to)? glass,
    bool slow = false,
  }) {
    final chain = _geometry(crop, rotateTurns, outW, outH, profile, slow: slow);
    final framed = chain.length;

    switch (look.kind) {
      case ShaderKind.ccd || ShaderKind.film:
        chain
          ..add('unsharp=5:5:${_f(look.sharpen * 1.6)}:5:5:0')
          ..add('format=gbrp')
          ..add(colorMatrix(look))
          ..add(lut(look))
          ..add('format=yuv420p');
        final cn = (look.chromaNoise * 255 * 0.6).round();
        chain.add('noise=c1s=$cn:c2s=$cn:c1f=t:c2f=t');
      case ShaderKind.jpegPixel:
        if (look.vignette > 0) chain.add('vignette=a=${_f(look.vignette * 3.2)}');
        chain
          ..add('format=gbrp')
          ..add(colorMatrix(look))
          ..add(lut(look, posterize: look.posterize))
          ..add('format=yuv420p')
          ..add('noise=alls=${(look.grainAmount * 255).round()}:allf=t');
      case ShaderKind.vhs:
        final bleedH = (look.bleed * 6).round();
        final jit = _f(look.jitter * 2.5);
        chain
          // ~240 lines of horizontal luma resolution.
          ..add('scale=${(outW * 0.45).round() & ~1}:$outH:flags=bilinear')
          ..add('scale=$outW:$outH:flags=bicubic')
          // The camcorder's edge "enhancement": bright halos round dark
          // edges (a wide luma unsharp).
          ..add('unsharp=9:9:0.85:3:3:0')
          ..add('pad=${outW + 16}:$outH:8:0')
          // time-base wobble, and now and then (unpredictably) a frame that
          // hops sideways
          ..add(
            "crop=$outW:$outH:'8+$jit*sin(t*2.3)+$jit*(random(0)-0.5)+gt(random(1),0.985)*(random(2)-0.5)*12':0",
          )
          ..add('vignette=a=${_f(look.vignette * 3.2)}')
          ..add('format=gbrp')
          ..add(colorMatrix(look))
          ..add(lut(look))
          ..add('format=yuv444p')
          ..add('chromashift=cbh=$bleedH:crh=${(bleedH * 0.6).round()}')
          // Soft tape chroma. avgblur (LGPL) on the chroma planes only;
          // boxblur would be equivalent but is GPL-only and absent from the
          // min build ("Error initializing complex filters").
          ..add('avgblur=sizeX=3:sizeY=1:planes=6')
          ..add('noise=c0s=${(look.grainAmount * 255).round()}:c0f=t+u');
    }

    final g = StringBuffer(_head(chain, framed, glass, '[base]'));
    var last = 'base';
    // The lens (VideoLens), on the picture, under the scanlines and OSD.
    if (lens != null) {
      g.write(';${lens(last, 'lensed')}');
      last = 'lensed';
    }
    if (look.kind == ShaderKind.vhs) {
      g.write(';[$last][1:v]overlay=0:0:shortest=1:format=auto[scan]');
      last = 'scan';
      // Dropouts on the tape (under the OSD): see TapeDropouts.
      for (var i = 0; i < tapeOverlays.length; i++) {
        g.write(';[$last]${tapeOverlays[i]}[tape$i]');
        last = 'tape$i';
      }
    }
    if (hasOsd) {
      final x = outW - osdW - (outW * 0.06).round();
      final y = outH - osdH - (outH * 0.06).round();
      g.write(';[$last][$osdInputIndex:v]overlay=$x:$y:eof_action=repeat[osd]');
      last = 'osd';
    }
    // Further decals: each entry is "[N:v]overlay=..." (see OsdLayer).
    for (var i = 0; i < extraOverlays.length; i++) {
      g.write(';[$last]${extraOverlays[i]}[dec$i]');
      last = 'dec$i';
    }
    g.write(';[$last]format=yuv420p[vout]');
    return g.toString();
  }

  /// Super 8. Inputs: [0:v] camera clip, [1:v] looping dust/hair PNG
  /// sequence, [2:v] the film strip around the frame (CineStrip, canvas
  /// [canvasW]x[canvasH]). [cubePath] is the stock's LUT with sRGB input
  /// (same film model as the preview and the stills). The picture is
  /// [outW]x[outH]; the reel is the full-gate scan around it.
  static String filmGraph({
    required FilmProfile film,
    required GrainStrength grain,
    required String cubePath,
    required PixelRect crop,
    required int outW,
    required int outH,
    required VideoProfile profile,
    int rotateTurns = 0,
    int? canvasW,
    int? canvasH,
    int? cueInput,
    List<(double, double)> cueTimes = const [],
    bool stripPortrait = false,
    String Function(String from, String to)? lens,
    String Function(String from, String to)? glass,
    bool slow = false,
  }) {
    // [canvasW] x [canvasH]: the strip, holes on the left. A portrait frame
    // goes in on its side ([stripPortrait]) and the strip is turned back up.
    final cw = canvasW ?? outW, chh = canvasH ?? outH;
    final (fw, fh) = stripPortrait ? (outH, outW) : (outW, outH);
    final (ow, oh) = stripPortrait ? (chh, cw) : (cw, chh);
    // A cinema print sits still in the gate (no weave at all).
    final weaveX = film.weave == 0 ? 0.0 : math.max(1.0, outH * 0.0035 * film.weave);
    final weaveY = film.weave == 0 ? 0.0 : math.max(1.0, outH * 0.0055 * film.weave);
    final pad = (math.max(weaveX, weaveY) * 2).ceil() + 2;
    final halSigma = _f(math.max(2.0, outH * 0.014));
    final res = film.grainResolution * grain.resolution;
    final grainW = (outW * res / outH / 1.3).round().clamp(64, outW) & ~1;
    final grainH = (res / 1.3).round().clamp(48, outH) & ~1;
    // The grain stream below has a std of ~24 levels; grainmerge adds it.
    // Matched to the owner's Super 8 scans (fine, ~0.015 high-pass in the frame).
    final grainOpacity = _f((film.grainAmount * grain.factor * 255 / 24 * 0.3).clamp(0.0, 1.0));
    // Grey levels of grain at mid-grey; deep shadows and highlights carry
    // about half.
    final amp = film.grainAmount * grain.factor * 255 / GrainPlates.scale;
    final plateMix = 'clip(x+(y-128)*${_f(amp)}*(0.55+1.8*(x/255)*(1-x/255)),0,255)';
    final halOpacity = _f((film.halation * 1.6).clamp(0.0, 1.0));
    final hr = (255 * film.halationColor[0]).round(), hg = (255 * film.halationColor[1]).round();
    final hb = (255 * film.halationColor[2]).round();

    // Stocks made of grain (plates on input 3): the picture softens to the
    // grain's own size, so detail stops at the grain.
    final form = film.process.formation;
    final plateScale = form == null ? 0.0 : GrainPlates.filmScale(form, outH, grain.resolution);
    final softness = form == null
        ? math.max(0.6, outH / 720 * 1.1)
        : math.max(0.6, form.clouds[1] * plateScale);
    final framing = _geometry(crop, rotateTurns, outW, outH, profile, slow: slow);
    final base = [
      ...framing,
      // Super 8 is soft: a small lens on a 5.8 mm frame.
      'gblur=sigma=${_f(softness)}',
      'format=gbrp',
      "lut3d=file='$cubePath':interp=tetrahedral",
      // Exposure flicker: a jump every frame plus a slow pulse (uneven
      // shutter and lamp), clearly visible like real home movies.
      'format=yuv444p',
      "hue=b='${_f(1.1 * film.flicker)}*(random(3)-0.5)+${_f(0.35 * film.flicker)}*sin(6.1*t)*sin(1.7*t)'",
      'format=gbrp',
      'split=2[img][hi]',
    ];
    // Full-gate composite: the frame, slivers of its neighbours across the
    // frame lines, then the strip (edges, sprocket hole) on top.
    final x0 = (CineStrip.picX * cw).round(), y0 = (CineStrip.picY * chh).round();
    final gapPx = (CineStrip.gap * chh).round();
    final topH = math.max(2, y0 - gapPx), botY = y0 + fh + gapPx, botH = math.max(2, chh - botY);
    final strip = film.gate > 0
        ? [
            '[dusty]${stripPortrait ? 'transpose=2,' : ''}split=3[fa][fb][fc]',
            '[fb]crop=$fw:$topH:0:${fh - topH}[ftop]',
            '[fc]crop=$fw:$botH:0:0[fbot]',
            '[fa]pad=$cw:$chh:$x0:$y0:color=0x120c0a[c0]',
            '[c0][ftop]overlay=$x0:0[c1]',
            '[c1][fbot]overlay=$x0:$botY[c2]',
            '[c2][2:v]overlay=0:0:format=auto${stripPortrait ? ',transpose=1' : ''}[gated]',
          ]
        : cueInput != null && cueTimes.isNotEmpty
        // Reel-change cue marks: a dot top right for four frames.
        ? [
            "[dusty][$cueInput:v]overlay=0:0:format=auto:enable='"
                "${cueTimes.map((c) => 'between(t,${_f(c.$1)},${_f(c.$2)})').join('+')}'[gated]",
          ]
        : ['[dusty]null[gated]'];

    return [
      _head(base, framing.length, glass, ''),
      // Halation: highlights -> red-orange glow -> screen.
      "[hi]lutrgb=r='clip((val-205)*${hr / 255 * 4.2},0,255)':g='clip((val-205)*${hg / 255 * 4.2},0,255)'"
          ":b='clip((val-205)*${hb / 255 * 4.2},0,255)',gblur=sigma=$halSigma[glow]",
      '[img][glow]blend=all_mode=screen:all_opacity=$halOpacity[hal]',
      if (form == null) ...[
        // Coarse grain: mid-grey noise at grain resolution, scaled up, merged.
        // Mostly-luma noise with a little chroma, like dye clouds.
        'color=c=0x808080:s=${grainW}x$grainH:r=${profile.fps},format=yuv444p,'
            'noise=c0s=100:c0f=t+u:c1s=${(60 * film.grainChroma).round()}:c1f=t+u'
            ':c2s=${(60 * film.grainChroma).round()}:c2f=t+u,scale=$outW:$outH:flags=bicubic,format=gbrp[grain]',
        '[hal][grain]blend=all_mode=grainmerge:all_opacity=$grainOpacity:shortest=1[grained]',
      ] else ...[
        // Formed grain: a plate per frame at a random offset, added in
        // proportion to the tone (strongest in the mid-tones, as formed
        // grain shows) through a precomputed 8-bit table.
        '[3:v]format=gbrp,crop=$outW:$outH:'
            "'random(5)*${2 * GrainPlates.margin(outH)}':'random(6)*${2 * GrainPlates.margin(outH)}'[grain]",
        "[hal][grain]lut2=c0='$plateMix':c1='$plateMix':c2='$plateMix'[grained]",
      ],
      '[grained]format=yuv444p,vignette=a=${_f(film.vignette * 2.2)}[vig]',
      if (lens == null)
        '[vig][1:v]overlay=0:0:shortest=1:format=auto[dusty]'
      else ...[
        // The lens (VideoLens), on the picture before the strip.
        '[vig][1:v]overlay=0:0:shortest=1:format=auto[dusty0]',
        lens('dusty0', 'dusty'),
      ],
      ...strip,
      // Gate weave: the film hops a pixel or two in the gate every frame.
      '[gated]pad=${ow + 2 * pad}:${oh + 2 * pad}:$pad:$pad:color=0x120c0a,'
          "crop=$ow:$oh:'$pad+${_f(weaveX)}*(random(1)-0.5)':'$pad+${_f(weaveY)}*(random(2)-0.5)',"
          'format=yuv420p[vout]',
    ].join(';');
  }

  /// The camera's picture through [chain] (its first [framed] filters the
  /// crop and turn) to [out]: the Colour filter's [glass] between the two,
  /// in front of the look.
  static String _head(List<String> chain, int framed, String Function(String, String)? glass, String out) {
    if (glass == null) return '[0:v]${chain.join(',')}$out';
    final frame = chain.take(framed).join(','), rest = chain.skip(framed).join(',');
    return '[0:v]${frame.isEmpty ? 'null' : frame}[framed];${glass('framed', 'glassed')};'
        '[glassed]${rest.isEmpty ? 'null' : rest}$out';
  }

  /// Filter names used by a filtergraph string (for the LGPL test).
  static Set<String> filterNames(String graph) {
    final names = <String>{};
    for (final chain in graph.split(';')) {
      var rest = chain.trim();
      // Strip leading [labels].
      while (rest.startsWith('[')) {
        rest = rest.substring(rest.indexOf(']') + 1);
      }
      for (final part in _splitTopLevel(rest, ',')) {
        var f = part.trim();
        while (f.startsWith('[')) {
          f = f.substring(f.indexOf(']') + 1);
        }
        final name = f.split(RegExp(r'[=\[]')).first.trim();
        if (name.isNotEmpty) names.add(name);
      }
    }
    return names;
  }

  /// Splits on [sep] outside single quotes.
  static List<String> _splitTopLevel(String s, String sep) {
    final out = <String>[];
    var quoted = false;
    var start = 0;
    for (var i = 0; i < s.length; i++) {
      final c = s[i];
      if (c == "'") quoted = !quoted;
      if (!quoted && c == sep) {
        out.add(s.substring(start, i));
        start = i + 1;
      }
    }
    out.add(s.substring(start));
    return out;
  }

  /// Sanity check used by tests: profile + timestamp style combination.
  static bool wantsOsd(CameraSpec spec, bool timestampEnabled) =>
      timestampEnabled && spec.timestampStyle != TimestampStyle.none;
}
