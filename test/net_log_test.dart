import 'dart:async';
import 'dart:io';

import 'package:darkroom/core/diagnostics/net_log.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

const _main = 'https://darkroomcamera.app';
const _backup = 'https://darkroom-site.darkroomphotoapp.workers.dev';

http.StreamedResponse _answer(int status, Map<String, String> headers, List<int> body) =>
    http.StreamedResponse(Stream.value(body), status, headers: headers);

void main() {
  test('requests are named in a few words', () {
    expect(NetLog.kindOf('GET', '/api/events/abc/photos'), 'photo list');
    expect(NetLog.kindOf('GET', '/api/events/abc/photos?since=5'), 'photo list (changes)');
    expect(NetLog.kindOf('GET', '/api/events/abc?guests'), 'party info');
    expect(NetLog.kindOf('GET', '/api/events/abc'), 'party refresh');
    expect(NetLog.kindOf('PUT', '/api/events/abc/photos/x1'), 'upload');
    expect(NetLog.kindOf('GET', '/api/f/abc/x1?thumb&t=1.x'), 'picture small');
    expect(NetLog.kindOf('GET', '/api/f/abc/x1?v&t=1.x'), 'picture screen');
    expect(NetLog.kindOf('GET', '/api/f/abc/x1?t=1.x'), 'picture full');
    expect(NetLog.kindOf('GET', '/api/codes/ABCDEFGHJK'), 'invite lookup');
    expect(NetLog.kindOf('POST', '/api/codes/ABCDEFGHJK/join'), 'join');
    expect(NetLog.kindOf('POST', '/api/events'), 'create party');
    expect(NetLog.kindOf('GET', '/api/mod/reports'), 'moderation reports');
  });

  test('errors in plain words first', () {
    expect(
      NetTry.reason(const SocketException('Failed host lookup: darkroomcamera.app')),
      startsWith('address lookup failed: '),
    );
    expect(
      NetTry.reason(TimeoutException('x', const Duration(seconds: 15))),
      startsWith('no answer in 15 s'),
    );
    expect(
      NetTry.reason(http.ClientException('net::ERR_CONNECTION_REFUSED')),
      startsWith('connection refused'),
    );
    expect(
      NetTry.reason(const HandshakeException('CERTIFICATE_VERIFY_FAILED')),
      startsWith('secure connection failed'),
    );
  });

  test('what someone waiting is told, step by step', () async {
    await NetLog.clear();
    final call = NetLog.start('GET', '/api/events/e1/photos?since=1');
    final a = call.ask(_main);
    var w = NetLog.waitText(['photo list'], const Duration(seconds: 3));
    expect(w.stage, 'asking');
    expect(w.text, contains('Asked darkroomcamera.app'));
    expect(w.text, contains("the party's photos"));

    final b = call.ask(_backup);
    w = NetLog.waitText(['photo list'], const Duration(seconds: 3));
    expect(w.stage, 'racing');
    expect(w.text, contains('the backup server is being tried too'));

    a.failed(const SocketException('Failed host lookup: darkroomcamera.app'));
    w = NetLog.waitText(['photo list'], const Duration(seconds: 4));
    expect(w.stage, 'failover');
    expect(w.text, contains("darkroomcamera.app couldn't be reached (address lookup failed)"));

    final res = _answer(200, {
      'cf-ray': '8f00aa-SYD',
      'server-timing': 'total;dur=12, rtt;dur=40',
      'x-dr-api': '2',
    }, List.filled(3000, 1));
    b.headers(res, protocol: 'h3');
    w = NetLog.waitText(['photo list'], const Duration(seconds: 13));
    expect(w.stage, 'downloading');
    expect(w.text, contains('Connected to the backup server'));
    expect(w.text, contains('slower than usual'));

    final got = await b.receive(res);
    call.answered(b);
    expect(got.bodyBytes.length, 3000);
    expect(b.colo, 'SYD');
    expect(b.serverMs, 12);
    expect(NetLog.api, 2);

    // nothing under way, and the last one answered: the phone's own work
    w = NetLog.waitText(['photo list'], const Duration(seconds: 2), local: 'Getting the photos ready…');
    expect(w.stage, 'local');
    expect(w.text, 'Getting the photos ready…');

    NetLog.waitShown('party board', w.stage, w.text, const Duration(seconds: 2));
    final report = await NetLog.report();
    expect(report, contains('photo list (changes): 1:'));
    expect(report, contains('@backup 200'));
    expect(report, contains('srv total 12 rtt 40'));
    expect(report, contains('SYD'));
    expect(report, contains('h3'));
    expect(report, contains('main +0 ms address lookup failed'));
    expect(report, contains('WAITS SHOWN'));
    expect(report, contains('[local] "Getting the photos ready…"'));
    // (a photo ticket never goes into the report)
    final pic = NetLog.start('GET', '/api/f/e1/x1?thumb&t=1700000000000.secretsecretsecretsecret');
    pic.failed(TimeoutException('x'));
    expect(await NetLog.report(), isNot(contains('secretsecret')));
  });
}
