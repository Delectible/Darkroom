import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/party_state.dart';
import 'party_colors.dart';
import 'party_event_screen.dart';
import 'party_home_screen.dart';
import 'party_viewfinder.dart' show partyStatusLine;

/// The Corkboard's Party Roll panel, above the darkroom: the event in hand
/// (in or stepped out, its photos face down until the reveal), or a quiet
/// way in to start or join one.
class PartyCorkPanel extends ConsumerWidget {
  const PartyCorkPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(partyEnabledProvider)) return const SizedBox.shrink();
    final s = ref.watch(partyProvider);
    final now = DateTime.now();
    final e = s.active ?? s.events.firstOrNull;
    if (e == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Material(
          color: const Color(0xCC241C08),
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => unawaited(Navigator.of(context).push(PartyHomeScreen.route())),
            child: const Padding(
              padding: EdgeInsets.fromLTRB(12, 10, 10, 10),
              child: Row(
                children: [
                  Icon(Icons.celebration_outlined, size: 16, color: PartyColors.safelight),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'PARTY ROLL · start one or join with a code',
                      style: TextStyle(
                        color: PartyColors.safelight,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 18, color: PartyColors.safelight),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final inIt = s.shooting && s.activeId == e.id;
    final live = e.liveAt(now);
    final where = !live
        ? ''
        : inIt
        ? " · you're in"
        : ' · stepped out';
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
          onTap: () {
            if (s.activeId != e.id) ref.read(partyProvider.notifier).select(e);
            unawaited(Navigator.of(context).push(PartyEventScreen.route()));
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.celebration_outlined, size: 14, color: PartyColors.safelight),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'PARTY ROLL${live ? ' · LIVE' : ''}',
                        style: const TextStyle(
                          color: PartyColors.safelight,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.5,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    if (s.events.length > 1)
                      GestureDetector(
                        onTap: () => unawaited(Navigator.of(context).push(PartyHomeScreen.route())),
                        child: Text(
                          'All ${s.events.length}',
                          style: const TextStyle(
                            color: PartyColors.safelight,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  e.name,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (var i = 0; i < 4; i++) ...[
                      Expanded(child: _FaceDown(last: i == 3 && e.shots > 3 ? '+${e.shots - 3}' : null)),
                      if (i < 3) const SizedBox(width: 6),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '${e.shots > 0 ? '${e.shots} shots · ' : ''}${partyStatusLine(e, now)}$where',
                  style: const TextStyle(color: Color(0xFFD8C9A5), fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A print face down: nobody sees it before the reveal.
class _FaceDown extends StatelessWidget {
  const _FaceDown({this.last});

  final String? last;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF3A3020), Color(0xFF5B4A2A)],
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          last ?? '?',
          style: const TextStyle(color: Color(0xAAF2C14E), fontWeight: FontWeight.w800, fontSize: 12),
        ),
      ),
    );
  }
}
