import 'dart:io';
import 'dart:ui' as ui;

import 'package:darkroom/core/providers.dart';
import 'package:darkroom/features/camera/application/camera_ui_state.dart';
import 'package:darkroom/features/party/application/http_party_api.dart';
import 'package:darkroom/features/party/application/party_api.dart';
import 'package:darkroom/features/party/application/party_vault.dart';
import 'package:darkroom/features/party/presentation/moderator_screen.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// The moderator screen against a running server with a report waiting
/// (darkroom-site's api/test.mjs leaves one): both tabs lay out.
///   PARTY_API=http://localhost:8788 ADMIN_KEY=... SHOTS=dir flutter test test/moderator_screen_test.dart
void main() {
  final base = Platform.environment['PARTY_API'];
  final key = Platform.environment['ADMIN_KEY'];
  final shots = Platform.environment['SHOTS'];

  testWidgets('moderation: reports and parties', (tester) async {
    HttpOverrides.global = null;
    tester.view.physicalSize = const Size(1280, 2856);
    tester.view.devicePixelRatio = 3.1;
    addTearDown(tester.view.reset);
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    final prefs = (await tester.runAsync(
      () => SharedPreferencesWithCache.create(
        cacheOptions: const SharedPreferencesWithCacheOptions(allowList: PrefKeys.all),
      ),
    ))!;
    final api = HttpPartyApi(PartyVault(null), base: base!, fallbacks: const []);
    await tester.runAsync(() async {
      await api.modEnroll(key!, 'Test phone');
      await prefs.setBool(PrefKeys.moderator, true);
    });
    final c = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs), partyApiProvider.overrideWithValue(api)],
    );
    addTearDown(c.dispose);
    final boundary = GlobalKey();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: RepaintBoundary(
          key: boundary,
          child: const MaterialApp(debugShowCheckedModeBanner: false, home: ModeratorScreen()),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
    }
    Future<void> save(String name) async {
      if (shots == null) return;
      await tester.runAsync(() async {
        final ro = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await ro.toImage(pixelRatio: 1);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/moderation_$name.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }

    expect(find.text('Reported photos'), findsOneWidget);
    await save('reports');
    await tester.tap(find.text('Parties'));
    // (the numbers are fetched the first time the tab opens)
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
    }
    expect(find.text('The server'), findsOneWidget);
    await save('parties');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  }, skip: base == null || key == null);
}
