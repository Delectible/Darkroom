import 'dart:async';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/providers.dart';
import '../../camera/application/camera_ui_state.dart' show PrefKeys;
import '../application/http_party_api.dart';
import '../application/party_api.dart';
import 'party_style.dart';
import 'party_wait.dart';
import 'party_board_screen.dart' show PartyPicture;

/// This phone is a Party Roll moderator device (enrolled in Debug).
final partyModeratorProvider = NotifierProvider<PartyModerator, bool>(PartyModerator.new);

class PartyModerator extends Notifier<bool> {
  @override
  bool build() {
    try {
      return ref.read(sharedPrefsProvider).getBool(PrefKeys.moderator) ?? false;
    } catch (_) {
      return false;
    }
  }

  String? get topic => ref.read(sharedPrefsProvider).getString(PrefKeys.moderatorTopic);

  Future<void> set(bool on, {String? topic}) async {
    state = on;
    final prefs = ref.read(sharedPrefsProvider);
    await prefs.setBool(PrefKeys.moderator, on);
    if (topic != null && topic.isNotEmpty) await prefs.setString(PrefKeys.moderatorTopic, topic);
    if (!on) await prefs.remove(PrefKeys.moderatorTopic);
  }
}

/// Debug > Party Roll Moderator: enrolls this phone with the review page's
/// key (sent once, never kept), or opens the reports once it is one.
Future<void> openModeration(BuildContext context, WidgetRef ref) async {
  if (ref.read(partyModeratorProvider)) {
    await Navigator.of(context).push(ModeratorScreen.route());
    return;
  }
  final key = TextEditingController();
  final name = TextEditingController(text: 'My phone');
  String? error;
  var busy = false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        backgroundColor: PartyStyle.card,
        title: const Text('Make this a moderator device', style: TextStyle(color: PartyStyle.ink)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Type the review page's key. It's checked once and never kept on the phone; "
              'from then on this phone sees and answers reports, and gets an alert for each.',
              style: PartyStyle.body,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: key,
              obscureText: true,
              autocorrect: false,
              style: const TextStyle(color: PartyStyle.ink),
              decoration: const InputDecoration(labelText: 'Review key'),
            ),
            TextField(
              controller: name,
              style: const TextStyle(color: PartyStyle.ink),
              decoration: const InputDecoration(labelText: 'This phone'),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(error!, style: const TextStyle(color: PartyStyle.danger)),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(
            onPressed: busy
                ? null
                : () async {
                    set(() {
                      busy = true;
                      error = null;
                    });
                    try {
                      final api = ref.read(partyApiProvider) as HttpPartyApi;
                      final topic = await api.modEnroll(key.text.trim(), name.text.trim());
                      await ref.read(partyModeratorProvider.notifier).set(true, topic: topic);
                      if (c.mounted) Navigator.pop(c, true);
                    } on PartyApiException catch (e) {
                      set(() => error = e.message);
                    } catch (_) {
                      set(() => error = "Couldn't reach the server. Try again.");
                    } finally {
                      if (c.mounted) set(() => busy = false);
                    }
                  },
            child: Text(busy ? 'Checking…' : 'Enroll'),
          ),
        ],
      ),
    ),
  );
  key.clear();
  if (ok == true && context.mounted) await Navigator.of(context).push(ModeratorScreen.route());
}

/// The website review page's look (api/worker.js admin), shared here.
abstract final class _Mod {
  static const bg = Color(0xFF111318);
  static const card = Color(0xFF1B1E25);
  static const line = Color(0xFF262A33);
  static const ink = Color(0xFFF2F2F4);
  static const muted = Color(0xFF9AA0AB);
  static const safe = Color(0xFFF2C14E);
  static const safeInk = Color(0xFF2A1F05);
  static const night = Color(0xFF241C08);
  static const danger = Color(0xFFFF6B66);
  static const good = Color(0xFF9FE0A8);

