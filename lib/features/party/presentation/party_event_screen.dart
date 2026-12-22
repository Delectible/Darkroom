import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/diagnostics/perf_recorder.dart';

import 'package:material_ui/material_ui.dart';

import '../../../core/navigation/back_to_camera.dart';

import 'package:share_plus/share_plus.dart';

import '../application/party_data.dart';
import '../../cameras/domain/camera_catalog.dart';
import '../application/party_api.dart';
import '../application/party_keep.dart';
import '../application/party_state.dart';
import '../domain/party_event.dart';
import '../domain/party_invite.dart';
import 'party_board_screen.dart';
import 'party_colors.dart';
import 'party_qr.dart';
import 'party_reports.dart';
import 'party_style.dart';
import 'party_wait.dart';
import 'party_text.dart';

export 'party_style.dart';

/// Party Info, the same shape whatever stage the party is at: its latest
/// photos as a contact sheet on top (face down until they're out), the name
/// and where it stands, one amber action, the numbers (people opens the
/// guest list), then what this stage needs:
///
///  * Open: where your photos go (Step out / Step back in), the cameras,
///    Invite people, and for hosts the guests and Host controls.
///  * Ended or developed: when the photos stay until; Leave party.
class PartyEventScreen extends ConsumerStatefulWidget {
  const PartyEventScreen({super.key});

  static const _name = 'party-event';
  static int _open = 0;

  static Route<void> route() => partyRoute<void>((_) => const PartyEventScreen(), name: _name);

  /// Opens Party Info: back to the one already under this screen if there
  /// is one (so Info from a photo doesn't stack board, photo, info, board...
  /// that Back has to walk through), else a new one.
  static void open(NavigatorState nav) {
    if (_open > 0) {
      nav.popUntil((r) => r.settings.arguments == _name || r.isFirst);
    } else {
      unawaited(nav.push(route()));
    }
  }

  @override
  ConsumerState<PartyEventScreen> createState() => _PartyEventScreenState();
}

class _PartyEventScreenState extends ConsumerState<PartyEventScreen> {
  List<PartyGuest>? _guests;
  Timer? _poll;

  /// Changes made here and not yet confirmed by the server: they show at
  /// once (guest id -> what it'll be: null = removed).
  final _pending = <String, PartyRole?>{};
  int _ticks = 0;

  @override
  void initState() {
    super.initState();
    PerfRecorder.event('screen: party info');
    PartyEventScreen._open++;
    // (the guest list as last seen, kept on the phone: at once, then the
    // server's answer, a 304 when nothing changed)
    final e = ref.read(partyProvider).active;
    if (e != null && !e.pending) {
      unawaited(
        ref.read(partyApiProvider).keptGuests(e).then((g) {
          if (mounted && _guests == null && g != null) setState(() => _guests = g);
        }, onError: (Object _) {}),
      );
    }
    unawaited(_refresh());
    // A party just started is shown while the server makes it (pending):
    // the first refresh can't ask yet, so it's asked once, the moment the
    // server has it (else the guest list said "Loading…" till a refresh).
    ref.listenManual(partyProvider.select((s) => s.active), (was, now) {
      if (was != null && was.pending && now != null && !now.pending) unawaited(_refresh());
    });
    // While it's open and the app is in front: the event every 30 s (the
    // count, the end, being made co-host); the guest list too for hosts,
    // who manage it. Pull down or the refresh button for now.
    _poll = Timer.periodic(const Duration(seconds: 30), (_) {
      final front = WidgetsBinding.instance.lifecycleState;
      if (front != null && front != AppLifecycleState.resumed) return;
      // (over and its photos out: nothing changes on its own any more)
      final e = ref.read(partyProvider).active;
      if (e != null && e.endedAt(DateTime.now()) && partyPhotosOut(e, DateTime.now())) return;
      // (nobody else in it yet: every 2 minutes is plenty to see someone join)
      if (e != null && partyAlone(e) && (++_ticks % 4) != 0) return;
      unawaited(_refresh(guests: ref.read(partyProvider).active?.role.moderates ?? false));
    });
  }

