import 'dart:io';
import 'dart:ui' as ui;

import 'package:darkroom/core/db/media_repository.dart';
import 'package:darkroom/core/providers.dart';
import 'package:darkroom/core/settings/settings_repository.dart';
import 'package:darkroom/features/sd_card/application/sd_card_controller.dart';
import 'package:darkroom/features/sd_card/presentation/win98/explorer_dialogs.dart';
import 'package:darkroom/features/sd_card/presentation/win98/explorer_screen.dart';
import 'package:darkroom/features/sd_card/presentation/win98/win98_display.dart';
import 'package:darkroom/features/sd_card/presentation/win98/win98_widgets.dart';
import 'package:darkroom/features/camera/application/camera_ui_state.dart'
    show
        PrefKeys,
        UserNameNotifier,
        Win98MonitorNotifier,
        Win98ThemeNotifier,
        userNameProvider,
        win98MonitorProvider,
        win98ThemeProvider;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:darkroom/core/diagnostics/speed_test_run.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _Prefs extends ExplorerPrefsNotifier {
  @override
  ExplorerPrefs build() => const ExplorerPrefs();
}

/// Every explorer tab, menu and dialog at a Pixel 9 Pro's size, through the
/// 1.3x Win98 scale: any overflow fails. `SHOTS=dir` saves each frame.
void main() {
  final shots = Platform.environment['SHOTS'];
  final boundary = GlobalKey();

  MediaItem file(
    String id,
    String camera,
    String name, {
    MediaKind kind = MediaKind.photo,
    bool onC = false,
  }) => MediaItem(
    id: id,
    cameraId: camera,
    kind: kind,
    status: MediaStatus.ready,
    fileName: name,
    capturedAt: DateTime(2026, 10, 6, 9),
    readyAt: DateTime(2026, 10, 6, 9),
    bytes: kind == MediaKind.video ? 5400000 : 380000,
    durationMs: kind == MediaKind.video ? 42000 : null,
    width: 640,
    height: 480,
    location: onC ? MediaLocation.c : MediaLocation.sd,
    savedAt: onC ? DateTime(2026, 10, 7) : null,
  );

  final items = [
    file('1', 'ccd2003', 'DSC00001.JPG'),
    file('2', 'flipphone', 'IMG_0002.JPG'),
    file('3', 'floppy99', 'FLP00003.JPG'),
    file('4', 'camcorder90', 'CLIP0004.MP4', kind: MediaKind.video),
    file('5', 'ccd2003', 'DSC00005.JPG', onC: true),
  ];

  var shotTag = '';
  Future<void> shoot(WidgetTester tester, String name) async {
    if (shots == null) return;
    await tester.runAsync(() async {
      final ro = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await ro.toImage(pixelRatio: 1);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$shots/explorer_$name$shotTag.png').writeAsBytes(png!.buffer.asUint8List());
    });
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  // Portrait, and held sideways (the app turns Win98 to landscape) on a few
  // phones, with the insets they report (a punch hole / notch at a side);
  // then the chunkiest and the finest monitor settings.
  const big = Win98Display(crt: true, res: Win98Res.vga, largeFonts: true, tint: Win98Tint.green);
  const medium = Win98Display(crt: true, res: Win98Res.svga, tint: Win98Tint.cool);
  const fine = Win98Display(res: Win98Res.xga, tint: Win98Tint.amber, brightness: 0.7, contrast: 0.3);
  for (final (tag, size, dpr, pad, display) in [
    ('', const Size(1280, 2856), 3.1, const FakeViewPadding(top: 150, bottom: 75), const Win98Display()),
    ('_land', const Size(2856, 1280), 3.1, const FakeViewPadding(left: 150), const Win98Display()),
    ('_land_s10', const Size(2280, 1080), 2.625, const FakeViewPadding(left: 105), const Win98Display()),
    (
      '_land_iphone',
      const Size(2556, 1179),
      3.0,
      const FakeViewPadding(left: 177, right: 177, bottom: 63),
      const Win98Display(),
    ),
    ('_land_small', const Size(1480, 720), 2.0, const FakeViewPadding(left: 60), const Win98Display()),
    ('_640', const Size(1280, 2856), 3.1, const FakeViewPadding(top: 150, bottom: 75), big),
    ('_640_land', const Size(2856, 1280), 3.1, const FakeViewPadding(left: 150), big),
    ('_640_land_small', const Size(1480, 720), 2.0, const FakeViewPadding(left: 60), big),
    ('_800', const Size(1280, 2856), 3.1, const FakeViewPadding(top: 150, bottom: 75), medium),
    ('_800_land', const Size(2856, 1280), 3.1, const FakeViewPadding(left: 150), medium),
    ('_1024', const Size(1280, 2856), 3.1, const FakeViewPadding(top: 150, bottom: 75), fine),
    ('_1024_land', const Size(2856, 1280), 3.1, const FakeViewPadding(left: 150), fine),
  ]) {
    final land = tag.contains('land');
    testWidgets('explorer ${land ? 'landscape $tag' : 'portrait'}: tabs, menus and dialogs fit', (
      tester,
    ) async {
      shotTag = tag;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = dpr;
      tester.view.padding = pad;
      addTearDown(tester.view.reset);
      addTearDown(() => Win98Display.current.value = const Win98Display());
      SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
      final prefs = (await tester.runAsync(
        () => SharedPreferencesWithCache.create(
          cacheOptions: const SharedPreferencesWithCacheOptions(allowList: PrefKeys.all),
        ),
      ))!;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            sdCardItemsProvider.overrideWith((ref) => Stream.value(items)),
            explorerPrefsProvider.overrideWith(_Prefs.new),
            userNameProvider.overrideWith(_Name.new),
            win98ThemeProvider.overrideWith(_Theme.new),
            win98MonitorProvider.overrideWith(_Monitor.new),
            cSeenProvider.overrideWith(_Seen.new),
            win98DisplayProvider.overrideWith(() => _Display(display)),
            initialGlobalSettingsProvider.overrideWithValue(const GlobalSettings()),
            initialCameraSettingsProvider.overrideWithValue(const {}),
          ],
          child: RepaintBoundary(
            key: boundary,
            // On its monitor, as it appears in the app.
            child: const MaterialApp(
              debugShowCheckedModeBanner: false,
              home: ExplorerMonitor(child: ExplorerScreen()),
            ),
          ),
        ),
      );
      await settle(tester);

      if (tag == '_640') {
        // Run Speed Test: the explorer shows its biggest drive in the view
        // asked for, and says the one it was in (put back after).
        expect(SpeedTestRun.explorerShow, isNotNull);
        final was = SpeedTestRun.explorerShow!('details');
        await settle(tester);
        expect(was, isNotNull);
        expect(SpeedTestRun.explorerScroll?.call(), isNotNull);
        SpeedTestRun.explorerShow!(was);
        await settle(tester);
      }

      for (final tab in ['SD Card (E:)', 'A:', 'C:', 'My Computer']) {
        await tester.tap(find.text(tab).first);
        await settle(tester);
        await shoot(tester, 'tab_${tab.replaceAll(RegExp(r'[^A-Za-z]'), '')}');
      }
      for (final menu in ['File', 'Edit', 'View', 'Tools', 'Help']) {
        await tester.tap(find.text(menu).first);
        await settle(tester);
        await shoot(tester, 'menu_$menu');
        await tester.tapAt(Offset(land ? 5 : 405, land ? 380 : 900)); // dismiss (off the folder tree)
        await settle(tester);
      }
      // Edit > Multi-Select: a bar says so over the files; Done ends it.
      // (on the shortest screens the last menu is still open: shut it)
      await tester.tapAt(const Offset(2, 2));
      await settle(tester);
      await settle(tester);
      await tester.tap(find.text('C:').first);
      await settle(tester);
      await tester.tap(find.text('Edit').first);
      await settle(tester);
      await tester.tap(find.text('Multi-Select'));
      await settle(tester);
      expect(find.textContaining('Multi-Select is on'), findsOneWidget);
      await shoot(tester, 'multi');
      await tester.tap(find.text('Done'));
      await settle(tester);
      expect(find.textContaining('Multi-Select is on'), findsNothing);
      await tester.tap(find.text('My Computer').first);
      await settle(tester);
      await tester.tap(find.text('Start'));
      await settle(tester);
      await shoot(tester, 'start');
      await tester.tapAt(Offset(land ? 800 : 400, 100));
      await settle(tester);

      final ctx = tester.element(find.byType(ExplorerScreen));
      for (final (name, open) in <(String, Future<void> Function())>[
        (
          'properties',
          () => showDriveProperties(ctx, label: 'SD Card (E:)', used: 3000000, capacity: sdCardCapacityBytes),
        ),
        ('options', () => showExplorerOptions(ctx)),
        ('about', () => showAboutDarkroom(ctx)),
        ('tip', () => showTipOfTheDay(ctx)),
        ('run', () => showRunDialog(ctx)),
        ('rename', () => showRenameDialog(ctx, 'DSC00005.JPG')),
        (
          'box',
          () => win98Box(
            ctx,
            'Confirm File Delete',
            "Are you sure you want to delete 'DSC00001.JPG'?",
            buttons: const ['Yes', 'No'],
          ),
        ),
      ]) {
        final future = open();
        await settle(tester);
        await shoot(tester, 'dialog_$name');
        if (name == 'options') {
          for (final t in ['Monitor', 'Screen Saver']) {
            await tester.tap(find.text(t).last);
            await settle(tester);
            await shoot(tester, 'dialog_options_${t.replaceAll(' ', '')}');
          }
          await tester.tap(find.text('3D Text'));
          await settle(tester);
          await shoot(tester, 'dialog_options_text');
        }
        Navigator.of(tester.element(find.byType(ExplorerScreen)), rootNavigator: true).pop();
        await settle(tester);
        await future;
      }

      // The window's ×: it shuts, the desktop and taskbar stay (still in
      // Darkroom 98); Start > My Pictures opens it again.
      await tester.tap(find.byWidgetPredicate((w) => w is Win98CaptionButton && w.glyph == '×').first);
      await settle(tester);
      expect(find.byType(ExplorerScreen), findsOneWidget);
      expect(find.textContaining('Exploring'), findsNothing);
      expect(find.text('Start'), findsOneWidget);
      // The desktop: its icons; Games opens the folder, High Scores in it.
      for (final name in ['My Pictures', 'Camera', 'Games', 'Settings']) {
        expect(find.text(name), findsOneWidget);
      }
      await shoot(tester, 'closed');
      if (tag == '') {
        // A tap selects, another opens (the 9x way).
        await tester.tap(find.text('Games'));
        await settle(tester);
        expect(find.text('Pinball'), findsNothing);
        await tester.tap(find.text('Games'));
        await settle(tester);
        expect(find.text('Pinball'), findsOneWidget);
        await shoot(tester, 'games');
        await tester.tap(find.text('High Scores'));
        await settle(tester);
        await tester.tap(find.text('High Scores'));
        await settle(tester);
        expect(find.text('Fastest win'), findsOneWidget);
        await shoot(tester, 'high_scores');
        await tester.tap(find.text('OK'));
        await settle(tester);
        Navigator.of(tester.element(find.text('Pinball'))).pop();
        await settle(tester);
      }
      await tester.tap(find.text('Start'));
      await settle(tester);
      await tester.tap(find.text('My Pictures').last); // (the Start menu's, over the desktop's)
      await settle(tester);
      expect(find.textContaining('Exploring - Local Disk'), findsWidgets);
    });
  }
}

/// Nothing opened yet, all of it new: C: shows its blue dot.
class _Seen extends CSeenNotifier {
  @override
  ({Set<String> ids, DateTime since}) build() => (ids: const {}, since: DateTime(2026));

  @override
  void seeAll() {}
}

class _Display extends Win98DisplayNotifier {
  _Display(this.d);

  final Win98Display d;

  @override
  Win98Display build() => d;

  @override
  void set(Win98Display d, {bool save = true}) {
    state = d;
    Win98Display.current.value = d;
  }
}

class _Monitor extends Win98MonitorNotifier {
  @override
  String? build() => null;
}

class _Theme extends Win98ThemeNotifier {
  @override
  String? build() => null;
}

class _Name extends UserNameNotifier {
  @override
  String? build() => 'Sam';
}
