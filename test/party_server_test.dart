import 'dart:io';

import 'package:crypto/crypto.dart' as c;
import 'package:darkroom/features/party/application/http_party_api.dart';
import 'package:darkroom/features/party/application/party_api.dart';
import 'package:darkroom/features/party/application/party_vault.dart';
import 'package:darkroom/features/party/domain/party_event.dart';
import 'package:flutter_test/flutter_test.dart';

/// The app's client against a running Party Roll server (darkroom-site,
/// `npx wrangler dev -c api/wrangler.local.jsonc --port 8788`):
///   PARTY_API=http://localhost:8788 flutter test test/party_server_test.dart
/// Skipped without PARTY_API.
void main() {
  final base = Platform.environment['PARTY_API'];
  TestWidgetsFlutterBinding.ensureInitialized();

  test('host, join, upload, reveal rules, roles', () async {
    // (the test setup fakes all networking: a real connection here)
    HttpOverrides.global = null;
    final host = HttpPartyApi(PartyVault(null), base: base!, fallbacks: const []);
    final guest = HttpPartyApi(PartyVault(null), base: base, fallbacks: const []);
    final now = DateTime.now();
    final e = await host.create(
      name: 'Dart test',
      hostName: 'Maya',
      rolls: const ['ccd2003'],
      startsAt: now,
      endsAt: now.add(const Duration(hours: 2)),
      reveal: PartyReveal.instant,
    );
    expect(e.role, PartyRole.host);
    expect((await guest.lookup(e.code)).hostName, 'Maya');
    final joined = await guest.join(e.code, name: 'Sam');
    expect(joined.guests, 2);

    final dir = await Directory.systemTemp.createTemp('party');
    final f = File('${dir.path}/shot.jpg')..writeAsBytesSync([0xff, 0xd8, 1, 2, 3, 0xff, 0xd9]);
    final v = File('${dir.path}/shot.view.jpg')..writeAsBytesSync([0xff, 0xd8, 9, 9, 0xff, 0xd9]);
    await guest.upload(
      PartyUploadRequest(
        eventId: e.id,
        shotId: 'dartshot01',
        path: f.path,
        sha256: c.sha256.convert(f.readAsBytesSync()).toString(),
        cameraId: 'ccd2003',
        capturedAt: now,
        video: false,
        viewPath: v.path,
      ),
    );
    final photos = await host.photos(e);
    expect(photos.single.guestName, 'Sam');
    // (by ticket: no signature, the screen-sized copy for the viewer)
    expect(photos.single.sign, isNull);
    expect(photos.single.url, contains('/api/f/'));
    expect(photos.single.viewUrl, contains('v&t='));
    final got = await HttpClient().getUrl(Uri.parse(photos.single.url!)).then((r) => r.close());
    expect(got.statusCode, 200);
    await got.drain<void>();
    // (the view copy rode along with the photo)
    final view = await HttpClient().getUrl(Uri.parse(photos.single.viewUrl!)).then((r) => r.close());
    expect(await view.fold<List<int>>([], (a, b) => a..addAll(b)), v.readAsBytesSync());
    // asked again with nothing new: the same list, from a "not modified"
    expect((await host.photos(e)).single.id, photos.single.id);
    // a second photo and the first deleted: the next list is just the
    // changes, merged in
    await guest.upload(
      PartyUploadRequest(
        eventId: e.id,
        shotId: 'dartshot02',
        path: f.path,
        sha256: c.sha256.convert(f.readAsBytesSync()).toString(),
        cameraId: 'ccd2003',
        capturedAt: now.subtract(const Duration(seconds: 1)),
        video: false,
      ),
    );
    await host.removePhoto(e, photos.single);
    expect((await host.photos(e)).map((p) => p.id), ['dartshot02']);
    // and the event with its guests in one request
    final (fresh, people) = await host.refreshWithGuests(e);
    expect(fresh.guests, 2);
    expect(people.length, 2);

    final g = (await host.guests(e)).firstWhere((x) => x.name == 'Sam');
    await host.setCohost(e, g, on: true);
    expect((await guest.refresh(e)).role, PartyRole.cohost);
    await expectLater(
      guest.join('AAAAAAAAAA', name: 'x'),
      throwsA(isA<PartyApiException>().having((x) => x.notFound, 'notFound', true)),
    );
  }, skip: base == null ? 'set PARTY_API to run against a server' : false);
}
