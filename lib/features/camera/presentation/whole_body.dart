import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:flutter_scene/scene.dart' as fs;
import 'package:vector_math/vector_math.dart' as vm;
import 'package:vector_math/vector_math_64.dart' as v64 show Vector3;

import '../../../core/diagnostics/probe.dart';
import '../../../core/device/device_memory.dart';
import '../../../core/diagnostics/launch_timer.dart';
import '../../../core/diagnostics/perf_recorder.dart';
import '../../../core/diagnostics/speed_tests.dart';
import '../../../core/performance/quality.dart';
import '../../../core/skins/camera_skins.dart';
import 'body_quality.dart';
import '../../../core/startup/launch_curtain.dart';
import '../../cameras/domain/camera_spec.dart';
import '../../cameras/domain/camera_catalog.dart';
import '../application/camera_ui_state.dart' show appModeProvider, selectedCameraProvider;
import 'launch_picture.dart';
import '../../settings/application/settings_controllers.dart';

/// The 3D cameras (1.6): each body is a real 3D model (made in Blender by
/// tool/render/blender/export_glb.py: the path-traced materials baked into
/// textures, every moving piece its own node) drawn live with Flutter Scene,
/// lit by the renders' studio. Labels, the LCD, the gallery thumbnail and
/// the live viewfinder are the app's own widgets laid on its face; the
/// controls' moving parts (keys, dial, lever, flash tab, rocker, shutter)
/// move on the model (see [LivePart]).
///
/// Everything sits in one design space, 412 x 968 dp, scaled to the
/// screen's width. Phones less tall than that lose a band out of the middle
/// of the viewfinder ([DesignFit]); the model's middle piece squeezes (or
/// stretches) to match ([LiveBody.fit]).
class WholeArt {
  WholeArt._(this.design, this.cutY, this.dist, this.band, this.bodies);

  static const root = 'assets/body3d';

  final Size design;

  /// Design y the face is squeezed / stretched at (inside the viewfinder).
  final double cutY;

  /// Camera distance from the face, design dp.
  final double dist;

  /// Half-height of the model's stretchable middle piece, design dp.
  final double band;
  final Map<AppMode, WholeBody> bodies;

  // What the bodies still to load need (see [loadRest]).
  Map<String, dynamic>? _manifest;
  fs.EnvironmentMap? _env;
  final _ready = <AppMode, Completer<void>>{};
  String? Function(AppMode mode)? _skinOf;

  /// Whether [mode]'s model is loaded (or failed to). Until then it can't
  /// be swapped to.
  bool isReady(AppMode mode) => _ready[mode]?.isCompleted ?? true;

  /// Completes once [mode]'s model is loaded (or given up on).
  Future<void> ready(AppMode mode) => _ready[mode]?.future ?? Future<void>.value();

  /// The layout of both bodies and, with [scenes] (needs Flutter GPU: not in
  /// tests or on phones without it, which get the classic bodies), the
  /// model of [first] (the camera in hand). The other model loads after,
  /// with [loadRest], so the app opens sooner.
  /// [skin]: the skin each body is wearing, put on before it's first seen.
  /// [early]: return as soon as the layout is in, loading the first model
  /// after (the launch picture stands in for it meanwhile); [onFirstFailed]
  /// if that model then doesn't load.
  static Future<WholeArt?> load({
    bool scenes = true,
    AppMode first = AppMode.film,
    String? Function(AppMode mode)? skin,
    bool early = false,
    void Function()? onFirstFailed,
  }) async {
    // (the 3D library's loading steps, in Debug > Performance Report's events)
    fs.darkroomTrace ??= (m) => PerfRecorder.event('3D lib: $m');
    try {
      final j = jsonDecode(await rootBundle.loadString('$root/manifest.json')) as Map<String, dynamic>;
      final d = j['design'] as Map<String, dynamic>;
      final design = Size((d['w'] as num).toDouble(), (d['h'] as num).toDouble());
      final studio = j['studio'] as Map<String, dynamic>;
      fs.EnvironmentMap? env;
      if (scenes) {
        await fs.Scene.initializeStaticResources();
        LaunchTimer.once('3D: engine ready');
        env = await fs.EnvironmentMap.fromEquirectImageAsset(
          assetPath: '$root/studio.hdr',
          // (half the detail where RAM is short: quicker to build at launch)
          maxWidth: DeviceMemory.low ? 512 : 1024,
          diffuseSphericalHarmonics: [
            for (final c in studio['diffuseSH'] as List<dynamic>)
              vm.Vector3(
                ((c as List<dynamic>)[0] as num).toDouble(),
                (c[1] as num).toDouble(),
                (c[2] as num).toDouble(),
              ),
          ],
        );
      }
      if (scenes) LaunchTimer.once('3D: studio light built');
      final bodies = <AppMode, WholeBody>{};
      for (final mode in AppMode.values) {
        final b = j[mode.name] as Map<String, dynamic>?;
        final lay = (j['layout'] as Map<String, dynamic>?)?[mode.name] as Map<String, dynamic>?;
        if (b == null || lay == null) continue;
        final lug = (b['lug'] as List<dynamic>).cast<num>();
        bodies[mode] = WholeBody._(
          layout: WholeLayout._fromJson(lay),
          alt: b['alt'] as String,
          press: {
            for (final MapEntry(key: k, value: v) in (b['press'] as Map<String, dynamic>).entries)
              k: (v as num).toDouble(),
          },
          lug: vm.Vector3(lug[0].toDouble(), lug[1].toDouble(), lug[2].toDouble()),
        );
      }
      if (bodies.isEmpty) return null;
      final art = WholeArt._(
        design,
        (d['cutY'] as num).toDouble(),
        (d['dist'] as num).toDouble(),
        (d['band'] as num).toDouble(),
        bodies,
      );
      if (!scenes) return art;
      art
        .._manifest = j
        .._skinOf = skin
        .._env = env;
      for (final mode in bodies.keys) {
        art._ready[mode] = Completer<void>();
      }
      final hand = bodies.containsKey(first) ? first : bodies.keys.first;
      if (early) {
        unawaited(
          art._loadModel(hand).then((_) {
            if (bodies[hand]?.live == null) onFirstFailed?.call();
          }),
        );
        return art;
      }
      await art._loadModel(hand);
      // Without its model the camera in hand can't be drawn in 3D at all.
      if (bodies[hand]?.live == null) return null;
      return art;
    } catch (e, s) {
      // Not bundled, or no Flutter GPU here: the classic bodies.
      debugPrint('3D bodies unavailable: $e\n$s');
      return null;
    }
  }

