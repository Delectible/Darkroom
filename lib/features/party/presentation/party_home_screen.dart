import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/monetization/pro.dart';
import '../../../core/theme/note_box.dart';
import '../../camera/application/camera_ui_state.dart';
import '../../cameras/domain/camera_catalog.dart';
import '../../cameras/domain/camera_spec.dart';
import '../../monetization/pro_sheet.dart';
import '../application/party_api.dart';
import '../application/party_state.dart';
import '../domain/party_event.dart';
import '../domain/party_invite.dart';
import 'moderator_screen.dart';
import 'party_about_screen.dart';
import 'party_colors.dart';
import 'party_rules_screen.dart';
import 'party_event_screen.dart';
import 'party_text.dart';
import 'party_join_screen.dart';
import 'party_viewfinder.dart' show partyStatusLine;

/// Darkroom Party Roll's front door: your events, join with a code, start
/// one (the host needs Pro; guests never do).
class PartyHomeScreen extends ConsumerStatefulWidget {
  const PartyHomeScreen({super.key});

  static Route<void> route() => partyRoute<void>((_) => const PartyHomeScreen());

  /// (mockups: how a party that hasn't opened yet looks in the list)
  static int look = 1;

  @override
  ConsumerState<PartyHomeScreen> createState() => _PartyHomeScreenState();
}

