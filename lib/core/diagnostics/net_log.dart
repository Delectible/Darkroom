import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../app_info.dart';
import 'launch_timer.dart';

/// Every Party Roll request, as the phone saw it (Win98 Help > Debug >
/// Network Report; always on): which server address was asked and when,
/// the race between the two addresses, how long the server took to answer
/// (and how long of that was the server itself: its Server-Timing), how
/// many bytes, where Cloudflare served it from, HTTP/2 or HTTP/3, a 304 or
/// a fresh answer, errors worded as the phone's network stack gave them.
/// Plus pictures (from the phone or fetched), the "Waiting on server…"
/// messages people saw, invite steps, and what's kept on the phone.
///
/// Times are on the Performance Report's clock (seconds since the app's
/// code started), with the wall clock on errors and launches. The current
/// launch's summary and last requests are saved on the phone, so the
/// report after a relaunch still shows the launch that went wrong.
abstract final class NetLog {
  static final bool _test = !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  /// The HTTP client in use ("Cronet (HTTP/2, HTTP/3, Brotli)"...).
  static String client = 'not made yet';

  /// The server's addresses in the order they're asked (the first answered
  /// last), from PartyHttp.
  static List<String> Function() addresses = () => const [];

  /// The address saved for the next launch (the one that answered first).
  static String? saved;

  /// The server's API version (x-dr-api), once heard.
  static int? api;

  static int _ids = 0;
  static final _recent = <NetCall>[];
  static final _active = <NetCall>[];
  static final _kinds = <String, _Stats>{};
  static final _bases = <String, _BaseStats>{};
  static final _errors = <String>[];
  static final _notes = <String>[];
  static final _waits = <String>[];
  static final _steps = <String>[];
  static final _slowPictures = <String>[];

  // ---- recording ---------------------------------------------------------------------

  /// A request starting ([why]: 'preload', 'shown', 'poll'...).
  static NetCall start(String method, String path, {int bytesOut = 0, String? why}) {
    _boot();
    final c = NetCall._(++_ids, method, _clean(path), kindOf(method, path), bytesOut, why);
    _active.add(c);
    return c;
  }

  static void _finished(NetCall c) {
    _active.remove(c);
    _add(_recent, c, 200);
    final s = _kinds[c.kind] ??= _Stats();
    s.count++;
    final st = c.status;
    if (st == null) {
      s.failed++;
    } else if (st == 304) {
      s.notModified++;
    } else if (st >= 200 && st < 300) {
      s.ok++;
    } else if (st >= 500) {
      s.c5++;
    } else {
      s.c4++;
    }
    _cap(s.ms, c.ageMs);
    final w = c.winner;
    if (w != null) {
      s.bytes += w.bytes;
      if (w.serverMs case final ms?) _cap(s.server, ms);
    }
    if (c.tries.length > 1) {
      s.raced++;
      if (w != null && w != c.tries.first) s.second++;
    }
    for (final t in c.tries) {
      final b = _bases[t.base] ??= _BaseStats();
      b.asked++;
      if (t.headersUs != null) {
        b.answered++;
        _cap(b.ttfb, (t.headersUs! - t.startUs) ~/ 1000);
        b.lastOk = _clock();
      }
      if (t.error != null) {
        b.failed++;
        b.lastError = '${_clock()} ${t.error}';
      }
      if (t.lost) b.lost++;
      if (t.colo != null) _where = '${t.colo}${t.placement == null ? '' : ' (placement ${t.placement})'}';
      if (t.protocol != null) _protocols[t.protocol!] = (_protocols[t.protocol!] ?? 0) + 1;
    }
    if (c.status == null || (c.status! >= 400 && c.status != 404)) {
      _add(
        _errors,
        '${_clock()} ${_wall(c.wall)} ${c.method} ${c.kind} ${c.path}: '
        '${c.status != null ? 'HTTP ${c.status}' : c.error ?? 'failed'}'
        '${c.tries.length > 1 ? ' [${c.tries.map((t) => '${_name(t.base)} ${t.error ?? t.status ?? '…'}').join('; ')}]' : ''}',
        60,
      );
    }
    _changed();
  }

  /// Where the last answer was served from (Cloudflare's data center).
  static String? _where;
  static final _protocols = <String, int>{};

