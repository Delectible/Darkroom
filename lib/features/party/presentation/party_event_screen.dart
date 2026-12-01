import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/navigation/back_to_camera.dart';

import 'package:share_plus/share_plus.dart';

import '../application/party_api.dart';
import '../application/party_keep.dart';
import '../application/party_state.dart';
import '../domain/party_event.dart';
import '../domain/party_invite.dart';
import 'party_board_screen.dart';
import 'party_colors.dart';
import 'party_lab_screen.dart';
import 'party_qr.dart';
import 'party_style.dart';
import 'party_text.dart';

export 'party_style.dart';

/// Event Info: one event, in the shape of where it stands.
///
///  * Open: in or out, the plain lines, the cameras, the invite, and for
///    the host and co-hosts the guests and the controls; Leave Event.
///  * Ended: a big countdown to the photos, the numbers, the guest list.
///  * Developed: "Congrats!", the photos, the guest list; Leave Group.
class PartyEventScreen extends ConsumerStatefulWidget {
  const PartyEventScreen({super.key});

  static Route<void> route() => partyRoute<void>((_) => const PartyEventScreen());

  @override
  ConsumerState<PartyEventScreen> createState() => _PartyEventScreenState();
}

class _PartyEventScreenState extends ConsumerState<PartyEventScreen> {
  List<PartyGuest>? _guests;
  Timer? _poll;

