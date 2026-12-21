import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:darkroom/core/processing/crop_math.dart';
import 'package:darkroom/core/processing/fe2/fe2_check.dart';
import 'package:darkroom/core/processing/fe2/fe2_cpu_engine.dart';
import 'package:darkroom/core/processing/fe2/fe2_engine.dart';
import 'package:darkroom/core/processing/fe2/fe2_math.dart';
import 'package:darkroom/core/processing/fe2/fe2_pack.dart';
import 'package:darkroom/core/processing/fe2/fe2_photo.dart';
import 'package:darkroom/core/processing/film/film_profile.dart';
import 'package:darkroom/core/processing/filter_glass.dart';
import 'package:darkroom/core/processing/isolate_jobs.dart';
import 'package:darkroom/core/processing/photo_pipeline.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Film Engine 2 in the photo pipeline, and every way it falls back: a
/// GPU picture that fails the check, Film Engine 2 failing outright.
void main() {
  final json = File('assets/film_engine/fe2.json').readAsStringSync();
  final pack = Fe2Pack.parse(json);
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('fe2_pipe'));
  tearDown(() => dir.deleteSync(recursive: true));

  PhotoJob job(String id, {int w = 480, int h = 360, String camera = 'portra400'}) {
    final src = img.Image(width: w, height: h);
    for (final p in src) {
      p
        ..r = (p.x * 255 ~/ w)
        ..g = (p.y * 255 ~/ h)
        ..b = 90 + (p.x + p.y) % 60;
    }
    final raw = File('${dir.path}/$id.jpg')..writeAsBytesSync(img.encodeJpg(src));
    return PhotoJob(
      id: id,
      cameraId: camera,
      rawPath: raw.path,
      outputPath: '${dir.path}/$id-out.jpg',
      thumbPath: '${dir.path}/$id-thumb.jpg',
      aspect: AspectRatioOption.r4x3,
      previewAspect: 4 / 3,
      flash: FlashSetting.off,
      timestamp: false,
      capturedAtMs: 0,
      glass: FilterGlass.rose,
      grain: GrainStrength.strong,
      fe2: true,
    );
  }

  double meanOf(String path) {
    final i = img.decodeJpg(File(path).readAsBytesSync())!;
    var s = 0.0;
    for (final p in i) {
      s += p.r + p.g + p.b;
    }
    return s / (3 * i.width * i.height);
  }

  test('the job keeps its engine and light through JSON', () {
    final j = PhotoJob.fromJson(jsonDecode(jsonEncode(job('a').toJson())) as Map<String, Object?>);
    expect(j.fe2, isTrue);
    expect(PhotoJob.fromJson({...job('b').toJson()}..remove('fe2')).fe2, isFalse);
  });

  test('every film camera of a stock in the pack maps to it', () {
    for (final id in Fe2App.stocks.values) {
      expect(pack.stocks.containsKey(id), isTrue, reason: id);
    }
    expect(Fe2App.stockFor('portra400'), 'soft400');
  });

  test('on the CPU (background worker), through an isolate', () async {
    final j = job('cpu');
    final r = await fe2RunInIsolate(j, json);
    expect(r.engine, contains('no GPU; CPU'));
    expect(File(j.outputPath).existsSync() && File(j.thumbPath).existsSync(), isTrue);
    expect((r.width, r.height), (480, 360));
    expect(meanOf(j.outputPath), inInclusiveRange(20, 235));
  });

  test('a good GPU picture is used; a bad one is made again on the CPU', () async {
    final j = job('gpu');
    final p = Fe2Photo.front(j, json)!;
    final st = p.stage;
    // what a working GPU gives: the CPU's picture, as RGBA
    final cpu = Fe2Cpu.develop(
      pack,
      pack.stocks[p.stock]!,
      p.shot,
      Uint8List.fromList(st.data),
      st.width,
      st.height,
      p.meter,
      seed: j.seed,
      grainScale: p.grainScale,
    );
    Uint8List rgba(Uint8List rgb, int Function(int) f) {
      final out = Uint8List(rgb.length ~/ 3 * 4);
      for (var i = 0, k = 0; i < rgb.length; i += 3, k += 4) {
        out[k] = f(rgb[i]);
        out[k + 1] = f(rgb[i + 1]);
        out[k + 2] = f(rgb[i + 2]);
        out[k + 3] = 255;
      }
      return out;
    }

    final good = await Fe2Photo.back(j, Fe2Photo.front(j, json)!, json, rgba(cpu, (v) => v), 'GPU test');
    expect(good.engine, contains('check'));
    expect(good.engine, isNot(contains('CPU')));
    final goodMean = meanOf(j.outputPath);

    for (final (name, f) in [('black', (int v) => 0), ('dark', (int v) => v * 3 ~/ 4)]) {
      final r = await Fe2Photo.back(j, Fe2Photo.front(j, json)!, json, rgba(cpu, f), 'GPU test');
      expect(r.engine, contains(Fe2Engines.rejected), reason: name);
      expect(r.engine, contains('CPU'), reason: name);
      expect((meanOf(j.outputPath) - goodMean).abs(), lessThan(1.0), reason: name);
    }
    final short = await Fe2Photo.back(j, Fe2Photo.front(j, json)!, json, Uint8List(16), 'GPU test');
    expect(short.engine, contains('wrong size'));
  });

  test('Film Engine 2 failing falls back to today\'s engine', () async {
    final j = job('old');
    final r = await Fe2Photo.run(j, '{"broken": true}');
    expect(r.engine, contains(Fe2Engines.old));
    expect(File(j.outputPath).existsSync(), isTrue);
  });

  test('the front done at capture gives the same print, and its file goes', () async {
    final a = job('ahead', w: 640, h: 480);
    expect(Fe2Ahead.prepare(a, json), isTrue);
    expect(File(Fe2Ahead.pathOf(a.rawPath)).existsSync(), isTrue);
    expect(File(PhotoJob.previewPathOf(a.rawPath)).existsSync(), isTrue);
    final pa = Fe2Photo.front(a, json)!;
    expect(pa.ahead, isTrue);
    expect(File(Fe2Ahead.pathOf(a.rawPath)).existsSync(), isFalse);
    final ra = await Fe2Photo.back(a, pa, json, null, 'no GPU');
    expect(ra.engine, contains('front at capture'));
    final first = File(a.outputPath).readAsBytesSync();
    // the same shot again, the usual way (its file is gone now)
    final pb = Fe2Photo.front(a, json)!;
    expect(pb.ahead, isFalse);
    expect(pa.meter.toJson(), pb.meter.toJson());
    expect(pa.proxy, pb.proxy);
    await Fe2Photo.back(a, pb, json, null, 'no GPU');
    expect(File(a.outputPath).readAsBytesSync(), first);
    // a damaged file: the front runs as usual
    final c = job('broken', w: 640, h: 480);
    File(Fe2Ahead.pathOf(c.rawPath)).writeAsStringSync('FE2Ajunk');
    expect(Fe2Photo.front(c, json)!.ahead, isFalse);
  });

  test('on the CPU: fast (in strips too), plain when asked, the same picture', () async {
    final j = job('ways', w: 640, h: 480);
    Future<(PhotoResult, Uint8List)> go({int bands = 1, bool plain = false}) async {
      final r = await Fe2Photo.back(
        j,
        Fe2Photo.front(j, json)!,
        json,
        null,
        'no GPU',
        bands: bands,
        plain: plain,
      );
      return (r, img.decodeJpg(File(j.outputPath).readAsBytesSync())!.toUint8List());
    }

    final (fast, a) = await go();
    expect(fast.engine, contains('CPU fast, '));
    final (strips, b) = await go(bands: 3);
    expect(strips.engine, contains('CPU fast in 3 strips'));
    expect(b, a);
    final (plain, c) = await go(plain: true);
    expect(plain.engine, contains('CPU plain'));
    var sum = 0;
    for (var i = 0; i < a.length; i++) {
      sum += (a[i] - c[i]).abs();
    }
    expect(sum / a.length, lessThan(0.5));
  });

  test('strips: the spare cores shared between the prints developing', () {
    int n(int cores, int developing, {bool low = false, Fe2CpuWay way = Fe2CpuWay.strips}) =>
        Fe2Engine.stripsFor(way, cores: cores, developing: developing, lowRam: low);
    expect([n(8, 1), n(8, 2), n(8, 4), n(6, 1), n(6, 3), n(2, 1), n(16, 1)], [4, 2, 1, 3, 1, 1, 4]);
    expect(n(8, 1, low: true), 1);
    expect(n(8, 1, way: Fe2CpuWay.fast), 1);
  });

  test('the frame is cut to the stock\'s scan size', () {
    final j = job('big', w: 2400, h: 1800, camera: 'polaroid600');
    final p = Fe2Photo.front(j, json)!;
    final short = p.stage.width < p.stage.height ? p.stage.width : p.stage.height;
    expect(short, lessThanOrEqualTo(pack.stocks['instant']!.scanPx));
  });

  test('the per-shot check passes the lab fixtures and catches broken pictures', () {
    final cases = jsonDecode(File('test/fixtures/fe2/manifest.json').readAsStringSync()) as List;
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
      final i = img.decodePng(File('test/fixtures/fe2/${c['name']}_in.png').readAsBytesSync())!;
      final rgb = i.convert(numChannels: 3).toUint8List();
      final w = i.width, h = i.height;
      final proxy = c['proxy'] as int;
      final (meter, small, lw, lh) = Fe2Cpu.measure(pack, stock, shot, rgb, w, h, proxy: proxy);
      final out = Fe2Cpu.develop(pack, stock, shot, rgb, w, h, meter, seed: c['seed'] as int);
      final f = Fe2Cpu.factor(pack, w, h, proxy: proxy);
      final (mean, worst) = Fe2Check.compare(out, 3, w, h, small, lw, lh, f);
      expect(Fe2Check.verdict(mean, worst), isNull, reason: '${c['name']}: $mean / $worst');
      final half = Uint8List.fromList(out)..fillRange(out.length ~/ 2, out.length, 0);
      final (mh, wh) = Fe2Check.compare(half, 3, w, h, small, lw, lh, f);
      expect(Fe2Check.verdict(mh, wh), isNotNull, reason: '${c['name']} half black');
    }
  });
}