  @override
  void dispose() {
    PartyEventScreen._open--;
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refresh({bool guests = true}) async {
    final e = ref.read(partyProvider).active;
    if (e == null || e.pending) return;
    final api = ref.read(partyApiProvider);
    try {
      if (!guests) {
        ref.read(partyProvider.notifier).update(await api.refresh(e));
        return;
      }
      final (fresh, g) = await api.refreshWithGuests(e);
      ref.read(partyProvider.notifier).update(fresh);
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
    // (a party that couldn't be made after all: back where they were; the
    // note says why. One deleted on the server: back too, and a note.)
    ref.listen(partyProvider.select((p) => p.active), (was, now) {
      if (was == null || now != null) return;
      if (!was.pending) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('That Party Roll was deleted, so it\'s gone from this phone.')),
        );
      }
      Navigator.of(context).maybePop();
    });
    final s = ref.watch(partyProvider);
    final e = s.active;
    ref.watch(partyMinuteProvider); // (built again each minute)
    final now = DateTime.now();
    final page = Scaffold(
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
              child: e.endedAt(now)
                  ? _panes(_top(e, now), _over(e, now), out: partyPhotosOut(e, now))
                  : _panes(_top(e, now), _open(e, s.shooting, now), out: partyPhotosOut(e, now), lead: 4),
            ),
    );
    return e == null ? page : PartyAlertListener(event: e, child: page);
  }

  /// One list upright; held sideways, two panes: the party at a glance on
  /// the left, the rest beside it. With photos out the left is the contact
  /// sheet, name and See all (the numbers go right); otherwise it also
  /// takes the first [lead] of [rest] (in or out, the cameras), so the
  /// right is invite, guests and controls.
  Widget _panes(List<Widget> top, List<Widget> rest, {required bool out, int lead = 0}) {
    if (!partyWide(context)) {
      return partySides(
        context,
        ListView(
          padding: partyPad(context, const EdgeInsets.fromLTRB(20, 4, 20, 40)),
          children: [...top, ...rest],
        ),
      );
    }
    // (_top ends with a gap and the numbers)
    final left = out ? top.sublist(0, top.length - 2) : [...top, ...rest.take(lead)];
    var right = out ? [top.last, ...rest] : rest.skip(lead).toList();
    if (right.isNotEmpty && right.first is SizedBox) right = right.sublist(1);
    final pad = MediaQuery.paddingOf(context);
    return partySides(
      context,
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ListView(padding: EdgeInsets.fromLTRB(20 + pad.left, 4, 12, 32), children: left),
          ),
          Expanded(
            child: ListView(padding: EdgeInsets.fromLTRB(12, 4, 20 + pad.right, 40), children: right),
          ),
        ],
      ),
    );
  }

  // ---- every stage: sheet, name, status, the one action, the numbers -------------

  List<Widget> _top(PartyEvent e, DateTime now) {
    final mine = ref.watch(partyMineProvider(e.id)).value ?? 0;
    final out = partyPhotosOut(e, now);
    void board() => unawaited(Navigator.of(context).push(PartyBoardScreen.route()));
    return [
      _ContactSheet(event: e, now: now, onOpen: out ? board : null),
      const SizedBox(height: 16),
      Text(e.name, style: PartyStyle.title),
      const SizedBox(height: 6),
      _Status(event: e, now: now),
      if (out) ...[
        const SizedBox(height: 18),
        FilledButton.icon(
          style: PartyStyle.yellow,
          icon: const Icon(Icons.photo_library_outlined, size: 20),
          label: Text(e.shots > 1 ? 'See all ${e.shots} photos' : 'See the photos'),
          onPressed: board,
        ),
      ],
      const SizedBox(height: 18),
      _Stats(event: e, mine: mine, onPeople: () => _guestSheet(e)),
    ];
  }

  // ---- open (or about to open) -------------------------------------------------

  List<Widget> _open(PartyEvent e, bool shooting, DateTime now) {
    final upcoming = e.upcomingAt(now);
    if (e.pending) {
      // (on screen at once; the server still making it)
      return [
        const SizedBox(height: 18),
        const _Working(),
        const SizedBox(height: 26),
        _Section(
          title: 'Everyone shoots with',
          child: Row(
            children: [
              for (final id in e.knownRolls) Expanded(child: PartyRollTile(id: id, boxed: false)),
              for (var i = e.knownRolls.length; i < PartyEvent.maxRolls; i++)
                const Expanded(child: SizedBox()),
            ],
          ),
        ),
      ];
    }
    return [
      const SizedBox(height: 18),
      if (e.removed)
        const _Banner(text: 'A host took you out of this party.')
      else
        _InOut(event: e, shooting: shooting, upcoming: upcoming, amber: !partyPhotosOut(e, now)),
      const SizedBox(height: 26),
      _Section(
        title: 'Everyone shoots with',
        child: Row(
          children: [
            for (final id in e.knownRolls) Expanded(child: PartyRollTile(id: id, boxed: false)),
            for (var i = e.knownRolls.length; i < PartyEvent.maxRolls; i++) const Expanded(child: SizedBox()),
          ],
        ),
      ),
      if (!e.removed && (e.role.moderates || e.joiningOpen)) ...[
        const SizedBox(height: 22),
        OutlinedButton.icon(
          style: PartyStyle.outline,
          icon: const Icon(Icons.qr_code_2, size: 18),
          label: const Text('Invite people'),
          onPressed: () => _inviteSheet(e),
        ),
      ],
      if (e.role.moderates) ...[
        const SizedBox(height: 28),
        _Section(title: 'Guests', child: _guestList(e, manage: true)),
        const SizedBox(height: 26),
        _hostTools(e),
      ],
      // (the host doesn't walk out of their own party: they end it)
      if (e.role != PartyRole.host) ...[
        const SizedBox(height: 30),
        OutlinedButton(
          style: PartyStyle.red,
          onPressed: () => _leaveEvent(e),
          child: const Text('Leave party'),
        ),
      ],
    ];
  }

  void _inviteSheet(PartyEvent e) => unawaited(
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: PartyStyle.card,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: _Invite(event: e),
        ),
      ),
    ),
  );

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
            activeThumbColor: PartyColors.ink,
            activeTrackColor: const Color(0x99F2C14E),
            inactiveThumbColor: PartyStyle.muted,
            inactiveTrackColor: PartyStyle.line,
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
            style: PartyStyle.red,
            onPressed: () async {
              final yes = await _confirm(
                title: 'End the party now?',
                body: 'No more photos go in, for anyone. They develop as planned.',
                yes: 'End the party',
                danger: true,
              );
              if (yes != true) return;
              try {
                party.update(await api.end(e).timeout(const Duration(seconds: 15)));
              } on PartyApiException catch (err) {
                // (the server's own reason, not a blanket "try again"; ended
                // already: the phone just catches up)
                if (err.message == 'It has ended already.') {
                  try {
                    party.update(await api.refresh(e));
                  } catch (_) {}
                }
                if (mounted) _note("Couldn't end it: ${err.message}");
              } on TimeoutException {
                if (mounted) _note("Couldn't end it: no answer in 15 s. Check your signal and try again.");
              } catch (err) {
                if (mounted) _note("Couldn't end it ($err). Try again.");
              }
            },
            child: const Text('End the party for everyone'),
          ),
        ],
      ),
    );
  }

  // ---- over (developing, or developed) ------------------------------------------------

  List<Widget> _over(PartyEvent e, DateTime now) => [
    if (partyPhotosOut(e, now)) ...[
      const SizedBox(height: 12),
      Text('The photos stay here until ${PartyText.when(e.keptUntil)}.', style: PartyStyle.body),
    ],
    const SizedBox(height: 30),
    OutlinedButton(style: PartyStyle.red, onPressed: () => _leaveGroup(e), child: const Text('Leave party')),
  ];

  // ---- guests ---------------------------------------------------------------------

  Widget _guestList(PartyEvent e, {required bool manage}) {
    final list = _shownGuests;
    if (_guests == null) {
      return const Padding(
        padding: EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Loading…', style: PartyStyle.body),
            PartyWait.note(screen: 'party info', kinds: ['party info', 'party refresh']),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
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
    if (e.pending) return;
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

/// "Working out the details…": a party on screen before the server has
/// finished making it (its invite comes a moment later).
class _Working extends StatelessWidget {
  const _Working();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    decoration: BoxDecoration(color: PartyStyle.card, borderRadius: BorderRadius.circular(14)),
    child: const Row(
      children: [
        SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2.2, color: PartyColors.safelight),
        ),
        SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Working out the details…', style: PartyStyle.label),
              PartyWait.note(screen: 'new party', kinds: ['create party', 'health check']),
            ],
          ),
        ),
      ],
    ),
  );
}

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

