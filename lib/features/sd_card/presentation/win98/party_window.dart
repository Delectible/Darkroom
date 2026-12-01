import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../party/application/party_state.dart';
import '../../../party/domain/party_event.dart';
import '../../../party/presentation/party_event_screen.dart';
import '../../../party/presentation/party_home_screen.dart';
import '../../../party/presentation/party_viewfinder.dart' show partyStatusLine;
import 'pixel_icons.dart';
import 'win98_widgets.dart';

/// Darkroom 98's Party Roll program: the events this phone is part of, and
/// Leave / Rejoin, the event (invite and guests) and New, as on the phone.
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
                  partyStatusLine(picked, now),
                  if (picked.role != PartyRole.guest)
                    picked.role == PartyRole.host ? 'You host it' : "You're a co-host",
                ].join('\n'),
                style: W98.text,
              ),
            ),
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
