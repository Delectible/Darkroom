import 'dart:io';
import 'dart:ui' as ui;

import 'package:darkroom/core/device/physical_orientation.dart';
import 'package:darkroom/core/providers.dart';
import 'package:darkroom/core/settings/settings_repository.dart';
import 'package:darkroom/core/theme/retro_theme.dart';
import 'package:darkroom/features/camera/application/camera_ui_state.dart';

import 'support/fake_party_server.dart';

import 'package:darkroom/features/party/application/party_api.dart';
import 'package:darkroom/features/party/application/party_state.dart';
import 'package:darkroom/features/party/domain/party_event.dart';
import 'package:darkroom/features/party/presentation/party_board_screen.dart';
import 'package:darkroom/features/party/presentation/party_cork_panel.dart';
import 'package:darkroom/features/party/presentation/party_event_screen.dart';
import 'package:darkroom/features/party/presentation/party_rules_screen.dart';
import 'package:darkroom/features/party/presentation/party_about_screen.dart';
import 'package:darkroom/features/party/presentation/party_home_screen.dart';
import 'package:darkroom/features/party/presentation/party_join_screen.dart';
import 'package:darkroom/features/party/presentation/party_viewfinder.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:darkroom/features/sd_card/presentation/win98/party_window.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Darkroom Party Roll's screens at Pixel 9 Pro size: they lay out without
/// overflow. `SHOTS=dir` saves a PNG of each.
void main() {
  // Upright, then held sideways on a big phone (Pixel 9 Pro) and a small one.
  // (with the status bar, or the camera cutout at the side, in physical px)
  for (final (tag, size, ratio, pad) in const [
    ('', Size(1280, 2856), 3.1, FakeViewPadding(top: 150, bottom: 75)),
    ('_land', Size(2856, 1280), 3.0, FakeViewPadding(left: 150)),
    ('_land_small', Size(1480, 720), 2.0, FakeViewPadding(left: 60)),
  ]) {
    group('${tag.isEmpty ? 'portrait' : tag.substring(1)}:', () => _screens(tag, size, ratio, pad));
  }
}

