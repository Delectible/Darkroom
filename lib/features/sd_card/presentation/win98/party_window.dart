import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../party/application/party_state.dart';
import '../../../party/domain/party_event.dart';
import '../../../party/presentation/party_event_screen.dart';
import '../../../party/presentation/party_home_screen.dart';
import '../../../../core/db/media_repository.dart';
import '../../../party/application/party_data.dart';
import '../../../party/presentation/party_board_screen.dart';
import '../../../party/presentation/party_text.dart';
import 'pixel_icons.dart';
import 'win98_widgets.dart';

/// Darkroom 98's Party Roll program: the events this phone is part of, and
/// as on the Corkboard's panel the event in one line and its photos as they
/// come (a click opens them all); Leave / Rejoin, Photos, the event (invite
/// and guests) and New.
Future<void> showPartyWindow(BuildContext context) {
  return showWin98Window<void>(
    context,
    title: 'Party Roll',
    width: 330,
    icon: const PixelIconView(PixelIcon.camera),
    builder: (context) => const _PartyWindow(),
  );
}

class _PartyWindow extends ConsumerStatefulWidget {
  const _PartyWindow();

  @override
  ConsumerState<_PartyWindow> createState() => _PartyWindowState();
}

class _PartyWindowState extends ConsumerState<_PartyWindow> {
  String? _picked;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(partyProvider);
    final now = DateTime.now();
    final picked = s.events.where((e) => e.id == (_picked ?? s.activeId)).firstOrNull ?? s.events.firstOrNull;
    final inIt = picked != null && s.shooting && s.activeId == picked.id;
    final nav = Navigator.of(context);
    void open(Route<void> route) {
      nav.pop();
      unawaited(nav.push(route));
    }

    void openBoard(PartyEvent e) {
      if (s.activeId != e.id) ref.read(partyProvider.notifier).select(e);
      open(PartyBoardScreen.route());
    }

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(s.events.isEmpty ? 'No Party Rolls yet.' : "Events you're part of:", style: W98.text),
          const SizedBox(height: 6),
          if (s.events.isNotEmpty)
            Win98Bevel(
              style: BevelStyle.sunken,
              color: W98.window,
              padding: const EdgeInsets.all(2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final e in s.events)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _picked = e.id),
                      child: Container(
                        color: e.id == picked?.id ? W98.navy : W98.window,
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                        child: Text(
                          '${e.name} · ${e.upcomingAt(now)
                              ? 'opens soon'
                              : e.liveAt(now)
                              ? 'open'
                              : (e.revealedAt(now) ? 'developed' : 'ended')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: W98.text.copyWith(color: e.id == picked?.id ? W98.selectInk : W98.windowInk),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (picked != null) ...[
            const SizedBox(height: 8),
            Win98Bevel(
              style: BevelStyle.sunken,
              color: W98.face,
              padding: const EdgeInsets.all(6),
              child: Text(
                [
                  'Status: ${picked.upcomingAt(now)
                      ? 'Not open yet'
                      : inIt
                      ? 'In the event'
                      : (picked.liveAt(now) ? 'Stepped out' : 'Over')}',
                  PartyText.summary(picked, ref.watch(partyMineProvider(picked.id)).value ?? 0, now),
                  if (picked.role != PartyRole.guest)
                    picked.role == PartyRole.host ? 'You host it' : "You're a co-host",
                ].join('\n'),
                style: W98.text,
              ),
            ),
            if (picked.reveal == PartyReveal.instant || picked.revealedAt(now)) ...[
              const SizedBox(height: 8),
              _Photos(event: picked, onOpen: () => openBoard(picked)),
            ],
          ],
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 6,
            runSpacing: 6,
            children: [
              if (picked != null && picked.canShootAt(now))
                Win98Button(
                  minWidth: 70,
                  onPressed: () {
                    final party = ref.read(partyProvider.notifier);
                    if (inIt) {
                      unawaited(party.stepOut());
                    } else {
                      if (s.activeId != picked.id) party.select(picked);
                      unawaited(party.shootIn());
                    }
                  },
                  child: Text(inIt ? 'Leave' : 'Rejoin'),
                ),
              if (picked != null && (picked.reveal == PartyReveal.instant || picked.revealedAt(now)))
                Win98Button(minWidth: 70, onPressed: () => openBoard(picked), child: const Text('Photos…')),
              if (picked != null)
                Win98Button(
                  minWidth: 70,
                  onPressed: () {
                    if (s.activeId != picked.id) ref.read(partyProvider.notifier).select(picked);
                    open(PartyEventScreen.route());
                  },
                  child: const Text('Event…'),
                ),
              Win98Button(
                minWidth: 70,
                onPressed: () => open(PartyHomeScreen.route()),
                child: const Text('New…'),
              ),
              Win98Button(minWidth: 70, onPressed: () => nav.pop(), child: const Text('Close')),
            ],
          ),
        ],
      ),
    );
  }
}

/// The event's latest photos, small, in a sunken strip; past four the last
/// says "+n". A click anywhere opens them all.
class _Photos extends ConsumerWidget {
  const _Photos({required this.event, required this.onOpen});

  final PartyEvent event;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final developing = event.reveal == PartyReveal.instant
        ? ref.watch(partyDevelopingProvider(event.id)).value ?? const <MediaItem>[]
        : const <MediaItem>[];
    final out = ref.watch(partyPhotosProvider(event.id)).value ?? const <PartyPhoto>[];
    final total = developing.length + out.length;
    const slots = 4;
    final tiles = <Widget>[
      for (final m in developing.take(slots))
        ColoredBox(
          color: W98.face,
          child: Center(
            child: Text(
              'Ready\n${PartyText.clock(m.readyAt)}',
              textAlign: TextAlign.center,
              style: W98.text.copyWith(fontSize: 10),
            ),
          ),
        ),
      for (final p in out.reversed.take(slots - developing.length.clamp(0, slots)))
        PartyPicture(photo: p, thumb: true),
    ];
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onOpen,
      child: Win98Bevel(
        style: BevelStyle.sunken,
        color: W98.window,
        padding: const EdgeInsets.all(3),
        child: SizedBox(
          height: 64,
          child: total == 0
              ? Center(child: Text('No photos yet.', style: W98.text))
              : Row(
                  children: [
                    for (var i = 0; i < slots; i++) ...[
                      if (i > 0) const SizedBox(width: 3),
                      Expanded(
                        child: i >= tiles.length
                            ? const SizedBox()
                            : Stack(
                                fit: StackFit.expand,
                                children: [
                                  tiles[i],
                                  if (i == slots - 1 && total > slots)
                                    ColoredBox(
                                      color: W98.navy.withValues(alpha: .75),
                                      child: Center(
                                        child: Text(
                                          '+${total - slots + 1}',
                                          style: W98.text.copyWith(
                                            color: W98.selectInk,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}