class _PartyHomeScreenState extends ConsumerState<PartyHomeScreen> {
  final _code = TextEditingController();
  String? _codeError;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _openCode() {
    final code = PartyInvite.normalize(_code.text);
    if (code == null) {
      setState(() => _codeError = 'Codes are 10 letters and numbers, like 7KQMX TW2PA.');
      return;
    }
    setState(() => _codeError = null);
    unawaited(ref.read(partyProvider.notifier).remember(code));
    unawaited(Navigator.of(context).push(PartyJoinScreen.route(code)));
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(partyProvider);
    final now = DateTime.now();
    return Scaffold(
      backgroundColor: PartyStyle.bg,
      appBar: AppBar(
        backgroundColor: PartyStyle.bg,
        foregroundColor: PartyStyle.ink,
        elevation: 0,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: PartyColors.safelight,
                side: const BorderSide(color: Color(0x80F2C14E)),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                visualDensity: VisualDensity.compact,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
              ),
              onPressed: () => unawaited(Navigator.of(context).push(PartyAboutScreen.route())),
              child: const Text(
                'What are Party Rolls?',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          const Text('DARKROOM', style: PartyStyle.eyebrow),
          const Text('Party Roll', style: PartyStyle.title),
          const SizedBox(height: 6),
          const Text(
            'Everyone at the party shoots with the same cameras, and the photos come out together.',
            style: PartyStyle.body,
          ),
          const SizedBox(height: 22),
          if (s.events.isNotEmpty && PartyHomeScreen.look == 2) ...[
            for (final (head, list) in [
              ('Your parties', [for (final e in s.events) if (!e.upcomingAt(now)) e]),
              ('Coming up', [for (final e in s.events) if (e.upcomingAt(now)) e]),
            ])
              if (list.isNotEmpty) ...[
                Text(head, style: PartyStyle.label),
                const SizedBox(height: 8),
                for (final e in list)
                  _EventRow(
                    event: e,
                    inIt: s.shooting && s.activeId == e.id,
                    line: partyStatusLine(e, now),
                    onTap: () {
                      if (s.activeId != e.id) ref.read(partyProvider.notifier).select(e);
                      unawaited(Navigator.of(context).push(PartyEventScreen.route()));
                    },
                  ),
                const SizedBox(height: 14),
              ],
            const SizedBox(height: 8),
          ] else if (s.events.isNotEmpty) ...[
            const Text('Your parties', style: PartyStyle.label),
            const SizedBox(height: 8),
            for (final e in s.events)
              _EventRow(
                event: e,
                inIt: s.shooting && s.activeId == e.id,
                line: partyStatusLine(e, now),
                onTap: () {
                  if (s.activeId != e.id) ref.read(partyProvider.notifier).select(e);
                  unawaited(Navigator.of(context).push(PartyEventScreen.route()));
                },
              ),
            const SizedBox(height: 22),
          ],
          const Text('Got an invite?', style: PartyStyle.label),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _code,
                  textCapitalization: TextCapitalization.characters,
                  autocorrect: false,
                  onSubmitted: (_) => _openCode(),
                  style: const TextStyle(color: PartyStyle.ink, fontSize: 16, letterSpacing: 1.2),
                  decoration: InputDecoration(
                    hintText: 'Code or link',
                    hintStyle: const TextStyle(color: PartyStyle.muted, letterSpacing: 0),
                    errorText: _codeError,
                    errorMaxLines: 2,
                    filled: true,
                    fillColor: PartyStyle.card,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 56,
                child: FilledButton(
                  style: PartyStyle.yellow,
                  onPressed: _openCode,
                  child: const Text('Open'),
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('Or scan the host\'s QR code with your camera.', style: PartyStyle.body),
          ),
          const SizedBox(height: 26),
          const Text('Hosting?', style: PartyStyle.label),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: PartyStyle.outline,
            icon: const Icon(Icons.celebration_outlined, size: 18),
            label: const Text('Start a Party Roll'),
            onPressed: () async {
              if (!ref.read(proProvider)) {
                unawaited(showProSheet(context));
                return;
              }
              if (!await agreePartyRules(context, ref) || !context.mounted) return;
              unawaited(Navigator.of(context).push(PartyCreateScreen.route()));
            },
          ),
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('Only the host needs Darkroom Pro. Guests join free.', style: PartyStyle.body),
          ),
          // (a moderator device: the reports, a tap away)
          if (ref.watch(partyModeratorProvider)) ...[
            const SizedBox(height: 18),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: PartyColors.safelight),
              icon: const Icon(Icons.shield_outlined, size: 18),
              label: const Text('Moderation'),
              onPressed: () => unawaited(Navigator.of(context).push(ModeratorScreen.route())),
            ),
          ],
        ],
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow({required this.event, required this.inIt, required this.line, required this.onTap});

  final PartyEvent event;
  final bool inIt;
  final String line;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final soon = event.upcomingAt(DateTime.now());
    final look = PartyHomeScreen.look;
    Widget? lead;
    if (soon && look == 1) {
      const months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
      lead = Container(
        width: 46,
        margin: const EdgeInsets.only(right: 12),
        padding: const EdgeInsets.symmetric(vertical: 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0x80F2C14E)),
        ),
        child: Column(
          children: [
            Text(
              months[event.startsAt.month - 1],
              style: const TextStyle(color: PartyColors.safelight, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1),
            ),
            Text(
              '${event.startsAt.day}',
              style: const TextStyle(color: PartyStyle.ink, fontSize: 19, fontWeight: FontWeight.w800, height: 1.1),
            ),
          ],
        ),
      );
    }
    final tail = soon && look == 3
        ? const PartyChip('Planned', lit: false)
        : const Icon(Icons.chevron_right, color: PartyStyle.muted);
    final row = Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          ?lead,
          if (soon && look == 2)
            const Padding(
              padding: EdgeInsets.only(right: 12),
              child: Icon(Icons.event_outlined, color: PartyColors.safelight, size: 22),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(event.name, style: PartyStyle.label.copyWith(color: soon && look == 3 ? PartyStyle.muted : null)),
                const SizedBox(height: 2),
                Text(inIt ? "You're in · $line" : line, style: PartyStyle.body.copyWith(fontSize: 13)),
              ],
            ),
          ),
          tail,
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: soon && look == 3
          ? CustomPaint(
              painter: _Dashed(),
              child: Material(
                color: Colors.transparent,
                child: InkWell(borderRadius: BorderRadius.circular(12), onTap: onTap, child: row),
              ),
            )
          : Material(
              color: inIt ? PartyColors.night : PartyStyle.card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: inIt ? PartyColors.safelight : PartyStyle.line, width: inIt ? 1.5 : 1),
              ),
              child: InkWell(borderRadius: BorderRadius.circular(12), onTap: onTap, child: row),
            ),
    );
  }
}

/// A dashed rounded outline: a party that hasn't opened yet.
class _Dashed extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12)));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..color = const Color(0x99A89E8F);
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashed old) => false;
}

/// A host's new event: a name, when it opens and closes, when the photos
/// appear, up to three cameras (films or digital).
class PartyCreateScreen extends ConsumerStatefulWidget {
  const PartyCreateScreen({super.key});

  static Route<void> route() => partyRoute<void>((_) => const PartyCreateScreen());

  @override
  ConsumerState<PartyCreateScreen> createState() => _PartyCreateScreenState();
}

class _PartyCreateScreenState extends ConsumerState<PartyCreateScreen> {
  late final _name = TextEditingController(
    text: ref.read(userNameProvider) == null ? '' : "${ref.read(userNameProvider)}'s party",
  );

  @override
  void initState() {
    super.initState();
    // (the phone's key and a connection ready while the form is filled in)
    unawaited(ref.read(partyApiProvider).warmUp());
  }