  /// Loads the models [load] left for later (the camera not in hand).
  Future<void> loadRest() async {
    for (final mode in [...bodies.keys]) {
      if (isReady(mode)) continue;
      PerfRecorder.mark('launch: other 3D camera loading', hold: const Duration(seconds: 3));
      await _loadModel(mode);
    }
  }

  Future<void> _loadModel(AppMode mode) async {
    final done = _ready[mode];
    if (done == null || done.isCompleted) return;
    final body = bodies[mode]!;
    try {
      final j = _manifest!;
      final d = j['design'] as Map<String, dynamic>;
      final studio = j['studio'] as Map<String, dynamic>;
      final b = j[mode.name] as Map<String, dynamic>;
      final scenePath = '$root/${b['scene']}';
      // each step's time, for the Performance Report's events (which one
      // holds the app's thread up when the second camera loads)
      final clock = Stopwatch()..start();
      final steps = <String>[];
      void step(String name) {
        steps.add('$name ${clock.elapsedMilliseconds}');
        clock.reset();
        // (each step's end on the report's clock: lines up with its stalls)
        PerfRecorder.event('3D ${mode.name}: $name done');
      }

      final node = await fs.loadScene(scenePath);
      LaunchTimer.once('3D: model read');
      step('read');
      // (kept to ourselves till it's dressed and warmed: the screen draws a
      // body as soon as `live` is set, and the digital one drew undressed,
      // its skin still loading, as the curtain lifted)
      final live = LiveBody._(
        node,
        body,
        _env!,
        prefix: scenePath.replaceAll(RegExp(r'\.glb$'), ''),
        exposure: (studio['exposure'] as num).toDouble(),
        design: design,
        cutY: cutY,
        dist: dist,
        band: band,
      );
      step('built');
      // The skin it's wearing, before it's first seen; then let go of the
      // loader's cached copy of the file (we never make a second model from it).
      try {
        await live.wear(_skinOf?.call(mode));
      } catch (e) {
        debugPrint('3D body $mode skin unavailable: $e');
      }
      LaunchTimer.once('3D: skin on');
      step('skin');
      unawaited(fs.releaseScene(scenePath));
      // Compile its shaders now, not on the first frame it's seen.
      try {
        await live.scene.warmUp([
          fs.RenderView(
            camera: fs.PerspectiveCamera(
              position: vm.Vector3(0, 0, -(d['dist'] as num).toDouble()),
              target: vm.Vector3.zero(),
            ),
          ),
        ]);
      } catch (_) {}
      body.live = live;
      step('warm');
      PerfRecorder.event('3D ${mode.name} loaded (ms): ${steps.join(', ')}');
      // (kept with the launch, so it can't scroll off the events)
      LaunchTimer.after('3D ${mode.name} (ms): ${steps.join(', ')}');
    } catch (e, s) {
      // (Both models come from the same pipeline: if the first loaded,
      // this one does too. Kept swappable rather than stuck.)
      debugPrint('3D body $mode unavailable: $e\n$s');
    } finally {
      done.complete();
    }
  }
}

class WholeBody {
  WholeBody._({required this.layout, required this.alt, required this.press, required this.lug});

  final WholeLayout layout;

  /// The other shutter on this body (Super 8 RUN / camcorder REC).
  final String alt;

  /// How far each pressed piece travels, in its own units.
  final Map<String, double> press;

  /// The strap lug, model space (x right, y up, z toward the viewer; the
  /// face's centre at the origin).
  final vm.Vector3 lug;

  /// The model, drawn live (null without Flutter GPU, e.g. in tests, and
  /// until it has loaded: the face is laid out before it, see LaunchPicture).
  LiveBody? live;

  /// The face's parts standing in for the model's moving pieces ([LivePart]):
  /// kept here, not on the model, so a model that arrives after the face
  /// is laid out (the launch picture) finds them without the face being
  /// rebuilt. Read again just before the model draws (LiveBody.syncParts).
  final Set<_RenderLivePart> _parts = {};

  /// Where those parts are now, in a line (each as last drawn): the launch
  /// picture is only shown for a body whose parts are where they were in it.
  String get poses {
    final all = [
      for (final p in _parts)
        if (p.pose != null) '${p._name}:${p.pose}',
    ]..sort();
    return all.join(' ');
  }
}

/// Where things are on the face, design dp.
class WholeLayout {
  WholeLayout._(this.frame, this.screenInset, this.label, this.parts);

  factory WholeLayout._fromJson(Map<String, dynamic> j) {
    Rect r(Object? v) {
      final l = (v! as List<dynamic>).cast<num>();
      return Rect.fromLTRB(l[0].toDouble(), l[1].toDouble(), l[2].toDouble(), l[3].toDouble());
    }

    return WholeLayout._(r(j['frame']), (j['screenInset'] as num).toDouble(), r(j['memo'] ?? j['lcd']), {
      for (final MapEntry(key: k, value: v) in (j['parts'] as Map<String, dynamic>).entries)
        k: Offset(((v as List<dynamic>)[0] as num).toDouble(), (v[1] as num).toDouble()),
    });
  }

  /// The viewfinder's frame; the live picture fills it less [screenInset].
  final Rect frame;
  final double screenInset;

  /// Memo holder (film) / LCD (digital).
  final Rect label;
  final Map<String, Offset> parts;

