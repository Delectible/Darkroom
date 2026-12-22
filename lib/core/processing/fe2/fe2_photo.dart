import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../../features/cameras/domain/camera_catalog.dart';
import '../capture_decode.dart';
import '../film/film_profile.dart';
import '../photo_pipeline.dart';
import 'fe2_check.dart';
import 'fe2_cpu.dart';
import 'fe2_cpu_engine.dart';
import 'fe2_math.dart';
import 'fe2_pack.dart';

/// How the app's cameras map onto Film Engine 2.
class Fe2App {
  const Fe2App._();

  /// App film stock (FilmProfile.id) -> the pack's stock. Video stocks
  /// stay on today's engine.
  static const stocks = {
    'ektar100': 'sunny100',
    'portra400': 'soft400',
    'hp5plus400': 'noir400',
    'polaroid600': 'instant',
    'gold200': 'summer200',
    'cinestill800t': 'neon800t',
    'velvia50': 'postcard50',
    'superia400': 'snapshot27',
  };

  /// The pack's stock for a camera, or null (digital, video, unknown).
  static String? stockFor(String cameraId) {
    final film = CameraCatalog.byId(cameraId).film;
    return film == null ? null : stocks[film.id];
  }

  /// The Grain setting: times the grain's size.
  static double grainScale(GrainStrength g) => switch (g) {
    GrainStrength.weak => 0.6,
    GrainStrength.normal => 1.0,
    GrainStrength.strong => 1.6,
  };

  /// The light the shot was taken in: what the phone measured (its white
  /// balance, read at capture), else a guess from how bright the scene was.
  static String light(String? measured, double? sceneEv) {
    if (measured != null) return measured;
    if (sceneEv == null || sceneEv >= 10) return 'day';
    return sceneEv >= 7 ? 'mixed' : 'tungsten';
  }

  static Fe2Shot shot(PhotoJob job, double? sceneEv, bool flash) => Fe2Shot(
    ev: sceneEv,
    light: light(job.light, sceneEv),
    glass: job.glass?.name,
    flash: flash,
    comp: job.exposureComp,
  );
}

/// A shot ready for Film Engine 2 (Fe2Photo.front): the picture at the
/// stock's scan size, its meter and the meter copy's picture.
class Fe2Prepared {
  Fe2Prepared(
    this.stage,
    this.stock,
    this.shot,
    this.grainScale,
    this.meter,
    this.proxy,
    this.lw,
    this.lh,
    this.f,
  );

  final PhotoStage stage;
  final String stock;
  final Fe2Shot shot;
  final double grainScale;
  final Fe2Meter meter;
  final Uint8List proxy;
  final int lw, lh, f;
  int frontMs = 0, loadMs = 0;
  Fe2Exposure? exposure;

  /// Prepared at capture ([Fe2Ahead]): [frontMs] then is the read back.
  bool ahead = false;
}

/// A shot's Film Engine 2 front, done right after capture (with the
/// darkroom's picture, from the same decode) and kept beside the raw file
/// until the print's turn: its turn then only runs the film. One file:
/// 'FE2A', a JSON header's length (4 bytes) and the header, the meter
/// copy's picture, the picture (RGB at the stock's scan size).
class Fe2Ahead {
  const Fe2Ahead._();

  static String pathOf(String rawPath) => '$rawPath.fe2';