  /// Something worth a line (an address saved, a ticket refused, a warm-up).
  static void note(String what) {
    _boot();
    _add(_notes, '${_clock()} $what', 120);
    _changed();
  }

  /// A step of an invite or a join, timed from the app's start (an invite
  /// link opening the app: how long to the join screen, to the answer).
  static void step(String what) {
    _boot();
    _add(_steps, '${_clock()} ${_wall(DateTime.now())} $what', 60);
    _changed();
  }

  // pictures
  static int picPhone = 0, picFetched = 0, picFailed = 0, picBytes = 0;
  static int preloadAsked = 0, preloadDone = 0, preloadFailed = 0, ticketsRefused = 0;
  static int Function() preloadWaiting = () => 0;
  static final _shown = <String, List<int>>{};
  static int _shownPhone = 0, _shownFetched = 0;

  /// A picture's file: from the phone's copy, or fetched now.
  static void pictureFile({required bool fromPhone, int bytes = 0}) {
    if (fromPhone) {
      picPhone++;
    } else {
      picFetched++;
      picBytes += bytes;
    }
  }

  /// A picture went on screen [ms] after it was asked for ([fileMs] of it
  /// getting the file), [size] 'small', 'screen' or 'full'.
  static void pictureShown(String size, {required int fileMs, required int ms, required bool fetched}) {
    _cap(_shown[size] ??= [], ms);
    fetched ? _shownFetched++ : _shownPhone++;
    if (ms >= 400) {
      _add(
        _slowPictures,
        '${_clock()} $size picture: $ms ms (file $fileMs ms, ${fetched ? 'fetched' : 'from the phone'})',
        40,
      );
    }
  }

  // waits shown to people
  /// A party screen still loading after 2 s said [text] ([stage]: what was
  /// going on, for the report).
  static void waitShown(String screen, String stage, String text, Duration waited) {
    _add(_waits, '${_clock()} $screen after ${_s(waited)}: [$stage] "$text"', 80);
    _changed();
  }

  /// That wait ended after [waited] (left: the screen closed first).
  static void waitEnded(String screen, Duration waited, {required bool left}) {
    _add(_waits, '${_clock()} $screen: ${left ? 'left after' : 'loaded after'} ${_s(waited)}', 80);
    _changed();
  }

  // ---- what to tell someone waiting --------------------------------------------------

  /// What's holding up a screen waiting on [kinds] (request kinds, by
  /// prefix: 'photo list' covers 'photo list (changes)'), [waited] in: a
  /// plain sentence or two, specific enough that a handful of people
  /// quoting it point at the same cause. [stage] says which case it was.
  static ({String stage, String text}) waitText(List<String> kinds, Duration waited, {String? local}) {
    bool mine(NetCall c) => kinds.any(c.kind.startsWith);
    final call = _active.where(mine).lastOrNull;
    final secs = waited.inSeconds;
    String stage;
    String text;
    var heard = false;
    if (call == null) {
      final last = _recent.where(mine).lastOrNull;
      final recent = last != null && LaunchTimer.sinceStartUs - (last.endUs ?? 0) < 30000000;
      if (recent && last.status == null) {
        stage = 'retry';
        text = "Couldn't reach the Party Roll server (${_plain(last.error)}). Trying again…";
      } else if (recent && last.status != null && last.status! >= 500) {
        stage = 'server-error';
        text = 'The Party Roll server had a problem (error ${last.status}). Trying again…';
      } else {
        stage = 'local';
        text = local ?? 'Getting ready on this phone… (nothing has been sent to the server yet)';
      }
    } else {
      final open = call.tries.where((t) => t.endUs == null && t.error == null).toList();
      final failed = call.tries.where((t) => t.error != null).toList();
      final receiving = call.tries.where((t) => t.headersUs != null && t.endUs == null).firstOrNull;
      heard = call.tries.any((t) => t.headersUs != null);
      if (receiving != null) {
        stage = 'downloading';
        text =
            'Connected to ${_name(receiving.base)}. Downloading ${_what(call.kind)} '
            '(${_kb(receiving.bytes)} so far)…';
      } else if (call.tries.isEmpty || open.isEmpty && failed.isEmpty) {
        stage = 'sending';
        text = 'Waiting on server connection… (sending the request)';
      } else if (failed.isNotEmpty && open.isNotEmpty) {
        stage = 'failover';
        text =
            "${_cap1(_name(failed.first.base))} couldn't be reached (${_plain(failed.first.error)}). "
            'Trying ${_name(open.first.base)}…';
      } else if (open.length > 1) {
        stage = 'racing';
        text =
            "Waiting on server connection… ${_name(call.tries.first.base)} hasn't answered in "
            '${call.tries.first.ageS} s, so ${_name(call.tries[1].base)} is being tried too.';
      } else {
        stage = 'asking';
        text =
            'Waiting on server connection… Asked ${_name(open.first.base)} '
            '${open.first.ageS} s ago for ${_what(call.kind)}, no answer yet.';
      }
    }
    final conn = _conn;
    if (conn != null) {
      if (conn['online'] == false) {
        stage = 'offline+$stage';
        text = 'This phone has no internet connection right now. $text';
      } else if (conn['validated'] == false || conn['captive'] == true) {
        stage = 'no-internet+$stage';
        text = 'This network is connected but has no internet (it may need a sign-in page). $text';
      }
    }
    if (secs >= 8) text += ' This is slower than usual.';
    if (secs >= 12 && !heard) {
      text +=
          ' Some Wi-Fi networks (work, school, hotels) hold up connections to new websites; '
          'mobile data may get through.';
    }
    if (secs >= 20) text += " You can leave this screen; it'll keep trying.";
    return (stage: stage, text: text);
  }

