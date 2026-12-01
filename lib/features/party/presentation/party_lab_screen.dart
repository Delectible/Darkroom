import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/navigation/back_to_camera.dart';

import '../../../core/providers.dart';
import '../../camera/application/camera_ui_state.dart' show PrefKeys;
import '../application/fake_party_server.dart';
import '../application/party_api.dart';
import '../application/party_state.dart';
import '../application/party_uploader.dart';
import '../domain/party_event.dart';
import '../domain/party_invite.dart';
import 'party_colors.dart';
import 'party_event_screen.dart' show PartyStyle;
import 'party_home_screen.dart';

/// Party Roll's test lab: plays everyone else while the server doesn't
/// exist yet. Be invited (by a link, a code, or as a fresh install), have
/// guests join and shoot, be made co-host or removed, move the clock to the
/// end, the reveal or the deletion, and make the network slow, flaky or
/// gone. With the Debug preview switch on.
class PartyLabScreen extends ConsumerStatefulWidget {
  const PartyLabScreen({super.key});

  static Route<void> route() => MaterialPageRoute<void>(builder: (_) => const PartyLabScreen());

  @override
  ConsumerState<PartyLabScreen> createState() => _PartyLabScreenState();
}

class _PartyLabScreenState extends ConsumerState<PartyLabScreen> {
  String? _invite;
  bool _busy = false;

  FakePartyServer? get _server {
    final api = ref.read(partyApiProvider);
    return api is FakePartyServer ? api : null;
  }