  Rect get screen => frame.deflate(screenInset);
}

/// Design space onto a screen: scaled to its width, and a band taken out of
/// the middle (at [WholeArt.cutY], inside the viewfinder) on phones less
/// tall than the design (added there, stretched, on taller ones).
class DesignFit {
  DesignFit(this.art, Size screen)
    : s = screen.width / art.design.width,
      trim = art.design.height - screen.height / (screen.width / art.design.width);

  final WholeArt art;

  /// Screen dp per design dp.
  final double s;

  /// Design dp taken out at the cut (negative: added).
  final double trim;

  double y(double dy) => (dy <= art.cutY ? dy : dy - trim) * s;
  Offset point(Offset d) => Offset(d.dx * s, y(d.dy));
  Rect rect(Rect d) => Rect.fromLTRB(d.left * s, y(d.top), d.right * s, y(d.bottom));

  /// The screen point the body turns about (the cut, mid-width).
  Offset get pivot => Offset(art.design.width / 2 * s, art.cutY * s);

  /// The screen's centre, where the camera looks.
  Offset get centre => Offset(art.design.width / 2 * s, (art.design.height - trim) / 2 * s);

  /// Screen space (dp; x right, y down, z into the screen) seen through the
  /// models' camera: perspective about the screen's centre from [WholeArt.dist].
  Matrix4 get camera {
    final c = centre;
    return Matrix4.translationValues(c.dx, c.dy, 0)
      ..multiply(Matrix4.identity()..setEntry(3, 2, 1 / (art.dist * s)))
      ..multiply(Matrix4.translationValues(-c.dx, -c.dy, 0));
  }
}

/// Whether the 3D bodies are wanted this run: Fancy graphics was on at
/// launch or has been switched on since (then they stay loaded).
class _Want3d extends Notifier<bool> {
  @override
  bool build() {
    ref.listen(globalSettingsProvider.select((s) => s.controls3d), (_, on) {
      if (on) state = true;
    });
    return ref.read(globalSettingsProvider).controls3d;
  }
}

final _want3dProvider = NotifierProvider<_Want3d, bool>(_Want3d.new);

/// The 3D bodies: none with Fancy graphics off (nothing loads). On, the
/// camera in hand first (the launch screen waits for it, main.dart), the
/// other right after; it can't be swapped to until it's in
/// ([WholeArt.isReady]).
final wholeArtProvider = FutureProvider<WholeArt?>((ref) async {
  if (!ref.watch(_want3dProvider)) {
    // (no 3D this launch: the saved picture isn't needed, let it go)
    unawaited(LaunchPicture.loaded.then((_) => LaunchPicture.done()));
    return null;
  }
  await DeviceMemory.ready;
  // A picture of this camera from last time that still matches: the layout
  // goes out at once and the model loads behind the picture (the launch can
  // lift on the live viewfinder over it). If the model then fails: no more
  // picture, and the classic bodies as before.
  await LaunchPicture.loaded;
  final first = ref.read(appModeProvider);
  final camera = ref.read(selectedCameraProvider)[first];
  final early = LaunchPicture.candidate(
    LaunchPicture.wantOf(
      mode: first,
      skin: ref.read(cameraSkinProvider)[first],
      camera: camera,
      video: camera != null && CameraCatalog.byId(camera).recordsVideo,
    ),
  );
  if (!early) LaunchPicture.done(); // (not this time: let it go)
  final art = await WholeArt.load(
    first: first,
    skin: (mode) => ref.read(cameraSkinProvider)[mode],
    early: early,
    onFirstFailed: () {
      LaunchPicture.off();
      ref.invalidateSelf();
    },
  );
  if (art != null) {
    unawaited(art.ready(first).then((_) => LaunchTimer.once('3D camera in')));
    // The other camera once the launch curtain has gone (it stuttered the
    // fade) and the first is in, and after the first frames when 3D is
    // switched on later.
    unawaited(
      Future.wait([LaunchCurtain.gone, art.ready(first)])
          .then((_) => Future<void>.delayed(const Duration(milliseconds: 400), art.loadRest)),
    );
  }
  return art;
});

/// The 3D body for [mode] when 3D is on and it can be drawn here.
final wholeBodyProvider = Provider.family<WholeBody?, AppMode>((ref, mode) {
  final art = ref.watch(wholeArtProvider).value;
  final body = art?.bodies[mode];
  if (body == null) return null; // (settings untouched: tests run without them)
  return ref.watch(globalSettingsProvider.select((s) => s.controls3d)) ? body : null;
});

// ------------------------------------------------------------------ live

typedef _Maps = ({fs.TextureSource? base, fs.TextureSource? mr, fs.TextureSource? normal});