  /// Front + preview at capture (an isolate). False: not a Film Engine 2
  /// shot (the caller makes the usual preview).
  static bool prepare(PhotoJob job, String packJson) {
    final p = Fe2Photo.front(job, packJson, saved: false);
    if (p == null) return false;
    final st = p.stage;
    final head = utf8.encode(
      jsonEncode({
        'v': 1,
        'stock': p.stock,
        'w': st.width,
        'h': st.height,
        'ev': st.sceneEv,
        'flash': st.flashFired,
        'orig': st.originalPath,
        'meter': p.meter.toJson(),
        'lw': p.lw,
        'lh': p.lh,
        'f': p.f,
        'proxy': p.proxy.length,
        'frontMs': p.frontMs,
        'loadMs': p.loadMs,
        'decode': st.decode,
      }),
    );
    final b = BytesBuilder(copy: false)
      ..add(ascii.encode('FE2A'))
      ..add((ByteData(4)..setUint32(0, head.length)).buffer.asUint8List())
      ..add(head)
      ..add(p.proxy)
      ..add(st.data);
    final path = pathOf(job.rawPath);
    File('$path.part')
      ..writeAsBytesSync(b.takeBytes(), flush: true)
      ..renameSync(path);
    PhotoPipeline.previewFrom(job, st);
    return true;
  }

  /// The prepared front, if there is one for [job] (the file is deleted).
  static Fe2Prepared? read(PhotoJob job, Fe2Pack pack) {
    final file = File(pathOf(job.rawPath));
    if (!file.existsSync()) return null;
    final t = Stopwatch()..start();
    try {
      final all = file.readAsBytesSync();
      if (ascii.decode(all.sublist(0, 4)) != 'FE2A') return null;
      final n = ByteData.sublistView(all, 4, 8).getUint32(0);
      final j = jsonDecode(utf8.decode(all.sublist(8, 8 + n))) as Map<String, dynamic>;
      final stock = j['stock'] as String;
      if (j['v'] != 1 || Fe2App.stockFor(job.cameraId) != stock || pack.stocks[stock] == null) return null;
      final w = j['w'] as int, h = j['h'] as int, pl = j['proxy'] as int;
      final at = 8 + n;
      if (all.length != at + pl + w * h * 3) return null;
      final m = j['meter'] as Map<String, dynamic>;
      final meter = Fe2Meter(
        ref: (m['ref'] as num).toDouble(),
        mean: [for (final v in m['mean'] as List) (v as num).toDouble()],
        white: (m['white'] as num).toDouble(),
      );
      final ev = (j['ev'] as num?)?.toDouble(), flash = j['flash'] as bool;
      final st = PhotoStage(Uint8List.sublistView(all, at + pl), w, h, ev, flash, j['orig'] as String?)
        ..decode = j['decode'] as String?;
      final shot = Fe2App.shot(job, ev, flash);
      return Fe2Prepared(
          st,
          stock,
          shot,
          Fe2App.grainScale(job.grain),
          meter,
          Uint8List.sublistView(all, at, at + pl),
          j['lw'] as int,
          j['lh'] as int,
          j['f'] as int,
        )
        ..ahead = true
        ..frontMs = t.elapsedMilliseconds
        ..loadMs = (j['frontMs'] as num).toInt()
        ..exposure = Fe2Exposure.of(pack, pack.stocks[stock]!, shot, w, h);
    } catch (_) {
      return null;
    } finally {
      try {
        file.deleteSync();
      } on FileSystemException {
        // gone already
      }
    }
  }
}

/// How Film Engine 2 exposed a shot, for its note and the Debug window:
/// the scene's light (EV at ISO 100, from the phone), what the camera could
/// do with it at the stock's speed (its EV range: widest aperture at the
/// slowest shutter to smallest at the fastest), the glass's loss, and the
/// stops the film ended up over (+) or under (-), and the light's cast.
class Fe2Exposure {
  const Fe2Exposure(
    this.ev,
    this.lo,
    this.hi,
    this.fixed,
    this.glass,
    this.stops,
    this.cast,
    this.flash,
    this.comp,
  );

  static Fe2Exposure of(Fe2Pack pack, Fe2Stock stock, Fe2Shot shot, int w, int h) {
    final fr = Fe2Frame(pack, stock, shot, w, h);
    final cam = stock.camera;
    final iso = log2(stock.iso / 100);
    return Fe2Exposure(
      shot.ev,
      log2(cam.aperture * cam.aperture / cam.slowest) - iso,
      cam.fixed ? null : log2(cam.smallest * cam.smallest / cam.fastest) - iso,
      cam.fixed,
      fr.glassFactor,
      fr.exposure,
      fr.castMult,
      shot.flash,
      shot.comp,
    );
  }

