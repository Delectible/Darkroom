import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../features/camera/application/camera_ui_state.dart' show PrefKeys;
import '../../app_info.dart';
import '../../device/device_memory.dart';
import '../../device/gpu_gate.dart';
import '../../device/white_balance.dart';
import '../capture_processor.dart' show CaptureProcessor;
import '../isolate_jobs.dart';
import '../due_gate.dart';
import '../photo_pipeline.dart';
import 'fe2_gpu.dart';
import 'fe2_jank.dart';
import 'fe2_math.dart';
import 'fe2_memory_test.dart';
import 'fe2_pack.dart';
import 'fe2_photo.dart';
import 'fe2_probe.dart';
import 'fe2_program.dart';

/// Debug > Film Engine 2: off (today's engine), on (the GPU, falling back
/// to the CPU), or the CPU only.
enum Fe2Mode {
  off('Off'),
  gpu('GPU'),
  cpu('CPU only');

  const Fe2Mode(this.label);
  final String label;
}

/// One shot through Film Engine 2, for the Debug window.
class Fe2LogEntry {
  const Fe2LogEntry(this.at, this.cameraId, this.width, this.height, this.ms, this.note);

  final DateTime at;
  final String cameraId;
  final int width, height;
  final int ms;
  final String note;

  @override
  String toString() {
    final t = '${at.hour}:${at.minute.toString().padLeft(2, '0')}:${at.second.toString().padLeft(2, '0')}';
    return '$t $cameraId ${width}x$height ${(ms / 1000).toStringAsFixed(1)} s: $note';
  }
}

/// Film Engine 2's front door on the main isolate. The film's heavy work is
/// in isolates (Fe2Photo); only the GPU passes run here, one shot at a time.
///
/// Safety nets, in order:
///  * the GPU check (Fe2Probe: float targets, then every stock against the
///    CPU) once per app version; a check that never finished (the app died
///    in it) counts as failed;
///  * a shot too big for the GPU's memory, or on a low-RAM phone, goes to
///    the CPU;
///  * a GPU picture not back in [timeout], or failing the per-shot check
///    against the CPU's meter copy (Fe2Check), is made again on the CPU; two
///    such in one run switch the GPU off until the next app version;
///  * Film Engine 2 failing at all falls back to today's engine.
class Fe2Engine {
  Fe2Engine._();

  static SharedPreferencesWithCache? prefs;

  /// The Debug switch (saved).
  static Fe2Mode get mode =>
      _mode ??= Fe2Mode.values.asNameMap()[prefs?.getString(PrefKeys.fe2)] ?? Fe2Mode.off;
  static Fe2Mode? _mode;
  static Future<void> setMode(Fe2Mode m) async {
    _mode = m;
    await prefs?.setString(PrefKeys.fe2, m.name);
  }

  /// The longest a GPU picture may take.
  static const timeout = Duration(seconds: 30);

  /// The most GPU memory a shot may take (float images, ~6 frames' worth).
  static const maxGpuBytes = 900 << 20;

  /// The last shots, newest last.
  static final log = <Fe2LogEntry>[];
  static final changed = ValueNotifier<int>(0);

  static String? _packJson;
  static Fe2Pack? _pack;
  static Fe2GpuDevice? _gpu;
  static Future<Fe2GpuDevice?>? _starting;
  static String? gpuNote;
  static int _rejects = 0;
  static Future<void> _lock = Future<void>.value();

  static Future<String> packJson() async => _packJson ??= await rootBundle.loadString(Fe2Pack.asset);
  static Future<Fe2Pack> pack() async => _pack ??= Fe2Pack.parse(await packJson());

  /// The saved GPU check (null: none for this version).
  static Map<String, dynamic>? get savedCheck {
    final s = prefs?.getString(PrefKeys.fe2Probe);
    if (s == null) return null;
    try {
      final j = jsonDecode(s) as Map<String, dynamic>;
      return j['version'] == _version ? j : null;
    } catch (_) {
      return null;
    }
  }

  // (g2: careful GPU mode; checks saved before it start again)
  static String get _version => '${AppInfo.version}/${_pack?.source ?? '?'}/g2';

  static Future<void> _save(Map<String, Object?> j) async =>
      prefs?.setString(PrefKeys.fe2Probe, jsonEncode({...j, 'version': _version}));

  /// The GPU, checked; null if this phone's isn't fit for it.
  /// (Not checked from the background: the check waits for a shot in front.)
  static Future<Fe2GpuDevice?> gpu() {
    if (_starting == null && savedCheck == null && !GpuGate.inFront) return Future.value();
    return _starting ??= _start();
  }