/// One body's model in its own scene: fitted to the phone, posed (the swap)
/// and with its moving pieces where the controls put them.
///
/// Model space is the export's: x right, y up, z toward the viewer, 1 =
/// one design dp, the face's centre at the origin. Flutter Scene's build-
/// time import turns glTF's z round (its view space is left-handed), so in
/// the scene the face looks down -z and the camera sits on that side.
class LiveBody extends ChangeNotifier {
  LiveBody._(
    this.node,
    this.body,
    fs.EnvironmentMap env, {
    required this.prefix,
    required double exposure,
    required this.design,
    required this.cutY,
    required this.dist,
    required this.band,
  }) {
    scene
      ..environment = env
      // the studio map is made with x mirrored, the scene has z turned
      // round: half a turn about y between them
      ..environmentTransform = vm.Matrix3.rotationY(math.pi)
      ..exposure = exposure
      ..toneMapping = fs.ToneMappingMode.agx
      // Never re-show the last frame because the GPU is behind (the
      // library's default): the keys drawn over the body move on every
      // frame, so a held body made them slip on it in a swipe.
      ..maxGpuFramesInFlight = 0;
    // Phones with little RAM (and so a modest GPU): drawn no wider than
    // 1080 px (the body maps hold no more detail), and a step softer at a
    // time if frames run late in a swap, back up once they don't
    // (BodyQuality). Others hold full quality.
    // Sharper screens (>= 1100 px) with enough RAM draw the body at 90%: no
    // visible difference (the labels and controls are drawn on top, at
    // full sharpness) for a fifth less GPU work and render memory.
    final px = WidgetsBinding.instance.platformDispatcher.views.firstOrNull?.physicalSize.width ?? 0;
    BodyQuality.init(px: px, low: DeviceMemory.low);
    void steer() {
      // (Debug > Speed Tests: 3D at 70%, cheaper edge smoothing)
      scene
        ..renderScale =
            BodyQuality.base *
            BodyQuality.detail.value *
            (SpeedTests.small3d.value ? 0.7 : 1) *
            SpeedTests.scale3d.value
        ..maxGpuFramesInFlight = SpeedTests.pace3d.value ? 1 : 0
        ..antiAliasingMode = SpeedTests.cheapEdges.value || Quality.fxaa.value
            ? fs.AntiAliasingMode.fxaa
            : fs.AntiAliasingMode.auto;
    }

    steer();
    BodyQuality.detail.addListener(steer);
    Listenable.merge([SpeedTests.changed, Quality.fxaa]).addListener(() {
      steer();
      _changed();
    });
    if (body.alt == 'run') _restyleRun(node);
    scene.add(node);
    void index(fs.Node n) {
      _nodes[n.name] = n;
      _rest[n] = n.localTransform.clone();
      for (final c in n.children) {
        index(c);
      }
    }

    index(node);
    // The body's and the (one set of) finish panels' materials: the skins
    // and the full-size body maps swap their textures in (slim_glb.py).
    for (final MapEntry(key: name, value: n) in _nodes.entries) {
      for (final p in n.mesh?.primitives ?? const <fs.MeshPrimitive>[]) {
        final m = p.material;
        if (m is! fs.PhysicallyBasedMaterial) continue;
        if (name.startsWith('finish.')) {
          _defaultFinish ??= name.split('.')[1];
          _finishMats.add(m);
        } else if (m.name.endsWith('-body')) {
          _bodyMats.add(m);
        }
      }
    }
    if (_finishMats.isNotEmpty) _finishDefault = _mapsOf(_finishMats.first);
    // (at rest: the slides are measured in their parents' units)
    for (final n in _nodes.values) {
      if (n.name.endsWith('.slide')) _parentScale(n);
    }
    showShutter(false);
    _finish = _defaultFinish;
  }

  /// Super 8's RUN button, less like a toy (2.1.10): its own copy of the
  /// parts material, a touch darker and warmer (the white RUN goes cream)
  /// and satin rather than a candy gloss. Before the scene takes the model:
  /// it doesn't pick up a material swapped in after.
  static void _restyleRun(fs.Node root) {
    fs.Node? find(fs.Node n) {
      if (n.name == 'mv.shutteralt.press') return n;
      for (final c in n.children) {
        if (find(c) case final f?) return f;
      }
      return null;
    }

    void restyle(fs.Node n) {
      for (final p in n.mesh?.primitives ?? const <fs.MeshPrimitive>[]) {
        if (p.material case final fs.PhysicallyBasedMaterial m) {
          p.material =
              fs.PhysicallyBasedMaterial(
                  baseColorTexture: m.baseColorTexture,
                  metallicRoughnessTexture: m.metallicRoughnessTexture,
                  normalTexture: m.normalTexture,
                  emissiveTexture: m.emissiveTexture,
                  occlusionTexture: m.occlusionTexture,
                  environment: m.environment,
                )
                ..baseColorFactor = vm.Vector4(0.86, 0.8, 0.72, 1)
                ..metallicFactor = m.metallicFactor
                ..roughnessFactor = m.roughnessFactor * 3.2;
        }
      }
      n.children.forEach(restyle);
    }

    if (find(root) case final press?) restyle(press);
  }

  /// Where this body's files are: `<prefix>.glb` and
  /// `<prefix>_skin_<name>.glb`.
  final String prefix;

  /// The skin the model's finish panels came with, their materials, and the
  /// maps they came with; any other skin's maps are loaded when it's worn.
  String? _defaultFinish;
  final Set<fs.PhysicallyBasedMaterial> _finishMats = {};
  final Set<fs.PhysicallyBasedMaterial> _bodyMats = {};
  _Maps _finishDefault = (base: null, mr: null, normal: null);

  static _Maps _mapsOf(fs.PhysicallyBasedMaterial m) =>
      (base: m.baseColorTexture, mr: m.metallicRoughnessTexture, normal: m.normalTexture);

  /// A swatch's maps (a one-triangle scene made by slim_glb.py), or null.
  /// Its scene is released straight away: only the textures stay.
  Future<_Maps?> _swatch(String name) async {
    final path = '${prefix}_$name.glb';
    try {
      final n = await fs.loadScene(path);
      fs.PhysicallyBasedMaterial? found;
      void find(fs.Node x) {
        for (final p in x.mesh?.primitives ?? const <fs.MeshPrimitive>[]) {
          if (p.material case final fs.PhysicallyBasedMaterial m) found ??= m;
        }
        x.children.forEach(find);
      }

      find(n);
      unawaited(fs.releaseScene(path));
      final m = found;
      return m == null ? null : _mapsOf(m);
    } catch (e) {
      debugPrint('3D swatch $path unavailable: $e');
      return null;
    }
  }

  /// GPU memory this model's textures hold (each counted once, whole mip
  /// chains): Debug > Performance Report (memory).
  int textureBytes() => _textures().bytes;

  /// How many of its textures are in each pixel format (block-compressed
  /// ones are a quarter of rgba8 or less).
  String textureFormats() {
    final n = <String, int>{};
    for (final f in _textures().formats) {
      n[f] = (n[f] ?? 0) + 1;
    }
    return [for (final MapEntry(:key, :value) in n.entries) '$value $key'].join(', ');
  }