  final double? ev;
  final double lo;
  final double? hi;
  final bool fixed;
  final double glass, stops;
  final List<double> cast;
  final bool flash;
  final double comp;

  static String _f(double v) => '${v >= 0 ? '+' : ''}${v.toStringAsFixed(1)}';

  @override
  String toString() {
    final scene = ev == null ? 'EV ?' : 'EV ${ev!.toStringAsFixed(1)}';
    final range = fixed
        ? 'fixed EV ${lo.toStringAsFixed(1)}'
        : 'EV ${lo.toStringAsFixed(1)}-${hi!.toStringAsFixed(1)}';
    return '$scene, camera $range${comp != 0 ? ', dial ${_f(comp)}' : ''}'
        '${glass > 0.05 ? ', glass -${glass.toStringAsFixed(1)}' : ''}'
        '${flash ? ', flash' : ''}: ${_f(stops)} stops; cast '
        '${cast.map((c) => _f(log2(c))).join('/')}';
  }
}

/// Film Engine 2's isolate side: before the GPU ([front]) and after it
/// ([back]), or all on the CPU ([run]: the background worker). Whatever
/// goes wrong, a shot still comes out: the CPU if the GPU's picture fails
/// the check, the CPU's plain passes if its fast way fails, today's engine
/// if Film Engine 2 itself fails. Nothing here leaves a file behind: a
/// print cut short (the app closed) is made again from its raw file.
class Fe2Photo {
  const Fe2Photo._();

  /// Before [front] or [run]: the capture decoded the Debug way
  /// (PhotoPipeline.warm), unless the front was done at capture.
  static Future<void> warm(PhotoJob job, String packJson, DecodeAsk? ask) async {
    if (ask == null || ask.way == DecodeWay.dart) return;
    try {
      final id = Fe2App.stockFor(job.cameraId);
      if (id == null) return await CaptureDecode.warm(job, ask);
      if (File(Fe2Ahead.pathOf(job.rawPath)).existsSync()) return;
      await CaptureDecode.warm(job, ask, short: Fe2Pack.parse(packJson).stocks[id]!.scanPx);
    } catch (_) {
      // (a broken pack: front says so)
    }
  }

  /// Null if the camera has no Film Engine 2 stock.
  static Fe2Prepared? front(PhotoJob job, String packJson, {bool saved = true}) {
    final t = Stopwatch()..start();
    final id = Fe2App.stockFor(job.cameraId);
    if (id == null) return null;
    final pack = Fe2Pack.parse(packJson);
    // done at capture already (Fe2Ahead)?
    final ahead = saved ? Fe2Ahead.read(job, pack) : null;
    if (ahead != null) return ahead;
    final stock = pack.stocks[id]!;
    final st = PhotoPipeline.front(job, short: stock.scanPx, glass: false);
    final load = t.elapsedMilliseconds;
    final shot = Fe2App.shot(job, st.sceneEv, st.flashFired);
    final (meter, proxy, lw, lh) = Fe2Cpu.measure(pack, stock, shot, st.data, st.width, st.height);
    final f = Fe2Cpu.factor(pack, st.width, st.height);
    return Fe2Prepared(st, id, shot, Fe2App.grainScale(job.grain), meter, proxy, lw, lh, f)
      ..frontMs = t.elapsedMilliseconds
      ..loadMs = load
      ..exposure = Fe2Exposure.of(pack, stock, shot, st.width, st.height);
  }