  /// Changes made here and not yet confirmed by the server: they show at
  /// once (guest id -> what it'll be: null = removed).
  final _pending = <String, PartyRole?>{};

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    // While it's open and the app is in front: the event every 30 s (the
    // count, the end, being made co-host); the guest list too for hosts,
    // who manage it. Pull down or the refresh button for now.
    _poll = Timer.periodic(const Duration(seconds: 30), (_) {
      final front = WidgetsBinding.instance.lifecycleState;
      if (front != null && front != AppLifecycleState.resumed) return;
      unawaited(_refresh(guests: ref.read(partyProvider).active?.role.moderates ?? false));
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refresh({bool guests = true}) async {
    final e = ref.read(partyProvider).active;
    if (e == null) return;
    final api = ref.read(partyApiProvider);
    try {
      ref.read(partyProvider.notifier).update(await api.refresh(e));
      if (!guests) return;
      final g = await api.guests(e);
      if (mounted) setState(() => _guests = g);
    } catch (_) {
      // (offline: the saved copy shows)
    }
  }

  void _note(String text) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 4)));

  /// Does [change] at once on screen, then on the server; puts it back with
  /// a note if the server says no or doesn't answer in 15 s.
  void _optimistic(PartyGuest g, PartyRole? to, Future<void> Function() change, String failed) {
    setState(() => _pending[g.id] = to);
    unawaited(() async {
      try {
        await change().timeout(const Duration(seconds: 15));
        await _refresh();
      } catch (_) {
        if (mounted) _note(failed);
      } finally {
        if (mounted) setState(() => _pending.remove(g.id));
      }
    }());
  }

  List<PartyGuest> get _shownGuests => [
    for (final g in _guests ?? const <PartyGuest>[])
      if (!_pending.containsKey(g.id))
        g
      else if (_pending[g.id] != null)
        PartyGuest(id: g.id, name: g.name, role: _pending[g.id]!, shots: g.shots, me: g.me),
  ];

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(partyProvider);
    final e = s.active;
    ref.watch(partyMinuteProvider); // (built again each minute)
    final now = DateTime.now();
    return Scaffold(
      backgroundColor: PartyStyle.bg,
      appBar: AppBar(
        backgroundColor: PartyStyle.bg,
        foregroundColor: PartyStyle.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: const Text('Party Info', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () => unawaited(_refresh()),
          ),
        ],
      ),
      body: e == null
          ? const Center(child: Text('No Party Roll here.', style: PartyStyle.body))
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
                children: [
                  const Text('DARKROOM PARTY ROLL', style: PartyStyle.eyebrow),
                  const SizedBox(height: 4),
                  Text(e.name, style: PartyStyle.title),
                  const SizedBox(height: 16),
                  ...switch (e) {
                    _
                        when e.revealedAt(now) && e.endedAt(now) ||
                            e.reveal == PartyReveal.instant && e.endedAt(now) =>
                      _developed(e),
                    _ when e.endedAt(now) => _ended(e, now),
                    _ => _open(e, s.shooting, now),
                  },
                  if (ref.watch(partyEnabledProvider)) ...[
                    const SizedBox(height: 28),
                    Center(
                      child: TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: PartyStyle.muted),
                        icon: const Icon(Icons.science_outlined, size: 17),
                        label: const Text('Test lab'),
                        onPressed: () async {
                          await Navigator.of(context).push(PartyLabScreen.route());
                          await _refresh();
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  // ---- open (or about to open) -------------------------------------------------

  List<Widget> _open(PartyEvent e, bool shooting, DateTime now) {
    final mine = ref.watch(partyMineProvider(e.id)).value ?? 0;
    final upcoming = e.upcomingAt(now);
    return [
      PartyCountdown(
        to: upcoming ? e.startsAt : e.endsAt,
        builder: (left) => _StatusRow(
          chip: PartyChip(upcoming ? 'Soon' : 'Open'),
          text: upcoming ? 'Opens in $left' : 'Party open for $left',
        ),
      ),
      const SizedBox(height: 18),
      if (e.removed)
        const _Banner(text: 'A host took you out of this party.')
      else
        _InOut(event: e, shooting: shooting, upcoming: upcoming),
      const SizedBox(height: 22),
      _Lines([PartyText.shots(e), PartyText.open(e, now), PartyText.available(e, now), PartyText.mine(mine)]),
      // Instant: the photos are there to see while it's on.
      if (e.reveal == PartyReveal.instant && !upcoming) ...[
        const SizedBox(height: 16),
        OutlinedButton.icon(
          style: PartyStyle.outline,
          icon: const Icon(Icons.photo_library_outlined, size: 18),
          label: Text(e.shots > 0 ? 'See the ${e.shots} photos' : 'See the photos'),
          onPressed: () => unawaited(Navigator.of(context).push(PartyBoardScreen.route())),
        ),
      ],
      const SizedBox(height: 24),
      _Section(
        title: e.knownRolls.length == 1 ? 'The camera' : 'The cameras',
        child: Row(
          children: [
            for (final id in e.knownRolls) Expanded(child: PartyRollTile(id: id, boxed: false)),
            for (var i = e.knownRolls.length; i < PartyEvent.maxRolls; i++) const Expanded(child: SizedBox()),
          ],
        ),
      ),
      if (!e.removed && (e.role.moderates || e.joiningOpen)) ...[
        const SizedBox(height: 26),
        _Invite(event: e),
      ],
      if (e.role.moderates) ...[
        const SizedBox(height: 26),
        _Section(title: 'Guests', child: _guestList(e, manage: true)),
        const SizedBox(height: 26),
        _hostTools(e),
      ],
      const SizedBox(height: 30),
      OutlinedButton(
        style: PartyStyle.red,
        onPressed: () => _leaveEvent(e),
        child: const Text('Leave party'),
      ),
    ];
  }

  Widget _hostTools(PartyEvent e) {
    final api = ref.read(partyApiProvider);
    final party = ref.read(partyProvider.notifier);
    return _Section(
      title: 'Host controls',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeThumbColor: PartyColors.safelight,
            title: const Text('Let new people join', style: TextStyle(color: PartyStyle.ink)),
            subtitle: const Text('People already in can always come back', style: PartyStyle.body),
            value: e.joiningOpen,
            onChanged: (open) {
              // (at once; back with a note if the server says no)
              party.update(e.copyWith(joiningOpen: open));
              unawaited(
                api
                    .setJoining(e, open: open)
                    .timeout(const Duration(seconds: 15))
                    .then(
                      party.update,
                      onError: (Object _) {
                        party.update(e);
                        if (mounted) _note("Couldn't change that. Try again.");
                      },
                    ),
              );
            },
          ),
          const SizedBox(height: 6),
          OutlinedButton(
            style: PartyStyle.outline,
            onPressed: () async {
              final yes = await _confirm(
                title: 'End the party now?',
                body: 'No more photos go in. They develop as planned.',
                yes: 'End it',
              );
              if (yes != true) return;
              try {
                party.update(await api.end(e).timeout(const Duration(seconds: 15)));
              } catch (_) {
                if (mounted) _note("Couldn't end it. Try again.");
              }
            },
            child: const Text('End the party now'),
          ),
        ],
      ),
    );
  }

  // ---- ended, developing -------------------------------------------------------------

  List<Widget> _ended(PartyEvent e, DateTime now) {
    final mine = ref.watch(partyMineProvider(e.id)).value ?? 0;
    return [
      const Align(alignment: Alignment.centerLeft, child: PartyChip('Ended', lit: false)),
      const SizedBox(height: 16),
      const Text('Photos ready in', style: TextStyle(color: PartyStyle.muted, fontSize: 16)),
      PartyCountdown(
        to: e.revealAt,
        builder: (left) => Text(
          left,
          style: const TextStyle(
            color: PartyColors.safelight,
            fontSize: 52,
            fontWeight: FontWeight.w800,
            height: 1.05,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
      Text(PartyText.when(e.revealAt, now), style: PartyStyle.body),
      const SizedBox(height: 26),
      _Stats(event: e, mine: mine),
      const SizedBox(height: 26),
      _Section(title: 'Guest list', child: _guestList(e, manage: false)),
      const SizedBox(height: 30),
      OutlinedButton(
        style: PartyStyle.red,
        onPressed: () => _leaveGroup(e),
        child: const Text('Leave party'),
      ),
    ];
  }

  // ---- developed ------------------------------------------------------------------

  List<Widget> _developed(PartyEvent e) {
    final mine = ref.watch(partyMineProvider(e.id)).value ?? 0;
    return [
      const Align(alignment: Alignment.centerLeft, child: PartyChip('Developed')),
      const SizedBox(height: 14),
      const Text(
        'Congrats! The photos are ready.',
        style: TextStyle(color: PartyStyle.ink, fontSize: 20, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 18),
      SizedBox(
        height: 64,
        child: FilledButton.icon(
          style: PartyStyle.yellow.copyWith(
            textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ),
          icon: const Icon(Icons.photo_library_outlined, size: 24),
          label: Text(e.shots > 0 ? 'See the ${e.shots} photos' : 'See the photos'),
          onPressed: () => unawaited(Navigator.of(context).push(PartyBoardScreen.route())),
        ),
      ),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        style: PartyStyle.outline,
        icon: const Icon(Icons.people_outline, size: 18),
        label: const Text('Guest list'),
        onPressed: () => _guestSheet(e),
      ),
      const SizedBox(height: 22),
      _Stats(event: e, mine: mine),
      const SizedBox(height: 12),
      Text('The photos stay here until ${PartyText.when(e.keptUntil)}.', style: PartyStyle.body),
      const SizedBox(height: 30),
      OutlinedButton(
        style: PartyStyle.red,
        onPressed: () => _leaveGroup(e),
        child: const Text('Leave party'),
      ),
    ];
  }

  // ---- guests ---------------------------------------------------------------------

  Widget _guestList(PartyEvent e, {required bool manage}) {
    final list = _shownGuests;
    if (_guests == null) {
      return const Padding(
        padding: EdgeInsets.all(8),
        child: Text('Loading…', style: PartyStyle.body),
      );
    }
    return Column(
      children: [
        for (final g in list)
          _GuestRow(guest: g, actions: manage ? _actionsFor(e, g) : const [], onAction: (a) => _act(e, g, a)),
        if (manage && e.role == PartyRole.host)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text(
              'Co-hosts can remove guests, close joining and end the party.',
              style: PartyStyle.body,
            ),
          ),
      ],
    );
  }

  /// The host does anything to anyone but themselves; a co-host can only
  /// remove guests.
  List<_GuestAction> _actionsFor(PartyEvent e, PartyGuest g) {
    if (g.me || g.role == PartyRole.host) return const [];
    final host = e.role == PartyRole.host;
    return [
      if (host && g.role == PartyRole.guest) _GuestAction.cohost,
      if (host && g.role == PartyRole.cohost) _GuestAction.uncohost,
      if (host || g.role == PartyRole.guest) _GuestAction.remove,
    ];
  }

  Future<void> _act(PartyEvent e, PartyGuest g, _GuestAction a) async {
    final api = ref.read(partyApiProvider);
    switch (a) {
      case _GuestAction.cohost:
        _optimistic(
          g,
          PartyRole.cohost,
          () => api.setCohost(e, g, on: true),
          "Couldn't make ${g.name} a co-host.",
        );
      case _GuestAction.uncohost:
        _optimistic(
          g,
          PartyRole.guest,
          () => api.setCohost(e, g, on: false),
          "Couldn't change ${g.name}'s role.",
        );
      case _GuestAction.remove:
        final yes = await _confirm(
          title: 'Remove ${g.name}?',
          body:
              "They're taken out of the party and can't join again with the link. "
              'Photos they\'ve already taken stay in the Party Roll unless you delete them separately.',
          yes: 'Remove',
          danger: true,
        );
        if (yes == true) {
          _optimistic(g, null, () => api.remove(e, g), "Couldn't remove ${g.name}. Try again.");
        }
    }
  }

  void _guestSheet(PartyEvent e) {
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: PartyStyle.card,
        isScrollControlled: true,
        builder: (c) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .7),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
              children: [
                Text('Guest list · ${_shownGuests.length}', style: PartyStyle.label.copyWith(fontSize: 18)),
                const SizedBox(height: 8),
                for (final g in [..._shownGuests]..sort((a, b) => b.shots.compareTo(a.shots)))
                  _GuestRow(guest: g, actions: const [], onAction: (_) {}),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---- leaving --------------------------------------------------------------------

  Future<bool?> _confirm({
    required String title,
    required String body,
    required String yes,
    bool danger = false,
  }) => showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        TextButton(
          style: danger ? TextButton.styleFrom(foregroundColor: PartyStyle.danger) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(yes),
        ),
      ],
    ),
  );

  Future<void> _leaveEvent(PartyEvent e) async {
    final yes = await _confirm(
      title: 'Leave ${e.name}?',
      body:
          'You can join again any time with the invite link while the party is open. '
          "The photos you've taken are safe in the Party Roll.",
      yes: 'Leave',
      danger: true,
    );
    if (yes != true || !mounted) return;
    final party = ref.read(partyProvider.notifier);
    await party.stepOut();
    await party.forget(e.id);
    if (mounted) backToCamera(context);
  }

  Future<void> _leaveGroup(PartyEvent e) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Leave ${e.name}?'),
        content: const Text(
          'The party and its photos go from this phone. '
          'Want to keep them? Save them all to your Corkboard first.',
        ),
        actionsOverflowDirection: VerticalDirection.down,
        actionsOverflowButtonSpacing: 4,
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: PartyStyle.danger),
            onPressed: () => Navigator.pop(c, 'leave'),
            child: const Text('Just leave'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, 'save'),
            child: const Text('Save to Corkboard and leave'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'save') {
      try {
        final photos = await ref.read(partyApiProvider).photos(e);
        if (!mounted) return;
        final n = await PartyKeep.save(ref, e, photos);
        if (mounted) _note('$n ${n == 1 ? 'photo' : 'photos'} saved to your Corkboard.');
      } catch (_) {
        if (mounted) _note("Couldn't fetch the photos, so nothing was removed. Try again.");
        return;
      }
    }
    await ref.read(partyProvider.notifier).forget(e.id);
    if (mounted) Navigator.of(context).maybePop();
  }
}

