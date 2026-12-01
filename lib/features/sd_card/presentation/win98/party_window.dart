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

/// Darkroom 98's Party Roll program, in plain words: which party, whether
/// your shots are going to it (and the one button that changes that), its
/// photos (a click opens them all), then Event Info, New Party, Close.
Future<void> showPartyWindow(BuildContext context) {
  return showWin98Window<void>(
    context,
    title: 'Party Roll',
    width: 340,
    icon: const PixelIconView(PixelIcon.party),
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
    ref.watch(partyMinuteProvider); // (built again each minute)
    final now = DateTime.now();
    final picked = s.events.where((e) => e.id == (_picked ?? s.activeId)).firstOrNull ?? s.events.firstOrNull;
    final inIt = picked != null && s.shooting && s.activeId == picked.id;
    final nav = Navigator.of(context);
    void open(Route<void> route) {
      nav.pop();
      unawaited(nav.push(route));
    }

    void select(PartyEvent e) {
      if (s.activeId != e.id) ref.read(partyProvider.notifier).select(e);
    }

    void openBoard(PartyEvent e) {
      select(e);
      open(PartyBoardScreen.route());
    }

    final bold = W98.text.copyWith(fontWeight: FontWeight.bold);
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (picked == null) ...[
            Row(
              children: [
                const PixelIconView(PixelIcon.party, size: 32),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    "You're not in a Party Roll yet.\nStart one, or open an invite link a friend sent you.",
                    style: W98.text,
                  ),
                ),
              ],
            ),
          ] else ...[
            // More than one: pick which.
            if (s.events.length > 1) ...[
              Text('Your parties:', style: W98.text),
              const SizedBox(height: 4),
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
                          color: e.id == picked.id ? W98.navy : W98.window,
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                          child: Text(
                            e.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: W98.text.copyWith(
                              color: e.id == picked.id ? W98.selectInk : W98.windowInk,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            // The party, and where your shots are going.
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const PixelIconView(PixelIcon.party, size: 32),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(picked.name, style: bold, maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      Text(
                        PartyText.summary(picked, ref.watch(partyMineProvider(picked.id)).value ?? 0, now),
                        style: W98.text,
                      ),
                      if (picked.role != PartyRole.guest)
                        Text(
                          picked.role == PartyRole.host ? 'You host it.' : "You're a co-host.",
                          style: W98.text,
                        ),
                    ],
                  ),
                ),
              ],
            ),
            Win98GroupBox(
              label: 'Your camera',
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      picked.upcomingAt(now)
                          ? "It hasn't started. Your photos are your own until it does."
                          : !picked.liveAt(now)
                          ? 'The party is over. Your photos are your own.'
                          : inIt
                          ? 'Your photos go to this party.'
                          : 'You stepped out. Your photos are your own.',
                      style: W98.text,
                    ),
                  ),
                  if (picked.canShootAt(now)) ...[
                    const SizedBox(width: 8),
                    Win98Button(
                      minWidth: 74,
                      onPressed: () {
                        final party = ref.read(partyProvider.notifier);
                        if (inIt) {
                          unawaited(party.stepOut());
                        } else {
                          select(picked);
                          unawaited(party.shootIn());
                        }
                      },
                      child: Text(inIt ? 'Step out' : 'Step back in'),
                    ),
                  ],
                ],
              ),
            ),
            Win98GroupBox(
              label: 'Photos',
              child: picked.reveal == PartyReveal.instant || picked.revealedAt(now)
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Photos(event: picked, onOpen: () => openBoard(picked)),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(child: Text('Click a photo to see them all.', style: W98.text)),
                            Win98Button(
                              minWidth: 74,
                              onPressed: () => openBoard(picked),
                              child: const Text('See all...'),
                            ),
                          ],
                        ),
                      ],
                    )
                  : SizedBox(
                      width: double.infinity,
                      child: Text(
                        'Face down until ${PartyText.when(picked.revealAt, now)}.',
                        style: W98.text,
                      ),
                    ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 6,
            runSpacing: 6,
            children: [
              if (picked != null)
                Win98Button(
                  minWidth: 74,
                  onPressed: () {
                    select(picked);
                    open(PartyEventScreen.route());
                  },
                  child: const Text('Party info...'),
                ),
              Win98Button(
                minWidth: 74,
                onPressed: () => open(PartyHomeScreen.route()),
                child: const Text('New party...'),
              ),
              Win98Button(minWidth: 74, onPressed: () => nav.pop(), child: const Text('Close')),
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
