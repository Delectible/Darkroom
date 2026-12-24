import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../features/camera/application/camera_ui_state.dart' show PrefKeys;
import '../../app_info.dart';
import '../../device/device_memory.dart';
import '../../device/gpu_gate.dart';
import '../../device/heat.dart';
import '../../device/white_balance.dart';
import '../capture_decode.dart';
import '../capture_processor.dart' show CaptureProcessor;
import '../isolate_jobs.dart';
import '../../diagnostics/develop_pace.dart';
import '../../shaders/fe2_viewfinder.dart';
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

/// Film Engine 2's mode (Debug > Film Engine 2): the CPU (the default,
/// 2.6.8), the GPU (falling back to the CPU), or off (the old engine).
enum Fe2Mode {
  off('Off'),
  gpu('GPU'),
  cpu('CPU');

  const Fe2Mode(this.label);
  final String label;
}

/// How the CPU makes a print (Debug): the fast way with its back half in
/// strips side by side, the fast way on one core, or the plain passes (the
/// reference the other two are checked against).
enum Fe2CpuWay {
  strips('Fast+strips'),
  fast('Fast'),
  plain('Plain');

  const Fe2CpuWay(this.label);
  final String label;
}

/// Debug > Film Engine 2's tabs.
enum Fe2Section {
  shots('Shots'),
  light('Light'),
  engine('Engine'),
  frames('Frames');

  const Fe2Section(this.label);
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

  Map<String, Object> toJson() => {
    'at': at.millisecondsSinceEpoch,
    'camera': cameraId,
    'w': width,
    'h': height,
    'ms': ms,
    'note': note,
  };

