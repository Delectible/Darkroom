import 'dart:typed_data';

import '../../../features/cameras/domain/camera_catalog.dart';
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

  static Fe2Shot shot(PhotoJob job, double? sceneEv, bool flash) =>
      Fe2Shot(ev: sceneEv, light: light(job.light, sceneEv), glass: job.glass?.name, flash: flash);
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
}

/// Film Engine 2's isolate side: before the GPU ([front]) and after it
/// ([back]), or all on the CPU ([run]: the background worker). Whatever
/// goes wrong, a shot still comes out: the CPU if the GPU's picture fails
/// the check, today's engine if Film Engine 2 itself fails.
class Fe2Photo {
  const Fe2Photo._();

  /// Null if the camera has no Film Engine 2 stock.
  static Fe2Prepared? front(PhotoJob job, String packJson) {
    final t = Stopwatch()..start();
    final id = Fe2App.stockFor(job.cameraId);
    if (id == null) return null;
    final pack = Fe2Pack.parse(packJson);
    final stock = pack.stocks[id]!;
    final st = PhotoPipeline.front(job, short: stock.scanPx, glass: false);
    final load = t.elapsedMilliseconds;
    final shot = Fe2App.shot(job, st.sceneEv, st.flashFired);
    final (meter, proxy, lw, lh) = Fe2Cpu.measure(pack, stock, shot, st.data, st.width, st.height);
    final f = Fe2Cpu.factor(pack, st.width, st.height);
    return Fe2Prepared(st, id, shot, Fe2App.grainScale(job.grain), meter, proxy, lw, lh, f)
      ..frontMs = t.elapsedMilliseconds
      ..loadMs = load;
  }

  /// The film from the GPU's picture ([gpu], RGBA) if it passes the check,
  /// else on the CPU; then the rest. [note] says how the GPU went.
  static PhotoResult back(PhotoJob job, Fe2Prepared p, String packJson, Uint8List? gpu, String note) {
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
        st.data = Fe2Cpu.develop(
          pack,
          pack.stocks[p.stock]!,
          p.shot,
          st.data,
          st.width,
          st.height,
          p.meter,
          seed: job.seed,
          grainScale: p.grainScale,
          // (the app is open: leave the cores room for the screen)
          device: Fe2CpuDevice(rest: 0.25),
        );
        how = '$how; CPU ${t.elapsedMilliseconds} ms';
      }
    } catch (e) {
      // Film Engine 2 itself failed: today's engine on the same frame.
      PhotoPipeline.oldFilm(job, st, glass: true);
      how = '$how; ${Fe2Engines.old}: $e';
    }
    final film = t.elapsedMilliseconds;
    final r = PhotoPipeline.back(job, st);
    return r.withEngine(
      '${p.stock}, ${p.shot.light}${job.light == null ? ' (guessed)' : ''}; '
      'front ${p.frontMs} ms (load ${p.loadMs}); $how; back ${t.elapsedMilliseconds} ms '
      '(film $film, file ${t.elapsedMilliseconds - film})',
    );
  }

  /// Film Engine 2 all on the CPU (no GPU here: the background worker).
  static PhotoResult run(PhotoJob job, String packJson) {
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
