import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:darkroom/core/db/media_repository.dart';
import 'package:darkroom/core/providers.dart';
import 'package:darkroom/core/settings/settings_repository.dart';
import 'package:darkroom/features/sd_card/application/sd_card_controller.dart';
import 'package:darkroom/features/sd_card/presentation/win98/win98_display.dart';
import 'package:darkroom/features/sd_card/presentation/win98/win98_viewer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// The Win98 photo viewer: its actions at full size (wrapping, never
/// shrinking), the count in the status bar, and a Close button at the
/// bottom right, in portrait, landscape, large fonts and 640 x 480. `SHOTS=dir` saves it.
void main() {
  final shots = Platform.environment['SHOTS'];
  final boundary = GlobalKey();

  MediaItem file(String id, String name, {String camera = 'floppy99', bool video = false}) => MediaItem(
    id: id,
    kind: video ? MediaKind.video : MediaKind.photo,
    cameraId: camera,
    outputPath: video ? '/fake/$name' : null,
    durationMs: video ? 42000 : null,
    status: MediaStatus.ready,
    fileName: name,
    capturedAt: DateTime(2026, 10, 6, 9),
    readyAt: DateTime(2026, 10, 6, 9),
    bytes: 34000,
    width: video ? 1920 : 640,
    height: video ? 1080 : 480,
    location: MediaLocation.c,
    savedAt: DateTime(2026, 10, 7),
  );

  const screens = [
    ('portrait', Size(1280, 2856), 3.1, Win98Display()),
    ('landscape', Size(2856, 1280), 3.1, Win98Display()),
    ('large', Size(1280, 2856), 3.1, Win98Display(largeFonts: true, res: Win98Res.vga)),
    ('large_land', Size(2856, 1280), 3.1, Win98Display(largeFonts: true, res: Win98Res.vga)),
  ];
  final kinds = [
    ('', (int i) => file('$i', 'FLP000$i.JPG')),
    ('video_', (int i) => file('$i', 'CAM000$i.MP4', camera: 'camcorder90', video: true)),
    ('dslr_', (int i) => file('$i', 'DSC000$i.JPG', camera: 'dslr08')),
  ];
  for (final (kind, make) in kinds) {
    for (final (name, size, dpr, display) in screens) {
      testWidgets('viewer toolbar and Close ($kind$name)', (tester) async {
        // (clips play on a fake; photos keep the real platform, which the
        // window's sounds find missing and stay quiet)
        if (kind == 'video_') {
          final real = VideoPlayerPlatform.instance;
          VideoPlayerPlatform.instance = _FakeVideo();
          addTearDown(() => VideoPlayerPlatform.instance = real);
        }
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = dpr;
        addTearDown(tester.view.reset);
        Win98Display.current.value = display;
        addTearDown(() => Win98Display.current.value = const Win98Display());
        final items = [for (var i = 1; i <= 53; i++) make(i)];
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              initialGlobalSettingsProvider.overrideWithValue(const GlobalSettings()),
              initialCameraSettingsProvider.overrideWithValue(const {}),
              cSeenProvider.overrideWith(_Seen.new),
            ],
            child: RepaintBoundary(
              key: boundary,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                home: Builder(
                  builder: (context) => Scaffold(
                    body: Center(
                      child: TextButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => Win98ViewerScreen(items: items, initialIndex: 12),
                          ),
                        ),
                        child: const Text('open'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        // (the player's start-up checks)
        if (kind == 'video_') {
          await tester.pump(const Duration(seconds: 2));
          await tester.pumpAndSettle();
        }
        expect(find.text('13 of 53'), findsOneWidget);
        expect(find.text('Send'), findsOneWidget);
        // every action at its full size: none squeezed below a thumb's height
        for (final label in ['Send', 'Rename', 'Delete', 'Favourite']) {
          expect(
            tester
                .getSize(find.ancestor(of: find.text(label), matching: find.byType(GestureDetector)).first)
                .height,
            greaterThan(24),
          );
        }
        expect(tester.takeException(), isNull);
        if (shots != null) {
          await tester.runAsync(() async {
            final ro = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
            final image = await ro.toImage(pixelRatio: 2);
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            await File('$shots/win98_viewer_$kind$name.png').writeAsBytes(png!.buffer.asUint8List());
          });
        }
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        expect(find.byType(Win98ViewerScreen), findsNothing);
      });
    }
  }
}

class _Seen extends CSeenNotifier {
  @override
  ({Set<String> ids, DateTime since}) build() => (ids: const {}, since: DateTime(2026));

  @override
  void see(String id) {}
}

/// A clip that plays without a phone: 16:9, 42 s, drawn as a sunset.
class _FakeVideo extends VideoPlayerPlatform {
  final _events = <int, StreamController<VideoEvent>>{};
  var _next = 0;

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final id = _next++;
    // ignore: close_sinks (closed in dispose)
    final c = _events[id] = StreamController<VideoEvent>();
    c.add(
      VideoEvent(
        eventType: VideoEventType.initialized,
        size: const Size(1920, 1080),
        duration: const Duration(seconds: 42),
      ),
    );
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;

  @override
  Future<void> dispose(int playerId) async => _events.remove(playerId)?.close();

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> play(int playerId) async {}

  @override
  Future<void> pause(int playerId) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> seekTo(int playerId, Duration position) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<Duration> getPosition(int playerId) async => const Duration(seconds: 13);

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF2B4C7E), Color(0xFFE8925A), Color(0xFF3A2A22)],
        stops: [0, 0.62, 0.63],
      ),
    ),
  );
}