  ({int bytes, List<String> formats}) _textures() {
    final seen = <Object>{};
    var bytes = 0;
    final formats = <String>[];
    void add(fs.TextureSource? t) {
      final g = t?.sampledTexture;
      if (g == null || !seen.add(g)) return;
      formats.add(g.format.name);
      for (var l = 0; l < g.mipLevelCount; l++) {
        bytes += g.getMipLevelSizeInBytes(l);
      }
    }

    for (final n in _nodes.values) {
      for (final p in n.mesh?.primitives ?? const <fs.MeshPrimitive>[]) {
        if (p.material case final fs.PhysicallyBasedMaterial m) {
          add(m.baseColorTexture);
          add(m.metallicRoughnessTexture);
          add(m.normalTexture);
          add(m.emissiveTexture);
          add(m.occlusionTexture);
        }
      }
    }
    return (bytes: bytes, formats: formats);
  }

  /// The skin on show.
  String? get finish => _finish;

  /// Model to scene: z turned round.
  static v64.Vector3 _scene(vm.Vector3 v) => v64.Vector3(v.x, v.y, -v.z);

  final fs.Node node;
  final WholeBody body;
  final fs.Scene scene = fs.Scene();
  final Size design;
  final double cutY;
  final double dist;
  final double band;
  final Map<String, fs.Node> _nodes = {};
  final Map<fs.Node, vm.Matrix4> _rest = {};

  double _trim = 0;
  bool? _alt;

  /// The controls' parts that move a piece of the model, and how.
  static const _moving = {
    'flashtab': ('mv.flashtab.slide', null),
    'aspecttop': ('mv.aspect.turn', null),
    'lensdot': ('mv.lensdot.turn', null),
    'menu': ('mv.menu.press', 'menu'),
    'pill': ('mv.pill.press', 'pill'),
    'pillwide': ('mv.pillwide.press', 'pillwide'),
    'pillsmall': ('mv.pillsmall.press', 'pillsmall'),
    'release': ('mv.shutter.press', 'shutter'),
    'lever': ('mv.shutter.lever', null),
    'shutter': ('mv.shutter.press', 'shutter'),
    'run': ('mv.shutteralt.press', 'shutteralt'),
    'rec': ('mv.shutteralt.press', 'shutteralt'),
    'rocker': ('mv.rocker.rock', null),
  };

  /// The body's other shutter (Super 8 RUN, camcorder REC) instead of its
  /// usual one.
  ///
  /// Switching, the one in place sinks into the body and the other rises
  /// out of it (a beat each).
  void showShutter(bool alt) {
    if (alt == _alt) return;
    final first = _alt == null;
    _alt = alt;
    final going = _nodes[alt ? 'part.shutter' : 'part.shutteralt'];
    final coming = _nodes[alt ? 'part.shutteralt' : 'part.shutter'];
    if (first || going == null || coming == null) {
      going?.visible = false;
      coming?.visible = true;
      return;
    }
    final run = ++_swapRun;
    final clock = Stopwatch()..start();
    const ms = 420.0;
    void frame(Duration _) {
      if (run != _swapRun) return;
      final t = (clock.elapsedMilliseconds / ms).clamp(0.0, 1.0);
      if (t < 0.5) {
        going.visible = true;
        coming.visible = false;
        _sink[going] = Curves.easeIn.transform(t * 2);
      } else {
        going.visible = false;
        _sink[going] = 0;
        coming.visible = true;
        _sink[coming] = 1 - Curves.easeOutBack.transform((t - 0.5) * 2);
      }
      _placePart(going);
      _placePart(coming);
      notifyListeners();
      if (t < 1) {
        SchedulerBinding.instance.scheduleFrameCallback(frame);
      } else {
        _sink.remove(coming);
        _placePart(coming);
      }
    }

    SchedulerBinding.instance.scheduleFrameCallback(frame);
    SchedulerBinding.instance.scheduleFrame();
  }

  int _swapRun = 0;

  /// How far a part has sunk into the body (0 = in place, 1 = gone).
  final Map<fs.Node, double> _sink = {};

  /// A placed part (`part.*`): moved with the bottom piece by the fit, and
  /// sunk into the body by [_sink].
  void _placePart(fs.Node c) {
    final rest = _rest[c]!;
    final m = vm.Matrix4.translationValues(0, rest.getTranslation().y < 0 ? _trim : 0, 0)..multiply(rest);
    final k = _sink[c] ?? 0;
    if (k > 0) {
      m
        ..translateByDouble(0, 0, 34 * k, 1)
        ..scaleByDouble(1 - 0.35 * k, 1 - 0.35 * k, 1, 1);
    }
    c.localTransform = m;
  }

  /// Squeezes (stretches) the middle piece by [trim] design dp, moving
  /// everything below it up (down) to match [DesignFit].
  void fit(double trim) {
    if (trim == _trim) return;
    _trim = trim;
    final k = math.max(0.04, (2 * band - trim) / (2 * band));
    final root = _nodes['body'];
    for (final c in root?.children ?? const <fs.Node>[]) {
      // the body's pieces and each finish's: *.top / *.mid / *.bot
      if (c.name.endsWith('.mid')) {
        c.localTransform = vm.Matrix4.translationValues(0, trim / 2, 0)
          ..multiply(_rest[c]!)
          ..scaleByDouble(1, k, 1, 1);
      } else if (c.name.endsWith('.bot')) {
        c.localTransform = vm.Matrix4.translationValues(0, trim, 0)..multiply(_rest[c]!);
      } else if (c.name.startsWith('part.')) {
        _placePart(c);
      }
    }
  }

  /// The finishes this body comes in (its skins), in order. (Every skin
  /// keeps an empty node in the model, so the names still list them.)
  List<String> get finishes => [
    for (final n in _nodes.keys)
      if (n.startsWith('finish.') && n.endsWith('.top')) n.split('.')[1],
  ];

  String? _finish;

