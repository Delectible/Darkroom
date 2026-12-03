import 'dart:async';
import 'dart:convert';

import 'package:darkroom/features/party/application/http_party_api.dart';
import 'package:darkroom/features/party/application/party_api.dart';
import 'package:darkroom/features/party/application/party_http.dart';
import 'package:darkroom/features/party/application/party_vault.dart';
import 'package:darkroom/features/party/domain/party_event.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// With two addresses, a request with no body was raced (sent as a GET):
/// "End the party", remove and report (POSTs with no body) went out as GETs
/// signed as POSTs and the server refused them (401, owner's Network Report).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final seen = <String>[];
  late http.Client before;

  setUp(() {
    seen.clear();
    before = PartyHttp.client;
  });
  tearDown(() => PartyHttp.client = before);

  final now = DateTime.now().millisecondsSinceEpoch;
  final event = PartyEvent.fromJson({
    'id': 'ev-12345678',
    'code': 'ABCDEFGH',
    'name': 'Test',
    'rolls': ['classic'],
    'starts': now - 3600000,
    'ends': now + 3600000,
    'reveal_at': now + 7200000,
    'kept': now + 86400000 * 30,
    'role': 'host',
  });

  HttpPartyApi api(http.Response Function(http.Request r) answer) {
    PartyHttp.client = MockClient((r) async {
      seen.add('${r.method} ${r.url.path}');
      return answer(r);
    });
    return HttpPartyApi(PartyVault(null), base: 'https://a.test', fallbacks: const ['https://b.test']);
  }

  test('End the party goes as a POST, with two addresses', () async {
    final a = api((r) {
      if (r.url.path == '/api/health') return http.Response('ok', 200);
      if (r.method != 'POST') return http.Response('{"error":"Bad signature."}', 401);
      return http.Response(jsonEncode({...event.toJson(), 'ends': now}), 200);
    });
    await a.end(event);
    expect(seen.where((s) => s.endsWith('/end')), everyElement(startsWith('POST ')));
  });

  test('a party the server says is gone is announced', () async {
    final a = api((r) => http.Response(jsonEncode({'error': HttpPartyApi.goneMessage}), 404));
    final heard = PartyGone.stream.first.timeout(const Duration(seconds: 5));
    await expectLater(a.refresh(event), throwsA(isA<PartyApiException>()));
    expect(await heard, event.id);
  });
}