  /// The film from the GPU's picture ([gpu], RGBA) if it passes the check,
  /// else on the CPU; then the rest. [note] says how the GPU went. On the
  /// CPU: the fast way (Fe2Fast), its back half in [bands] strips at once
  /// (each an isolate), or the [plain] passes (Debug).
  static Future<PhotoResult> back(
    PhotoJob job,
    Fe2Prepared p,
    String packJson,
    Uint8List? gpu,
    String note, {
    int bands = 1,
    bool plain = false,
  }) async {
    final st = p.stage;
    final t = Stopwatch()..start();
    var how = note;
    try {
      var done = false;
      if (gpu != null) {
        final size = gpu.length == st.width * st.height * 4;
        final (mean, worst) = size
            ? Fe2Check.compare(gpu, 4, st.width, st.height, p.proxy, p.lw, p.lh, p.f)
            : (double.infinity, double.infinity);
        final bad = size ? Fe2Check.verdict(mean, worst) : 'wrong size';
        if (bad == null) {
          final d = st.data;
          for (var i = 0, j = 0; i < d.length; i += 3, j += 4) {
            d[i] = gpu[j];
            d[i + 1] = gpu[j + 1];
            d[i + 2] = gpu[j + 2];
          }
          done = true;
          how = '$note, check ${mean.toStringAsFixed(1)}/${worst.toStringAsFixed(0)}';
        } else {
          how = '$note; ${Fe2Engines.rejected}: $bad';
        }
      }
      if (!done) {
        final pack = Fe2Pack.parse(packJson);
        final stock = pack.stocks[p.stock]!;
        Uint8List? out;
        var way = 'plain';
        if (!plain) {
          try {
            var peak = 0;
            out = await Fe2Cpu.developBanded(
              pack,
              stock,
              p.shot,
              st.data,
              st.width,
              st.height,
              p.meter,
              seed: job.seed,
              grainScale: p.grainScale,
              bands: bands,
              peak: (b) => peak = b,
            );
            way = 'fast${bands > 1 ? ' in $bands strips' : ''}, ${peak >> 20} MB';
          } catch (e) {
            way = 'plain (fast failed: $e)';
          }
        }
        // (the plain passes: one after another, with room left for the screen)
        out ??= Fe2Cpu.develop(
          pack,
          stock,
          p.shot,
          st.data,
          st.width,
          st.height,
          p.meter,
          seed: job.seed,
          grainScale: p.grainScale,
          device: Fe2CpuDevice(rest: 0.25),
        );
        st.data = out;
        how = '$how; CPU $way ${t.elapsedMilliseconds} ms';
      }
    } catch (e) {
      // Film Engine 2 itself failed: today's engine on the same frame.
      PhotoPipeline.oldFilm(job, st, glass: true);
      how = '$how; ${Fe2Engines.old}: $e';
    }
    final film = t.elapsedMilliseconds;
    final r = PhotoPipeline.back(job, st);
    return r.withEngine(
      '${p.stock}, ${Fe2Light.name(p.shot.light)}'
      '${job.light == null ? ' (guessed)' : ' (${p.shot.light})'}; ${p.exposure ?? '-'}; '
      '${p.ahead ? 'front at capture ${p.loadMs} ms, read ${p.frontMs} ms' : 'front ${p.frontMs} ms (load ${p.loadMs})'}'
      '${st.decode == null ? '' : ', decode ${st.decode}'}; $how; back ${t.elapsedMilliseconds} ms '
      '(film $film, file ${t.elapsedMilliseconds - film})',
    );
  }

  /// Film Engine 2 all on the CPU (no GPU here: the background worker).
  static Future<PhotoResult> run(PhotoJob job, String packJson) async {
    final Fe2Prepared? p;
    try {
      p = front(job, packJson);
    } catch (e) {
      return PhotoPipeline.run(job).withEngine('${Fe2Engines.old}: $e');
    }
    if (p == null) return PhotoPipeline.run(job);
    return back(job, p, packJson, null, 'no GPU');
  }
}

/// Words in the engine notes that Fe2Engine counts.
class Fe2Engines {
  const Fe2Engines._();

  static const rejected = 'GPU picture rejected';
  static const old = 'old engine';
}