void _screens(String tag, Size size, double ratio, FakeViewPadding pad) {
  final shots = Platform.environment['SHOTS'];
  final boundary = GlobalKey();
  final sideways = size.width > size.height;

  Future<void> save(WidgetTester tester, String name) async {
    if (shots == null) return;
    await tester.runAsync(() async {
      final ro = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await ro.toImage(pixelRatio: double.parse(Platform.environment['SHOTS_RATIO'] ?? '1'));
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$shots/party_$name$tag.png').writeAsBytes(png!.buffer.asUint8List());
    });
  }

  Future<(ProviderContainer, PartyEvent)> setUpEvent(
    WidgetTester tester, {
    bool host = true,
    FakePartyServer Function(SharedPreferencesWithCache)? server,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = ratio;
    tester.view.padding = pad;
    tester.view.viewPadding = pad;
    addTearDown(tester.view.reset);
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    final prefs = (await tester.runAsync(
      () => SharedPreferencesWithCache.create(
        cacheOptions: const SharedPreferencesWithCacheOptions(allowList: PrefKeys.all),
      ),
    ))!;
    final c = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        initialGlobalSettingsProvider.overrideWithValue(const GlobalSettings()),
        physicalOrientationProvider.overrideWith(() => _Held(sideways)),
        partyApiProvider.overrideWithValue((server ?? FakePartyServer.new)(prefs)),
      ],
    );
    addTearDown(c.dispose);
    await tester.runAsync(() async {
      await c.read(userNameProvider.notifier).set('Maya');
    });
    final e = (await tester.runAsync(
      () => c
          .read(partyApiProvider)
          .create(
            name: "Maya & Theo's wedding",
            hostName: 'Maya',
            rolls: const ['gold200', 'cinestill800t', 'hp5plus400'],
            startsAt: DateTime.now().subtract(const Duration(minutes: 1)),
            endsAt: DateTime.now().add(const Duration(hours: 6)),
            reveal: PartyReveal.morningAfter,
          ),
    ))!;
    return (c, host ? e : e.copyWith(role: PartyRole.guest));
  }

  Future<void> show(WidgetTester tester, ProviderContainer c, Widget home) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: RetroPalette.film.toTheme(),
            home: home,
          ),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('join screen: the event, three lines, the name, Join', (tester) async {
    final (c, e) = await setUpEvent(tester);
    await show(tester, c, PartyJoinScreen(code: e.code));
    expect(find.text("Maya & Theo's wedding"), findsOneWidget);
    expect(find.text('Join and start shooting'), findsOneWidget);
    await save(tester, 'join');
  });

  testWidgets('event screen (host): in, rolls, invite, guests, controls', (tester) async {
    final (c, e) = await setUpEvent(tester);
    await tester.runAsync(() => c.read(partyProvider.notifier).joined(e));
    await show(tester, c, const PartyEventScreen());
    expect(find.text('Invite people'), findsOneWidget);
    await save(tester, 'event_top');
    // (held sideways: the right-hand pane)
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await show(tester, c, const PartyEventScreen());
    await tester.drag(find.byType(ListView).last, const Offset(0, -1100));
    await tester.pump();
    await save(tester, 'event_guests');
  });

  testWidgets("a guest's menu near the bottom opens in place, no sliding", (tester) async {
    final (c, e) = await setUpEvent(tester, server: _Crowd.new);
    await tester.runAsync(() => c.read(partyProvider.notifier).joined(e));
    await show(tester, c, const PartyEventScreen());
    final more = find.byIcon(Icons.more_horiz);
    final bottom = tester.view.physicalSize.height / tester.view.devicePixelRatio;
    // (scroll until one sits just above the bottom edge)
    bool low(int n) {
      final y = tester.getCenter(more.at(n)).dy;
      return y > bottom - 90 && y < bottom - 24;
    }

    int? at() => [for (var n = 0; n < more.evaluate().length; n++) n].where(low).firstOrNull;
    for (var i = 0; i < 40 && at() == null; i++) {
      await tester.drag(find.byType(ListView).last, const Offset(0, -60));
      await tester.pump(const Duration(milliseconds: 400));
    }
    await tester.tap(more.at(at()!));
    await tester.pump();
    final tops = <double>{};
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final item = find.text('Remove from party');
      if (item.evaluate().isNotEmpty) tops.add(tester.getTopLeft(item).dy.roundToDouble());
    }
    // (a PopupMenuButton's: down to 48 pixels up as it grew)
    expect(tops, hasLength(1));
    await tester.tap(find.text('Remove from party'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Make co-host'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home: Happening now, then Coming up', (tester) async {
    final (c, e) = await setUpEvent(tester);
    final later = (await tester.runAsync(
      () => c
          .read(partyApiProvider)
          .create(
            name: "Sam's 30th",
            hostName: 'Maya',
            rolls: const ['portra400'],
            startsAt: DateTime.now().add(const Duration(days: 9)),
            endsAt: DateTime.now().add(const Duration(days: 9, hours: 5)),
            reveal: PartyReveal.morningAfter,
          ),
    ))!;
    await tester.runAsync(() => c.read(partyProvider.notifier).joined(later));
    await tester.runAsync(() => c.read(partyProvider.notifier).joined(e));
    await show(tester, c, const PartyHomeScreen());
    expect(find.text('Happening now'), findsOneWidget);
    expect(find.text('Coming up'), findsOneWidget);
    await save(tester, 'home_sections');
  });

  testWidgets('What are Party Rolls?', (tester) async {
    final (c, _) = await setUpEvent(tester);
    await show(tester, c, const PartyAboutScreen());
    expect(find.text('How it works'), findsOneWidget);
    await save(tester, 'about');
  });

  testWidgets('home and new event', (tester) async {
    final (c, e) = await setUpEvent(tester);
    await tester.runAsync(() => c.read(partyProvider.notifier).joined(e));
    await show(tester, c, const PartyHomeScreen());
    await save(tester, 'home');
    await show(tester, c, const PartyCreateScreen());
    await save(tester, 'create');
  });

  // (the camera stays upright, so its viewfinder is only checked upright)
  if (!sideways) {
    testWidgets('viewfinder: the yellow edge and chip; stepped out, Rejoin', (tester) async {
      final (c, e) = await setUpEvent(tester);
      await tester.runAsync(() => c.read(partyProvider.notifier).joined(e));
      Widget frame() => Scaffold(
        backgroundColor: const Color(0xFF1B1B1B),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 340,
                height: 450,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFF2A2238), Color(0xFF4A3346), Color(0xFF1D1720)],
                  ),
                ),
                child: const PartyViewfinderMark(),
              ),
              const SizedBox(height: 24),
              SizedBox(width: 340, child: PartyCorkPanel(tray: (m, now) => const SizedBox())),
            ],
          ),
        ),
      );
      await show(tester, c, frame());
      expect(find.text("Maya & Theo's wedding"), findsNWidgets(2));
      await save(tester, 'viewfinder_in');
      await tester.runAsync(() => c.read(partyProvider.notifier).stepOut());
      await show(tester, c, frame());
      expect(find.text('Step back in'), findsOneWidget);
      await save(tester, 'viewfinder_out');
    });
  }

  testWidgets('the shared board after the reveal, and the test lab', (tester) async {
    final (c, _) = await setUpEvent(tester);
    final server = c.read(partyApiProvider) as FakePartyServer;
    await tester.runAsync(() async {
      final code = await server.inviteFromSomeoneElse();
      final e = await server.join(code, name: 'Sam');
      await c.read(partyProvider.notifier).joined(e);
      await server.revealNow(code);
      c.read(partyProvider.notifier).update(await server.refresh(e));
    });
    await show(tester, c, const PartyBoardScreen());
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('18 photos'), findsOneWidget);
    await save(tester, 'board');
    // a print held up from the board, with the roll under it
    await tester.tap(find.byType(PartyPicture).hitTestable().at(sideways ? 1 : 4));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Info'), findsOneWidget);
    expect(find.textContaining(' of 18'), findsOneWidget);
    await save(tester, 'viewer');
  });

  testWidgets('the rules, before the first party', (tester) async {
    final (c, _) = await setUpEvent(tester);
    await show(tester, c, const PartyRulesScreen());
    expect(find.text('Before you join'), findsOneWidget);
    // (the button waits for the box)
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await tester.tap(find.text('I agree to these rules'));
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNotNull);
    await save(tester, 'rules');
  });

  testWidgets('Darkroom 98: the Party Roll window', (tester) async {
    final (c, own) = await setUpEvent(tester);
    final server = c.read(partyApiProvider) as FakePartyServer;
    Future<void> window(String name) async {
      await show(
        tester,
        c,
        Builder(
          builder: (context) => ColoredBox(
            color: const Color(0xFF008080),
            child: Center(
              child: TextButton(onPressed: () => showPartyWindow(context), child: const Text('open')),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await save(tester, name);
    }

    // your own party, open, shooting for it
    await tester.runAsync(() async {
      await c.read(partyProvider.notifier).joined(own);
      await c.read(partyProvider.notifier).shootIn();
    });
    await window('win98_live');
    expect(find.text('Step out'), findsOneWidget);
    await tester.runAsync(() async {
      final code = await server.inviteFromSomeoneElse();
      final e = await server.join(code, name: 'Sam');
      await c.read(partyProvider.notifier).joined(e);
      await server.revealNow(code);
      c.read(partyProvider.notifier).update(await server.refresh(e));
    });
    await window('win98');
    expect(find.text('See all...'), findsOneWidget);
    await save(tester, 'win98');
  });

  testWidgets('Corkboard panel across the board, and the invite sheet', (tester) async {
    final (c, own) = await setUpEvent(tester);
    final server = c.read(partyApiProvider) as FakePartyServer;
    await tester.runAsync(() async {
      final code = await server.inviteFromSomeoneElse();
      final e = await server.join(code, name: 'Sam');
      await c.read(partyProvider.notifier).joined(e);
      await server.revealNow(code);
      c.read(partyProvider.notifier).update(await server.refresh(e));
    });
    await show(
      tester,
      c,
      Scaffold(
        backgroundColor: const Color(0xFF8A6A4A),
        body: SafeArea(
          child: ListView(children: [PartyCorkPanel(tray: (m, now) => const SizedBox())]),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('+'), findsOneWidget);
    await save(tester, 'cork_panel');
    // your own party: Party Info, then its invite sheet
    await tester.runAsync(() => c.read(partyProvider.notifier).joined(own));
    await show(tester, c, const PartyEventScreen());
    await tester.tap(find.text('Invite people'));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 200));
    }
    await save(tester, 'invite');
  });

  testWidgets('event info: ended (countdown) and developed', (tester) async {
    final (c, _) = await setUpEvent(tester);
    final server = c.read(partyApiProvider) as FakePartyServer;
    late PartyEvent e;
    await tester.runAsync(() async {
      final code = await server.inviteFromSomeoneElse();
      e = await server.join(code, name: 'Sam');
      await c.read(partyProvider.notifier).joined(e);
      await server.endNow(code);
      c.read(partyProvider.notifier).update(await server.refresh(e));
    });
    await show(tester, c, const PartyEventScreen());
    expect(find.textContaining('photos ready in'), findsOneWidget);
    await save(tester, 'event_ended');
    await tester.runAsync(() async {
      await server.revealNow(e.code);
      c.read(partyProvider.notifier).update(await server.refresh(e));
    });
    await show(tester, c, const PartyEventScreen());
    expect(find.text('Developed · the photos are ready'), findsOneWidget);
    await save(tester, 'event_developed');
    await show(tester, c, const PartyCreateScreen());
    await save(tester, 'create2');
  });
}

class _Held extends PhysicalOrientationNotifier {
  _Held(this.sideways);

  final bool sideways;

  @override
  DeviceOrientation build() => sideways ? DeviceOrientation.landscapeLeft : DeviceOrientation.portraitUp;
}

/// A party with enough guests that the last one's menu opens near the bottom.
class _Crowd extends FakePartyServer {
  _Crowd(super.prefs);

  @override
  Future<List<PartyGuest>> guests(PartyEvent event) async => [
    for (var i = 0; i < 12; i++) PartyGuest(id: 'g$i', name: 'Guest $i', role: PartyRole.guest, shots: i),
  ];
}