  static String _what(String kind) => switch (kind) {
    'photo list' || 'photo list (changes)' => "the party's photos",
    'party info' || 'party refresh' => "the party's details",
    'invite lookup' => 'the invite',
    'join' => 'your place in the party',
    'create party' => 'the new party',
    'health check' => 'a connection',
    _ when kind.startsWith('picture') => 'the photo',
    _ when kind.startsWith('moderation') => 'the reports',
    _ => kind,
  };

  /// An error's plain words ("address lookup failed"), without the stack's.
  static String _plain(String? e) => e == null ? 'no answer' : e.split(': ').first;

  // ("The backup server…"; a web address stays as it's written)
  static String _cap1(String s) => s.startsWith('the ') ? 'T${s.substring(1)}' : s;

  // ---- the phone's connection --------------------------------------------------------

  static Map<Object?, Object?>? _conn;
  static DateTime _connAt = DateTime(0);

  /// Asks the phone about its connection (Wi-Fi or mobile, internet or
  /// not, VPN, Private DNS, Low Data Mode...), at most every 5 s.
  static Future<Map<Object?, Object?>?> connection() async {
    if (_test || kIsWeb) return null;
    if (DateTime.now().difference(_connAt) < const Duration(seconds: 5)) return _conn;
    _connAt = DateTime.now();
    try {
      final channel = Platform.isAndroid ? 'darkroom/display' : 'darkroom/device';
      final m = await MethodChannel(channel)
          .invokeMethod<Map<Object?, Object?>>('network')
          .timeout(const Duration(seconds: 2));
      return _conn = m;
    } catch (_) {
      return _conn;
    }
  }

  static String _connLine(Map<Object?, Object?>? m) {
    if (m == null) return 'Connection now: ? (the phone did not say)';
    final parts = <String>[
      m['online'] == false ? 'OFFLINE' : (m['transport'] as String? ?? '?'),
      if (m['validated'] == true) 'internet checked by the phone',
      if (m['validated'] == false) 'NO internet (not validated)',
      if (m['captive'] == true) 'needs a sign-in page',
      if (m['vpn'] == true) 'VPN on',
      if (m['metered'] == true) 'metered',
      if (m['expensive'] == true) 'expensive (mobile/hotspot)',
      if (m['constrained'] == true) 'Low Data Mode ON',
      if (m['dataSaver'] == true) 'Data Saver ON',
      if (m['privateDns'] case final String d when d.isNotEmpty) 'Private DNS $d',
      if (m['proxy'] == true) 'proxy set',
      if (m['roaming'] == true) 'roaming',
      if (m['airplane'] == true) 'airplane mode',
      if (m['downKbps'] case final num k when k > 0) '~${(k / 1000).toStringAsFixed(1)} Mbps down (estimate)',
      if (m['upKbps'] case final num k when k > 0) '~${(k / 1000).toStringAsFixed(1)} up',
      if (m['ipv6'] == true) 'IPv6',
      if (m['ipv4'] == false) 'no IPv4',
    ];
    return 'Connection now: ${parts.join(', ')}';
  }