  /// Wears the [name] finish (unknown: the default). Another skin's maps
  /// load first (a moment), the old ones are let go: only the skin on show
  /// is ever in memory.
  void setFinish(String? name) => unawaited(wear(name));

  /// As [setFinish], completing once the skin is on.
  Future<void> wear(String? name) async {
    final all = finishes;
    final def = _defaultFinish;
    if (all.isEmpty || def == null) return;
    final f = all.contains(name) ? name! : def;
    if (f == _finish) return;
    _finish = f;
    final _Maps maps;
    if (f == def) {
      maps = _finishDefault;
    } else {
      final s = await _swatch('skin_$f');
      if (s == null || _finish != f) return;
      maps = (base: s.base, mr: s.mr ?? _finishDefault.mr, normal: s.normal ?? _finishDefault.normal);
    }
    for (final m in _finishMats) {
      m
        ..baseColorTexture = maps.base
        ..metallicRoughnessTexture = maps.mr
        ..normalTexture = maps.normal;
    }
    _changed();
  }

  /// Scene space (y up, z away from the viewer) to screen space (dp; y
  /// down, z into the screen), for [s] screen dp per design dp.
  Matrix4 _toScreen(double s) =>
      Matrix4.diagonal3Values(s, -s, s)..setTranslationRaw(design.width / 2 * s, design.height / 2 * s, 0);

  /// Places the body by [screen]: a transform in screen space (dp, about
  /// whatever it likes; identity = at rest) for a screen [s] dp per design dp.
  void pose(Matrix4 screen, double s) {
    final a = _toScreen(s);
    final m = Matrix4.inverted(a)
      ..multiply(screen)
      ..multiply(a);
    node.localTransform = vm.Matrix4.fromList(m.storage)..multiply(_rest[node]!);
  }

  /// Where the strap lug is on screen, the body posed by [screenPose] and
  /// seen through [camera] (see [DesignFit.camera]).
  Offset lugAt(Matrix4 screenPose, Matrix4 camera, double s) {
    final p =
        (camera.clone()
              ..multiply(screenPose)
              ..multiply(_toScreen(s)))
            .perspectiveTransform(_scene(body.lug));
    return Offset(p.x, p.y);
  }

  /// A control's part moved: slid by ([dx], [dy]) and turned by [angle]
  /// (screen sense, radians) from its rest place, in [state] (pressed,
  /// rocked). Repaints on the next frame.
  /// The face's parts standing in for this body's moving pieces: read
  /// again just before the model draws ([syncParts]), so the model and the
  /// widgets on it show the same frame. (A part used to report only when it
  /// painted, after the model had drawn: the model ran a frame behind, and a
  /// dropped frame mid-swap showed the keys slipping on the body.)

  /// Brings every moving piece to where its part is this frame (layout is
  /// done by now; called from the model's paint).
  void syncParts() {
    for (final p in body._parts) {
      p.report(quiet: true);
    }
  }

  void setPart(
    String name, {
    double dx = 0,
    double dy = 0,
    double angle = 0,
    String? state,
    bool quiet = false,
  }) {
    final entry = _moving[name];
    if (entry == null) return;
    final n = _nodes[entry.$1];
    if (n == null) return;
    final m = _rest[n]!.clone();
    // Each piece moves only its own way (the control's other drift, a dp
    // or two off its layout spot, mustn't shift it).
    switch (entry.$1.split('.').last) {
      case 'slide':
        // in the piece's parent's units (screen y is down)
        m.translateByDouble(dx / _parentScale(n), 0, 0, 1);
      case 'turn' || 'lever':
        // seen from -z, a turn clockwise on screen is a turn about +z
        m.rotateZ(angle);
      case 'press' when state == 'down':
        // pushed in (+z, away from the viewer) and, as a straight-down
        // push barely shows face-on, a touch smaller, the way it reads
        final travel = entry.$2 == null ? 0.0 : (body.press[entry.$2] ?? 0);
        m
          ..translateByDouble(0, 0, travel, 1)
          ..scaleByDouble(0.93, 0.93, 1, 1);
      case 'rock' when state == 'w' || state == 't':
        // tips about its own y (turned round with z: so the sign)
        m.rotateY(state == 'w' ? _rock : -_rock);
    }
    if (m == n.localTransform) return;
    n.localTransform = m;
    // (from syncParts the model is drawing this very frame)
    if (!quiet) _changed();
  }

  /// How far the zoom rocker tips each way (radians).
  static const _rock = 0.09;

  final Map<fs.Node, double> _scales = {};

  double _parentScale(fs.Node n) => _scales[n] ??= () {
    final p = n.parent;
    if (p == null) return 1.0;
    final c = p.globalTransform.getColumn(0);
    return math.max(1e-6, math.sqrt(c.x * c.x + c.y * c.y + c.z * c.z));
  }();

  bool _pending = false;

  void _changed() {
    if (_pending) return;
    _pending = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _pending = false;
      notifyListeners();
    });
    SchedulerBinding.instance.scheduleFrame();
  }
}

/// The model drawn over the whole of this widget's box (a phone's screen):
/// fitted by [fit], posed by [pose] (screen space, null = at rest). Paints
/// only when something changes (no ticker).
class LiveBodyView extends StatefulWidget {
  const LiveBodyView({super.key, required this.body, required this.fit, this.pose});

  final LiveBody body;
  final DesignFit fit;
  final Matrix4? pose;

  @override
  State<LiveBodyView> createState() => _LiveBodyViewState();
}

class _LiveBodyViewState extends State<LiveBodyView> {
  int _version = 0;

  /// How many views draw each body: one no longer drawn anywhere (the
  /// camera put away after a swap) lets go of its drawing buffers.
  static final _shown = <LiveBody, int>{};

  static void _show(LiveBody b) => _shown[b] = (_shown[b] ?? 0) + 1;

