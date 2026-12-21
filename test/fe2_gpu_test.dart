import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:darkroom/features/camera/application/camera_ui_state.dart' show PrefKeys;
import 'package:darkroom/core/processing/crop_math.dart';
import 'package:darkroom/core/processing/fe2/fe2_cpu_engine.dart';
import 'package:darkroom/core/processing/fe2/fe2_device.dart';
import 'package:darkroom/core/processing/fe2/fe2_engine.dart';
import 'package:darkroom/core/processing/fe2/fe2_gpu.dart';
import 'package:darkroom/core/processing/fe2/fe2_memory_test.dart';
import 'package:darkroom/core/processing/fe2/fe2_math.dart';
import 'package:darkroom/core/processing/fe2/fe2_pack.dart';
import 'package:darkroom/core/processing/fe2/fe2_probe.dart';
import 'package:darkroom/core/processing/fe2/fe2_program.dart';
import 'package:darkroom/core/processing/filter_glass.dart';
import 'package:darkroom/core/processing/photo_pipeline.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:image/image.dart' as img;

/// Film Engine 2 on the GPU against the lab's fixtures (and so the CPU
/// engine). Needs real float render targets: run with
///   flutter test --enable-impeller test/fe2_gpu_test.dart
/// (plain flutter test renders 8-bit, so these skip themselves).
void main() {
  final pack = Fe2Pack.parse(File('assets/film_engine/fe2.json').readAsStringSync());
  final cases = jsonDecode(File('test/fixtures/fe2/manifest.json').readAsStringSync()) as List;

  (Uint8List, int, int) png(String path) {
    final i = img.decodePng(File(path).readAsBytesSync())!.convert(numChannels: 3);
    return (i.toUint8List(), i.width, i.height);
  }

  testWidgets('FE2 on the GPU matches the lab', (tester) async {
    await tester.runAsync(() async {
      final dev = await Fe2GpuDevice.create();
      final probe = await Fe2Probe.run(dev);
      if (!probe.ok) {
        if (Platform.environment['FE2_GPU_REQUIRED'] != null) {
          fail('no float render targets: ${probe.reason}');
        }
        markTestSkipped('no float render targets here (${probe.reason}): run with --enable-impeller');
        return;
      }
      for (final c in cases.cast<Map<String, dynamic>>()) {
        final s = c['shot'] as Map<String, dynamic>;
        final shot = Fe2Shot(
          ev: (s['ev'] as num?)?.toDouble(),
          light: s['light'] as String,
          phone: s['phone'] as bool,
          glass: s['glass'] as String?,
          flash: s['flash'] as bool,
        );
        final stock = pack.stocks[c['stock']]!;
        final (src, w, h) = png('test/fixtures/fe2/${c['name']}_in.png');
        final (want, _, _) = png('test/fixtures/fe2/${c['name']}_out.png');
        final (meter, _, _, _) = Fe2Cpu.measure(
          pack,
          stock,
          shot,
          src,
          w,
          h,
          proxy: c['proxy'] as int,
          plain: true,
        );
        final frame = Fe2Frame(pack, stock, shot, w, h);
        final (out, _) = Fe2Program(
          dev,
          frame,
          seed: c['seed'] as int,
          meter: meter,
        ).render(await dev.source(src, w, h));
        final got = await Fe2GpuDevice.bytes(out);
        dev.reset();
        var worst = 0, sum = 0, off = 0;
        for (var i = 0; i < got.length; i++) {
          final d = (got[i] - want[i]).abs();
          if (d > worst) worst = d;
          if (d > 1) off++;
          sum += d;
        }
        final mean = sum / got.length;
        // ignore: avoid_print
        print('GPU ${c['name']}: max $worst, mean ${mean.toStringAsFixed(4)}, >1: $off');
        expect(worst, lessThanOrEqualTo(3), reason: '${c['name']} max difference');
        expect(off / got.length, lessThan(1e-3), reason: '${c['name']} share off by more than 1');
        expect(mean, lessThan(0.05), reason: '${c['name']} mean difference');
      }
      dev.dispose();
    });
  });

  testWidgets('the GPU stops when the app leaves the front', (tester) async {
    await tester.runAsync(() async {
      final dev = await Fe2GpuDevice.create();
      final probe = await Fe2Probe.run(dev);
      if (!probe.ok) {
        if (Platform.environment['FE2_GPU_REQUIRED'] != null) fail('no float render targets');
        markTestSkipped('no float render targets here: run with --enable-impeller');
        return;
      }
      var calls = 0;
      dev
        ..pace = (() async {})
        ..away = (() => ++calls > 3);
      final src = await dev.floats(Float32List(64 * 48 * 4), 64, 48);
      var img = src;
      for (var i = 0; i < 6; i++) {
        img = dev.run(Fe2Kernel.peek, [img], [0], 64, 48);
      }
      await expectLater(Fe2GpuDevice.readFloats(img), throwsA(isA<Fe2Away>()));
      dev.reset();
      dev.away = null;
      img = dev.run(Fe2Kernel.peek, [await dev.floats(Float32List(64 * 48 * 4), 64, 48)], [0], 64, 48);
      expect((await Fe2GpuDevice.readFloats(img)).length, 64 * 48 * 4);
      dev.dispose();
    });
  });

  testWidgets('a shot through the front door, on the GPU', (tester) async {
    await tester.runAsync(() async {
      final probe = await Fe2Probe.run(await Fe2GpuDevice.create());
      if (!probe.ok) {
        if (Platform.environment['FE2_GPU_REQUIRED'] != null) {
          fail('no float render targets: ${probe.reason}');
        }
        markTestSkipped('no float render targets here: run with --enable-impeller');
        return;
      }
      final dir = Directory.systemTemp.createTempSync('fe2_door');
      PhotoJob job(String id) {
        final src = img.Image(width: 480, height: 360);
        for (final p in src) {
          p
            ..r = p.x * 255 ~/ 480
            ..g = p.y * 255 ~/ 360
            ..b = 90 + (p.x + p.y) % 60;
        }
        final raw = File('${dir.path}/raw.jpg')..writeAsBytesSync(img.encodeJpg(src));
        return PhotoJob(
          id: 'door',
          cameraId: 'portra400',
          rawPath: raw.path,
          outputPath: '${dir.path}/$id.jpg',
          thumbPath: '${dir.path}/$id-thumb.jpg',
          aspect: AspectRatioOption.r4x3,
          previewAspect: 4 / 3,
          flash: FlashSetting.off,
          timestamp: false,
          capturedAtMs: 0,
          glass: FilterGlass.lilac,
          fe2: true,
        );
      }

      await Fe2Engine.setMode(Fe2Mode.gpu);
      final a = await Fe2Engine.develop(job('gpu'));
      // ignore: avoid_print
      print('front door: ${a.engine}');
      expect(a.engine, contains('GPU'));
      expect(a.engine, contains('check'));
      expect(a.engine, isNot(contains('CPU')));
      await Fe2Engine.setMode(Fe2Mode.cpu);
      final b = await Fe2Engine.develop(job('cpu'));
      expect(b.engine, contains('CPU only'));
      final x = img.decodeJpg(File('${dir.path}/gpu.jpg').readAsBytesSync())!;
      final y = img.decodeJpg(File('${dir.path}/cpu.jpg').readAsBytesSync())!;
      var d = 0.0;
      for (var i = 0; i < x.width * x.height; i++) {
        final p = x.getPixel(i % x.width, i ~/ x.width), q = y.getPixel(i % x.width, i ~/ x.width);
        d += (p.r - q.r).abs() + (p.g - q.g).abs() + (p.b - q.b).abs();
      }
      expect(d / (3 * x.width * x.height), lessThan(0.5), reason: 'GPU and CPU shots differ');
      expect(Fe2Engine.log.length, 2);

      // In the background: no GPU work (some drivers crash reading back
      // then), the CPU instead, and the GPU stays on.
      await Fe2Engine.setMode(Fe2Mode.gpu);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      final c = await Fe2Engine.develop(job('away'));
      expect(c.engine, contains('background'));
      expect(c.engine, contains('CPU'));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      for (var i = 0; i < 2; i++) {
        expect((await Fe2Engine.develop(job('back$i'))).engine, contains('check'));
      }

      // A failed picture: strict mode first (saved), the GPU still on; only
      // two more in strict mode turn it off.
      await Fe2Engine.rejectForTest('a picture failed the check');
      expect(Fe2Engine.gpuNote, contains('strict'));
      expect((await Fe2Engine.gpu())!.thorough, isTrue);
      final s = await Fe2Engine.develop(job('strict'));
      expect(s.engine, contains('check'));
      expect(s.engine, isNot(contains('CPU')));
      await Fe2Engine.rejectForTest('a picture failed the check');
      expect(await Fe2Engine.gpu(), isNotNull);
      await Fe2Engine.rejectForTest('a picture failed the check');
      expect(await Fe2Engine.gpu(), isNull);
      expect(Fe2Engine.gpuNote, contains('GPU off'));

      // A GPU print that took the app down: no going back to the GPU after
      // the restart (it would crash again), the CPU instead.
      SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
      Fe2Engine.prefs = await SharedPreferencesWithCache.create(
        cacheOptions: const SharedPreferencesWithCacheOptions(allowList: PrefKeys.all),
      );
      await Fe2Engine.recheck();
      expect(await Fe2Engine.gpu(), isNotNull);
      expect((await Fe2Engine.develop(job('fine'))).engine, contains('check'));
      expect(Fe2Engine.gpuBusy, isFalse);
      await Fe2Engine.crashForTest();
      expect(await Fe2Engine.gpu(), isNull);
      expect(Fe2Engine.gpuNote, contains('closed during a GPU print'));
      expect((await Fe2Engine.develop(job('after'))).engine, contains('CPU'));
      Fe2Engine.prefs = null;

      dir.deleteSync(recursive: true);
    });
  });

  testWidgets('the memory test times each step', (tester) async {
    await tester.runAsync(() async {
      final dev = await Fe2GpuDevice.create();
      final ok = (await Fe2Probe.run(dev)).ok;
      dev.dispose();
      if (!ok) {
        if (Platform.environment['FE2_GPU_REQUIRED'] != null) fail('no float render targets');
        markTestSkipped('no float render targets here: run with --enable-impeller');
        return;
      }
      final steps = <String>[];
      final r = await Fe2MemoryTest.run(steps.add);
      expect(steps, contains('free 6 MP float #1'));
      expect(steps, contains('free three 6 MP float at once'));
      expect(steps.last, 'collecting the last frames');
      expect(r, contains('free 6 MP float #1:'));
      expect(r, contains('read 6 MP 8-bit #3:'));
    });
  });
}
