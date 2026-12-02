import 'dart:async';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/providers.dart';
import '../../camera/application/camera_ui_state.dart' show PrefKeys;
import '../application/http_party_api.dart';
import '../application/party_api.dart';
import 'party_colors.dart';
import 'party_style.dart';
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

/// The moderator's reports: each reported photo big, who took it and where,
/// and Keep / Remove / Remove and take them out. Alerts come by push (ntfy);
/// the review page in a browser still works as a backup.
class ModeratorScreen extends ConsumerStatefulWidget {
  const ModeratorScreen({super.key});

  static Route<void> route() => partyRoute<void>((_) => const ModeratorScreen());

  @override
  ConsumerState<ModeratorScreen> createState() => _ModeratorScreenState();
}

class _ModeratorScreenState extends ConsumerState<ModeratorScreen> {
  List<ModReport>? _reports;
  String? _error;
  final _deciding = <String>{};

  HttpPartyApi get _api => ref.read(partyApiProvider) as HttpPartyApi;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final (topic, list) = await _api.modReports();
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

  void _note(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _decide(ModReport r, String action) async {
    setState(() => _deciding.add(r.photo));
    try {
      await _api.modDecide(r, action);
      if (!mounted) return;
      setState(() => _reports = [...?_reports]..removeWhere((x) => x.photo == r.photo));
      _note(switch (action) {
        'keep' => 'Kept.',
        'remove' => 'Removed for everyone.',
        _ => 'Removed, and ${r.by} is out of the party.',
      });
    } catch (_) {
      if (mounted) _note("That didn't go through. Try again.");
    } finally {
      if (mounted) setState(() => _deciding.remove(r.photo));
    }
  }

  Future<void> _test() async {
    try {
      final bytes = (await rootBundle.load('assets/samples/bridge.jpg')).buffer.asUint8List();
      await _api.modTest(bytes);
      _note('Test report sent. The alert should arrive in a moment.');
      await _load();
    } catch (_) {
      _note("Couldn't send the test report.");
    }
  }

  Future<void> _alerts() async {
    final topic = ref.read(partyModeratorProvider.notifier).topic;
    if (topic == null) return;
    // The ntfy app (free, App Store / Play): opens straight on this topic.
    final app = Uri.parse('ntfy://ntfy.sh/$topic');
    if (!await launchUrl(app, mode: LaunchMode.externalApplication)) {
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

  @override
  Widget build(BuildContext context) {
    final reports = _reports;
    final mq = MediaQuery.of(context);
    final cap = (mq.size.width * mq.devicePixelRatio).round();
    return Scaffold(
      backgroundColor: PartyStyle.bg,
      appBar: AppBar(
        backgroundColor: PartyStyle.bg,
        foregroundColor: PartyStyle.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: const Text('Reports', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () => unawaited(_load()),
          ),
          PopupMenuButton<String>(
            onSelected: (v) => unawaited(v == 'test' ? _test() : (v == 'alerts' ? _alerts() : _leave())),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'test', child: Text('Send a test report')),
              PopupMenuItem(value: 'alerts', child: Text('Set up alerts (ntfy)')),
              PopupMenuItem(value: 'leave', child: Text('Stop being a moderator device')),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_error!, style: const TextStyle(color: PartyStyle.danger)),
              ),
            if (reports == null && _error == null)
              const Padding(
                padding: EdgeInsets.only(top: 80),
                child: Center(child: CircularProgressIndicator(color: PartyColors.safelight)),
              )
            else if (reports != null && reports.isEmpty) ...[
              const SizedBox(height: 60),
              const Icon(Icons.verified_outlined, color: PartyColors.safelight, size: 44),
              const SizedBox(height: 12),
              const Center(child: Text('Nothing to look at', style: PartyStyle.title)),
              const SizedBox(height: 6),
              const Center(child: Text('Every report has been dealt with.', style: PartyStyle.body)),
              const SizedBox(height: 28),
              OutlinedButton.icon(
                style: PartyStyle.outline,
                icon: const Icon(Icons.science_outlined, size: 18),
                label: const Text('Send a test report'),
                onPressed: () => unawaited(_test()),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: PartyStyle.outline,
                icon: const Icon(Icons.notifications_active_outlined, size: 18),
                label: const Text('Set up alerts (ntfy)'),
                onPressed: () => unawaited(_alerts()),
              ),
            ] else if (reports != null)
              for (final r in reports) _card(r, cap),
          ],
        ),
      ),
    );
  }

  Widget _card(ModReport r, int cap) {
    final busy = _deciding.contains(r.photo);
    final late = DateTime.now().difference(r.at) > const Duration(hours: 20);
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: PartyStyle.card,
        borderRadius: BorderRadius.circular(18),
        border: late ? Border.all(color: PartyStyle.danger, width: 1.5) : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 4 / 3,
            child: ColoredBox(
              color: Colors.black,
              child: Image(
                image: PartyPicture.providerOf(r.picture, cap: cap),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) =>
                    const Center(child: Icon(Icons.broken_image_outlined, color: PartyStyle.muted)),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.test ? 'Test report' : '${r.by} at ${r.party}', style: PartyStyle.label),
                const SizedBox(height: 3),
                Text(
                  '${r.reports} report${r.reports == 1 ? '' : 's'}'
                  '${r.byHost ? ' · a host reported it' : ''} · ${_ago(r.at)} · ${r.state}',
                  style: TextStyle(color: late ? PartyStyle.danger : PartyStyle.muted, fontSize: 13),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: PartyStyle.outline,
                    onPressed: busy ? null : () => unawaited(_decide(r, 'keep')),
                    child: const Text('Keep'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: PartyStyle.danger,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: busy ? null : () => unawaited(_decide(r, 'remove')),
                    child: const Text('Remove'),
                  ),
                ),
                if (!r.test) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF7A1F1C),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: busy ? null : () => unawaited(_decide(r, 'block')),
                      child: const Text('Remove + out', maxLines: 1),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "just now", "3h ago", "2d ago".
String _ago(DateTime t) {
  final m = DateTime.now().difference(t).inMinutes;
  if (m < 2) return 'just now';
  if (m < 60) return '${m}m ago';
  if (m < 48 * 60) return '${m ~/ 60}h ago';
  return '${m ~/ (24 * 60)}d ago';
}