  static Future<Fe2GpuDevice?> _start() async {
    Fe2GpuDevice? made;
    try {
      final p = await pack();
      final saved = savedCheck;
      if (saved != null && saved['ok'] != true) {
        gpuNote = saved['state'] == 'running'
            ? 'GPU off: its check never finished last time'
            : 'GPU off: ${saved['reason']}';
        if (saved['state'] == 'running') await _save({'ok': false, 'reason': 'its check never finished'});
        return null;
      }
      final dev = made = await Fe2GpuDevice.create()
        ..pace = _frame
        ..careful = true
        ..thorough = saved?['thorough'] == true
        ..away = _away;
      if (saved == null) {
        await _save({'ok': false, 'state': 'running'});
        final jc = Fe2Jank.start('GPU check');
        Fe2ProbeResult r;
        try {
          r = await Fe2Probe.run(dev, pack: p).timeout(const Duration(seconds: 60));
          if (!r.ok) {
            // once more, stricter (each pass read back in full)
            dev
              ..reset()
              ..thorough = true;
            r = await Fe2Probe.run(dev, pack: p).timeout(const Duration(seconds: 90));
          }
        } finally {
          Fe2Jank.end(jc);
        }
        await _save({...r.toJson(), 'state': 'done', 'thorough': dev.thorough});
        if (!r.ok) {
          dev.dispose();
          gpuNote = 'GPU off: ${r.reason}';
          return null;
        }
        gpuNote =
            'GPU checked: ${r.ms} ms, within ${r.worst} levels of the CPU${dev.thorough ? ' (strict mode)' : ''}';
      } else {
        gpuNote =
            'GPU checked earlier: within ${saved['worst']} levels of the CPU'
            '${dev.thorough ? ' (strict mode)' : ''}';
      }
      return _gpu = dev;
    } on Fe2Away {
      // Not the GPU's fault: check again on a later shot.
      made?.dispose();
      gpuNote = 'GPU check put off: the app went to the background';
      await prefs?.remove(PrefKeys.fe2Probe);
      _starting = null;
      return null;
    } catch (e) {
      gpuNote = 'GPU off: $e';
      await _save({'ok': false, 'reason': '$e', 'state': 'done'});
      return null;
    }
  }

  static bool _away() => !GpuGate.inFront;

  /// Forgets the GPU check (Debug: check again).
  /// Debug > Memory Test (Fe2MemoryTest), never during a shot.
  static Future<String> memoryTest(void Function(String) progress) =>
      _turns.run(DateTime(2000), () => Fe2MemoryTest.run(progress));

  static Future<void> recheck() async {
    final old = _starting;
    _starting = null;
    _rejects = 0;
    final dev = await old;
    dev?.dispose();
    _gpu = null;
    await prefs?.remove(PrefKeys.fe2Probe);
    await gpu();
  }

  /// Develops [job] (a film camera, job.fe2) through Film Engine 2.
  /// One Film Engine 2 print at a time (front, GPU and back): with four at
  /// once (the cores' worth) the screen froze for up to 412 ms at a time
  /// on the Pixel; one at a time, its worst frame was 66 ms (2.6.6 reports).
  ///
  /// [due]: when the print comes out of the darkroom; while one develops,
  /// the waiting print due soonest goes next (an instant before a roll's
  /// frames).
  static Future<PhotoResult> develop(PhotoJob job, {DateTime? due}) =>
      _turns.run(due ?? DateTime.now(), () => _develop(job));

  static final _turns = DueGate();

  static Future<PhotoResult> _develop(PhotoJob job) async {
    final t = Stopwatch()..start();
    String json;
    Fe2Prepared? p;
    final jf = Fe2Jank.start('front');
    try {
      json = await packJson();
      p = await Fe2Jank.step('front (isolate)', () => fe2FrontInIsolate(job, json));
    } catch (e) {
      Fe2Jank.end(jf);
      final r = (await renderPhotoInIsolate(job)).withEngine('${Fe2Engines.old}: $e');
      _note(job, r, t);
      return r;
    }
    Fe2Jank.end(jf);
    if (p == null) return renderPhotoInIsolate(job);
    final (gpu, note) = mode == Fe2Mode.gpu ? await _onGpu(job, p) : (null, 'CPU only');
    final jb = Fe2Jank.start('back');
    final r = await Fe2Jank.step('back (isolate)', () => fe2BackInIsolate(job, p!, json, gpu, note));
    Fe2Jank.end(jb);
    Fe2Jank.lasting('3 s after', const Duration(seconds: 3));
    if (gpu != null && (r.engine ?? '').contains(Fe2Engines.rejected)) {
      await _reject('a picture failed the check');
    }
    _note(job, r, t);
    return r;
  }