/// The numbers: photos, people (a tap opens the guest list), yours.
class _Stats extends StatelessWidget {
  const _Stats({required this.event, required this.mine, required this.onPeople});

  final PartyEvent event;
  final int mine;
  final VoidCallback onPeople;

  @override
  Widget build(BuildContext context) {
    Widget stat(int n, String label, {VoidCallback? onTap}) => Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            children: [
              Text(
                '$n',
                style: const TextStyle(
                  color: PartyStyle.ink,
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: PartyStyle.body),
                  if (onTap != null) const Icon(Icons.chevron_right, size: 16, color: PartyStyle.muted),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: PartyStyle.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PartyStyle.line),
      ),
      child: Row(
        children: [
          stat(event.shots, event.shots == 1 ? 'photo' : 'photos'),
          stat(event.guests, event.guests == 1 ? 'person' : 'people', onTap: onPeople),
          stat(mine, 'yours'),
        ],
      ),
    );
  }
}

/// The status line's dot: grey, or lit amber and slowly blinking like a
/// recording light (down to 15%, never out; still when the phone asks for
/// less motion).
class _Dot extends StatefulWidget {
  const _Dot({required this.lit});

  final bool lit;

  @override
  State<_Dot> createState() => _DotState();
}

class _DotState extends State<_Dot> with SingleTickerProviderStateMixin {
  late final _blink = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _run();
  }

  @override
  void didUpdateWidget(_Dot old) {
    super.didUpdateWidget(old);
    _run();
  }

  void _run() {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.lit && !still) {
      if (!_blink.isAnimating) _blink.repeat(reverse: true);
    } else {
      _blink
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dot = Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: widget.lit ? PartyColors.safelight : PartyStyle.muted,
        boxShadow: widget.lit ? const [BoxShadow(color: Color(0xAAF2C14E), blurRadius: 8)] : null,
      ),
    );
    if (!widget.lit) return dot;
    return FadeTransition(
      opacity: _blink.drive(Tween(begin: 1.0, end: 0.15).chain(CurveTween(curve: Curves.easeInOutSine))),
      child: dot,
    );
  }
}