  // ---- the report --------------------------------------------------------------------

  static String _clock() => '${(LaunchTimer.sinceStartUs / 1e6).toStringAsFixed(2)}s';
  static String _two(int n) => n.toString().padLeft(2, '0');
  static String _wall(DateTime t) => '(${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)})';
  static String _s(Duration d) => '${(d.inMilliseconds / 1000).toStringAsFixed(1)} s';
  static String _kb(int b) => b < 1024 ? '$b B' : '${(b / 1024).toStringAsFixed(b < 10240 ? 1 : 0)} KB';
  static String _mb(int b) => '${(b / (1 << 20)).toStringAsFixed(1)} MB';

  /// The address as people know it.
  static String _name(String base) {
    final host = Uri.tryParse(base)?.host ?? base;
    if (host.endsWith('workers.dev')) return 'the backup server';
    return host;
  }

  /// The same, short, for the report's lines.
  static String _short(String base) {
    final host = Uri.tryParse(base)?.host ?? base;
    if (host.endsWith('workers.dev')) return 'backup';
    if (host == 'darkroomcamera.app') return 'main';
    return host;
  }

  static String _stats(List<int> v) {
    if (v.isEmpty) return '-';
    final s = [...v]..sort();
    final avg = s.reduce((a, c) => a + c) ~/ s.length;
    return '$avg/${s[math.min(s.length - 1, (s.length * .9).floor())]}/${s.last}';
  }

  /// The report, to copy: this launch, then the launches before it as
  /// they were saved.
  static Future<String> report() async {
    _boot();
    await _loaded;
    final conn = await connection();
    final disk = await _onPhone();
    return [
      _now(conn),
      disk,
      _session(full: true),
      ..._earlier.map((e) => '${e['head']}\n${e['text']}'),
    ].join('\n\n');
  }