  /// Opens now (to the minute), closes six hours later.
  late DateTime _start = _minute(DateTime.now());
  late DateTime _end = _start.add(const Duration(hours: 6));
  bool _startNow = true;
  PartyReveal _reveal = PartyReveal.morningAfter;
  late final List<String> _rolls = [
    // (the film in the camera now, for a start)
    if (!CameraCatalog.byId(ref.read(selectedCameraProvider)[AppMode.film]!).recordsVideo)
      ref.read(selectedCameraProvider)[AppMode.film]!,
  ];
  String? _error;

  static DateTime _minute(DateTime t) => DateTime(t.year, t.month, t.day, t.hour, t.minute);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _toggle(String id) {
    setState(() {
      if (_rolls.contains(id)) {
        _rolls.remove(id);
      } else if (_rolls.length < PartyEvent.maxRolls) {
        _rolls.add(id);
      }
    });
  }

  /// A date, then a time.
  Future<DateTime?> _pick(DateTime initial, {required DateTime first}) async {
    final day = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(first) ? first : initial,
      firstDate: DateTime(first.year, first.month, first.day),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (day == null || !mounted) return null;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(initial));
    if (time == null) return null;
    return DateTime(day.year, day.month, day.day, time.hour, time.minute);
  }

  /// One of your own parties open at a time (the server checks it too):
  /// plan as many as you like, just not overlapping.
  String? _clash(DateTime start) {
    final now = DateTime.now();
    for (final e in ref.read(partyProvider).events) {
      if (e.role != PartyRole.host || !e.endsAt.isAfter(now)) continue;
      if (e.startsAt.isBefore(_end) && e.endsAt.isAfter(start)) {
        return 'You already have a party on then: ${e.name}, until ${PartyText.when(e.endsAt)}. '
            'You can plan more than one, just not at the same time. Pick a time after it closes.';
      }
    }
    return null;
  }

  Future<void> _create() async {
    final name = _name.text.trim();
    final start = _startNow ? _minute(DateTime.now()) : _start;
    final error = name.isEmpty
        ? 'Give the party a name.'
        : _rolls.isEmpty
        ? 'Pick at least one camera.'
        : !_end.isAfter(start)
        ? 'It has to close after it opens.'
        : _end.difference(start) > const Duration(days: 7)
        ? 'A party can run for a week at most.'
        : _clash(start);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    // Checked here as the server checks it, so it's sure to go through: on
    // screen at once, the server finishing behind "Working out the details…".
    final made = ref
        .read(partyApiProvider)
        .create(
          name: name,
          hostName: ref.read(userNameProvider) ?? 'Host',
          rolls: _rolls,
          startsAt: start,
          endsAt: _end,
          reveal: _reveal,
        );
    final revealAt = _reveal == PartyReveal.instant ? start : _morningAfter(_end);
    final pending = PartyEvent(
      id: 'pending:${DateTime.now().microsecondsSinceEpoch}',
      code: '',
      name: name,
      hostName: ref.read(userNameProvider) ?? 'Host',
      rolls: List.of(_rolls),
      startsAt: start,
      endsAt: _end,
      revealAt: revealAt,
      keptUntil: (revealAt.isAfter(_end) ? revealAt : _end).add(const Duration(days: 30)),
      reveal: _reveal,
      role: PartyRole.host,
      guests: 1,
    );
    unawaited(
      ref
          .read(partyProvider.notifier)
          .create(pending, made, onFailed: (why) => Notes.show("Couldn't start the party. $why")),
    );
    unawaited(Navigator.of(context).pushReplacement(PartyEventScreen.route()));
  }

  /// 9am the morning after [end] (the same morning when it ends before 9).
  static DateTime _morningAfter(DateTime end) {
    final nine = DateTime(end.year, end.month, end.day, 9);
    return end.isBefore(nine) ? nine : nine.add(const Duration(days: 1));
  }

  Widget _when(String label, String value, VoidCallback onTap, {Widget? trailing}) => Material(
    color: PartyStyle.card,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Row(
          children: [
            SizedBox(width: 64, child: Text(label, style: PartyStyle.body)),
            Expanded(child: Text(value, style: PartyStyle.label)),
            trailing ?? const Icon(Icons.edit_calendar_outlined, color: PartyStyle.muted, size: 20),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final films = [
      for (final s in CameraCatalog.film)
        if (!s.recordsVideo) s,
    ];
    final digital = [
      for (final s in CameraCatalog.digital)
        if (!s.recordsVideo) s,
    ];
    Widget grid(List<CameraSpec> specs) => GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: .92,
      children: [
        for (final s in specs)
          PartyRollTile(id: s.id, selected: _rolls.contains(s.id), onTap: () => _toggle(s.id)),
      ],
    );
    return Scaffold(
      backgroundColor: PartyStyle.bg,
      appBar: AppBar(
        backgroundColor: PartyStyle.bg,
        foregroundColor: PartyStyle.ink,
        elevation: 0,
        title: const Text('Start a Party Roll (preview)', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          TextField(
            controller: _name,
            maxLength: 40,
            textCapitalization: TextCapitalization.sentences,
            style: const TextStyle(color: PartyStyle.ink, fontSize: 16),
            decoration: InputDecoration(
              labelText: 'Party name',
              labelStyle: const TextStyle(color: PartyStyle.muted),
              filled: true,
              fillColor: PartyStyle.card,
              counterText: '',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 22),
          const Text('When', style: PartyStyle.label),
          const SizedBox(height: 8),
          _when(
            'Opens',
            _startNow ? 'Now' : PartyText.when(_start),
            () async {
              final t = await _pick(_start, first: DateTime.now());
              if (t == null) return;
              setState(() {
                final length = _end.difference(_startNow ? DateTime.now() : _start);
                _start = t;
                _startNow = !t.isAfter(DateTime.now());
                if (!_end.isAfter(t)) _end = t.add(length.isNegative ? const Duration(hours: 6) : length);
              });
            },
            trailing: _startNow
                ? null
                : IconButton(
                    tooltip: 'Open now',
                    icon: const Icon(Icons.close, color: PartyStyle.muted, size: 20),
                    onPressed: () => setState(() => _startNow = true),
                  ),
          ),
          const SizedBox(height: 8),
          _when('Closes', PartyText.when(_end), () async {
            final t = await _pick(_end, first: _startNow ? DateTime.now() : _start);
            if (t != null) setState(() => _end = t);
          }),
          const SizedBox(height: 22),
          const Text('Photos appear', style: PartyStyle.label),
          const SizedBox(height: 10),
          // Two cards, each a picture of what happens: a face-down stack
          // turned over in the morning, or prints coming out one by one.
          Row(
            children: [
              for (final r in PartyReveal.values) ...[
                if (r != PartyReveal.values.first) const SizedBox(width: 10),
                Expanded(
                  child: _RevealCard(reveal: r, on: _reveal == r, onTap: () => setState(() => _reveal = r)),
                ),
              ],
            ],
          ),
          const SizedBox(height: 22),
          Text('Cameras (${_rolls.length} of ${PartyEvent.maxRolls})', style: PartyStyle.label),
          const SizedBox(height: 4),
          const Text('Everyone shoots with these. Pro ones are fine for guests.', style: PartyStyle.body),
          const SizedBox(height: 14),
          const Text('FILM', style: PartyStyle.eyebrow),
          const SizedBox(height: 8),
          grid(films),
          const SizedBox(height: 18),
          const Text('DIGITAL', style: PartyStyle.eyebrow),
          const SizedBox(height: 8),
          grid(digital),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(_error!, style: const TextStyle(color: PartyStyle.danger, fontSize: 14)),
          ],
          const SizedBox(height: 20),
          SizedBox(
            height: 54,
            child: FilledButton(
              style: PartyStyle.yellow,
              onPressed: _create,
              child: const Text(
                'Start the party',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One way for the photos to appear, as a card with a little picture of it.
class _RevealCard extends StatelessWidget {
  const _RevealCard({required this.reveal, required this.on, required this.onTap});

  final PartyReveal reveal;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final morning = reveal == PartyReveal.morningAfter;
    Widget print(double angle, {bool down = false, double dx = 0, double dy = 0}) => Transform.translate(
      offset: Offset(dx, dy),
      child: Transform.rotate(
        angle: angle,
        child: Container(
          width: 34,
          height: 40,
          padding: const EdgeInsets.fromLTRB(3, 3, 3, 8),
          decoration: BoxDecoration(
            color: down ? const Color(0xFF3A3024) : const Color(0xFFF2EDE4),
            borderRadius: BorderRadius.circular(2),
            boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 4, offset: Offset(0, 2))],
          ),
          child: down
              ? null
              : const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFFE9A85C), Color(0xFF6D4A7A)],
                    ),
                  ),
                ),
        ),
      ),
    );
    return Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
          decoration: BoxDecoration(
            color: on ? PartyColors.night : PartyStyle.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: on ? PartyColors.safelight : PartyStyle.line, width: on ? 1.5 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 52,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: morning
                      ? [
                          print(-.12, down: true, dx: 2),
                          print(.06, down: true, dx: 8, dy: -2),
                          print(-.02, down: true, dx: 14, dy: -4),
                        ]
                      : [print(-.08), print(.05, dx: 30, dy: 2), print(-.03, dx: 60, dy: -1)],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                morning ? 'All at once' : 'One by one',
                style: TextStyle(
                  color: on ? PartyColors.safelight : PartyStyle.ink,
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                morning ? 'Face down until 9am the next morning' : 'Each appears as it develops',
                style: PartyStyle.body,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
