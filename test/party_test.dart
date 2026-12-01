import 'dart:convert';

import 'package:darkroom/core/monetization/allowance.dart';
import 'package:darkroom/core/providers.dart';
import 'package:darkroom/features/camera/application/camera_ui_state.dart';
import 'package:darkroom/features/cameras/domain/camera_catalog.dart';
import 'package:darkroom/features/cameras/domain/camera_spec.dart';

import 'support/fake_party_server.dart';

import 'package:darkroom/features/party/application/party_api.dart';
import 'package:darkroom/features/party/application/party_identity.dart';
import 'package:darkroom/features/party/application/party_reminders.dart';
import 'package:darkroom/features/party/application/party_state.dart';
import 'package:darkroom/features/party/application/party_uploader.dart';
import 'package:darkroom/features/party/application/party_vault.dart';
import 'package:darkroom/features/party/domain/party_event.dart';
import 'package:darkroom/features/party/domain/party_invite.dart';
import 'package:darkroom/core/device/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Darkroom Party Roll on the phone: invites, the identity, joining,
/// stepping out and back in, free shots inside the event.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('invites', () {
    const code = '7KQMXTW2PA';

    test('the QR link, the app link and a typed code all give the code', () {
      expect(PartyInvite.codeOf(Uri.parse('https://darkroomcamera.app/p/$code')), code);
      expect(PartyInvite.codeOf(Uri.parse('https://www.darkroomcamera.app/p/${code.toLowerCase()}')), code);
      expect(PartyInvite.codeOf(Uri.parse('darkroom://party/$code')), code);
      expect(PartyInvite.codeOf(Uri.parse('darkroom://open/party/$code')), code);
      expect(PartyInvite.codeOf(Uri.parse('https://example.com/p/$code')), isNull);
      expect(PartyInvite.codeOf(Uri.parse('darkroom://party/SHORT')), isNull);
      expect(PartyInvite.normalize('7kqmx-tw2pa'), code);
      expect(PartyInvite.normalize(' 7KQMX TW2PA '), code);
      expect(PartyInvite.normalize('7KQMXTW2PO'), '7KQMXTW2P0', reason: 'O reads as zero');
      expect(PartyInvite.normalize('https://darkroomcamera.app/p/$code'), code);
      expect(PartyInvite.normalize('hello'), isNull);
      expect(PartyInvite.display(code), '7KQMX TW2PA');
    });

    test('new codes are 10 unambiguous characters, and links route to the join screen', () {
      final c = PartyInvite.newCode();
      expect(c.length, 10);
      expect(PartyInvite.normalize(c), c);
      expect(WidgetBridge.routeOf(Uri.parse(PartyInvite.linkFor(c))), 'party:$c');
      expect(WidgetBridge.routeOf(Uri.parse('darkroom://party/$c')), 'party:$c');
    });
  });

  test('morning after: 9am the next day, or the same morning after midnight', () {
    expect(PartyEvent.morningAfter(DateTime(2026, 12, 4, 23)), DateTime(2026, 12, 5, 9));
    expect(PartyEvent.morningAfter(DateTime(2026, 12, 5, 2)), DateTime(2026, 12, 5, 9));
    expect(PartyEvent.morningAfter(DateTime(2026, 12, 5, 9)), DateTime(2026, 12, 6, 9));
  });

  test('the identity is kept, and its signatures check out with its id alone', () async {
    final vault = PartyVault(null);
    final a = await PartyIdentity.load(vault);
    final msg = utf8.encode('POST /events/x/shots 1764500000 abc');
    final sig = await a.sign(msg);
    expect(await PartyIdentity.verify(msg, sig, a.id), isTrue);
    expect(await PartyIdentity.verify(utf8.encode('tampered'), sig, a.id), isFalse);
  });

  test('upload retries wait longer each time, up to 15 minutes', () {
    expect(PartyUploader.backoff(0), const Duration(seconds: 5));
    expect(PartyUploader.backoff(3), const Duration(minutes: 5));
    expect(PartyUploader.backoff(40), const Duration(minutes: 15));
  });

  test('reminders: the opening, the end and the photos; none for a removed event', () {
    final now = DateTime.now();
    PartyEvent ev({bool removed = false, PartyReveal reveal = PartyReveal.morningAfter}) => PartyEvent(
      id: 'e',
      code: 'C',
      name: 'Bash',
      hostName: 'H',
      rolls: const ['portra400'],
      startsAt: now.add(const Duration(hours: 1)),
      endsAt: now.add(const Duration(hours: 5)),
      revealAt: now.add(const Duration(hours: 15)),
      keptUntil: now.add(const Duration(days: 30)),
      reveal: reveal,
      removed: removed,
    );
    final r = PartyReminders.forEvents([ev()]);
    expect(r.map((x) => x.title), ['Bash is open', 'Bash is over', 'The photos are ready']);
    expect(PartyReminders.forEvents([ev(reveal: PartyReveal.instant)]).length, 2);
    expect(PartyReminders.forEvents([ev(removed: true)]), isEmpty);
  });

  test('before the start: joined, the camera waits for the opening', () async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    final prefs = await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(allowList: PrefKeys.all),
    );
    final c = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        partyApiProvider.overrideWithValue(FakePartyServer(prefs)),
      ],
    );
    addTearDown(c.dispose);
    final server = c.read(partyApiProvider) as FakePartyServer;
    final code = await server.inviteFromSomeoneElse(startsIn: const Duration(hours: 1));
    final e = await server.join(code, name: 'Sam');
    await c.read(partyProvider.notifier).joined(e);
    expect(c.read(partyShootingProvider), isNull, reason: 'not open yet');
    expect(c.read(partyUpcomingProvider)?.id, e.id);
  });

  group('joining and stepping out', () {
    late ProviderContainer c;

    setUp(() async {
      SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
      final prefs = await SharedPreferencesWithCache.create(
        cacheOptions: const SharedPreferencesWithCacheOptions(allowList: PrefKeys.all),
      );
      c = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          partyApiProvider.overrideWithValue(FakePartyServer(prefs)),
        ],
      );
    });
    tearDown(() => c.dispose());

    Future<PartyEvent> host({List<String> rolls = const ['portra400', 'hp5plus400']}) => c
        .read(partyApiProvider)
        .create(
          name: "Maya & Theo's wedding",
          hostName: 'Maya',
          rolls: rolls,
          startsAt: DateTime.now().subtract(const Duration(minutes: 1)),
          endsAt: DateTime.now().add(const Duration(hours: 6)),
          reveal: PartyReveal.morningAfter,
        );

    test('joining loads the first roll; stepping out puts their own film back', () async {
      final own = c.read(selectedCameraProvider)[AppMode.film]!;
      final e = await host(rolls: ['hp5plus400']);
      await c.read(partyProvider.notifier).joined(e);
      expect(c.read(partyShootingProvider)?.id, e.id);
      expect(c.read(activeSpecProvider).id, 'hp5plus400');

      await c.read(partyProvider.notifier).stepOut();
      expect(c.read(partyShootingProvider), isNull);
      expect(c.read(partyRejoinProvider)?.id, e.id, reason: 'Rejoin stays for the rest of the event');
      expect(c.read(selectedCameraProvider)[AppMode.film], own);

      await c.read(partyProvider.notifier).shootIn();
      expect(c.read(partyShootingProvider)?.id, e.id);
    });

    test('choosing another stock or the digital cameras steps out by itself', () async {
      final e = await host();
      await c.read(partyProvider.notifier).joined(e);
      await c.read(selectedCameraProvider.notifier).select(AppMode.film, 'hp5plus400');
      expect(c.read(partyShootingProvider), isNotNull, reason: "another of the event's rolls");
      final other = CameraCatalog.film.firstWhere((s) => !e.rolls.contains(s.id) && !s.pro);
      await c.read(selectedCameraProvider.notifier).select(AppMode.film, other.id);
      expect(c.read(partyShootingProvider), isNull);

      await c.read(partyProvider.notifier).shootIn();
      await c.read(appModeProvider.notifier).set(AppMode.digital);
      expect(c.read(partyShootingProvider), isNull);
    });

    test('with a digital camera too, the toss to digital keeps you in on it', () async {
      final e = await host(rolls: ['portra400', 'ccd2003']);
      await c.read(partyProvider.notifier).joined(e);
      expect(c.read(activeSpecProvider).id, 'portra400');
      await c.read(appModeProvider.notifier).set(AppMode.digital);
      c.read(activeSpecProvider);
      expect(c.read(partyShootingProvider), isNotNull);
      expect(c.read(activeSpecProvider).id, 'ccd2003');
    });

    test("the event's rolls shoot free and unlimited, Pro stocks too", () async {
      final pro = CameraCatalog.film.firstWhere((s) => s.pro && !s.recordsVideo);
      final e = await host(rolls: [pro.id]);
      expect(c.read(allowanceProvider.notifier).check(pro), Blocked.proOnly);
      await c.read(partyProvider.notifier).joined(e);
      for (var i = 0; i < 40; i++) {
        expect(c.read(allowanceProvider.notifier).check(pro), isNull);
        c.read(allowanceProvider.notifier).usePhoto(pro);
      }
      final free = CameraCatalog.film.firstWhere((s) => !s.pro && !s.recordsVideo);
      expect(
        c.read(allowanceProvider).left(free),
        Allowance.sizeOf(free),
        reason: 'their own roll untouched',
      );
    });

    test('an invite waits until it is joined, and a joined event survives a restart', () async {
      final e = await host();
      await c.read(partyProvider.notifier).remember(e.code);
      expect(c.read(partyProvider).pendingCode, e.code);
      await c.read(partyProvider.notifier).joined(e);
      expect(c.read(partyProvider).pendingCode, isNull);

      final prefs = c.read(sharedPrefsProvider);
      final again = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          partyApiProvider.overrideWithValue(FakePartyServer(prefs)),
        ],
      );
      addTearDown(again.dispose);
      expect(again.read(partyShootingProvider)?.id, e.id);
    });

    test('once the event ends, shots are their own again and Rejoin goes', () async {
      final e = await host();
      await c.read(partyProvider.notifier).joined(e);
      c
          .read(partyProvider.notifier)
          .update(e.copyWith(endsAt: DateTime.now().subtract(const Duration(minutes: 1))));
      expect(c.read(partyShootingProvider), isNull);
      expect(c.read(partyRejoinProvider), isNull);
    });

    test('the test server: an invite from someone else, the reveal, removal, deletion', () async {
      final server = c.read(partyApiProvider) as FakePartyServer;
      final code = await server.inviteFromSomeoneElse();
      final seen = await server.lookup(code);
      expect(seen.hostName, 'Maya');
      expect(seen.guests, 7);
      final e = await server.join(code, name: 'Sam');
      await c.read(partyProvider.notifier).joined(e);
      expect(c.read(partyShootingProvider)?.id, e.id);

      await server.upload(
        PartyUploadRequest(
          eventId: e.id,
          shotId: 'shot1',
          path: '/nowhere.jpg',
          sha256: 'x',
          cameraId: 'gold200',
          capturedAt: DateTime.now(),
          video: false,
        ),
      );
      // (a retry of the same shot makes no copy)
      await server.upload(
        PartyUploadRequest(
          eventId: e.id,
          shotId: 'shot1',
          path: '/nowhere.jpg',
          sha256: 'x',
          cameraId: 'gold200',
          capturedAt: DateTime.now(),
          video: false,
        ),
      );
      expect(await server.photos(e), isEmpty, reason: 'face down until the morning after');
      await server.revealNow(code);
      final photos = await server.photos(e);
      expect(photos.length, 19);
      expect(photos.where((p) => p.mine).length, 1);

      await server.removeMe(code);
      c.read(partyProvider.notifier).update(await server.refresh(e));
      expect(c.read(partyProvider).active?.removed, isTrue);
      expect(c.read(partyRejoinProvider), isNull);
      expect(() => server.join(code, name: 'Sam'), throwsA(isA<PartyApiException>()));

      await server.expire(code);
      c.read(partyProvider.notifier).update(await server.refresh(e));
      await Future<void>.delayed(Duration.zero);
      expect(c.read(partyProvider).events, isEmpty, reason: 'gone from the phone once its photos are');
    });

    test('the test server: offline and dropped uploads fail, then go through', () async {
      final server = c.read(partyApiProvider) as FakePartyServer;
      final e = await host();
      await server.setNetwork(FakeNetwork.offline);
      expect(() => server.refresh(e), throwsA(isA<PartyApiException>()));
      await server.setNetwork(FakeNetwork.normal);
      await server.failNextUploads(1);
      final shot = PartyUploadRequest(
        eventId: e.id,
        shotId: 's',
        path: '/x.jpg',
        sha256: 'x',
        cameraId: 'portra400',
        capturedAt: DateTime.now(),
        video: false,
      );
      await expectLater(server.upload(shot), throwsA(isA<PartyApiException>()));
      await server.upload(shot);
      await server.revealNow(e.code);
      expect((await server.photos(e)).length, 1);
    });
  });
}