  static String _now(Map<Object?, Object?>? conn) {
    final now = DateTime.now();
    final off = now.timeZoneOffset;
    final list = addresses();
    final b = StringBuffer()
      ..writeln('NETWORK')
      ..writeln(
        '${AppInfo.name} ${AppInfo.version}, ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      )
      ..writeln('Client: $client')
      ..writeln(_connLine(conn))
      ..writeln(
        'Addresses, in the order asked: ${list.isEmpty ? 'none yet' : [for (final (i, a) in list.indexed) '${i + 1}. ${Uri.tryParse(a)?.host ?? a}'].join(', ')}'
        '${saved == null ? '' : ' (saved for next launch: ${Uri.tryParse(saved!)?.host})'}',
      )
      ..writeln(
        'Server: ${api == null ? 'not heard yet' : 'api $api${api! >= 2 ? ' (takes screen-sized copies)' : ''}'}; '
        'last served from ${_where ?? '?'}'
        '${_protocols.isEmpty ? '' : '; protocols ${_protocols.entries.map((e) => '${e.key} ${e.value}').join(', ')}'}',
      )
      ..writeln(
        'Up ${_clock()}; local time ${_two(now.hour)}:${_two(now.minute)}:${_two(now.second)} '
        '(UTC${off.isNegative ? '-' : '+'}${_two(off.inHours.abs())}:${_two(off.inMinutes.abs() % 60)})',
      )
      ..writeln('Requests under way: ${_active.isEmpty ? 'none' : _active.map(_line).join('; ')}');
    return b.toString().trimRight();
  }

  /// This launch's numbers and lists ([full]: everything; saved: shorter).
  static String _session({required bool full}) {
    final b = StringBuffer()
      ..writeln(
        'ADDRESSES  asked, answered, failed, lost the race; time to first byte avg/p90/max ms; last ok, last error',
      );
    if (_bases.isEmpty) b.writeln('  nothing asked yet');
    for (final MapEntry(key: base, value: s) in _bases.entries) {
      b.writeln(
        '${Uri.tryParse(base)?.host ?? base}: ${s.asked} asked, ${s.answered} answered, ${s.failed} failed, '
        '${s.lost} lost; ${_stats(s.ttfb)}; ok ${s.lastOk ?? 'never'}; error ${s.lastError ?? 'none'}',
      );
    }
    var raced = 0, second = 0;
    for (final s in _kinds.values) {
      raced += s.raced;
      second += s.second;
    }
    b
      ..writeln(
        'Races: $raced requests asked the second address too (no answer in 1.5 s, or a failure); '
        '$second answered by it first',
      )
      ..writeln()
      ..writeln(
        'BY REQUEST  count: ok / 304 (unchanged) / 4xx / 5xx / failed; whole request avg/p90/max ms; '
        'server\'s own ms avg/p90/max; data in; raced',
      );
    if (_kinds.isEmpty) b.writeln('  none yet');
    final kinds = _kinds.entries.toList()..sort((a, c) => c.value.count.compareTo(a.value.count));
    for (final MapEntry(key: k, value: s) in kinds) {
      b.writeln(
        '$k: ${s.count}: ${s.ok} / ${s.notModified} / ${s.c4} / ${s.c5} / ${s.failed}; ${_stats(s.ms)}; '
        'server ${_stats(s.server)}; ${_kb(s.bytes)}; raced ${s.raced}',
      );
    }
    b
      ..writeln()
      ..writeln('PICTURES')
      ..writeln(
        'Files: $picPhone from the phone, $picFetched fetched (${_mb(picBytes)}), $picFailed failed; '
        'tickets refused $ticketsRefused',
      )
      ..writeln(
        'Fetched ahead (Corkboard, viewer neighbours): $preloadAsked asked, $preloadDone done, '
        '$preloadFailed failed, ${preloadWaiting()} waiting',
      )
      ..writeln(
        'On screen: $_shownPhone from the phone, $_shownFetched fetched; wait from asked to drawn avg/p90/max ms: '
        '${_shown.isEmpty ? 'none yet' : _shown.entries.map((e) => '${e.key} ${_stats(e.value)}').join(', ')}',
      )
      ..writeln('Slow pictures (400 ms+): ${_slowPictures.isEmpty ? 'none' : ''}')
      ..writeAll([for (final l in _slowPictures.reversed.take(full ? 40 : 10).toList().reversed) '  $l\n'])
      ..writeln()
      ..writeln('WAITS SHOWN  a party screen still loading after 2 s: what it said, and how it ended')
      ..writeln(_waits.isEmpty ? '  none' : _waits.reversed.take(full ? 80 : 30).toList().reversed.join('\n'))
      ..writeln()
      ..writeln('STEPS  (invites and joining, from the app\'s start)')
      ..writeln(_steps.isEmpty ? '  none' : _steps.join('\n'))
      ..writeln()
      ..writeln('NOTES  (addresses, warm-ups, tickets, lists)')
      ..writeln(
        _notes.isEmpty ? '  none' : _notes.reversed.take(full ? 120 : 30).toList().reversed.join('\n'),
      )
      ..writeln()
      ..writeln('ERRORS  (failed requests and server errors, last 60)')
      ..writeln(
        _errors.isEmpty ? '  none' : _errors.reversed.take(full ? 60 : 20).toList().reversed.join('\n'),
      )
      ..writeln()
      ..writeln(
        'LAST REQUESTS  time, request, address (main / backup), status, ms to first byte / whole, data, '
        'server ms, where (Cloudflare data center), protocol; other addresses asked',
      )
      ..writeln(
        _recent.isEmpty
            ? '  none'
            : _recent.reversed.take(full ? 200 : 60).toList().reversed.map(_line).join('\n'),
      );
    return b.toString().trimRight();
  }

  static String _line(NetCall c) {
    final w = c.winner ?? c.tries.lastOrNull;
    final at = '${(c.startUs / 1e6).toStringAsFixed(2)}s';
    final head = '$at ${c.method} ${c.kind}${c.why == null ? '' : ' (${c.why})'}';
    if (w == null) return '$head: ${c.error ?? 'not sent'}';
    final ttfb = w.headersUs == null ? '-' : '${(w.headersUs! - c.startUs) ~/ 1000}';
    final parts = <String>[
      '@${_short(w.base)}',
      '${c.status ?? w.error ?? (c.done ? 'failed' : 'waiting')}',
      '$ttfb/${c.done ? c.ageMs : '${c.ageMs}+'} ms',
      if (c.bytesOut > 0) 'up ${_kb(c.bytesOut)}',
      _kb(w.bytes),
      if (w.serverTiming != null) 'srv ${w.serverTiming}',
      if (w.colo != null) w.colo!,
      if (w.placement != null) 'placed ${w.placement}',
      if (w.cache != null) 'edge ${w.cache}',
      if (w.protocol != null) w.protocol!,
      if (w.reused == true) 'reused',
    ];
    final others = [
      for (final t in c.tries)
        if (t != w)
          '${_short(t.base)} +${(t.startUs - c.startUs) ~/ 1000} ms ${t.error ?? (t.lost ? 'lost' : t.status ?? '…')}',
    ];
    return '$head ${parts.join(' ')}${others.isEmpty ? '' : ' | ${others.join(', ')}'}';
  }

  /// What Party Roll keeps on the phone, and how big.
  static Future<String> _onPhone() async {
    final b = StringBuffer()..writeln('ON THE PHONE  (kept between launches)');
    try {
      final cache = await getApplicationCacheDirectory();
      final support = await getApplicationSupportDirectory();
      (int, int) scan(Directory d, [bool Function(String)? only]) {
        if (!d.existsSync()) return (0, 0);
        var n = 0, bytes = 0;
        for (final f in d.listSync()) {
          if (f is File && (only == null || only(f.path))) {
            n++;
            bytes += f.lengthSync();
          }
        }
        return (n, bytes);
      }

      final (pn, pb) = scan(Directory('${cache.path}/party'));
      final (ln, lb) = scan(Directory('${support.path}/party_lists'));
      final (iN, ib) = scan(Directory('${support.path}/party_info'));
      final (mn, mb) = scan(support, (p) => p.split('/').last.startsWith('moderation_'));
      b
        ..writeln('Pictures: $pn files, ${_mb(pb)} of 400 MB (cache folder: the phone may clear it)')
        ..writeln(
          'Photo lists: $ln parties, ${_kb(lb)}; Party Info copies: $iN, ${_kb(ib)}; moderation copies: $mn, ${_kb(mb)}',
        );
    } catch (e) {
      b.writeln('? ($e)');
    }
    return b.toString().trimRight();
  }

  // ---- kept between launches ---------------------------------------------------------

  static Future<void>? _loaded;
  static var _earlier = <Map<String, Object?>>[];
  static String _head = '';
  static Timer? _saveTimer;
  // ignore: unused_field
  static AppLifecycleListener? _life;

  /// Loaded once, on the first request or report.
  static void _boot() {
    if (_loaded != null) return;
    final t = DateTime.now();
    _head =
        '---- LAUNCH ${t.year}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}:${_two(t.minute)} '
        '(${AppInfo.version}) ----';
    if (_test) {
      _loaded = Future.value();
      return;
    }
    _loaded = () async {
      try {
        final f = await _file();
        if (f.existsSync()) {
          final j = jsonDecode(await f.readAsString());
          if (j is Map && j['launches'] is List) {
            _earlier = [for (final e in j['launches'] as List) (e as Map).cast<String, Object?>()];
          }
        }
      } catch (_) {}
      try {
        _life = AppLifecycleListener(onPause: () => unawaited(_save()));
      } catch (_) {}
    }();
  }

  static Future<File> _file() async =>
      File('${(await getApplicationSupportDirectory()).path}/network_log.json');

  static void _changed() {
    if (_test) return;
    _saveTimer ??= Timer(const Duration(seconds: 5), () => unawaited(_save()));
  }

  static Future<void> _save() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    try {
      await _loaded;
      final launches = [
        {'head': _head, 'text': _session(full: false)},
        ..._earlier.take(3),
      ];
      await (await _file()).writeAsString(jsonEncode({'launches': launches}));
    } catch (_) {}
  }