  void _note(String text) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 3)));

  /// Runs a lab step, then brings the event in hand up to date.
  Future<void> _do(String done, Future<void> Function(FakePartyServer s) f) async {
    final s = _server;
    if (s == null || _busy) return;
    setState(() => _busy = true);
    try {
      await f(s);
      final e = ref.read(partyProvider).active;
      if (e != null) {
        // (the lab's own reading, past the pretend network)
        final net = s.network;
        await s.setNetwork(FakeNetwork.normal);
        try {
          ref.read(partyProvider.notifier).update(await s.refresh(e));
        } finally {
          await s.setNetwork(net);
        }
      }
      if (mounted) _note(done);
    } catch (e) {
      if (mounted) _note('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _server;
    final party = ref.watch(partyProvider);
    final e = party.active;
    final now = DateTime.now();
    if (s == null) {
      return const Scaffold(
        backgroundColor: PartyStyle.bg,
        body: Center(child: Text('The real server is in use: no test lab.', style: PartyStyle.body)),
      );
    }
    return Scaffold(
      backgroundColor: PartyStyle.bg,
      appBar: AppBar(
        backgroundColor: PartyStyle.bg,
        foregroundColor: PartyStyle.ink,
        elevation: 0,
        title: const Text('Party Roll test lab', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
          children: [
            const Text(
              "There's no server yet: this phone plays it, and this page plays everyone else. "
              'Nothing leaves the phone.',
              style: PartyStyle.body,
            ),
            const _Head('1 · Be a guest'),
            const Text(
              'An event hosted by Maya, already running with guests and photos.',
              style: PartyStyle.body,
            ),
            const SizedBox(height: 8),
            _Btn('Get invited (photos the morning after)', () async {
              final code = await s.inviteFromSomeoneElse();
              setState(() => _invite = code);
              _note('Invited. Now open it one of the ways below.');
            }),
            _Btn('Get invited (photos appear as they develop)', () async {
              final code = await s.inviteFromSomeoneElse(reveal: PartyReveal.instant);
              setState(() => _invite = code);
              _note('Invited. Now open it one of the ways below.');
            }),
            _Btn('Get invited (opens in 2 minutes)', () async {
              final code = await s.inviteFromSomeoneElse(startsIn: const Duration(minutes: 2));
              setState(() => _invite = code);
              _note('Invited. Join it, then wait for the opening reminder.');
            }),
            if (_invite != null) ...[
              const SizedBox(height: 6),
              Text('Invite code ${PartyInvite.display(_invite!)}', style: PartyStyle.label),
              const SizedBox(height: 6),
              _Btn('Tap the invite link (as from a message or the QR)', () async {
                final code = _invite!;
                await ref.read(partyProvider.notifier).remember(code);
                if (!context.mounted) return;
                backToCamera(context);
                ref.read(pendingRouteProvider.notifier).request('party:$code');
              }),
              _Btn('Type the code (copied: paste it on the Party Roll page)', () async {
                await Clipboard.setData(ClipboardData(text: PartyInvite.display(_invite!)));
                if (context.mounted) unawaited(Navigator.of(context).push(PartyHomeScreen.route()));
              }),
              _Btn('A new phone: install from the invite', () async {
                await ref.read(partyProvider.notifier).remember(_invite!);
                await ref.read(sharedPrefsProvider).setBool(PrefKeys.onboarded, false);
                if (!context.mounted) return;
                await showDialog<void>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Now close Darkroom'),
                    content: const Text(
                      'Swipe Darkroom away and open it again: it starts like a fresh install opened from the '
                      "invite, with the join screen in place of the tour. Your prints and settings stay.",
                    ),
                    actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
                  ),
                );
              }),
            ],
            const _Head('2 · The network'),
            RadioGroup<FakeNetwork>(
              groupValue: s.network,
              onChanged: (v) async {
                await s.setNetwork(v!);
                setState(() {});
                if (v == FakeNetwork.normal) PartyUploader.kick();
              },
              child: Column(
                children: [
                  for (final n in FakeNetwork.values)
                    RadioListTile<FakeNetwork>(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: n,
                      activeColor: PartyColors.safelight,
                      title: Text(n.label, style: const TextStyle(color: PartyStyle.ink)),
                    ),
                ],
              ),
            ),
            ValueListenableBuilder<int>(
              valueListenable: PartyUploader.unsent,
              builder: (_, n, _) => Text(
                n == 0 ? 'Every shot has been sent.' : '$n ${n == 1 ? 'shot' : 'shots'} waiting to send.',
                style: PartyStyle.body,
              ),
            ),
            const SizedBox(height: 6),
            _Btn(
              'The next 3 uploads drop mid-way',
              () => _do('The next 3 uploads will fail.', (s) => s.failNextUploads(3)),
            ),
            _Btn('Send now', () async {
              PartyUploader.kick();
              _note('Sending what waits.');
            }),
            const _Head('3 · The event in hand'),
            if (e == null)
              const Text(
                'None yet: start one (Party Roll > Start) or get invited above.',
                style: PartyStyle.body,
              )
            else ...[
              Text(e.name, style: PartyStyle.label),
              Text(
                '${e.role == PartyRole.host
                    ? 'You host it'
                    : e.role == PartyRole.cohost
                    ? "You're a co-host"
                    : "You're a guest"}'
                ' · ${e.liveAt(now)
                    ? 'running'
                    : e.revealedAt(now)
                    ? 'developed'
                    : 'ended, developing'}'
                '${e.removed ? ' · you were removed' : ''}',
                style: PartyStyle.body,
              ),
              const SizedBox(height: 8),
              const _Sub('Other people'),
              _Btn('5 people join', () => _do('5 people joined.', (s) => s.addGuests(e.code, 5))),
              _Btn('They take 12 photos', () => _do('12 more photos.', (s) => s.guestsShoot(e.code, 12))),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeThumbColor: PartyColors.safelight,
                value: FakePartyServer.liveCode == e.code,
                onChanged: (on) => setState(() => s.shootLive(on ? e.code : null)),
                title: const Text(
                  'They keep shooting (a photo every 4 s)',
                  style: TextStyle(color: PartyStyle.ink),
                ),
              ),
              if (e.role != PartyRole.host) ...[
                const _Sub('The host'),
                if (e.role == PartyRole.guest)
                  _Btn(
                    'Makes you a co-host',
                    () => _do("You're a co-host.", (s) => s.setMyRole(e.code, PartyRole.cohost)),
                  )
                else
                  _Btn(
                    'Makes you a guest again',
                    () => _do("You're a guest.", (s) => s.setMyRole(e.code, PartyRole.guest)),
                  ),
                _Btn(
                  'Removes you from the event',
                  () => _do('A host removed you.', (s) => s.removeMe(e.code)),
                ),
                _Btn(
                  e.joiningOpen ? 'Closes joining' : 'Opens joining',
                  () => _do('Done.', (s) => s.setJoiningOpen(e.code, !e.joiningOpen)),
                ),
              ],
              const _Sub('The clock'),
              _Btn('The event ends now', () => _do('It has ended.', (s) => s.endNow(e.code))),
              _Btn('Jump to the reveal', () => _do('The photos are out.', (s) => s.revealNow(e.code))),
              _Btn(
                'Jump past the 30 days (photos deleted)',
                () => _do('Its photos are gone.', (s) => s.expire(e.code)),
              ),
              _Btn('Back to running (6 more hours)', () => _do('Running again.', (s) => s.reopen(e.code))),
            ],
            const _Head('4 · Start over'),
            _Btn('Clear every test event', () async {
              s.shootLive(null);
              await s.wipe();
              for (final x in [...ref.read(partyProvider).events]) {
                await ref.read(partyProvider.notifier).forget(x.id);
              }
              await ref.read(partyProvider.notifier).forgetInvite();
              setState(() => _invite = null);
              _note('All clear.');
            }, danger: true),
          ],
        ),
      ),
    );
  }
}

class _Head extends StatelessWidget {
  const _Head(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 6),
    child: Text(text.toUpperCase(), style: PartyStyle.eyebrow),
  );
}

class _Sub extends StatelessWidget {
  const _Sub(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 4),
    child: Text(text, style: PartyStyle.label.copyWith(fontSize: 14)),
  );
}

class _Btn extends StatelessWidget {
  const _Btn(this.label, this.onTap, {this.danger = false});

  final String label;
  final Future<void> Function() onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: OutlinedButton(
      style: PartyStyle.outline.copyWith(
        alignment: Alignment.centerLeft,
        foregroundColor: danger ? const WidgetStatePropertyAll(Color(0xFFFF8A85)) : null,
      ),
      onPressed: () => unawaited(onTap()),
      child: Text(label),
    ),
  );
}
