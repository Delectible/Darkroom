import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/diagnostics/crumbs.dart';
import '../../../core/diagnostics/net_log.dart';

import 'package:material_ui/material_ui.dart';

import '../../../core/navigation/back_to_camera.dart';

import '../../../core/providers.dart';
import '../../camera/application/camera_ui_state.dart';
import '../../help/how_it_works_screen.dart';
import '../application/party_api.dart';
import '../application/party_state.dart';
import '../domain/party_event.dart';
import 'party_colors.dart';
import 'party_rules_screen.dart';
import 'party_style.dart';
import 'party_wait.dart';
import 'party_text.dart';

/// The one screen a guest sees: the event, what's going on, the name they
/// already gave, and Join. How it works opens on top and comes back here.
///
/// [firstRun]: opened by an invite on a fresh install, in place of the tour
/// (joining finishes onboarding; Not now goes on to the tour).
class PartyJoinScreen extends ConsumerStatefulWidget {
  const PartyJoinScreen({super.key, required this.code, this.firstRun = false, this.onDone});

  final String code;
  final bool firstRun;

  /// After joining or Not now (first run); else the screen just closes.
  final void Function({required bool joined})? onDone;

  static Route<void> route(String code) => partyRoute<void>((_) => PartyJoinScreen(code: code));

  @override
  ConsumerState<PartyJoinScreen> createState() => _PartyJoinScreenState();
}

