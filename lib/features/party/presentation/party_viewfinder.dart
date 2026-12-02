import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/device/haptics.dart';
import '../../../core/device/physical_orientation.dart';
import '../../../core/device/upright.dart';
import '../../../core/providers.dart';
import '../../camera/application/camera_ui_state.dart' show PrefKeys;
import '../application/party_data.dart';
import '../application/party_state.dart';
import '../application/party_uploader.dart';
import '../domain/party_event.dart';
import 'party_colors.dart';
import 'party_event_screen.dart';
import 'party_text.dart';

/// Party Roll on the viewfinder (CameraViewport, over the frame and outside
/// the snapshot). In the event: a safelight-yellow edge round the frame and
/// a chip with the event's name at the top; the chip offers Leave. Stepped
/// out: only a quiet dashed chip, Rejoin, in the same place, so nothing
/// ever lands on the camera body's own controls. The chip sits on whichever
/// edge is at the top as the phone is held; the corners stay clear for the
/// film dials and the digital readouts.
class PartyViewfinderMark extends ConsumerWidget {
  const PartyViewfinderMark({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shooting = ref.watch(partyShootingProvider);
    final rejoin = ref.watch(partyRejoinProvider);
    final upcoming = ref.watch(partyUpcomingProvider);
    if (shooting == null && rejoin == null && upcoming == null) return const SizedBox.shrink();
    final q = uprightQuarterTurns(ref.watch(uprightOrientationProvider));
    return LayoutBuilder(
      builder: (context, box) {
        // On the edge that's at the top for the person holding the phone,
        // turned to read upright there; it fades across when the phone turns.
        final side = q.isOdd;
        // (the corners keep ~56 dp each for the lens ring and the readouts)
        final maxChip = ((side ? box.maxHeight : box.maxWidth) - 112).clamp(90.0, 260.0);
        final edge = switch (q) {
          1 => Alignment.centerRight,
          2 => Alignment.bottomCenter,
          3 => Alignment.centerLeft,
          _ => Alignment.topCenter,
        };
        return Stack(
          children: [
            if (shooting != null)
              const Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.fromBorderSide(BorderSide(color: PartyColors.safelight, width: 3)),
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                layoutBuilder: (current, previous) => Stack(children: [...previous, ?current]),
                child: Align(
                  key: ValueKey(q),
                  alignment: edge,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: RotatedBox(
                      quarterTurns: q,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: maxChip),
                        child: shooting != null
                            ? _InChip(event: shooting)
                            : rejoin != null
                            ? _RejoinChip(event: rejoin)
                            : _SoonChip(event: upcoming!),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (shooting != null)
              Positioned.fill(
                child: RotatedBox(
                  quarterTurns: q,
                  child: _JoinedNote(event: shooting),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Once per party, the first time its photos start going to it: "Your
/// photos now go to (the party)", in the middle of the frame for a few seconds.
class _JoinedNote extends ConsumerStatefulWidget {
  const _JoinedNote({required this.event});

  final PartyEvent event;

  @override
  ConsumerState<_JoinedNote> createState() => _JoinedNoteState();
}

class _JoinedNoteState extends ConsumerState<_JoinedNote> {
  bool _show = false;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void didUpdateWidget(_JoinedNote old) {
    super.didUpdateWidget(old);
    if (old.event.id != widget.event.id) _check();
  }

  void _check() {
    List<String> said;
    try {
      said = ref.read(sharedPrefsProvider).getStringList(PrefKeys.partyAnnounced) ?? const [];
    } catch (_) {
      return; // (no settings: tests)
    }
    if (said.contains(widget.event.id)) return;
    unawaited(
      ref.read(sharedPrefsProvider).setStringList(PrefKeys.partyAnnounced, [
        ...said.length > 20 ? said.sublist(said.length - 20) : said,
        widget.event.id,
      ]),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _show = true);
    });
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _show = false);
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Center(
      child: AnimatedOpacity(
        opacity: _show ? 1 : 0,
        duration: const Duration(milliseconds: 300),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 24),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xD9120E09),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0x99F2C14E)),
          ),
          child: Text(
            'Your photos now go to\n${widget.event.name}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: PartyColors.safelight, fontWeight: FontWeight.w700, fontSize: 14.5),
          ),
        ),
      ),
    ),
  );
}

/// Joined, not open yet: when it opens (shots are your own until then).
class _SoonChip extends ConsumerWidget {
  const _SoonChip({required this.event});

  final PartyEvent event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(partyTickProvider).value ?? DateTime.now();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => unawaited(Navigator.of(context).push(PartyEventScreen.route())),
      child: CustomPaint(
        painter: const _DashedPill(color: PartyColors.safelight),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
          decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(999)),
          child: Text(
            '${event.name} opens in ${PartyText.countdown(event.startsAt.difference(now))}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: PartyColors.safelight, fontWeight: FontWeight.w700, fontSize: 11.5),
          ),
        ),
      ),
    );
  }
}

