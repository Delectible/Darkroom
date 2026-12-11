import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/db/media_repository.dart';
import '../application/party_data.dart';
import '../application/party_http.dart';
import '../application/party_state.dart';
import '../domain/party_event.dart';
import 'party_board_screen.dart';
import 'party_viewer.dart';
import 'party_colors.dart';
import 'party_event_screen.dart';
import 'party_text.dart';

/// The Corkboard's Party Roll panel: the event in hand in one plain line
/// (8 shots, 4 from you · 3 hrs left). With an instant reveal it also shows the photos as they come:
/// yours developing on the left (as the darkroom shows them), then the ones
/// that are out; past four, the last says "+16" and opens the board.
class PartyCorkPanel extends ConsumerWidget {
  const PartyCorkPanel({super.key, required this.tray});

  /// The darkroom's own developing tray, for a shot (the Corkboard's).
  final Widget Function(MediaItem item, DateTime now) tray;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(partyProvider);
    final e = s.active ?? s.events.firstOrNull;
    if (e == null) return const SizedBox.shrink();
    ref.watch(partyMinuteProvider); // (built again each minute)
    final now = DateTime.now();
    final mine = ref.watch(partyMineProvider(e.id)).value ?? 0;
    final inIt = s.shooting && s.activeId == e.id && e.liveAt(now);
    final live = e.liveAt(now);
    const line = TextStyle(color: Color(0xFFEDE0C2), fontSize: 14.5, height: 1.35);

    void openInfo() {
      if (s.activeId != e.id) ref.read(partyProvider.notifier).select(e);
      unawaited(Navigator.of(context).push(PartyEventScreen.route()));
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      decoration: BoxDecoration(
        color: PartyColors.night,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: PartyColors.safelight, width: 1.5),
        boxShadow: const [BoxShadow(color: Color(0x66F2C14E), blurRadius: 16, spreadRadius: -8)],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: openInfo,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.celebration_outlined, size: 15, color: PartyColors.safelight),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'PARTY ROLL${live
                            ? ' · OPEN'
                            : e.revealedAt(now)
                            ? ' · DEVELOPED'
                            : ' · ENDED'}',
                        style: const TextStyle(
                          color: PartyColors.safelight,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.5,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    if (inIt || s.shooting && s.activeId == e.id && e.upcomingAt(now))
                      const Text(
                        "You're in",
                        style: TextStyle(
                          color: PartyColors.safelight,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  e.name,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 19),
                ),
                const SizedBox(height: 4),
                Text(PartyText.summary(e, mine, now), style: line),
                if (e.reveal == PartyReveal.instant || e.revealedAt(now)) ...[
                  const SizedBox(height: 12),
                  _Strip(event: e, now: now, tray: tray),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Developing on the left, then what's out; four at most, the last one
/// "+n" when there are more. A tap opens the board.
class _Strip extends ConsumerWidget {
  const _Strip({required this.event, required this.now, required this.tray});

  final PartyEvent event;
  final DateTime now;
  final Widget Function(MediaItem item, DateTime now) tray;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final developing = event.reveal == PartyReveal.instant
        ? ref.watch(partyDevelopingProvider(event.id)).value ?? const <MediaItem>[]
        : const <MediaItem>[];
    final out = ref.watch(partyPhotosProvider(event.id)).value ?? const <PartyPhoto>[];
    final total = developing.length + out.length;
    // (fetched ahead while the panel's up: every photo's small copy for the
    // board, and the screen-sized copies of the four shown here, the likely
    // taps; on the phone by the time either opens)
    if (out.isNotEmpty) {
      PartyPreload.files([
        for (final p in out.reversed.take(4))
          if (p.path == null && (p.viewUrl ?? p.url) != null) (p.viewUrl ?? p.url!, p.sign),
        for (final p in out.reversed.take(60))
          if (p.path == null && p.thumbUrl != null) (p.thumbUrl!, p.sign),
      ]);
    }
    if (total == 0) return const SizedBox.shrink();
    // (the developing trays move every second; nothing else here does)
    final now = developing.isEmpty ? this.now : ref.watch(partyTickProvider).value ?? this.now;
    // Four upright; across a Corkboard turned sideways, as many more as keep
    // each print about as narrow (not four stretched flat ones).
    return LayoutBuilder(
      builder: (context, box) => _row(context, ref, developing, out, total, now, slotsFor(box.maxWidth)),
    );
  }

  /// How many prints fit across [width], each ~80 wide: 4 to 8.
  static int slotsFor(double width) => width.isFinite ? ((width + 8) / 88).floor().clamp(4, 8) : 4;

  Widget _row(
    BuildContext context,
    WidgetRef ref,
    List<MediaItem> developing,
    List<PartyPhoto> out,
    int total,
    DateTime now,
    int slots,
  ) {
    final items = <Widget>[
      for (final m in developing.take(slots))
        IgnorePointer(
          child: FittedBox(child: SizedBox(width: 90, height: 112, child: tray(m, now))),
        ),
      for (final p in out.reversed.take(slots - developing.length.clamp(0, slots)))
        // (a photo that's out: straight to it in the viewer)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (ref.read(partyProvider).activeId != event.id) ref.read(partyProvider.notifier).select(event);
            unawaited(Navigator.of(context).push(PartyPhotoViewer.route(event, out, out.indexOf(p))));
          },
          child: _Out(photo: p),
        ),
    ];
    final more = total - slots;
    // (the board shows the selected party: this one first, or it opened
    // blank, with no way back, when another party or none was selected)
    void board() {
      if (ref.read(partyProvider).activeId != event.id) ref.read(partyProvider.notifier).select(event);
      unawaited(Navigator.of(context).push(PartyBoardScreen.route()));
    }

    return GestureDetector(
      // (the developing trays don't take taps themselves: the whole strip
      // opens the board)
      behavior: HitTestBehavior.opaque,
      onTap: board,
      child: SizedBox(
        height: 112,
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: i == slots - 1 && more > 0
                    ? Stack(
                        fit: StackFit.expand,
                        children: [
                          items[i],
                          // (square, like the print under it; "+n" opens the board)
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: board,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(0x99000000),
                                borderRadius: BorderRadius.circular(2),
                              ),
                              child: Center(
                                child: Text(
                                  '+${more + 1}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 20,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    : items[i],
              ),
            ],
            for (var i = items.length; i < slots; i++) ...[
              const SizedBox(width: 8),
              const Expanded(child: SizedBox()),
            ],
          ],
        ),
      ),
    );
  }
}

class _Out extends StatelessWidget {
  const _Out({required this.photo});

  final PartyPhoto photo;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(3, 3, 3, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F1EA),
        borderRadius: BorderRadius.circular(2),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 4, offset: Offset(0, 2))],
      ),
      child: PartyPicture(photo: photo, thumb: true),
    );
  }
}