class _PartyJoinScreenState extends ConsumerState<PartyJoinScreen> {
  late Future<PartyEvent> _event = ref.read(partyApiProvider).lookup(widget.code);
  late final _name = TextEditingController(text: ref.read(userNameProvider) ?? '');
  bool _editing = false;
  bool _joining = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    NetLog.step('invite: join screen');
    Crumbs.add('invite: join screen');
    _event.then((_) {
      NetLog.step('invite: shown');
      Crumbs.add('invite: shown');
    }, onError: (Object e) => NetLog.step('invite: failed ($e)')).ignore();
    _editing = _name.text.trim().isEmpty;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() {
        _editing = true;
        _error = 'Add the name people will see on your photos.';
      });
      return;
    }
    if (!await agreePartyRules(context, ref) || !mounted) return;
    setState(() {
      _joining = true;
      _error = null;
    });
    try {
      await joinParty(ref, widget.code, name: name);
      if (ref.read(userNameProvider) == null) await ref.read(userNameProvider.notifier).set(name);
      if (widget.firstRun) await ref.read(sharedPrefsProvider).setBool(PrefKeys.onboarded, true);
      if (!mounted) return;
      if (widget.onDone != null) {
        widget.onDone!(joined: true);
      } else {
        backToCamera(context);
      }
    } on PartyApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't reach the Party Roll. Check your signal and try again.");
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  Future<void> _notNow() async {
    await ref.read(partyProvider.notifier).forgetInvite();
    if (!mounted) return;
    if (widget.onDone != null) {
      widget.onDone!(joined: false);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PartyStyle.bg,
      body: SafeArea(
        child: FutureBuilder<PartyEvent>(
          future: _event,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const PartyWait(
                screen: 'invite',
                kinds: ['invite lookup'],
                local: 'Reading the invite…',
              );
            }
            final e = snap.data;
            if (e == null) return _failed(snap.error);
            return _body(e);
          },
        ),
      ),
    );
  }

  Widget _failed(Object? error) {
    final api = error is PartyApiException ? error : null;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _top(),
          const Spacer(),
          Text(
            api?.message ?? "Couldn't reach the Party Roll. Check your signal and try again.",
            style: PartyStyle.label,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 18),
          if (api == null || api.retry)
            FilledButton(
              style: PartyStyle.yellow,
              onPressed: () => setState(() => _event = ref.read(partyApiProvider).lookup(widget.code)),
              child: const Text('Try again'),
            ),
          const Spacer(),
        ],
      ),
    );
  }

  Widget _top() => Row(
    children: [
      const Text('DARKROOM PARTY ROLL', style: PartyStyle.eyebrow),
      const Spacer(),
      TextButton(
        style: TextButton.styleFrom(foregroundColor: PartyStyle.muted),
        onPressed: _joining ? null : _notNow,
        child: const Text('Not now'),
      ),
    ],
  );

  Widget _body(PartyEvent e) {
    final now = ref.watch(partyTickProvider).value ?? DateTime.now();
    final already = ref.watch(partyProvider).events.any((x) => x.id == e.id);
    final upcoming = e.upcomingAt(now);
    final open = e.liveAt(now) || upcoming;
    final about = [
      _top(),
      const SizedBox(height: 18),
      Text(e.name, style: PartyStyle.title.copyWith(fontSize: 32)),
      const SizedBox(height: 14),
      Row(
        children: [
          PartyChip(open ? (upcoming ? 'Soon' : 'Open') : 'Ended', lit: open),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              upcoming
                  ? 'Opens in ${PartyText.countdown(e.startsAt.difference(now))}'
                  : open
                  ? 'Party open for ${PartyText.countdown(e.endsAt.difference(now))}'
                  : 'Photos ready in ${PartyText.countdown(e.revealAt.difference(now))}',
              style: const TextStyle(
                color: PartyStyle.ink,
                fontSize: 19,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 22),
      const Text('Everyone shoots with these:', style: PartyStyle.line16),
      const SizedBox(height: 12),
      Row(
        children: [
          for (final id in e.knownRolls) Expanded(child: PartyRollTile(id: id, boxed: false)),
          for (var i = e.knownRolls.length; i < PartyEvent.maxRolls; i++) const Expanded(child: SizedBox()),
        ],
      ),
      const SizedBox(height: 20),
      Text('${PartyText.available(e, now)}.', style: PartyStyle.line16),
      const SizedBox(height: 6),
      const Text('For now, enjoy the occasion!', style: PartyStyle.line16),
    ];
    final join = [
      _nameField(),
      if (_error != null) ...[
        const SizedBox(height: 10),
        Text(_error!, style: const TextStyle(color: PartyStyle.danger, fontSize: 14)),
      ],
      const SizedBox(height: 16),
      SizedBox(
        height: 54,
        child: FilledButton(
          style: PartyStyle.yellow,
          onPressed: _joining || !open ? null : _join,
          child: _joining
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: PartyColors.ink),
                )
              : Text(
                  already ? 'Back in' : 'Join and start shooting',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
        ),
      ),
      PartyWait.note(screen: 'join', kinds: const ['join', 'health check'], waiting: _joining),
      const SizedBox(height: 14),
      Center(
        child: TextButton(
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          onPressed: () => Navigator.of(context).push(HowItWorksScreen.route(backTo: e.name)),
          child: const Text('New to Darkroom? How it works ›', style: TextStyle(fontWeight: FontWeight.w600)),
        ),
      ),
    ];
    // Held sideways: the party on the left, the name and Join on the right
    // (Join in sight without scrolling).
    if (partyWide(context)) {
      return Row(
        children: [
          Expanded(
            flex: 11,
            child: ListView(padding: const EdgeInsets.fromLTRB(22, 8, 14, 24), children: about),
          ),
          Expanded(
            flex: 9,
            child: Center(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(14, 24, 22, 24),
                children: join,
              ),
            ),
          ),
        ],
      );
    }
    return ListView(
      padding: partyPad(context, const EdgeInsets.fromLTRB(22, 8, 22, 24)),
      children: [...about, const SizedBox(height: 22), ...join],
    );
  }

  Widget _nameField() {
    if (!_editing) {
      return Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        decoration: BoxDecoration(color: PartyStyle.card, borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text("You'll show up as", style: TextStyle(color: PartyStyle.muted, fontSize: 12)),
                  Text(_name.text.trim(), style: PartyStyle.label),
                ],
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: PartyStyle.coral),
              onPressed: () => setState(() => _editing = true),
              child: const Text('Edit'),
            ),
          ],
        ),
      );
    }
    return TextField(
      controller: _name,
      autofocus: _name.text.isEmpty,
      maxLength: 30,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _join(),
      style: const TextStyle(color: PartyStyle.ink, fontSize: 16),
      decoration: InputDecoration(
        labelText: 'Your name, as people will see it',
        labelStyle: const TextStyle(color: PartyStyle.muted),
        counterText: '',
        filled: true,
        fillColor: PartyStyle.card,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      ),
    );
  }
}
