import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:darkroom/core/processing/crop_math.dart';
import 'package:darkroom/core/processing/fe2/fe2_cpu_engine.dart';
import 'package:darkroom/core/processing/fe2/fe2_device.dart';
import 'package:darkroom/core/processing/fe2/fe2_engine.dart';
import 'package:darkroom/core/processing/fe2/fe2_gpu.dart';
import 'package:darkroom/core/processing/fe2/fe2_math.dart';
import 'package:darkroom/core/processing/fe2/fe2_pack.dart';
import 'package:darkroom/core/processing/fe2/fe2_probe.dart';
import 'package:darkroom/core/processing/fe2/fe2_program.dart';
import 'package:darkroom/core/processing/fe2/fe2_size_test.dart';
import 'package:darkroom/core/processing/filter_glass.dart';
import 'package:darkroom/core/processing/photo_pipeline.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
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
        final (meter, _, _, _) = Fe2Cpu.measure(pack, stock, shot, src, w, h, proxy: c['proxy'] as int);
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

  testWidgets('read in strips: the same bytes as a whole read; uploads checked by rows', (tester) async {
    await tester.runAsync(() async {
      final dev = await Fe2GpuDevice.create();
      if (!(await Fe2Probe.run(dev)).ok) {
        if (Platform.environment['FE2_GPU_REQUIRED'] != null) fail('no float render targets');
        markTestSkipped('no float render targets here: run with --enable-impeller');
        return;
      }
      dev.careful = true;
      Fe2GpuDevice.bands = true;
      Fe2GpuDevice.strips = true;
      addTearDown(() => Fe2GpuDevice.bands = Fe2GpuDevice.strips = false);
      final c = cases.cast<Map<String, dynamic>>().first;
      final stock = pack.stocks[c['stock']]!;
      // (big enough for bands, and three strips)
      const w = 1400, h = 1600;
      final src = Uint8List(w * h * 3);
      for (var i = 0; i < w * h; i++) {
        src[i * 3] = (i % w) * 255 ~/ w;
        src[i * 3 + 1] = (i ~/ w) * 255 ~/ h;
        src[i * 3 + 2] = (i * 7) % 251;
      }
      const shot = Fe2Shot();
      final (meter, _, _, _) = Fe2Cpu.measure(pack, stock, shot, src, w, h);
      final (out, _) = Fe2Program(
        dev,
        Fe2Frame(pack, stock, shot, w, h),
        seed: 3,
        meter: meter,
      ).render(await dev.source(src, w, h));
      expect(dev.steps.map((e) => e.$1), contains('upload check'));
      Fe2GpuDevice.strips = true;
      final a = await Fe2GpuDevice.rgba(out);
      Fe2GpuDevice.strips = false;
      final b = await Fe2GpuDevice.rgba(out);
      Fe2GpuDevice.strips = true;
      expect(a, b);
      expect(dev.steps.where((e) => e.$1.startsWith('blur 1400x1600')), isNotEmpty);
      // passes in bands: exactly the same picture as whole passes
      dev.reset();
      Fe2GpuDevice.bands = false;
      final (whole, _) = Fe2Program(
        dev,
        Fe2Frame(pack, stock, shot, w, h),
        seed: 3,
        meter: meter,
      ).render(await dev.source(src, w, h));
      final c2 = await Fe2GpuDevice.rgba(whole);
      Fe2GpuDevice.bands = true;
      expect(c2, a);
      expect(dev.steps.map((e) => e.$1), contains('read back'));
      dev.reset();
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

      // Debug's Size Test runs the last shot again, pass by pass.
      final last = Fe2Engine.lastShot!;
      final r = await Fe2SizeTest.run(
        File('assets/film_engine/fe2.json').readAsStringSync(),
        (_) {},
        only: const [(96, 128)],
        last: Fe2SizeCase.shot(last.$1, last.$2),
        passes: true,
      );
      expect(r, contains('Last shot: 480x360'));
      expect(r, contains('Last shot: ok'));
      expect(r, contains('Passes of Last shot'));
      expect(r, isNot(contains('WRONG')));
      expect(r, isNot(contains('First pass off')));
      dir.deleteSync(recursive: true);
    });
  });
}