// ---- pieces -------------------------------------------------------------------------

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(title, style: PartyStyle.label),
      const SizedBox(height: 10),
      child,
    ],
  );
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.chip, required this.text});

  final Widget chip;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      chip,
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          text,
          style: const TextStyle(
            color: PartyStyle.ink,
            fontSize: 20,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
    ],
  );
}

class _Lines extends StatelessWidget {
  const _Lines(this.lines);

  final List<String> lines;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final l in lines)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 9, right: 10),
                child: CircleAvatar(radius: 3, backgroundColor: PartyColors.safelight),
              ),
              Expanded(child: Text(l, style: PartyStyle.line16)),
            ],
          ),
        ),
    ],
  );
}

/// The numbers: photos taken, people, yours.
class _Stats extends StatelessWidget {
  const _Stats({required this.event, required this.mine});

  final PartyEvent event;
  final int mine;

  @override
  Widget build(BuildContext context) {
    Widget stat(int n, String label) => Expanded(
      child: Column(
        children: [
          Text(
            '$n',
            style: const TextStyle(color: PartyStyle.ink, fontSize: 28, fontWeight: FontWeight.w800),
          ),
          Text(label, style: PartyStyle.body, textAlign: TextAlign.center),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(color: PartyStyle.card, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          stat(event.shots, event.shots == 1 ? 'photo taken' : 'photos taken'),
          stat(event.guests, event.guests == 1 ? 'person' : 'people'),
          stat(mine, 'by you'),
        ],
      ),
    );
  }
}

/// In or out, with the one button that changes it (the screen stays).
class _InOut extends ConsumerWidget {
  const _InOut({required this.event, required this.shooting, required this.upcoming});