  static void _hide(LiveBody b) {
    final n = (_shown[b] ?? 1) - 1;
    if (n > 0) {
      _shown[b] = n;
      return;
    }
    _shown.remove(b);
    // (after this frame, and only if it hasn't come back meanwhile)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_shown.containsKey(b) || b.scene.isDisposed) return;
      // ignore: invalid_use_of_internal_member
      b.scene.surface.shedViewRenderTargets();
    });
  }

  @override
  void initState() {
    super.initState();
    widget.body.addListener(_repaint);
    _show(widget.body);
  }

  @override
  void didUpdateWidget(LiveBodyView old) {
    super.didUpdateWidget(old);
    if (old.body != widget.body) {
      old.body.removeListener(_repaint);
      widget.body.addListener(_repaint);
      _show(widget.body);
      _hide(old.body);
    }
  }

  @override
  void dispose() {
    widget.body.removeListener(_repaint);
    _hide(widget.body);
    super.dispose();
  }

  void _repaint() {
    if (mounted) setState(() => _version++);
  }

  @override
  Widget build(BuildContext context) {
    final fit = widget.fit;
    final body = widget.body
      ..fit(fit.trim)
      ..pose(widget.pose ?? Matrix4.identity(), fit.s);
    final visibleH = fit.art.design.height - fit.trim;
    // A fresh camera each build is what makes the (unticked) view repaint.
    final camera = fs.PerspectiveCamera(
      fovRadiansY: 2 * math.atan(visibleH / 2 / fit.art.dist),
      position: vm.Vector3(0, fit.trim / 2, -fit.art.dist),
      target: vm.Vector3(0, fit.trim / 2, 0),
      fovNear: fit.art.dist * 0.3,
      fovFar: fit.art.dist * 3,
    );
    return IgnorePointer(
      child: KeyedSubtree(
        key: ValueKey(body),
        child: _SyncParts(
          body: body,
          child: _BodyScene(scene: body.scene, camera: camera),
        ),
      ),
    );
  }
}

/// The face's layer of widgets (design dp, trimmed like [DesignFit]):
/// [LivePart]s report their place relative to it.
class LiveFace extends InheritedWidget {
  const LiveFace({super.key, required this.body, required this.rest, required super.child});

  /// The body the face is on (its model may not have loaded yet).
  final WholeBody body;

  /// Where a part sits at rest, in the face's coordinates.
  final Offset Function(String part) rest;

  static LiveFace? of(BuildContext context) => context.getInheritedWidgetOfExactType<LiveFace>();

  @override
  bool updateShouldNotify(LiveFace old) => old.body != body;
}

/// Brings [body]'s moving pieces up to date right before the model draws.
class _SyncParts extends SingleChildRenderObjectWidget {
  const _SyncParts({required this.body, super.child});

  final LiveBody body;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSyncParts(body);

  @override
  void updateRenderObject(BuildContext context, _RenderSyncParts renderObject) => renderObject.body = body;
}

class _RenderSyncParts extends RenderProxyBox {
  _RenderSyncParts(this.body);

  LiveBody body;

  @override
  void paint(PaintingContext context, Offset offset) {
    final clock = Stopwatch()..start();
    body.syncParts();
    Probes.record('3d.sync', clock.elapsedMicroseconds);
    super.paint(context, offset);
  }
}