  /// Clears this launch's lists and the saved launches.
  static Future<void> clear() async {
    _recent.clear();
    _kinds.clear();
    _bases.clear();
    _errors.clear();
    _notes.clear();
    _waits.clear();
    _steps.clear();
    _slowPictures.clear();
    _shown.clear();
    _protocols.clear();
    picPhone = picFetched = picFailed = picBytes = 0;
    preloadAsked = preloadDone = preloadFailed = ticketsRefused = 0;
    _shownPhone = _shownFetched = 0;
    _earlier = [];
    if (_test) return;
    try {
      final f = await _file();
      if (f.existsSync()) await f.delete();
    } catch (_) {}
  }

  // ---- helpers -----------------------------------------------------------------------

  static void _add<T>(List<T> to, T v, int keep) {
    to.add(v);
    if (to.length > keep) to.removeAt(0);
  }

  static void _cap(List<int> to, int v) => _add(to, v, 300);

  /// A path without its photo ticket or signature (never in a report).
  static String _clean(String path) {
    final q = path.indexOf('?');
    if (q < 0) return path;
    final kept = path
        .substring(q + 1)
        .split('&')
        .where((p) => !p.startsWith('t=') && !p.startsWith('sig=') && !p.startsWith('exp='));
    return '${path.substring(0, q)}${kept.isEmpty ? '' : '?${kept.join('&')}'}';
  }

