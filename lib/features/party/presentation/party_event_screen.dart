import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/providers.dart';
import '../../cameras/domain/camera_catalog.dart';
import '../application/party_api.dart';
import '../application/party_state.dart';
import '../application/party_uploader.dart';
import '../domain/party_event.dart';
import '../domain/party_invite.dart';
import 'party_board_screen.dart';
import 'party_colors.dart';
import 'party_lab_screen.dart';
import 'party_qr.dart';
import 'party_viewfinder.dart' show partyStatusLine;

/// Shared look for the Party Roll screens.
abstract final class PartyStyle {
  static const bg = Color(0xFF111318);
  static const card = Color(0xFF1B1E25);
  static const line = Color(0xFF262A33);
  static const ink = Color(0xFFF2F2F4);
  static const muted = Color(0xFF9AA0AB);
  static const coral = Color(0xFFFF5A55);

  static const eyebrow = TextStyle(
    color: PartyColors.safelight,
    fontWeight: FontWeight.w800,
    fontSize: 11,
    letterSpacing: 1.2,
  );
  static const title = TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 26, height: 1.1);
  static const body = TextStyle(color: muted, fontSize: 14, height: 1.35);
  static const label = TextStyle(color: ink, fontWeight: FontWeight.w700, fontSize: 15);

  static ButtonStyle yellow = FilledButton.styleFrom(
    backgroundColor: PartyColors.safelight,
    foregroundColor: PartyColors.ink,
    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  );
  static ButtonStyle outline = OutlinedButton.styleFrom(
    foregroundColor: ink,
    side: const BorderSide(color: line),
    padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  );
}

/// One event, everything about it: in or out, the invite (QR, link, code),
/// the rolls, your shots, and for the host and co-hosts the guests and the
/// controls. From the camera's chip, the Corkboard and Darkroom 98.
class PartyEventScreen extends ConsumerStatefulWidget {
  const PartyEventScreen({super.key});

  static Route<void> route() => MaterialPageRoute<void>(builder: (_) => const PartyEventScreen());

  @override
  ConsumerState<PartyEventScreen> createState() => _PartyEventScreenState();
}