/// Marks the face's coordinate space for [LivePart].
class LiveFaceRoot extends SingleChildRenderObjectWidget {
  const LiveFaceRoot({super.key, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFaceRoot();
}

class _RenderFaceRoot extends RenderProxyBox {}

/// Stands in for a control's moving part when the body is the live model:
/// draws nothing, and tells the model where the part is now (the
/// control's own slides, turns and presses, read off its transform) and in
/// what [state].
class LivePart extends LeafRenderObjectWidget {
  const LivePart({super.key, required this.name, this.state});

  final String name;
  final String? state;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderLivePart(name, state, LiveFace.of(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderLivePart)
        ..name = name
        ..state = state
        ..setFace(LiveFace.of(context));
}

class _RenderLivePart extends RenderBox {
  _RenderLivePart(this._name, this._state, this.face);

  String _name;
  String? _state;
  LiveFace? face;

  /// Where it was last drawn (WholeBody.poses): made into words only when
  /// asked (it was built on every frame of a swipe, for every part).
  String? get pose {
    final p = _pose;
    if (p == null) return null;
    return '${(p.dx * 2).round()},${(p.dy * 2).round()},${(p.angle * 200).round()},${p.state ?? ''}';
  }

  ({double dx, double dy, double angle, String? state})? _pose;

  void setFace(LiveFace? f) {
    if (f?.body != face?.body && attached) {
      face?.body._parts.remove(this);
      f?.body._parts.add(this);
    }
    face = f;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    face?.body._parts.add(this);
  }

  @override
  void detach() {
    face?.body._parts.remove(this);
    super.detach();
  }

  set name(String v) {
    if (v == _name) return;
    _name = v;
    markNeedsPaint();
  }

  set state(String? v) {
    if (v == _state) return;
    _state = v;
    markNeedsPaint();
  }

  @override
  void performLayout() => size = constraints.smallest;

  @override
  void paint(PaintingContext context, Offset offset) => report();

  /// Tells the model where this part is now.
  void report({bool quiet = false}) {
    final f = face;
    if (f == null || !attached || !hasSize) return;
    RenderObject? root = parent;
    while (root != null && root is! _RenderFaceRoot) {
      root = root.parent;
    }
    if (root == null) return;
    final m = getTransformTo(root);
    final at = MatrixUtils.transformPoint(m, size.center(Offset.zero));
    final rest = f.rest(_name);
    final angle = math.atan2(m.entry(1, 0), m.entry(0, 0));
    final dx = at.dx - rest.dx, dy = at.dy - rest.dy;
    _pose = (dx: dx, dy: dy, angle: angle, state: _state);
    f.body.live?.setPart(_name, dx: dx, dy: dy, angle: angle, state: _state, quiet: quiet);
  }
}

/// Draws [scene] seen by [camera], in step with the widgets over it.
///
/// The library renders each frame into one of only two textures and draws
/// that texture: with Flutter's frames overlapping (the UI thread a frame
/// or two ahead of the GPU on a busy swipe) a frame could show the body
/// already drawn for a later one, the keys on it a frame behind. Each
/// frame's picture is copied into a ring of our own, deep enough that the
/// GPU is done with it before it is drawn over.
class _BodyScene extends StatefulWidget {
  const _BodyScene({required this.scene, required this.camera});

  final fs.Scene scene;
  final fs.Camera camera;

  @override
  State<_BodyScene> createState() => _BodySceneState();
}

class _BodySceneState extends State<_BodyScene> {
  final _ring = _FrameRing();

  @override
  void didUpdateWidget(_BodyScene old) {
    super.didUpdateWidget(old);
    if (old.scene != widget.scene) _ring.clear();
  }

  @override
  void dispose() {
    _ring.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.infinite,
    painter: _BodyScenePainter(
      widget.scene,
      widget.camera,
      View.of(context).devicePixelRatio,
      _ring,
      // (the library asks for a repaint when something it loads lands)
      widget.scene.repaintRequested,
    ),
  );
}

/// Our own copies of the frames, used round in turn.
class _FrameRing {
  static const _depth = 3;

  final List<gpu.Texture> _textures = [];
  int _next = 0;

  /// False once a copy failed (a backend without texture copies): the
  /// library's own picture is drawn from then on.
  static bool works = true;

  gpu.Texture? take(gpu.Texture like) {
    if (_textures.isNotEmpty) {
      final t = _textures.first;
      if (t.width != like.width || t.height != like.height || t.format != like.format) clear();
    }
    if (_textures.length < _depth) {
      final t = gpu.gpuContext.createTexture(
        gpu.StorageMode.devicePrivate,
        like.width,
        like.height,
        format: like.format,
        enableRenderTargetUsage: true,
        enableShaderReadUsage: true,
      );
      _textures.add(t);
      _next = _textures.length % _depth;
      return t;
    }
    final t = _textures[_next];
    _next = (_next + 1) % _depth;
    return t;
  }

  void clear() {
    _textures.clear();
    _next = 0;
    last = null;
  }

  /// The last frame drawn from a copy (re-shown at 3D half rate), its size,
  /// and whether the last paint re-showed it.
  ui.Image? last;
  Size? lastSize;
  bool skipped = false;
}

class _BodyScenePainter extends CustomPainter {
  _BodyScenePainter(this.scene, this.camera, this.ratio, this.ring, Listenable repaint)
    : super(repaint: repaint);

  final fs.Scene scene;
  final fs.Camera camera;
  final double ratio;
  final _FrameRing ring;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    // (Debug > Speed Tests: every other frame re-shows the last render)
    final last = ring.last;
    if (SpeedTests.half3d.value && last != null && !ring.skipped && ring.lastSize == size) {
      ring.skipped = true;
      _draw(canvas, last, area);
      return;
    }
    ring.skipped = false;
    PerfRecorder.scene3d++;
    final clock = Stopwatch()..start();
    if (!_FrameRing.works || SpeedTests.noCopy.value) {
      scene.render(camera, canvas, viewport: area, pixelRatio: ratio);
      _passes();
      ring.last = null;
      _timeGpu(clock, null);
      return;
    }
    // Rendered onto a canvas that's thrown away: only its texture is kept.
    final recorder = ui.PictureRecorder();
    scene.render(camera, Canvas(recorder), viewport: area, pixelRatio: ratio);
    recorder.endRecording().dispose();
    _passes();
    final copying = Stopwatch()..start();
    // (on phones the library's textures are Flutter GPU's own; the cast is
    // for the analyzer, which sees the library's stand-in type)
    final drawn = scene.surface.lastSwapchainColorTexture() as gpu.Texture?;
    if (drawn == null) return;
    gpu.Texture? copy;
    try {
      copy = ring.take(drawn);
      if (copy != null) {
        final commands = gpu.gpuContext.createCommandBuffer()
          ..copyTextureToTexture(gpu.TextureRegion(drawn), gpu.TextureDestinationRegion(copy));
        _timeGpu(clock, commands);
      }
    } catch (_) {
      _FrameRing.works = false;
      ring.clear();
      copy = null;
    }
    final image = (copy ?? drawn).asImage();
    ring.last = copy == null ? null : image;
    ring.lastSize = size;
    _draw(canvas, image, area);
    Probes.record('3d.copy', copying.elapsedMicroseconds);
  }

  /// The speed test's PROBES: the library's own timing of each pass of the
  /// render just encoded (UI thread), as `3d.<pass>`, and the whole as
  /// `3d.render`.
  void _passes() {
    final f = scene.renderStats.latest;
    if (f == null) return;
    Probes.record('3d.render', f.cpuMicros);
    for (final v in f.views) {
      for (final p in v.passes) {
        Probes.record('3d.${p.name}', p.cpuMicros);
      }
    }
  }

  /// The 3D render's cost for the speed test: the UI thread's time encoding
  /// it ([clock], so far), and how long until the GPU had done it (a command
  /// buffer queued after it reports back; [commands], or an empty one).
  static void _timeGpu(Stopwatch clock, gpu.CommandBuffer? commands) {
    PerfRecorder.cpu3d(clock.elapsedMicroseconds / 1000);
    final sent = Stopwatch()..start();
    try {
      (commands ?? gpu.gpuContext.createCommandBuffer()).submit(
        completionCallback: (_) => PerfRecorder.gpu3d(sent.elapsedMicroseconds / 1000),
      );
    } catch (_) {
      if (commands != null) rethrow;
    }
  }

  void _draw(Canvas canvas, ui.Image image, Rect area) {
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      area,
      Paint()..filterQuality = scene.filterQuality,
    );
  }

  @override
  bool shouldRepaint(_BodyScenePainter old) =>
      old.camera != camera || old.scene != scene || old.ratio != ratio;
}