  static void _note(PhotoJob job, PhotoResult r, Stopwatch t) {
    log.add(
      Fe2LogEntry(DateTime.now(), job.cameraId, r.width, r.height, t.elapsedMilliseconds, r.engine ?? '-'),
    );
    if (log.length > 30) log.removeAt(0);
    changed.value++;
  }

  @visibleForTesting
  static Future<void> rejectForTest(String why) => _reject(why);

  static Future<void> _reject(String why) async {
    final dev0 = _gpu;
    if (dev0 != null && !dev0.thorough) {
      // First try the stricter mode (each pass read back in full) before
      // giving up on the GPU; saved for next time.
      dev0.thorough = true;
      _rejects = 0;
      gpuNote = 'GPU in strict mode: $why';
      await _save({...?savedCheck, 'thorough': true});
      return;
    }
    if (++_rejects < 2) return;
    gpuNote = 'GPU off: $why twice';
    _starting = Future.value();
    final dev = _gpu;
    _gpu = null;
    await _lock;
    dev?.dispose();
    await _save({'ok': false, 'reason': '$why twice', 'state': 'done'});
  }

  /// Between GPU passes: the next screen frame, so drawing the screen always
  /// comes first (or a short wait when no frame comes, e.g. in the background).
  static Future<void> _frame() => Future.any([
    SchedulerBinding.instance.endOfFrame,
    Future<void>.delayed(const Duration(milliseconds: 40)),
  ]);

  /// The film on the GPU: its RGBA picture, or null and why.
  static Future<(Uint8List?, String)> _onGpu(PhotoJob job, Fe2Prepared p) async {
    final dev = await gpu();
    if (dev == null) return (null, gpuNote ?? 'GPU off');
    final st = p.stage;
    if (DeviceMemory.low) return (null, 'low RAM: CPU');
    if (_away()) return (null, 'app in the background: CPU');
    if (st.width * st.height * 16 * 6 > maxGpuBytes) return (null, 'too big for the GPU: CPU');
    final pk = await pack();
    final done = Completer<(Uint8List?, String)>();
    final prev = _lock;
    _lock = done.future.then((_) {}, onError: (_) {});
    final w0 = Stopwatch()..start();
    final jw = Fe2Jank.start('waiting for the GPU');
    await prev;
    Fe2Jank.end(jw);
    final waited = w0.elapsedMilliseconds;
    final jg = Fe2Jank.start('GPU');
    done.future.whenComplete(() => Fe2Jank.end(jg)).ignore();
    if (!identical(_gpu, dev)) {
      done.complete((null, gpuNote ?? 'GPU off'));
      return done.future;
    }
    final t = Stopwatch()..start();
    try {
      final frame = Fe2Frame(pk, pk.stocks[p.stock]!, p.shot, st.width, st.height, grainScale: p.grainScale);
      final src = await dev.source(st.data, st.width, st.height);
      final (out, _) = Fe2Program(dev, frame, seed: job.seed, meter: p.meter).render(src);
      final bytes = await Fe2GpuDevice.rgba(out).timeout(timeout);
      done.complete((
        bytes,
        '${waited > 50 ? 'waited $waited ms for the GPU, ' : ''}'
            'GPU ${t.elapsedMilliseconds} ms, ${dev.passes} passes, ${dev.peakBytes >> 20} MB'
            '${dev.uploadWaits > 0 ? ', uploads waited ${dev.uploadWaits}x' : ''}'
            ' (slowest: ${dev.slowest()})',
      ));
    } on Fe2Away {
      done.complete((null, 'GPU stopped (${t.elapsedMilliseconds} ms): app went to the background; CPU'));
    } catch (e) {
      done.complete((null, 'GPU failed (${t.elapsedMilliseconds} ms): $e'));
      unawaited(_reject(e is TimeoutException ? 'too slow' : 'it failed'));
    } finally {
      dev.reset();
    }
    return done.future;
  }

  /// For Debug > Film Engine 2.
  static String report() {
    final s = savedCheck;
    return [
      'Film Engine 2: ${mode.label}',
      gpuNote ??
          (s == null ? 'GPU not checked yet (on the first shot)' : 'GPU check saved: ${jsonEncode(s)}'),
      'Prints developing at once: one (old engine: up to ${CaptureProcessor.maxWorkers})',
      'RAM: ${DeviceMemory.gb?.toStringAsFixed(1) ?? '?'} GB${DeviceMemory.low ? ' (low: CPU)' : ''}',
      'Light at the last shutter: ${WhiteBalance.last ?? '-'}',
      ...Fe2Jank.report(),
      '',
      if (log.isEmpty) 'No shots yet this run.',
      for (final e in log.reversed) e.toString(),
    ].join('\n');
  }
}