  static const eyebrow = TextStyle(fontFamily: 'Dial', fontSize: 12, letterSpacing: 2.2, color: safe);
  static const h1 = TextStyle(
    fontFamily: 'Manual',
    fontSize: 28,
    fontWeight: FontWeight.w800,
    color: ink,
    height: 1.1,
  );
  static const h2 = TextStyle(
    fontFamily: 'Manual',
    fontSize: 19,
    fontWeight: FontWeight.w800,
    color: ink,
    height: 1.2,
  );
  static const body = TextStyle(fontFamily: 'Manual', fontSize: 14.5, color: ink, height: 1.4);
  static const lede = TextStyle(fontFamily: 'Manual', fontSize: 14, color: muted, height: 1.45);
  static const sec = TextStyle(fontFamily: 'Dial', fontSize: 12, letterSpacing: 2, color: muted);
}

/// Party Roll moderation on a moderator device: Reports (as the website's
/// review page, plus a full-screen look at each photo) and Parties (the
/// server's numbers). Alerts come by push (ntfy); the website stays as a
/// backup.
class ModeratorScreen extends ConsumerStatefulWidget {
  const ModeratorScreen({super.key});

  static Route<void> route() => partyRoute<void>((_) => const ModeratorScreen());

  /// A moderator device, a little after launch: the reports' kept copy
  /// brought up to date (an empty answer when nothing changed), so the
  /// screen opens on the latest without waiting.
  static void warm(ProviderContainer c) {
    Timer(const Duration(seconds: 20), () async {
      try {
        if (!c.read(partyModeratorProvider)) return;
        final api = c.read(partyApiProvider);
        if (api is HttpPartyApi) await api.modReports();
      } catch (_) {}
    });
  }

  @override
  ConsumerState<ModeratorScreen> createState() => _ModeratorScreenState();
}

class _ModeratorScreenState extends ConsumerState<ModeratorScreen> {
  int _tab = 0;
  List<ModReport>? _reports;
  Map<String, Object?>? _stats;
  String? _error;
  String? _flash;
  final _deciding = <String>{};

  HttpPartyApi get _api => ref.read(partyApiProvider) as HttpPartyApi;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  /// Both tabs from the copies kept on the phone at once, then a check of
  /// the one in view (an empty answer when nothing changed).
  Future<void> _open() async {
    final kept = await _api.modReportsKept();
    final stats = await _api.modStatsKept();
    if (mounted) {
      setState(() {
        _reports ??= kept?.$2;
        _stats ??= stats;
      });
    }
    await _load();
  }

  /// Only what the tab in view needs, and only when asked (opening it, the
  /// refresh button, pulling down): nothing checks on its own; the push says
  /// when to look. [check]: only sent if it changed since the kept copy.
  Future<void> _load({bool check = true}) {
    _checked.add(_tab);
    return _tab == 0 ? _loadReports(check: check) : _loadStats(check: check);
  }

  final _checked = <int>{};