  final PartyEvent event;
  final bool shooting;
  final bool upcoming;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final party = ref.read(partyProvider.notifier);
    if (shooting) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Banner(
            text: upcoming
                ? "You're in. Your photos go to the party once it opens."
                : "You're in. Your photos go to this party.",
            lit: true,
          ),
          const SizedBox(height: 10),
          FilledButton(
            style: PartyStyle.yellow,
            onPressed: () => unawaited(party.stepOut()),
            child: const Text('Step out and shoot your own photos'),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Banner(text: "You've stepped out. Your photos are your own."),
        const SizedBox(height: 10),
        FilledButton(
          style: PartyStyle.yellow,
          onPressed: () => unawaited(party.shootIn()),
          child: const Text('Step back in'),
        ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, this.lit = false});

  final String text;
  final bool lit;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: lit ? PartyColors.night : PartyStyle.card,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: lit ? PartyColors.safelight : PartyStyle.line, width: lit ? 1.5 : 1),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: lit ? PartyColors.safelight : PartyStyle.ink,
        fontWeight: FontWeight.w700,
        fontSize: 14.5,
      ),
    ),
  );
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
            const SizedBox(height: 14),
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
                text: 'Code ',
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
              const Text('Joining is closed. People already in can come back.', style: PartyStyle.body),
            ],
          ],
        ),
      ),
    );
  }
}