class _PartyEventScreenState extends ConsumerState<PartyEventScreen> {
  Future<List<PartyGuest>>? _guests;
  int _mine = 0;
  bool _busy = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    // (what others do shows within a few seconds: guests, roles, the reveal)
    _poll = Timer.periodic(const Duration(seconds: 8), (_) => unawaited(_refresh()));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final e = ref.read(partyProvider).active;
    if (e == null) return;
    try {
      final fresh = await ref.read(partyApiProvider).refresh(e);
      ref.read(partyProvider.notifier).update(fresh);
    } catch (_) {
      // (offline: the saved copy shows)
    }
    final now = ref.read(partyProvider).active;
    var mine = 0;
    try {
      mine = await ref.read(partyShotsProvider).countFor(e.id);
    } catch (_) {
      // (no database: none counted)
    }
    if (!mounted) return;
    setState(() {
      _mine = mine;
      if (now != null && now.role.moderates) _guests = ref.read(partyApiProvider).guests(now);
    });
  }

  Future<void> _act(Future<void> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
    } on PartyApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(partyProvider);
    final e = s.active;
    final now = DateTime.now();
    return Scaffold(
      backgroundColor: PartyStyle.bg,
      appBar: AppBar(
        backgroundColor: PartyStyle.bg,
        foregroundColor: PartyStyle.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: e == null
          ? const Center(child: Text('No Party Roll here.', style: PartyStyle.body))
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                children: [
                  const Text('DARKROOM PARTY ROLL', style: PartyStyle.eyebrow),
                  const SizedBox(height: 4),
                  Text(e.name, style: PartyStyle.title),
                  const SizedBox(height: 6),
                  Text(partyStatusLine(e, now), style: PartyStyle.body),
                  Text(
                    'Hosted by ${e.hostName}${e.guests > 0 ? ' · ${e.guests} ${e.guests == 1 ? 'person' : 'people'}' : ''}',
                    style: PartyStyle.body,
                  ),
                  const SizedBox(height: 18),
                  _InOut(event: e, shooting: s.shooting),
                  const SizedBox(height: 22),
                  _Rolls(event: e),
                  if (e.liveAt(now) && !e.removed && (e.role.moderates || e.joiningOpen)) ...[
                    const SizedBox(height: 22),
                    _Invite(event: e),
                  ],
                  const SizedBox(height: 22),
                  _Section(
                    title: 'The photos',
                    child: e.reveal == PartyReveal.morningAfter && !e.revealedAt(now)
                        ? Text(
                            '${e.shots > 0 ? '${e.shots} so far, f' : 'F'}ace down until the reveal. Everyone sees them at once.',
                            style: PartyStyle.body,
                          )
                        : FilledButton.icon(
                            style: PartyStyle.yellow,
                            icon: const Icon(Icons.photo_library_outlined, size: 18),
                            label: Text(e.shots > 0 ? 'See the photos (${e.shots})' : 'See the photos'),
                            onPressed: () => unawaited(Navigator.of(context).push(PartyBoardScreen.route())),
                          ),
                  ),
                  const SizedBox(height: 22),
                  _Section(
                    title: 'Your shots',
                    child: ValueListenableBuilder<int>(
                      valueListenable: PartyUploader.unsent,
                      builder: (_, unsent, _) => Text(
                        [
                          '$_mine taken on this phone',
                          if (unsent > 0) '$unsent waiting to send (they go by themselves)',
                          if (!e.revealedAt(now)) 'Nobody sees them until the reveal, you included',
                        ].join(' · '),
                        style: PartyStyle.body,
                      ),
                    ),
                  ),
                  if (e.role.moderates) ...[
                    const SizedBox(height: 22),
                    _Guests(event: e, guests: _guests, onChanged: _refresh, act: _act),
                    const SizedBox(height: 22),
                    _HostTools(event: e, busy: _busy, act: _act),
                  ],
                  if (ref.watch(partyEnabledProvider)) ...[
                    const SizedBox(height: 22),
                    TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: PartyColors.safelight),
                      icon: const Icon(Icons.science_outlined, size: 18),
                      label: const Text('Test lab (pretend guests, the clock, the network)'),
                      onPressed: () async {
                        await Navigator.of(context).push(PartyLabScreen.route());
                        await _refresh();
                      },
                    ),
                  ],
                  if (!e.liveAt(now)) ...[
                    const SizedBox(height: 28),
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: PartyStyle.muted),
                      onPressed: () async {
                        await ref.read(partyProvider.notifier).forget(e.id);
                        if (context.mounted) Navigator.of(context).maybePop();
                      },
                      child: const Text('Remove from this phone'),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: PartyStyle.label),
        const SizedBox(height: 8),
        child,
      ],
    );
  }
}

/// In or out, with the one button that changes it.
class _InOut extends ConsumerWidget {
  const _InOut({required this.event, required this.shooting});

  final PartyEvent event;
  final bool shooting;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final party = ref.read(partyProvider.notifier);
    if (event.removed) {
      return const _Banner(text: 'A host took you out of this event.', tone: _Tone.quiet);
    }
    if (!event.liveAt(now)) {
      return _Banner(
        text: event.revealedAt(now)
            ? 'The photos have developed.'
            : 'This event has ended. The photos are developing.',
        tone: _Tone.quiet,
      );
    }
    if (shooting) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Banner(text: "You're in: your shots go to this event.", tone: _Tone.yellow),
          const SizedBox(height: 10),
          OutlinedButton(
            style: PartyStyle.outline,
            onPressed: () async {
              await party.stepOut();
              if (context.mounted) Navigator.of(context).maybePop();
            },
            child: const Text('Step out (shoot for yourself)'),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Banner(text: "You've stepped out: your shots are your own.", tone: _Tone.quiet),
        const SizedBox(height: 10),
        FilledButton(
          style: PartyStyle.yellow,
          onPressed: () async {
            await party.shootIn();
            if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
          },
          child: const Text('Rejoin and shoot'),
        ),
      ],
    );
  }
}

