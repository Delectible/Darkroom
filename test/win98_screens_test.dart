import 'dart:io';
import 'dart:ui' as ui;

import 'package:darkroom/core/diagnostics/phone_check.dart';
import 'package:darkroom/core/brand/app_look.dart';
import 'package:darkroom/core/db/media_repository.dart';
import 'package:darkroom/core/processing/fe2/fe2_engine.dart';
import 'package:darkroom/core/providers.dart';
import 'package:darkroom/core/settings/settings_repository.dart';
import 'package:darkroom/features/camera/application/camera_ui_state.dart'
    show PrefKeys, UserNameNotifier, userNameProvider;
import 'package:darkroom/features/sd_card/application/sd_card_controller.dart';
import 'package:darkroom/features/sd_card/presentation/win98/debug_menu.dart';
import 'package:darkroom/features/sd_card/presentation/win98/explorer_dialogs.dart';
import 'package:darkroom/features/sd_card/presentation/win98/explorer_screen.dart';
import 'package:darkroom/features/sd_card/presentation/win98/look_choice.dart';
import 'package:darkroom/features/sd_card/presentation/win98/win98_viewer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Layout smoke tests for the scaled Win98 screens at a Pixel 9 Pro's size
/// (an overflow anywhere fails the test). With `SHOTS=dir` the frames are
/// also saved as PNGs for a look, with real fonts if the SDK has them.
void main() {
  final shots = Platform.environment['SHOTS'];
  final boundary = GlobalKey();

  setUpAll(() async {
    final fonts = Directory(
      '${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts',
    );
    if (fonts.existsSync()) {
      final roboto = FontLoader('Roboto');
      for (final f in ['Roboto-Regular.ttf', 'Roboto-Bold.ttf']) {
        final file = File('${fonts.path}/$f');
        if (file.existsSync()) roboto.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
      }
      await roboto.load();
    }
  });

  Future<void> phone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 2856);
    tester.view.devicePixelRatio = 3.1;
    addTearDown(tester.view.reset);
  }

  Widget app(Widget home) => ProviderScope(
    overrides: [
      initialGlobalSettingsProvider.overrideWithValue(const GlobalSettings()),
      cSeenProvider.overrideWith(_Seen.new),
      userNameProvider.overrideWith(_Name.new),
    ],
    child: RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Roboto'),
        home: home,
      ),
    ),
  );

  Future<void> shoot(WidgetTester tester, String name) async {
    if (shots == null) return;
    await tester.runAsync(() async {
      final ro = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await ro.toImage(pixelRatio: 1);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$shots/$name.png').writeAsBytes(png!.buffer.asUint8List());
    });
  }

  testWidgets('viewer: photo with zoom trackbar and camera readout', (tester) async {
    await phone(tester);
    final dir = Directory.systemTemp.createTempSync('w98');
    final pic = img.Image(width: 640, height: 480);
    for (final p in pic) {
      p
        ..r = p.x % 256
        ..g = (p.y * 2) % 256
        ..b = 160;
    }
    final path = '${dir.path}/DSC00042.JPG';
    File(path).writeAsBytesSync(img.encodeJpg(pic));
    final item = MediaItem(
      id: 'a',
      cameraId: 'ccd2003',
      kind: MediaKind.photo,
      status: MediaStatus.ready,
      fileName: 'DSC00042.JPG',
      capturedAt: DateTime(2026, 10, 6),
      readyAt: DateTime(2026, 10, 6),
      outputPath: path,
      width: 640,
      height: 480,
      bytes: 48213,
      location: MediaLocation.c,
    );
    // Opened from the explorer: inside the same beige monitor.
    await tester.pumpWidget(
      app(ExplorerMonitor(child: Win98ViewerScreen(items: [item, item], initialIndex: 0))),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    expect(find.text('Reset Zoom'), findsOneWidget);
    expect(find.text('1 of 2'), findsOneWidget);
    // the camera and when it was taken, in the status bar
    expect(find.text('2003 CCD Compact'), findsOneWidget);
    expect(find.text('10/6/26 12:00 AM'), findsOneWidget);
    await shoot(tester, 'win98_viewer');
    dir.deleteSync(recursive: true);
  });

  testWidgets('debug window lists its tools and switches', (tester) async {
    DebugGate.key = DebugGate.hashOf('test-password');
    await phone(tester);
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => Scaffold(
            backgroundColor: const Color(0xFF008080),
            body: Center(
              child: ElevatedButton(onPressed: () => showDebugMenu(context), child: const Text('go')),
            ),
          ),
        ),
      ),
    );
    // Locked behind a password.
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'kitten');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Incorrect password.'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'test-password');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    // Performance starts open (the speed test on top); other folders open on a tap.
    expect(find.text('Phone Check'), findsOneWidget);
    expect(find.text('Run Speed Test'), findsOneWidget);
    expect(find.text('Performance Report'), findsOneWidget);
    await tester.tap(find.text('Performance'));
    await tester.pump();
    expect(find.text('Performance Report'), findsNothing);
    await tester.tap(find.text('Speed Test Switches'));
    await tester.pump();
    expect(find.text('No Viewfinder Look'), findsOneWidget);
    await tester.tap(find.text('Pro & Unlocks'));
    await tester.pump();
    expect(find.text('Refill Film & Battery'), findsOneWidget);
    // Darkroom Pro is a switch.
    await tester.tap(find.text('Darkroom Pro'));
    await tester.pump(const Duration(milliseconds: 400)); // past the double-tap wait
    expect(find.text('Turn On'), findsOneWidget);
    await tester.tap(find.text('Turn On'));
    await tester.pump();
    expect(find.text('Turn Off'), findsOneWidget);
    await tester.tap(find.text('Turn Off'));
    await tester.pump();
    await shoot(tester, 'win98_debug');
    // Film Engine 2 opens a window of its own (Open, not Turn On / Off).
    await tester.tap(find.text('Darkroom'));
    await tester.pump();
    await tester.tap(find.text('Film Engine 2'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Turn On'), findsNothing);
    // (with the app's own preferences: a key they don't allow throws)
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    Fe2Engine.prefs = await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(allowList: PrefKeys.all),
    );
    addTearDown(() => Fe2Engine.prefs = null);
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('[CPU]'), findsOneWidget);
    for (final tab in ['Light', 'Engine', 'Frames', 'Shots']) {
      await tester.tap(find.text(tab));
      await tester.pump();
      if (tab == 'Engine') await shoot(tester, 'win98_fe2');
    }
    expect(find.text('Copy All'), findsOneWidget);
  });

  testWidgets('Phone Check says what it is doing, and Stop closes it', (tester) async {
    await phone(tester);
    final check = PhoneCheck();
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => Scaffold(
            backgroundColor: const Color(0xFF008080),
            body: Center(
              child: ElevatedButton(
                onPressed: () => showPhoneCheckStatus(context, check),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Getting ready...'), findsOneWidget);
    check.status.value = ('Developing sample photos: 4 done, 18 s left...', 0.4);
    await tester.pump();
    expect(find.text('Developing sample photos: 4 done, 18 s left...'), findsOneWidget);
    await shoot(tester, 'win98_phone_check');
    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
    expect(find.text('Stop'), findsNothing);
  });

  testWidgets('floppy span dialog asks for the next disk', (tester) async {
    await phone(tester);
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => Scaffold(
            backgroundColor: const Color(0xFF008080),
            body: Center(
              child: ElevatedButton(
                onPressed: () => showFloppySpan(context, disks: 5, label: 'CLIP0003.MP4'),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump(const Duration(milliseconds: 200)); // window opens
    await tester.pump(const Duration(milliseconds: 16)); // first reading frame
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 50)); // disk 1 read
    }
    await tester.pump();
    expect(find.textContaining('Please insert disk 2 of 5'), findsOneWidget);
    await shoot(tester, 'win98_floppy');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });
  testWidgets('user profile picks the app icon, applied with OK', (tester) async {
    await phone(tester);
    addTearDown(Look.reset);
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => Scaffold(
            backgroundColor: const Color(0xFF008080),
            body: Center(
              child: ElevatedButton(onPressed: () => showUserProfile(context), child: const Text('go')),
            ),
          ),
        ),
      ),
    );
    Future<void> open() async {
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.runAsync(() async {
        for (final l in AppLook.values) {
          await precacheImage(AssetImage(l.preview), tester.element(find.byType(Win98LookChoice)));
        }
      });
      await tester.pumpAndSettle();
    }

    await open();
    await shoot(tester, 'win98_profile');
    await tester.tap(find.text('Lens'));
    await tester.pumpAndSettle();
    // nothing changes until OK; then it's picked, and the rabbit's eyes go
    expect(Look.current, AppLook.classic);
    expect(find.textContaining('takes the eyes off the rabbit'), findsOneWidget);
    await shoot(tester, 'win98_profile_lens');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(Look.current, AppLook.lens);
    expect(Look.eyes, isFalse);
    await tester.pump(const Duration(milliseconds: 500));
  });
}

class _Name extends UserNameNotifier {
  @override
  String? build() => 'Sam';

  @override
  Future<void> set(String? name) async => state = name;
}

class _Seen extends CSeenNotifier {
  @override
  ({Set<String> ids, DateTime since}) build() => (ids: const {}, since: DateTime(2026));

  @override
  void seeAll() {}

  @override
  void see(String id) {}
}