  /// What a request is, in a few words.
  static String kindOf(String method, String path) {
    final q = path.indexOf('?');
    final p = (q < 0 ? path : path.substring(0, q)).split('/').where((s) => s.isNotEmpty).toList();
    final query = q < 0 ? '' : path.substring(q + 1);
    if (p.length < 2 || p[0] != 'api') return '$method $path';
    final a = p[1];
    if (a == 'health') return 'health check';
    if (a == 'f') {
      return query.contains('thumb')
          ? 'picture small'
          : query.split('&').contains('v')
          ? 'picture screen'
          : 'picture full';
    }
    if (a == 'codes') return p.length > 3 && p[3] == 'join' ? 'join' : 'invite lookup';
    if (a == 'mod') return 'moderation ${p.length > 2 ? p[2] : ''}'.trim();
    if (a == 'blocks') return 'block';
    if (a == 'events') {
      if (p.length == 2) return method == 'POST' ? 'create party' : 'events';
      if (p.length == 3) return query.contains('guests') ? 'party info' : 'party refresh';
      final s = p[3];
      if (s == 'photos') {
        if (p.length == 4) return query.contains('since') ? 'photo list (changes)' : 'photo list';
        if (method == 'PUT') return 'upload';
        if (p.length == 6) return 'photo ${p[5]}';
        return query.contains('thumb') ? 'picture small (signed)' : 'picture full (signed)';
      }
      return s; // guests, joining, end, taken, alerts...
    }
    return '$method /api/$a';
  }
}

class _Stats {
  int count = 0, ok = 0, notModified = 0, c4 = 0, c5 = 0, failed = 0, bytes = 0, raced = 0, second = 0;
  final ms = <int>[];
  final server = <int>[];
}

class _BaseStats {
  int asked = 0, answered = 0, failed = 0, lost = 0;
  final ttfb = <int>[];
  String? lastOk, lastError;
}

/// One request (it may ask more than one address: [tries]).
class NetCall {
  NetCall._(this.id, this.method, this.path, this.kind, this.bytesOut, this.why);

  final int id;
  final String method;

  /// Without its ticket or signature.
  final String path;
  final String kind;
  final int bytesOut;
  final String? why;
  final int startUs = LaunchTimer.sinceStartUs;
  final DateTime wall = DateTime.now();
  final tries = <NetTry>[];
  int? status;
  String? error;
  int? endUs;
  NetTry? winner;

  bool get done => endUs != null;
  int get ageMs => ((endUs ?? LaunchTimer.sinceStartUs) - startUs) ~/ 1000;

  /// Asking [base] now.
  NetTry ask(String base) {
    final t = NetTry._(this, base);
    tries.add(t);
    return t;
  }

  /// Answered by [by] (the others lost the race).
  void answered(NetTry by) {
    if (done) return;
    winner = by;
    status = by.status;
    for (final t in tries) {
      if (t != by && t.endUs == null && t.error == null) t.lost = true;
    }
    endUs = LaunchTimer.sinceStartUs;
    NetLog._finished(this);
  }

  /// No address answered.
  void failed(Object e) {
    if (done) return;
    error = NetTry.reason(e);
    endUs = LaunchTimer.sinceStartUs;
    NetLog._finished(this);
  }
}

/// One address asked for one request.
class NetTry {
  NetTry._(this.call, this.base);

  final NetCall call;
  final String base;
  final int startUs = LaunchTimer.sinceStartUs;
  int? headersUs, endUs, status;
  int bytes = 0;
  String? error;
  bool lost = false;

  /// h2, h3, http/1.1 (as the phone's stack said), and whether the
  /// connection was already open (iPhone only).
  String? protocol;
  bool? reused;

