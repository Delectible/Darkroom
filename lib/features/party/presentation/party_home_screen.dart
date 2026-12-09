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
import '../application/party_data.dart';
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

  static List<(String, List<PartyEvent>)> _sections(List<PartyEvent> events, DateTime now) {
    final live = [
      for (final e in events)
        if (e.liveAt(now)) e,
    ];
    final soon = [
      for (final e in events)
        if (e.upcomingAt(now)) e,
    ]..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    final ended =
        [
          for (final e in events)
            if (e.endedAt(now)) e,
        ]..sort((a, b) {
          final out = (partyPhotosOut(b, now) ? 1 : 0) - (partyPhotosOut(a, now) ? 1 : 0);
          return out != 0 ? out : b.endsAt.compareTo(a.endsAt);
        });
    return [
      if (live.isNotEmpty) ('Happening now', live),
      if (soon.isNotEmpty) ('Coming up', soon),
      if (ended.isNotEmpty) ('Ended', ended),
    ];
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
      body: partySides(
        context,
        ListView(
          padding: partyPad(context, const EdgeInsets.fromLTRB(20, 0, 20, 32)),
          children: [
            const Text('DARKROOM', style: PartyStyle.eyebrow),
            const Text('Party Roll', style: PartyStyle.title),
            const SizedBox(height: 6),
            const Text(
              'Everyone at the party shoots with the same cameras, and the photos come out together.',
              style: PartyStyle.body,
            ),
            const SizedBox(height: 22),
            // Happening now, then Coming up (soonest first), then Ended (the
            // revealed ones first, then the latest first).
            for (final (head, list) in _sections(s.events, now)) ...[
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
            if (s.events.isNotEmpty) const SizedBox(height: 8),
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: inIt ? PartyColors.night : PartyStyle.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: inIt ? PartyColors.safelight : PartyStyle.line, width: inIt ? 1.5 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                // (not open yet: a calendar)
                if (soon)
                  const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: Icon(Icons.event_outlined, color: PartyColors.safelight, size: 22),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(event.name, style: PartyStyle.label),
                      const SizedBox(height: 2),
                      Text(inIt ? "You're in · $line" : line, style: PartyStyle.body.copyWith(fontSize: 13)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: PartyStyle.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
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
  /// Moderator devices have no such limit (testing).
  String? _clash(DateTime start) {
    if (ref.read(partyModeratorProvider)) return null;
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
    // (three across upright, more held sideways)
    Widget grid(List<CameraSpec> specs) => GridView.extent(
      maxCrossAxisExtent: 140,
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
        title: const Text('Start a Party Roll', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: partySides(
        context,
        ListView(
          padding: partyPad(context, const EdgeInsets.fromLTRB(20, 16, 20, 32)),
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
