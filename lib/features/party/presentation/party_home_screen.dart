import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/monetization/pro.dart';
import '../../camera/application/camera_ui_state.dart';
import '../../cameras/domain/camera_catalog.dart';
import '../../cameras/domain/camera_spec.dart';
import '../../monetization/pro_sheet.dart';
import '../application/party_api.dart';
import '../application/party_state.dart';
import '../domain/party_event.dart';
import '../domain/party_invite.dart';
import 'party_colors.dart';
import 'party_event_screen.dart';
import 'party_text.dart';
import 'party_join_screen.dart';
import 'party_lab_screen.dart';
import 'party_viewfinder.dart' show partyStatusLine;

/// Darkroom Party Roll's front door: your events, join with a code, start
/// one (the host needs Pro; guests never do).
class PartyHomeScreen extends ConsumerStatefulWidget {
  const PartyHomeScreen({super.key});

  static Route<void> route() => MaterialPageRoute<void>(builder: (_) => const PartyHomeScreen());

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
      appBar: AppBar(backgroundColor: PartyStyle.bg, foregroundColor: PartyStyle.ink, elevation: 0),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          const Text('DARKROOM', style: PartyStyle.eyebrow),
          const Text('Party Roll', style: PartyStyle.title),
          const SizedBox(height: 6),
          const Text(
            'Everyone at an event shoots with the same cameras. The photos appear together.',
            style: PartyStyle.body,
          ),
          const SizedBox(height: 22),
          if (s.events.isNotEmpty) ...[
            const Text('Your events', style: PartyStyle.label),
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
            onPressed: () {
              if (!ref.read(proProvider)) {
                unawaited(showProSheet(context));
                return;
              }
              unawaited(Navigator.of(context).push(PartyCreateScreen.route()));
            },
          ),
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('Only the host needs Darkroom Pro. Guests join free.', style: PartyStyle.body),
          ),
          const SizedBox(height: 26),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: PartyColors.safelight),
            icon: const Icon(Icons.science_outlined, size: 18),
            label: const Text('Test lab'),
            onPressed: () => unawaited(Navigator.of(context).push(PartyLabScreen.route())),
          ),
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

  static Route<void> route() => MaterialPageRoute<void>(builder: (_) => const PartyCreateScreen());

  @override
  ConsumerState<PartyCreateScreen> createState() => _PartyCreateScreenState();
}

class _PartyCreateScreenState extends ConsumerState<PartyCreateScreen> {
  late final _name = TextEditingController(
    text: ref.read(userNameProvider) == null ? '' : "${ref.read(userNameProvider)}'s party",
  );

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
  bool _busy = false;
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
        : null;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final e = await ref
          .read(partyApiProvider)
          .create(
            name: name,
            hostName: ref.read(userNameProvider) ?? 'Host',
            rolls: _rolls,
            startsAt: start,
            endsAt: _end,
            reveal: _reveal,
          );
      await ref.read(partyProvider.notifier).joined(e);
      if (!mounted) return;
      unawaited(Navigator.of(context).pushReplacement(PartyEventScreen.route()));
    } on PartyApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't start it. Check your signal and try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
        title: const Text('Start a Party Roll', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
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
          RadioGroup<PartyReveal>(
            groupValue: _reveal,
            onChanged: (v) => setState(() => _reveal = v!),
            child: Column(
              children: [
                for (final r in PartyReveal.values)
                  RadioListTile<PartyReveal>(
                    contentPadding: EdgeInsets.zero,
                    value: r,
                    activeColor: PartyColors.safelight,
                    title: Text(
                      r == PartyReveal.morningAfter
                          ? 'All together, the next morning at 9am'
                          : 'Each one once it has developed',
                      style: const TextStyle(color: PartyStyle.ink, fontSize: 15),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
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
              onPressed: _busy ? null : _create,
              child: Text(
                _busy ? 'Starting…' : 'Start the party',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