enum _GuestAction { cohost, uncohost, remove }

class _GuestRow extends StatelessWidget {
  const _GuestRow({required this.guest, required this.actions, required this.onAction});

  final PartyGuest guest;
  final List<_GuestAction> actions;
  final void Function(_GuestAction) onAction;

  @override
  Widget build(BuildContext context) {
    final g = guest;
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: PartyStyle.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                text: g.me ? '${g.name} (you)' : g.name,
                style: const TextStyle(color: PartyStyle.ink, fontSize: 15),
                children: [
                  TextSpan(
                    text: '  ${g.shots} ${g.shots == 1 ? 'photo' : 'photos'}',
                    style: const TextStyle(color: PartyStyle.muted, fontSize: 13),
                  ),
                ],
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (g.role != PartyRole.guest)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                g.role == PartyRole.host ? 'HOST' : 'CO-HOST',
                style: const TextStyle(
                  color: PartyColors.safelight,
                  fontWeight: FontWeight.w800,
                  fontSize: 11,
                  letterSpacing: .6,
                ),
              ),
            ),
          if (actions.isNotEmpty)
            PopupMenuButton<_GuestAction>(
              icon: const Icon(Icons.more_horiz, color: PartyStyle.muted),
              color: const Color(0xFF2E333D),
              onSelected: onAction,
              itemBuilder: (_) => [
                for (final a in actions)
                  PopupMenuItem(
                    value: a,
                    child: Text(
                      switch (a) {
                        _GuestAction.cohost => 'Make co-host',
                        _GuestAction.uncohost => 'Not a co-host',
                        _GuestAction.remove => 'Remove from party',
                      },
                      style: TextStyle(color: a == _GuestAction.remove ? PartyStyle.danger : PartyStyle.ink),
                    ),
                  ),
              ],
            )
          else
            const SizedBox(width: 12, height: 48),
        ],
      ),
    );
  }
}