  Future<void> _loadReports({bool check = true}) async {
    try {
      final (topic, list) = await _api.modReports(check: check);
      if (topic.isNotEmpty) await ref.read(partyModeratorProvider.notifier).set(true, topic: topic);
      if (mounted) {
        setState(() {
          _reports = list;
          _error = null;
        });
      }
    } on PartyApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't reach the server.");
    }
  }

  /// The server's numbers as counted on the hour ([fresh]: counted now).
  Future<void> _loadStats({bool fresh = false, bool check = true}) async {
    try {
      final st = await _api.modStats(fresh: fresh, check: check);
      if (mounted) {
        setState(() {
          _stats = st;
          _error = null;
        });
      }
    } on PartyApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't reach the server.");
    }
  }

  bool _working = false;

  /// A server tool; its message shown, the numbers fetched again.
  Future<void> _tool(String tool, {String? code, String? ask}) async {
    if (ask != null) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: _Mod.card,
          title: Text(ask, style: const TextStyle(color: _Mod.ink)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: _Mod.danger),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Go ahead'),
            ),
          ],
        ),
      );
      if (sure != true) return;
    }
    setState(() => _working = true);
    try {
      _say(await _api.modTool(tool, code: code));
      if (tool == 'delete') setState(() => _party = null);
      await _loadStats();
      if (tool == 'tests' || tool == 'delete') _reports = null;
    } on PartyApiException catch (e) {
      _say(e.message);
    } catch (_) {
      _say("That didn't go through.");
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  final _code = TextEditingController();
  Map<String, Object?>? _party;

  Future<void> _lookUp() async {
    final code = _code.text.trim();
    if (code.isEmpty) return;
    setState(() => _working = true);
    try {
      final p = await _api.modParty(code);
      if (mounted) setState(() => _party = p);
    } on PartyApiException catch (e) {
      _say(e.message);
      if (mounted) setState(() => _party = null);
    } catch (_) {
      _say("Couldn't reach the server.");
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _say(String t) => setState(() => _flash = t);

  Future<void> _decide(ModReport r, String action) async {
    if (action != 'keep') {
      final sure = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: _Mod.card,
          title: Text(
            action == 'remove'
                ? 'Remove this photo for good?'
                : 'Remove it and take ${r.by} out of the party?',
            style: const TextStyle(color: _Mod.ink),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: _Mod.danger),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (sure != true) return;
    }
    setState(() => _deciding.add(r.photo));
    try {
      await _api.modDecide(r, action);
      if (!mounted) return;
      setState(() => _reports = [...?_reports]..removeWhere((x) => x.photo == r.photo));
      _say(switch (action) {
        'keep' => "Kept. It's back for everyone (unless a host hid it).",
        'remove' => 'Removed for good.',
        _ => 'Removed, and ${r.by} was taken out of the party.',
      });
    } catch (_) {
      if (mounted) _say("That didn't go through. Try again.");
    } finally {
      if (mounted) setState(() => _deciding.remove(r.photo));
    }
  }

  Future<void> _test() async {
    try {
      final bytes = (await rootBundle.load('assets/samples/bridge.jpg')).buffer.asUint8List();
      await _api.modTest(bytes);
      _say("Test report sent. It went through the app's report path; the alert should arrive in a moment.");
      await _load();
    } catch (_) {
      _say("The test report didn't go through.");
    }
  }

  Future<void> _alerts() async {
    final topic = ref.read(partyModeratorProvider.notifier).topic;
    if (topic == null) return;
    // The ntfy app (free, App Store / Play): opens straight on this topic.
    if (!await launchUrl(Uri.parse('ntfy://ntfy.sh/$topic'), mode: LaunchMode.externalApplication)) {
      await launchUrl(Uri.parse('https://ntfy.sh/$topic'), mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _leave() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Stop being a moderator device?'),
        content: const Text('Reports stop coming to this phone. You can enroll it again with the key.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Stop')),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await _api.modLeave();
    } catch (_) {}
    await ref.read(partyModeratorProvider.notifier).set(false);
    if (mounted) Navigator.of(context).pop();
  }

  void _view(ModReport r) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (c) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: Text(r.party)),
          body: InteractiveViewer(
            maxScale: 5,
            child: Center(
              child: Image(image: PartyPicture.providerOf(r.picture), fit: BoxFit.contain),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final waiting = _reports?.length ?? 0;
    return Scaffold(
      backgroundColor: _Mod.bg,
      body: SafeArea(
        child: RefreshIndicator(
          color: _Mod.safe,
          onRefresh: () => _load(check: false),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 48),
            children: [
              Row(
                children: [
                  IconButton(
                    padding: EdgeInsets.zero,
                    alignment: Alignment.centerLeft,
                    icon: const Icon(Icons.arrow_back, color: _Mod.ink),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const Expanded(child: Text('PARTY ROLL · MODERATION', style: _Mod.eyebrow)),
                  IconButton(
                    tooltip: 'Refresh',
                    icon: const Icon(Icons.refresh, color: _Mod.muted),
                    onPressed: () => unawaited(_load(check: false)),
                  ),
                  PopupMenuButton<String>(
                    iconColor: _Mod.muted,
                    onSelected: (v) => unawaited(v == 'alerts' ? _alerts() : _leave()),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'alerts', child: Text('Set up alerts (ntfy)')),
                      PopupMenuItem(value: 'leave', child: Text('Stop being a moderator device')),
                    ],
                  ),
                ],
              ),
              // the tabs, as on the website
              Container(
                margin: const EdgeInsets.only(top: 4, bottom: 18),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: _Mod.line)),
                ),
                child: Row(
                  children: [
                    _tabButton(0, 'Reports', badge: waiting),
                    _tabButton(1, 'Parties'),
                  ],
                ),
              ),
              if (_error != null) _note(_error!, bad: true),
              if (_flash != null) _note(_flash!),
              if ((_tab == 0 ? _reports : _stats) == null && _error == null)
                const Padding(
                  padding: EdgeInsets.only(top: 80),
                  child: PartyWait(
                    screen: 'moderation',
                    kinds: ['moderation'],
                    spinner: CircularProgressIndicator(color: _Mod.safe),
                  ),
                )
              else if (_tab == 0)
                ..._reportsTab()
              else
                ..._partiesTab(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabButton(int i, String label, {int badge = 0}) {
    final on = _tab == i;
    return InkWell(
      onTap: () {
        setState(() {
          _tab = i;
          _flash = null;
        });
        // (the kept copy shows at once; checked once for changes, then only
        // on request)
        if (_checked.add(i)) unawaited(i == 1 ? _loadStats() : _loadReports());
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: on ? _Mod.safe : Colors.transparent, width: 2)),
        ),
        child: Row(
          children: [
            Text(
              label,
              style: TextStyle(
                fontFamily: 'Manual',
                fontWeight: FontWeight.w700,
                fontSize: 16,
                color: on ? _Mod.ink : _Mod.muted,
              ),
            ),
            if (badge > 0)
              Container(
                margin: const EdgeInsets.only(left: 6),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                decoration: BoxDecoration(color: _Mod.safe, borderRadius: BorderRadius.circular(99)),
                child: Text(
                  '$badge',
                  style: const TextStyle(color: _Mod.safeInk, fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _note(String t, {bool bad = false, bool good = false}) => Container(
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
    decoration: BoxDecoration(
      color: good ? const Color(0xFF16261A) : _Mod.night,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: bad ? _Mod.danger : (good ? const Color(0x664CAF50) : const Color(0x55F2C14E)),
      ),
    ),
    child: Text(
      t,
      style: TextStyle(
        fontFamily: 'Manual',
        fontSize: 14,
        color: bad ? _Mod.danger : (good ? _Mod.good : _Mod.safe),
      ),
    ),
  );

  /// Tiles two across (four in a row on a wide screen), as the website's.
  Widget _tiles(List<(String, String, bool)> list) => LayoutBuilder(
    builder: (context, box) {
      final across = box.maxWidth > 560 ? 4 : 2;
      final w = (box.maxWidth - 10 * (across - 1)) / across;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final (v, l, bad) in list)
            Container(
              width: w,
              padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
              decoration: BoxDecoration(
                color: _Mod.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _Mod.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    v,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Dial',
                      fontSize: 25,
                      height: 1.1,
                      color: bad ? _Mod.danger : _Mod.ink,
                    ),
                  ),
                  Text(
                    l,
                    style: const TextStyle(fontFamily: 'Manual', fontSize: 13, color: _Mod.muted),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );

  // ---- Reports ---------------------------------------------------------------------

  List<Widget> _reportsTab() {
    final list = _reports ?? const <ModReport>[];
    final overdue = list.where((r) => r.due.isNegative).length;
    return [
      const Text('Reported photos', style: _Mod.h1),
      const SizedBox(height: 6),
      const Text(
        "A reported photo is hidden from whoever reported it straight away, and from everyone once a host or two "
        "guests report it. It waits here, kept past the cleanup, until it's been looked at. Apple expects action "
        'within a day.',
        style: _Mod.lede,
      ),
      const SizedBox(height: 18),
      _tiles([
        ('${list.length}', 'waiting', false),
        ('$overdue', 'past a day', overdue > 0),
        (list.isEmpty ? '—' : _ago(list.first.at).replaceAll(' ago', ''), 'oldest', false),
        (
          '${list.where((r) => r.seenBy.startsWith('Hidden for everyone')).length}',
          'hidden for everyone',
          false,
        ),
      ]),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              style: _outline(_Mod.ink),
              onPressed: () => unawaited(_test()),
              child: const Text('Send a test report'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(
              style: _outline(_Mod.ink),
              onPressed: () => unawaited(_alerts()),
              child: const Text('Alerts (ntfy)'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 18),
      if (list.isEmpty)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 18),
          decoration: BoxDecoration(
            color: _Mod.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _Mod.line),
          ),
          child: const Column(
            children: [
              Text(
                'Nothing waiting',
                style: TextStyle(fontFamily: 'Manual', fontSize: 17, color: _Mod.ink),
              ),
              SizedBox(height: 4),
              Text(
                'New reports show up here and on the moderator phones.',
                textAlign: TextAlign.center,
                style: _Mod.lede,
              ),
            ],
          ),
        )
      else
        for (final r in list) _card(r),
      const SizedBox(height: 10),
      const Text(
        'Keep: back for everyone, unless a host hid it. Remove: deleted for good, files and all. Remove + take them '
        'out: also takes the person out of that party. Test reports are marked TEST and clear the same way. Tap a '
        'photo to see it full size.',
        style: TextStyle(fontFamily: 'Manual', fontSize: 13, color: _Mod.muted, height: 1.4),
      ),
    ];
  }

  ButtonStyle _outline(Color c) => OutlinedButton.styleFrom(
    foregroundColor: c,
    side: BorderSide(color: c == _Mod.danger ? const Color(0x66FF6B66) : _Mod.line),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
    textStyle: const TextStyle(fontFamily: 'Manual', fontWeight: FontWeight.w700, fontSize: 15),
  );

  Widget _card(ModReport r) {
    final busy = _deciding.contains(r.photo);
    final over = r.due.isNegative;
    final soon = !over && r.due < const Duration(hours: 4);
    final dueText = over
        ? 'overdue'
        : r.due.inHours > 0
        ? '${r.due.inHours} h ${r.due.inMinutes % 60} min left'
        : '${r.due.inMinutes} min left';
    final facts = <(String, String)>[
      ('Taken by', '${r.by}${r.byRemoved ? ' (taken out of the party)' : ''}'),
      (
        'Reports',
        '${r.reports}${r.byHost ? ' · a host or co-host reported it' : (r.reports >= 2 ? ' · two or more guests' : ' · one guest')}',
      ),
      if (r.seenBy.isNotEmpty) ('Who sees it', r.seenBy),
      ('First reported', _ago(r.at)),
      if (r.takenAt != null) ('Taken', _when(r.takenAt!)),
      if (r.byWaiting > 1) ('Same person', '${r.byWaiting} of their photos are waiting here'),
    ];
    final chipLit = r.tone == 'lit', chipTest = r.tone == 'test';
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _Mod.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: over ? _Mod.danger : (soon ? const Color(0x88F2C14E) : _Mod.line),
          width: over ? 1.6 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: () => _view(r),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 104,
                    height: 104,
                    child: ColoredBox(
                      color: Colors.black,
                      child: Image(
                        image: PartyPicture.providerOf(r.picture, thumb: true),
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, color: _Mod.muted),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            color: chipLit
                                ? _Mod.safe
                                : (chipTest ? Colors.transparent : const Color(0x1AFFFFFF)),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(
                              color: chipLit
                                  ? _Mod.safe
                                  : (chipTest ? const Color(0x88F2C14E) : const Color(0x40FFFFFF)),
                            ),
                          ),
                          child: Text(
                            r.state.toUpperCase(),
                            style: TextStyle(
                              fontFamily: 'Dial',
                              fontSize: 11,
                              letterSpacing: 1.6,
                              color: chipLit ? _Mod.safeInk : (chipTest ? _Mod.safe : _Mod.ink),
                            ),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          dueText,
                          style: TextStyle(
                            fontFamily: 'Manual',
                            fontSize: 12.5,
                            fontWeight: over ? FontWeight.w700 : FontWeight.w500,
                            color: over ? _Mod.danger : (soon ? _Mod.safe : _Mod.muted),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text.rich(
                      TextSpan(
                        text: r.party,
                        style: _Mod.h2,
                        children: [
                          if (r.code != null)
                            TextSpan(
                              text: '  ${r.code}',
                              style: const TextStyle(
                                fontFamily: 'Dial',
                                fontSize: 13,
                                letterSpacing: 1.5,
                                color: _Mod.muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final (k, v) in facts)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 108,
                    child: Text(
                      k,
                      style: const TextStyle(fontFamily: 'Manual', fontSize: 14, color: _Mod.muted),
                    ),
                  ),
                  Expanded(child: Text(v, style: _Mod.body)),
                ],
              ),
            ),
          const Divider(color: _Mod.line, height: 22),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: _Mod.safe,
                    foregroundColor: _Mod.safeInk,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    textStyle: const TextStyle(
                      fontFamily: 'Manual',
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  onPressed: busy ? null : () => unawaited(_decide(r, 'keep')),
                  child: const Text('Keep'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  style: _outline(_Mod.danger),
                  onPressed: busy ? null : () => unawaited(_decide(r, 'remove')),
                  child: const Text('Remove'),
                ),
              ),
              if (!r.test) ...[
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: OutlinedButton(
                    style: _outline(_Mod.danger),
                    onPressed: busy ? null : () => unawaited(_decide(r, 'block')),
                    child: const Text('Remove + take out', maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  // ---- Parties ---------------------------------------------------------------------

  List<Widget> _partiesTab() {
    final st = _stats;
    if (st == null) {
      return [_note("The server's numbers didn't come through. Pull down to try again.", bad: true)];
    }
    Map<String, Object?> m(String k) => ((st[k] as Map?) ?? const {}).cast<String, Object?>();
    num n(Map<String, Object?> g, String k) => (g[k] as num?) ?? 0;
    String dash(num v) => v == 0 ? '—' : (v % 1 == 0 ? '${v.toInt()}' : v.toStringAsFixed(1));
    final p = m('parties'), h = m('people'), f = m('photos'), s = m('storage'), c = m('cleanup');
    final photosBytes = n(s, 'photosBytes'), photosLimit = n(s, 'photosLimit');
    final dbBytes = n(s, 'dbBytes'), dbLimit = n(s, 'dbLimit');
    final share = [
      photosLimit > 0 ? photosBytes / photosLimit : 0,
      dbLimit > 0 ? dbBytes / dbLimit : 0,
    ].reduce((a, b) => a > b ? a : b);
    final perDay = n(f, 'day') * n(f, 'avgBytes') * 1.1;
    final daysLeft = perDay > 0 ? ((photosLimit - photosBytes) / perDay).floor() : null;
    final last = (c['last'] as num?)?.toInt();
    return [
      const Text('The server', style: _Mod.h1),
      const SizedBox(height: 6),
      Text(
        'Counted ${(st['at'] as num?) == null ? 'just now' : _ago(DateTime.fromMillisecondsSinceEpoch((st['at']! as num).toInt()))} '
        "(once an hour, or with Recount). Counts and sizes only: nothing here says who anyone is. Requests per day "
        "are in Cloudflare's dashboard (Workers > darkroom-site > Metrics; the free plan allows 100,000 a day).",
        style: _Mod.lede,
      ),
      const SizedBox(height: 16),
      if (share >= 0.75)
        _note(
          "Storage is ${(share * 100).round()}% of the free plan: time to look at Cloudflare's paid plan (R2 is about "
          r'$0.015 per GB a month).',
        )
      else
        _note(
          'Well within the free plans.${daysLeft == null ? '' : " At today's pace the photo storage lasts about "
                    "${daysLeft > 3650 ? 'ten years or more' : '$daysLeft days'} (photos also go 30 days after "
                    'their reveal).'}',
          good: true,
        ),
      const Text('PARTIES', style: _Mod.sec),
      const SizedBox(height: 8),
      _tiles([
        (dash(n(p, 'live')), 'on now', false),
        (dash(n(p, 'upcoming')), 'coming up', false),
        (dash(n(p, 'standby')), 'in standby', false),
        (dash(n(p, 'total')), 'on the server', false),
        (dash(n(p, 'waitingReveal')), 'over, still face down', false),
        (dash(n(p, 'revealed')), 'revealed, kept 30 days', false),
        (dash(n(p, 'madeDay')), 'started today', false),
        (dash(n(p, 'madeWeek')), 'started this week', false),
      ]),
      const SizedBox(height: 22),
      const Text('PEOPLE', style: _Mod.sec),
      const SizedBox(height: 8),
      _tiles([
        (dash(n(h, 'liveNow')), 'phones at a party now', false),
        (dash(n(h, 'phones')), 'phones in any party', false),
        (dash(n(p, 'avgGuests')), 'guests per party (2+)', false),
        (dash(n(p, 'biggest')), 'biggest party', false),
      ]),
      const SizedBox(height: 22),
      const Text('PHOTOS', style: _Mod.sec),
      const SizedBox(height: 8),
      _tiles([
        (dash(n(f, 'stored')), 'stored', false),
        (dash(n(f, 'perParty')), 'per party with photos', false),
        (n(f, 'avgBytes') == 0 ? '—' : _bytes(n(f, 'avgBytes')), 'average photo', false),
        (dash(n(f, 'most')), 'most in one party', false),
        (dash(n(f, 'hour')), 'sent in the last hour', false),
        (dash(n(f, 'day')), 'sent today', false),
        (dash(n(h, 'blocks')), 'blocks', false),
        (dash(n(h, 'moderators')), 'moderator phones', false),
      ]),
      const SizedBox(height: 22),
      const Text('STORAGE (FREE PLANS)', style: _Mod.sec),
      const SizedBox(height: 8),
      _meter('Photos (R2)', photosBytes, photosLimit),
      _meter('Database (D1)', dbBytes, dbLimit),
      const SizedBox(height: 22),
      const Text('TOOLS', style: _Mod.sec),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton(
            style: _outline(_Mod.ink),
            onPressed: _working ? null : () => unawaited(_loadStats(fresh: true)),
            child: const Text('Recount'),
          ),
          OutlinedButton(
            style: _outline(_Mod.ink),
            onPressed: _working ? null : () => unawaited(_tool('cleanup')),
            child: const Text('Run cleanup now'),
          ),
          OutlinedButton(
            style: _outline(_Mod.ink),
            onPressed: _working ? null : () => unawaited(_tool('ping')),
            child: const Text('Send a test alert'),
          ),
          OutlinedButton(
            style: _outline(_Mod.danger),
            onPressed: _working
                ? null
                : () => unawaited(_tool('tests', ask: 'Remove every test party and test report?')),
            child: const Text('Remove test data'),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              autocorrect: false,
              style: const TextStyle(fontFamily: 'Manual', color: _Mod.ink, letterSpacing: 1.5),
              onSubmitted: (_) => unawaited(_lookUp()),
              decoration: InputDecoration(
                hintText: 'Party code',
                hintStyle: const TextStyle(color: _Mod.muted),
                filled: true,
                fillColor: _Mod.card,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: _Mod.line),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: _Mod.safe),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            style: _outline(_Mod.ink),
            onPressed: _working ? null : () => unawaited(_lookUp()),
            child: const Text('Look up'),
          ),
        ],
      ),
      if (_party case final party?) ...[
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _Mod.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _Mod.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text.rich(
                TextSpan(
                  text: '${party['name']}',
                  style: _Mod.h2,
                  children: [
                    TextSpan(
                      text: '  ${party['code']}',
                      style: const TextStyle(
                        fontFamily: 'Dial',
                        fontSize: 13,
                        letterSpacing: 1.5,
                        color: _Mod.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${party['state']} · ${party['guests']} guest${party['guests'] == 1 ? '' : 's'} · '
                '${party['photos']} photo${party['photos'] == 1 ? '' : 's'} (${_bytes((party['bytes'] as num?) ?? 0)})'
                '${(party['reports'] as num? ?? 0) > 0 ? ' · ${party['reports']} report(s) waiting' : ''}',
                style: _Mod.body,
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                style: _outline(_Mod.danger),
                onPressed: _working
                    ? null
                    : () => unawaited(
                        _tool(
                          'delete',
                          code: party['code'] as String?,
                          ask: 'Delete "${party['name']}" and everything in it, for good?',
                        ),
                      ),
                child: const Text('Delete this party'),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 14),
      Text(
        'Cleanup runs hourly${last == null ? '' : '; last ${_ago(DateTime.fromMillisecondsSinceEpoch(last))}, '
                  '${n(c, 'removed')} ${n(c, 'removed') == 1 ? 'party' : 'parties'} removed'}. Parties nobody else '
        "joined and nothing was shot in go as soon as they're over; the rest 30 days after their photos are revealed.",
        style: const TextStyle(fontFamily: 'Manual', fontSize: 13, color: _Mod.muted, height: 1.4),
      ),
    ];
  }

  Widget _meter(String label, num used, num limit) {
    final pct = limit > 0 ? (used / limit).clamp(0.0, 1.0).toDouble() : 0.0;
    final warn = pct >= 0.75;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: _Mod.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _Mod.line),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Text(label, style: _Mod.body),
              const Spacer(),
              Text(
                '${_bytes(used)} of ${_bytes(limit)} · ${pct < 0.01 && used > 0 ? '<1' : (pct * 100).round()}%',
                style: const TextStyle(fontFamily: 'Manual', fontSize: 13.5, color: _Mod.muted),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: used > 0 ? pct.clamp(0.01, 1.0) : 0,
              minHeight: 8,
              backgroundColor: const Color(0x14FFFFFF),
              color: warn ? _Mod.danger : _Mod.safe,
            ),
          ),
        ],
      ),
    );
  }
}

/// "1.2 GB"
String _bytes(num n) {
  const g = 1024 * 1024 * 1024, m = 1024 * 1024;
  if (n >= g) return '${(n / g).toStringAsFixed(n >= 10 * g ? 0 : 1)} GB';
  if (n >= m) return '${(n / m).toStringAsFixed(n >= 100 * m ? 0 : 1)} MB';
  if (n >= 1024) return '${(n / 1024).round()} KB';
  return '${n.toInt()} B';
}

/// "2026-12-02 04:43"
String _when(DateTime t) =>
    '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} '
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// "just now", "12 min ago", "3 h ago", "2 days ago" (as the website).
String _ago(DateTime t) {
  final m = DateTime.now().difference(t).inMinutes;
  if (m < 1) return 'just now';
  if (m < 60) return '$m min ago';
  final h = m ~/ 60;
  return h < 48 ? '$h h ago' : '${h ~/ 24} days ago';
}