/// Where the party stands, in one line: a lit dot while it's on.
class _Status extends StatelessWidget {
  const _Status({required this.event, required this.now});

  final PartyEvent event;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final e = event;
    final live = e.liveAt(now);
    Widget line(String text, {bool lit = false}) => Row(
      children: [
        _Dot(lit: lit),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: lit ? PartyColors.safelight : PartyStyle.ink,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
    if (e.upcomingAt(now)) {
      return PartyCountdown(to: e.startsAt, builder: (left) => line('Opens in $left'));
    }
    if (live) {
      return PartyCountdown(to: e.endsAt, builder: (left) => line('Open · $left left', lit: true));
    }
    if (!partyPhotosOut(e, now)) {
      return PartyCountdown(to: e.revealAt, builder: (left) => line('Ended · photos ready in $left'));
    }
    return line('Developed · the photos are ready');
  }
}

/// The party's latest photos as a contact sheet, film edge and all; face
/// down until they're out. A tap opens them all.
class _ContactSheet extends ConsumerWidget {
  const _ContactSheet({required this.event, required this.now, this.onOpen});

  final PartyEvent event;
  final DateTime now;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final out = partyPhotosOut(event, now);
    final photos = out
        ? ref.watch(partyPhotosProvider(event.id)).value ?? const <PartyPhoto>[]
        : const <PartyPhoto>[];
    final latest = photos.reversed.take(8).toList();
    // Only what's real: the photos that are out, or (face down) one frame
    // for each shot taken; none taken, no sheet at all.
    // (face down: nothing to show yet, so no sheet of blank frames)
    final frames = out ? latest.length : 0;
    if (frames == 0) return const SizedBox.shrink();
    final roll = event.knownRolls.isEmpty ? 'PARTY ROLL' : CameraCatalog.byId(event.knownRolls.first).name;
    final developing = out ? math.max(0, event.shots - photos.length) : 0;
    final edge = !out
        ? '${roll.toUpperCase()} · ${event.shots} FACE DOWN · READY ${PartyText.when(event.revealAt, now).toUpperCase()}'
        : '${roll.toUpperCase()} · ${photos.length} ${photos.length == 1 ? 'PHOTO' : 'PHOTOS'}'
              '${developing > 0 ? ' · $developing DEVELOPING' : ''}';
    return Semantics(
      button: onOpen != null,
      label: out ? 'See the photos' : 'The photos are face down',
      child: GestureDetector(
        onTap: onOpen,
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
          decoration: BoxDecoration(color: const Color(0xFF0A0806), borderRadius: BorderRadius.circular(4)),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
                childAspectRatio: 3 / 2,
                children: [
                  for (var i = 0; i < frames; i++)
                    i < latest.length
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(1.5),
                            child: PartyPicture(photo: latest[i], thumb: true),
                          )
                        : DecoratedBox(
                            decoration: BoxDecoration(
                              color: const Color(0xFF1A140C),
                              borderRadius: BorderRadius.circular(1.5),
                            ),
                            child: Center(
                              child: Text(
                                '${i + 1}',
                                style: const TextStyle(
                                  color: Color(0x40F2C14E),
                                  fontFamily: 'Manual',
                                  fontSize: 10,
                                ),
                              ),
                            ),
                          ),
                ],
              ),
              Positioned(
                left: 2,
                right: 2,
                bottom: -19,
                child: Text(
                  edge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0x99F2C14E),
                    fontFamily: 'Manual',
                    fontSize: 10,
                    letterSpacing: 1.6,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Where your photos go, and the one button that changes it. Amber only
/// when nothing else on the screen is (the photos aren't out yet).
class _InOut extends ConsumerWidget {
  const _InOut({required this.event, required this.shooting, required this.upcoming, required this.amber});

  final PartyEvent event;
  final bool shooting;
  final bool upcoming;
  final bool amber;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final party = ref.read(partyProvider.notifier);
    final text = shooting
        ? (upcoming ? 'Your photos go to the party once it opens.' : 'Your photos go to this party.')
        : 'You stepped out. Your photos are your own.';
    final label = shooting ? 'Step out' : 'Step back in';
    void tap() => unawaited(shooting ? party.stepOut() : party.shootIn());
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        // Stepped in: outlined in safelight, with a faint wash of it.
        color: shooting
            ? Color.alphaBlend(PartyColors.safelight.withValues(alpha: .07), PartyStyle.card)
            : PartyStyle.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: shooting ? PartyColors.safelight : PartyStyle.line,
          width: shooting ? 1.5 : 1,
        ),
      ),
      child: Row(
        children: [
          Expanded(child: Text(text, style: PartyStyle.label)),
          const SizedBox(width: 10),
          if (amber && !shooting)
            FilledButton(style: PartyStyle.yellow, onPressed: tap, child: Text(label))
          else
            OutlinedButton(style: PartyStyle.outline, onPressed: tap, child: Text(label)),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: PartyStyle.card,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: PartyStyle.line),
    ),
    child: Text(
      text,
      style: const TextStyle(color: PartyStyle.ink, fontWeight: FontWeight.w700, fontSize: 14.5),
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
    final buttons = [
      FilledButton.icon(
        style: PartyStyle.yellow,
        icon: const Icon(Icons.ios_share, size: 18),
        label: const Text('Share link'),
        onPressed: () => unawaited(
          SharePlus.instance.share(
            ShareParams(text: 'Join ${event.name} on Darkroom Party Roll: $link', subject: event.name),
          ),
        ),
      ),
      OutlinedButton.icon(
        style: PartyStyle.outline,
        icon: const Icon(Icons.copy, size: 18),
        label: const Text('Copy'),
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: link));
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Link copied')));
          }
        },
      ),
    ];
    final code = Text.rich(
      TextSpan(
        text: 'Code ',
        style: PartyStyle.body,
        children: [
          TextSpan(
            text: PartyInvite.display(event.code),
            style: const TextStyle(color: PartyStyle.ink, fontWeight: FontWeight.w800, letterSpacing: 1.5),
          ),
        ],
      ),
    );
    const closed = Text('Joining is closed. People already in can come back.', style: PartyStyle.body);
    // Held sideways: the code beside the buttons (the whole card in sight).
    final wide = partyWide(context);
    return _Section(
      title: 'Invite people',
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: PartyStyle.card, borderRadius: BorderRadius.circular(14)),
        child: wide
            ? Row(
                children: [
                  PartyQr(data: link, size: 200),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        code,
                        const SizedBox(height: 14),
                        buttons[0],
                        const SizedBox(height: 8),
                        buttons[1],
                        if (!event.joiningOpen) ...[const SizedBox(height: 10), closed],
                      ],
                    ),
                  ),
                ],
              )
            : Column(
                children: [
                  PartyQr(data: link, size: 200),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(child: buttons[0]),
                      const SizedBox(width: 8),
                      Expanded(child: buttons[1]),
                    ],
                  ),
                  const SizedBox(height: 12),
                  code,
                  if (!event.joiningOpen) ...[const SizedBox(height: 8), closed],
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

  /// Opens over its button, or as far above it as it needs to fit. (A
  /// PopupMenuButton starts at the button and slides up once it has grown
  /// into the screen's edge.)
  Future<void> _menu(BuildContext button) async {
    final overlay = Navigator.of(button).overlay!.context.findRenderObject()! as RenderBox;
    final box = button.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
    final media = MediaQuery.of(button);
    // (8 above and below the items, 8 from the screen's edge)
    final lowest =
        overlay.size.height - media.padding.bottom - 8 - (actions.length * kMinInteractiveDimension + 16);
    final picked = await showMenu<_GuestAction>(
      context: button,
      color: const Color(0xFF2E333D),
      position: RelativeRect.fromLTRB(
        at.left,
        math.min(at.top, lowest),
        overlay.size.width - at.right,
        overlay.size.height - at.bottom,
      ),
      items: [
        for (final a in actions)
          PopupMenuItem(
            value: a,
            child: Text(switch (a) {
              _GuestAction.cohost => 'Make co-host',
              _GuestAction.uncohost => 'Not a co-host',
              _GuestAction.remove => 'Remove from party',
            }, style: TextStyle(color: a == _GuestAction.remove ? PartyStyle.danger : PartyStyle.ink)),
          ),
      ],
    );
    if (picked != null) onAction(picked);
  }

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
            Builder(
              builder: (button) => IconButton(
                icon: const Icon(Icons.more_horiz, color: PartyStyle.muted),
                tooltip: 'Show menu',
                onPressed: () => _menu(button),
              ),
            )
          else
            const SizedBox(width: 12, height: 48),
        ],
      ),
    );
  }
}