  /// From the answer's headers: Cloudflare's data center (cf-ray), Smart
  /// Placement (cf-placement), the server's own time (Server-Timing) and
  /// whether a picture came from Cloudflare's cache (x-dr-cache).
  String? colo, placement, serverTiming, cache;
  int? serverMs;

  int get ageS => (((endUs ?? LaunchTimer.sinceStartUs) - startUs) / 1e6).round();

  static final _byRequest = Expando<NetTry>();

  /// The try sending [r] (the iPhone's metrics arrive by request).
  static NetTry? of(http.BaseRequest r) => _byRequest[r];
  void link(http.BaseRequest r) => _byRequest[r] = this;

  /// The answer's status and headers arrived.
  void headers(http.BaseResponse r, {String? protocol}) {
    headersUs = LaunchTimer.sinceStartUs;
    status = r.statusCode;
    if (protocol != null && protocol.isNotEmpty && protocol != 'unknown') this.protocol = protocol;
    final h = r.headers;
    final ray = h['cf-ray'];
    if (ray != null && ray.contains('-')) colo = ray.split('-').last;
    placement = h['cf-placement'];
    cache = h['x-dr-cache'];
    final api = int.tryParse(h['x-dr-api'] ?? '');
    if (api != null) NetLog.api = api;
    final st = h['server-timing'];
    if (st != null) {
      // "db;dur=3.1, total;dur=12.4" -> "db 3 total 12"
      final parts = <String>[];
      int? total;
      for (final m in RegExp(r'([\w-]+)[^,]*?dur=([\d.]+)').allMatches(st)) {
        final ms = double.tryParse(m.group(2)!)?.round() ?? 0;
        parts.add('${m.group(1)} $ms');
        if (m.group(1) == 'total') total = ms;
      }
      if (parts.isNotEmpty) {
        serverTiming = parts.join(' ');
        serverMs = total ?? parts.map((p) => int.parse(p.split(' ').last)).reduce(math.max);
      }
    }
  }

  /// The body, counted as it comes in (the wait message shows how much).
  Future<http.Response> receive(http.StreamedResponse r, {Duration? timeout}) async {
    final out = BytesBuilder(copy: false);
    final s = r.stream.map((chunk) {
      bytes += chunk.length;
      return chunk;
    });
    final done = s.forEach(out.add);
    await (timeout == null ? done : done.timeout(timeout));
    endUs = LaunchTimer.sinceStartUs;
    return http.Response.bytes(
      out.takeBytes(),
      r.statusCode,
      request: r.request,
      headers: r.headers,
      isRedirect: r.isRedirect,
      persistentConnection: r.persistentConnection,
      reasonPhrase: r.reasonPhrase,
    );
  }

  void failed(Object e) {
    endUs = LaunchTimer.sinceStartUs;
    error = reason(e);
  }

  /// [e] in a few plain words, then what the stack said.
  static String reason(Object e) {
    final s = e.toString();
    final l = s.toLowerCase();
    String plain;
    if (e is TimeoutException) {
      plain = 'no answer in ${e.duration?.inSeconds ?? '?'} s';
    } else if (l.contains('host lookup') ||
        l.contains('name_not_resolved') ||
        l.contains('nodename') ||
        l.contains('-1003') ||
        l.contains('cannot find host')) {
      plain = 'address lookup failed';
    } else if (l.contains('internet_disconnected') ||
        l.contains('-1009') ||
        l.contains('network is unreachable') ||
        l.contains('offline')) {
      plain = 'no internet';
    } else if (l.contains('refused')) {
      plain = 'connection refused';
    } else if (l.contains('reset') || l.contains('-1005') || l.contains('connection_closed')) {
      plain = 'connection dropped';
    } else if (l.contains('timed_out') || l.contains('timed out') || l.contains('-1001')) {
      plain = 'timed out';
    } else if (l.contains('ssl') || l.contains('cert') || l.contains('handshake') || l.contains('-1200')) {
      plain = 'secure connection failed';
    } else if (l.contains('quic')) {
      plain = 'QUIC (HTTP/3) error';
    } else if (l.contains('proxy') || l.contains('tunnel')) {
      plain = 'proxy error';
    } else {
      plain = 'network error';
    }
    final detail = s.length > 140 ? '${s.substring(0, 140)}…' : s;
    return '$plain: $detail';
  }
}