  static Fe2LogEntry? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return Fe2LogEntry(
        DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
        j['camera'] as String,
        j['w'] as int,
        j['h'] as int,
        j['ms'] as int,
        j['note'] as String,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  String toString() {
    final t = '${at.hour}:${at.minute.toString().padLeft(2, '0')}:${at.second.toString().padLeft(2, '0')}';
    return '${at.day}/${at.month} $t $cameraId ${width}x$height ${(ms / 1000).toStringAsFixed(1)} s: $note';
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

  /// A saved Debug switch, null if it can't be read. Every photo asks these
  /// on its way: a key missing from PrefKeys.all threw here and lost every
  /// shot (2.6.9), so a switch never throws, it falls back to its default.
  static String? _switch(String key) {
    try {
      return prefs?.getString(key);
    } catch (_) {
      return null;
    }
  }

  /// The Debug switch (saved).
  static Fe2Mode get mode => _mode ??= Fe2Mode.values.asNameMap()[_switch(PrefKeys.fe2)] ?? Fe2Mode.cpu;
  static Fe2Mode? _mode;
  static Future<void> setMode(Fe2Mode m) async {
    _mode = m;
    await prefs?.setString(PrefKeys.fe2, m.name);
  }

  static Fe2CpuWay get cpuWay =>
      _cpuWay ??= Fe2CpuWay.values.asNameMap()[_switch(PrefKeys.fe2Cpu)] ?? Fe2CpuWay.strips;
  static Fe2CpuWay? _cpuWay;
  static Future<void> setCpuWay(Fe2CpuWay w) async {
    _cpuWay = w;
    await prefs?.setString(PrefKeys.fe2Cpu, w.name);
  }

  /// Who decodes a capture (Debug; Dart unless switched).
  static DecodeWay get decodeWay =>
      _decodeWay ??= DecodeWay.values.asNameMap()[_switch(PrefKeys.captureDecode)] ?? DecodeWay.dart;
  static DecodeWay? _decodeWay;
  static Future<void> setDecodeWay(DecodeWay w) async {
    _decodeWay = w;
    await prefs?.setString(PrefKeys.captureDecode, w.name);
  }

  /// For an isolate about to decode a capture (null: Dart, as ever).
  static DecodeAsk? get decodeAsk =>
      decodeWay == DecodeWay.dart ? null : DecodeAsk(decodeWay, RootIsolateToken.instance);

  /// Debug > Decode Test.
  static Future<String> decodeTest() => decodeTestInIsolate(RootIsolateToken.instance);

  /// Strips a CPU print starting now is cut into: the cores not spoken for
  /// (half the phone's, shared between the prints developing), at most 4;
  /// one with little RAM (each strip holds a copy of its rows).
  static int get strips => stripsFor(
    cpuWay,
    cores: Platform.numberOfProcessors,
    developing: _turns.running,
    lowRam: DeviceMemory.low,
    heat: Heat.now,
  );

  static int stripsFor(
    Fe2CpuWay way, {
    required int cores,
    required int developing,
    bool lowRam = false,
    Heat heat = Heat.cool,
  }) =>
      way != Fe2CpuWay.strips || lowRam ? 1 : (heat.cores(cores ~/ 2) ~/ math.max(1, developing)).clamp(1, 4);

  /// The longest a GPU picture may take.
  static const timeout = Duration(seconds: 30);

  /// The most GPU memory a shot may take (float images, ~6 frames' worth).
  static const maxGpuBytes = 900 << 20;

  /// The last shots, newest last (kept across launches, [keepLog]).
  static List<Fe2LogEntry> get log => _log ??= _loadLog();
  static List<Fe2LogEntry>? _log;
  static const keepLog = 40;

  static List<Fe2LogEntry> _loadLog() {
    try {
      final s = prefs?.getString(PrefKeys.fe2Log);
      if (s == null) return [];
      return [for (final j in jsonDecode(s) as List) ?Fe2LogEntry.fromJson(j)];
    } catch (_) {
      return [];
    }
  }

  static Future<void> clearLog() async {
    log.clear();
    Fe2Jank.clear();
    await prefs?.remove(PrefKeys.fe2Log);
    changed.value++;
  }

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
      // a GPU print that never finished last time: the app was closed (most
      // likely the system killed it) mid-print; don't loop into it again
      final busy = prefs?.getString(PrefKeys.fe2GpuBusy);
      if (busy != null) {
        await prefs?.remove(PrefKeys.fe2GpuBusy);
        if (busy == _version) {
          await _save({'ok': false, 'reason': 'the app closed during a GPU print', 'state': 'done'});
        }
      }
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
  static Future<String> memoryTest(void Function(String) progress) async {
    // alone on the GPU (after any shot's passes)
    final done = Completer<void>();
    final prev = _lock;
    _lock = done.future;
    await prev;
    try {
      return await Fe2MemoryTest.run(progress);
    } finally {
      done.complete();
    }
  }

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
  /// On the CPU, as many prints at once as the phone allows
  /// ([CaptureProcessor.maxWorkers]: half the cores, at most 4, fewer with
  /// little RAM; the work is all in isolates, the screen's thread is free).
  /// With the GPU, one at a time: its passes share the screen's own GPU
  /// queue (four at once froze the screen for up to 412 ms, 2.6.6).
  ///
  /// [due]: when the print comes out of the darkroom; the waiting print due
  /// soonest goes next (an instant before a roll's frames).

  /// Prints Film Engine 2 develops at once now: on the CPU at most 2 on
  /// Android (2.6.8 on the Pixel: four at once took ~5x as long each, worse
  /// than one after another, and the screen stuttered; few fast cores,
  /// shared memory bandwidth and heat), as many as the phone allows on the
  /// iPhone (three at once there: 8-19 s each and smooth, 2.6.8). Fewer
  /// while the phone is warm ([Heat]).
  static int get atOnce => mode == Fe2Mode.gpu
      ? 1
      : Platform.isAndroid
      ? Heat.now.jobs(math.min(2, CaptureProcessor.maxWorkers))
      : Heat.now.jobs(CaptureProcessor.maxWorkers);

  static final _turns = DueGate(() => atOnce);

  /// Prints developing / waiting in Film Engine 2's line.
  static int get running => _turns.running;
  static int get waiting => _turns.waiting;

  /// [onStart]: its turn has come. [pace]: when it was shot and its guess,
  /// for the numbers. [keep]: in the last shots (not Phone Check's samples).
  static Future<PhotoResult> develop(
    PhotoJob job, {
    DateTime? due,
    void Function()? onStart,
    PaceJob? pace,
    bool keep = true,
  }) async {
    final queued = DateTime.now();
    await Heat.read();
    return _turns.run(due ?? queued, () async {
      onStart?.call();
      final waited = DateTime.now().difference(queued).inMilliseconds;
      try {
        return await _develop(job, waited: waited, others: _turns.running - 1, pace: pace, keep: keep);
      } finally {
        // (before the next one's turn: how many may run now)
        await Heat.read();
      }
    });
  }

  static Future<PhotoResult> _develop(
    PhotoJob job, {
    int waited = 0,
    int others = 0,
    PaceJob? pace,
    bool keep = true,
  }) async {
    final t = Stopwatch()..start();
    final heat = Heat.now;
    String json;
    Fe2Prepared? p;
    final jf = Fe2Jank.start('front');
    try {
      json = await packJson();
      p = await Fe2Jank.step('front (isolate)', () => fe2FrontInIsolate(job, json, decode: decodeAsk));
    } catch (e) {
      Fe2Jank.end(jf);
      final r = (await renderPhotoInIsolate(job, decode: decodeAsk)).withEngine('${Fe2Engines.old}: $e');
      if (keep) _note(job, r, t);
      return r;
    }
    Fe2Jank.end(jf);
    if (p == null) return renderPhotoInIsolate(job, decode: decodeAsk);
    final (gpu, note) = mode == Fe2Mode.gpu ? await _onGpu(job, p) : (null, 'CPU only');
    final jb = Fe2Jank.start('back');
    final bands = strips;
    final r = await Fe2Jank.step(
      'back (isolate)',
      () => fe2BackInIsolate(job, p!, json, gpu, note, bands: bands, plain: cpuWay == Fe2CpuWay.plain),
    );
    Fe2Jank.end(jb);
    Fe2Jank.lasting('3 s after', const Duration(seconds: 3));
    if (gpu != null && (r.engine ?? '').contains(Fe2Engines.rejected)) {
      await _reject('a picture failed the check');
    }
    final after = await Heat.read();
    String s(Duration d) => '${(d.inMilliseconds / 1000).toStringAsFixed(1)} s';
    final guess = pace?.guess;
    if (!keep) return r;
    _note(
      job,
      r,
      t,
      queue:
          '${mode.label}, waited ${(waited / 1000).toStringAsFixed(1)} s, with $others others, '
          '${heat == after ? heat.label : '${heat.label} to ${after.label}'}'
          '${guess == null ? '' : ', guessed ${s(guess.difference(pace!.queued))} from the shutter, '
                    'took ${s(DateTime.now().difference(pace.queued))}'}',
    );
    return r;
  }

  static void _note(PhotoJob job, PhotoResult r, Stopwatch t, {String? queue}) {
    log.add(
      Fe2LogEntry(
        DateTime.now(),
        job.cameraId,
        r.width,
        r.height,
        t.elapsedMilliseconds,
        '${queue == null ? '' : '[$queue] '}${r.engine ?? '-'}',
      ),
    );
    while (log.length > keepLog) {
      log.removeAt(0);
    }
    changed.value++;
    unawaited(prefs?.setString(PrefKeys.fe2Log, jsonEncode([for (final e in log) e.toJson()])));
  }

  @visibleForTesting
  static Future<void> rejectForTest(String why) => _reject(why);

  /// The app went down mid-GPU-print and started again (tests).
  static Future<void> crashForTest() async {
    await prefs?.setString(PrefKeys.fe2GpuBusy, _version);
    final old = _starting;
    _starting = null;
    (await old)?.dispose();
    _gpu = null;
  }

  /// Whether a GPU print's marker is still set (tests).
  static bool get gpuBusy => prefs?.getString(PrefKeys.fe2GpuBusy) != null;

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
    // (cleared when this print is off the GPU; still there at the next
    // start means it took the app down)
    await prefs?.setString(PrefKeys.fe2GpuBusy, _version);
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
      await prefs?.remove(PrefKeys.fe2GpuBusy);
    }
    return done.future;
  }

  /// Debug > Film Engine 2's tabs; null: all of it (Copy).
  static String report([Fe2Section? only]) {
    String part(Fe2Section sec) => switch (sec) {
      Fe2Section.shots => [
        if (log.isEmpty) 'No shots yet.',
        for (final e in log.reversed) e.toString(),
      ].join('\n'),
      Fe2Section.light => [
        'Light at the last shutter: ${WhiteBalance.last ?? '-'}',
        'Viewfinder light now: ${Fe2Light.name(Fe2LiveLight.light.value)} (${Fe2LiveLight.light.value})',
        'Viewfinder look: ${Fe2ViewLuts.last ?? 'none built yet (open a film camera)'}',
        if (lightProbe != null) ...['', lightProbe!],
      ].join('\n'),
      Fe2Section.engine => [
        'Film Engine 2: ${mode.label}${mode == Fe2Mode.cpu ? ' (default)' : ''}',
        'On the CPU: ${cpuWay.label}${cpuWay == Fe2CpuWay.strips ? ' (default)' : ''}; '
            'a print starting now: $strips strip${strips == 1 ? '' : 's'}',
        '${decodeWay.label}${decodeWay == DecodeWay.dart ? ' (default)' : ' (Dart if it fails)'}',
        'Prints at once: up to $atOnce (${Heat.now.label}, cores ${Platform.numberOfProcessors}, '
            'RAM ${DeviceMemory.gb?.toStringAsFixed(1) ?? '?'} GB${DeviceMemory.low ? ', low' : ''}); '
            'now $running developing, $waiting waiting',
        'Stock pack: ${_pack?.source ?? 'not loaded yet'}',
        if (mode == Fe2Mode.gpu)
          gpuNote ??
              (savedCheck == null
                  ? 'GPU not checked yet (on the first shot)'
                  : 'GPU check saved: ${jsonEncode(savedCheck)}')
        else
          'GPU: not used (${savedCheck == null ? 'not checked' : 'checked earlier: ${savedCheck!['ok'] == true ? 'fit' : 'not fit'}'})',
      ].join('\n'),
      Fe2Section.frames => Fe2Jank.report().join('\n'),
    };
    if (only != null) return part(only);
    return [
      'Darkroom ${AppInfo.version}, ${Platform.operatingSystem}',
      for (final sec in Fe2Section.values) ...['== ${sec.label} ==', part(sec), ''],
    ].join('\n');
  }

  /// Debug > Film Engine 2 > Light > Read Now: the phone's raw reading.
  static String? lightProbe;

  static Future<void> readLight() async {
    final p = await pack();
    lightProbe = await WhiteBalance.probe((l) => Fe2Light.cast(p, l));
    changed.value++;
  }
}
