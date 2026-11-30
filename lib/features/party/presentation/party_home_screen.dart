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
            'One shared set of rolls for an event. Everyone shoots, nobody sees a thing until the reveal.',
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
            child: Text('Or scan the host\'s QR code with your phone\'s camera.', style: PartyStyle.body),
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
            label: const Text('Test lab (no server yet: try everything here)'),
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

/// A host's new event: a name, how long it runs, the reveal, up to three
/// rolls. It starts the moment it's made.
class PartyCreateScreen extends ConsumerStatefulWidget {
  const PartyCreateScreen({super.key});

  static Route<void> route() => MaterialPageRoute<void>(builder: (_) => const PartyCreateScreen());

  @override
  ConsumerState<PartyCreateScreen> createState() => _PartyCreateScreenState();
}

class _PartyCreateScreenState extends ConsumerState<PartyCreateScreen> {
  static const _lengths = [
    (Duration(hours: 3), '3 hours'),
    (Duration(hours: 6), '6 hours'),
    (Duration(hours: 12), '12 hours'),
    (Duration(hours: 24), '24 hours'),
    (Duration(days: 3), '3 days'),
  ];

  late final _name = TextEditingController(
    text: ref.read(userNameProvider) == null ? '' : "${ref.read(userNameProvider)}'s Party Roll",
  );
  int _length = 2;
  PartyReveal _reveal = PartyReveal.morningAfter;
  late final List<String> _rolls = [
    // (the film in the camera now, for a start)
    if (!CameraCatalog.byId(ref.read(selectedCameraProvider)[AppMode.film]!).recordsVideo)
      ref.read(selectedCameraProvider)[AppMode.film]!,
  ];
  bool _busy = false;
  String? _error;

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

  Future<void> _start() async {
    final name = _name.text.trim();
    if (name.isEmpty || _rolls.isEmpty) {
      setState(() => _error = name.isEmpty ? 'Give the event a name.' : 'Pick at least one roll.');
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
            endsAt: DateTime.now().add(_lengths[_length].$1),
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

  @override
  Widget build(BuildContext context) {
    final stocks = [
      for (final s in CameraCatalog.film)
        if (!s.recordsVideo) s,
    ];
    return Scaffold(
      backgroundColor: PartyStyle.bg,
      appBar: AppBar(
        backgroundColor: PartyStyle.bg,
        foregroundColor: PartyStyle.ink,
        elevation: 0,
        title: const Text('New Party Roll', style: TextStyle(fontWeight: FontWeight.w800)),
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
              labelText: 'Event name',
              labelStyle: const TextStyle(color: PartyStyle.muted),
              filled: true,
              fillColor: PartyStyle.card,
              counterStyle: const TextStyle(color: PartyStyle.muted),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Text('Runs for', style: PartyStyle.label),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, l) in _lengths.indexed)
                ChoiceChip(
                  label: Text(l.$2),
                  selected: _length == i,
                  onSelected: (_) => setState(() => _length = i),
                  selectedColor: PartyColors.safelight,
                  backgroundColor: PartyStyle.card,
                  labelStyle: TextStyle(color: _length == i ? PartyColors.ink : PartyStyle.ink),
                  showCheckmark: false,
                ),
            ],
          ),
          const SizedBox(height: 20),
          const Text('Photos appear', style: PartyStyle.label),
          const SizedBox(height: 8),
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
                          ? 'All together, the morning after (9am)'
                          : 'Each once it has developed',
                      style: const TextStyle(color: PartyStyle.ink, fontSize: 14.5),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text('Rolls everyone shoots (${_rolls.length} of ${PartyEvent.maxRolls})', style: PartyStyle.label),
          const SizedBox(height: 4),
          const Text('Pro stocks are fine: guests can use them inside the event.', style: PartyStyle.body),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: .95,
            children: [
              for (final s in stocks)
                PartyRollTile(id: s.id, selected: _rolls.contains(s.id), onTap: () => _toggle(s.id)),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Color(0xFFFF8A85), fontSize: 14)),
          ],
          const SizedBox(height: 18),
          FilledButton(
            style: PartyStyle.yellow,
            onPressed: _busy ? null : _start,
            child: Text(_busy ? 'Starting…' : 'Start the event'),
          ),
        ],
      ),
    );
  }
}