enum _Tone { yellow, quiet }

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.tone});

  final String text;
  final _Tone tone;

  @override
  Widget build(BuildContext context) {
    final yellow = tone == _Tone.yellow;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: yellow ? PartyColors.night : PartyStyle.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: yellow ? PartyColors.safelight : PartyStyle.line, width: yellow ? 1.5 : 1),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: yellow ? PartyColors.safelight : PartyStyle.ink,
          fontWeight: FontWeight.w700,
          fontSize: 14.5,
        ),
      ),
    );
  }
}

class _Rolls extends StatelessWidget {
  const _Rolls({required this.event});

  final PartyEvent event;

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: 'The rolls',
      child: Row(
        children: [
          for (final id in event.knownRolls) ...[
            Expanded(child: PartyRollTile(id: id)),
            if (id != event.knownRolls.last) const SizedBox(width: 8),
          ],
          for (var i = event.knownRolls.length; i < PartyEvent.maxRolls; i++) ...[
            const SizedBox(width: 8),
            const Expanded(child: SizedBox()),
          ],
        ],
      ),
    );
  }
}

/// A film stock as a small box-coloured tile.
class PartyRollTile extends StatelessWidget {
  const PartyRollTile({super.key, required this.id, this.selected = false, this.onTap});

  final String id;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final spec = CameraCatalog.byId(id);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
        decoration: BoxDecoration(
          color: PartyStyle.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? PartyColors.safelight : PartyStyle.line,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            SizedBox(height: 46, child: Image.asset(spec.artwork, fit: BoxFit.contain, cacheHeight: 140)),
            const SizedBox(height: 6),
            Text(
              spec.name,
              maxLines: 2,
              textAlign: TextAlign.center,
              style: const TextStyle(color: PartyStyle.ink, fontWeight: FontWeight.w600, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

/// The QR, the link to share, the code to read out.
class _Invite extends StatelessWidget {
  const _Invite({required this.event});

  final PartyEvent event;

  @override
  Widget build(BuildContext context) {
    final link = event.link;
    return _Section(
      title: 'Invite people',
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: PartyStyle.card, borderRadius: BorderRadius.circular(14)),
        child: Column(
          children: [
            PartyQr(data: link, size: 200),
            const SizedBox(height: 10),
            const Text('Scan with any phone camera', style: PartyStyle.body),
            const SizedBox(height: 12),
            SelectableText(link, style: const TextStyle(color: PartyStyle.ink, fontSize: 13)),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: PartyStyle.yellow,
                    icon: const Icon(Icons.ios_share, size: 18),
                    label: const Text('Share link'),
                    onPressed: () => unawaited(
                      SharePlus.instance.share(
                        ShareParams(
                          text: 'Join ${event.name} on Darkroom Party Roll: $link',
                          subject: event.name,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: PartyStyle.outline,
                    icon: const Icon(Icons.copy, size: 18),
                    label: const Text('Copy'),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: link));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(const SnackBar(content: Text('Link copied')));
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text.rich(
              TextSpan(
                text: 'Or type the code ',
                style: PartyStyle.body,
                children: [
                  TextSpan(
                    text: PartyInvite.display(event.code),
                    style: const TextStyle(
                      color: PartyStyle.ink,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                    ),
                  ),
                ],
              ),
            ),
            if (!event.joiningOpen) ...[
              const SizedBox(height: 8),
              const Text('Joining is closed: only people already in can come back.', style: PartyStyle.body),
            ],
          ],
        ),
      ),
    );
  }
}

class _Guests extends ConsumerWidget {
  const _Guests({required this.event, required this.guests, required this.onChanged, required this.act});

  final PartyEvent event;
  final Future<List<PartyGuest>>? guests;
  final Future<void> Function() onChanged;
  final Future<void> Function(Future<void> Function()) act;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _Section(
      title: 'Guests',
      child: FutureBuilder<List<PartyGuest>>(
        future: guests,
        builder: (context, snap) {
          final list = snap.data;
          if (list == null) {
            return const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Loading…', style: PartyStyle.body),
            );
          }
          return Column(
            children: [
              for (final g in list)
                _GuestRow(
                  guest: g,
                  event: event,
                  onMenu: (choice) => act(() async {
                    final api = ref.read(partyApiProvider);
                    switch (choice) {
                      case _GuestAction.cohost:
                        await api.setCohost(event, g, on: true);
                      case _GuestAction.uncohost:
                        await api.setCohost(event, g, on: false);
                      case _GuestAction.remove:
                        await api.remove(event, g);
                    }
                  }),
                ),
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Co-hosts can remove photos and people, close joining and end the event. Only the host can remove a co-host.',
                  style: PartyStyle.body,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

enum _GuestAction { cohost, uncohost, remove }

class _GuestRow extends StatelessWidget {
  const _GuestRow({required this.guest, required this.event, required this.onMenu});

  final PartyGuest guest;
  final PartyEvent event;
  final void Function(_GuestAction) onMenu;

  @override
  Widget build(BuildContext context) {
    final g = guest;
    final host = event.role == PartyRole.host;
    // The host can do anything to anyone but themselves; a co-host can't
    // touch the host or another co-host.
    final actions = [
      if (!g.me && g.role == PartyRole.guest) _GuestAction.cohost,
      if (!g.me && g.role == PartyRole.cohost && host) _GuestAction.uncohost,
      if (!g.me && g.role != PartyRole.host && (host || g.role == PartyRole.guest)) _GuestAction.remove,
    ];
    final colors = [0xFFC2553F, 0xFF4E7AC7, 0xFF6AA36F, 0xFFA77BD1, 0xFFC9A14A];
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: PartyStyle.line)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: Color(colors[g.name.hashCode.abs() % colors.length]),
            child: Text(
              g.name.isEmpty ? '?' : g.name.characters.first.toUpperCase(),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${g.name}${g.me ? ' (you)' : ''} · ${g.shots} ${g.shots == 1 ? 'shot' : 'shots'}',
              style: const TextStyle(color: PartyStyle.ink, fontSize: 14),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (g.role != PartyRole.guest)
            Text(
              g.role == PartyRole.host ? 'HOST' : 'CO-HOST',
              style: const TextStyle(
                color: PartyColors.safelight,
                fontWeight: FontWeight.w800,
                fontSize: 11,
                letterSpacing: .6,
              ),
            ),
          if (actions.isNotEmpty)
            PopupMenuButton<_GuestAction>(
              icon: const Icon(Icons.more_horiz, color: PartyStyle.muted),
              color: const Color(0xFF2E333D),
              onSelected: onMenu,
              itemBuilder: (_) => [
                for (final a in actions)
                  PopupMenuItem(
                    value: a,
                    child: Text(
                      switch (a) {
                        _GuestAction.cohost => 'Make co-host',
                        _GuestAction.uncohost => 'Not a co-host',
                        _GuestAction.remove => 'Remove from event',
                      },
                      style: TextStyle(
                        color: a == _GuestAction.remove ? const Color(0xFFFF8A85) : PartyStyle.ink,
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _HostTools extends ConsumerWidget {
  const _HostTools({required this.event, required this.busy, required this.act});

  final PartyEvent event;
  final bool busy;
  final Future<void> Function(Future<void> Function()) act;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = event.liveAt(DateTime.now());
    if (!live) return const SizedBox.shrink();
    final api = ref.read(partyApiProvider);
    final party = ref.read(partyProvider.notifier);
    return _Section(
      title: 'Event controls',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeThumbColor: PartyColors.safelight,
            title: const Text('Let new people join', style: TextStyle(color: PartyStyle.ink)),
            subtitle: const Text('People already in can always come back', style: PartyStyle.body),
            value: event.joiningOpen,
            onChanged: busy
                ? null
                : (open) => act(() async => party.update(await api.setJoining(event, open: open))),
          ),
          const SizedBox(height: 6),
          OutlinedButton(
            style: PartyStyle.outline,
            onPressed: busy
                ? null
                : () async {
                    final yes = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('End the event now?'),
                        content: const Text('No more shots go in. The photos develop as planned.'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c, false),
                            child: const Text('Keep going'),
                          ),
                          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('End it')),
                        ],
                      ),
                    );
                    if (yes == true) await act(() async => party.update(await api.end(event)));
                  },
            child: const Text('End the event now'),
          ),
        ],
      ),
    );
  }
}