class _InChip extends StatelessWidget {
  const _InChip({required this.event});

  final PartyEvent event;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Shooting for ${event.name}. Tap for party info or to step out.',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          unawaited(Haptics.selectionClick());
          unawaited(showPartyShootingSheet(context, event));
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
          decoration: BoxDecoration(color: PartyColors.safelight, borderRadius: BorderRadius.circular(999)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _LiveDot(),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  event.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: PartyColors.ink, fontWeight: FontWeight.w800, fontSize: 12),
                ),
              ),
              ValueListenableBuilder<int>(
                valueListenable: PartyUploader.unsent,
                builder: (_, n, _) => n == 0
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Icon(
                          Icons.cloud_upload_outlined,
                          size: 13,
                          color: PartyColors.ink.withValues(alpha: .7),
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

class _RejoinChip extends ConsumerWidget {
  const _RejoinChip({required this.event});

  final PartyEvent event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Semantics(
      button: true,
      label: 'Step back in to ${event.name}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          unawaited(Haptics.selectionClick());
          unawaited(ref.read(partyProvider.notifier).shootIn());
        },
        child: CustomPaint(
          painter: const _DashedPill(color: PartyColors.safelight),
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
            decoration: BoxDecoration(
              color: const Color(0xB3000000),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    event.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFE8E4DA),
                      fontWeight: FontWeight.w600,
                      fontSize: 11.5,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                const Text(
                  'Step back in',
                  style: TextStyle(color: PartyColors.safelight, fontWeight: FontWeight.w800, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LiveDot extends StatefulWidget {
  const _LiveDot();

  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void initState() {
    super.initState();
    if (!WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations) {
      unawaited(_c.repeat());
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final t = _c.value;
        return Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: const Color(0xFFD23B2F),
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFD23B2F).withValues(alpha: .35 * (1 - t)),
                spreadRadius: 4 * t,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DashedPill extends CustomPainter {
  const _DashedPill({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.height / 2));
    final path = Path()..addRRect(r.deflate(.75));
    final paint = Paint()
      ..color = color.withValues(alpha: .8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 7) {
        canvas.drawPath(m.extractPath(d, d + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedPill old) => old.color != color;
}

/// Held back because nobody else is at the party yet (party_uploader.dart).
bool _alone(WidgetRef ref, PartyEvent event) {
  final e = ref.watch(partyProvider).events.where((e) => e.id == event.id).firstOrNull ?? event;
  return e.liveAt(DateTime.now()) && partyAlone(e);
}

/// The chip's sheet: the event, what's waiting to send, Leave.
Future<void> showPartyShootingSheet(BuildContext context, PartyEvent event) {
  return showUprightSheet<void>(
    context,
    backgroundColor: PartyStyle.card,
    builder: (context, {required landscape}) => Consumer(
      builder: (context, ref, _) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                event.name,
                style: const TextStyle(color: PartyStyle.ink, fontWeight: FontWeight.w800, fontSize: 22),
              ),
              const SizedBox(height: 4),
              // (said the same way everywhere: where your photos are going)
              const Text(
                'Your photos go to this party.',
                style: TextStyle(color: PartyStyle.ink, fontSize: 15, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              for (final l in [PartyText.open(event), PartyText.available(event)])
                Text(l, style: const TextStyle(color: PartyStyle.muted, fontSize: 14)),
              ValueListenableBuilder<Map<String, int>>(
                valueListenable: PartyUploader.unsentByParty,
                builder: (_, by, _) {
                  final n = by[event.id] ?? 0;
                  final others = by.entries.where((e) => e.key != event.id).fold(0, (a, e) => a + e.value);
                  String shots(int k) => '$k ${k == 1 ? 'photo' : 'photos'}';
                  final lines = [
                    if (n > 0)
                      '${shots(n)} waiting to send. ${_alone(ref, event) ? 'These will be uploaded when someone else joins the party.' : 'They go by themselves once there\'s signal.'}',
                    if (others > 0) '${shots(others)} still waiting to upload to other parties.',
                  ];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final l in lines)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(l, style: const TextStyle(color: PartyStyle.muted, fontSize: 13.5)),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 18),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: PartyColors.safelight,
                  foregroundColor: PartyColors.ink,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: () {
                  final nav = Navigator.of(context)..pop();
                  unawaited(nav.push(PartyEventScreen.route()));
                },
                child: const Text('Party Info'),
              ),
              const SizedBox(height: 8),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: () {
                  Navigator.of(context).pop();
                  unawaited(ref.read(partyProvider.notifier).stepOut());
                },
                child: const Text('Step out and shoot your own photos'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// One line for an event in a list (Darkroom 98, Party Roll home).
String partyStatusLine(PartyEvent e, DateTime now) {
  if (e.upcomingAt(now) || e.liveAt(now)) return PartyText.open(e, now);
  return PartyText.available(e, now);
}
