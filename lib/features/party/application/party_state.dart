import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/monetization/pro.dart';
import '../../camera/application/camera_ui_state.dart';
import '../../cameras/domain/camera_catalog.dart';
import '../../cameras/domain/camera_spec.dart';
import '../domain/party_event.dart';
import 'party_api.dart';
import 'party_vault.dart';

/// Where this phone stands with Darkroom Party Roll.
@immutable
class PartyState {
  const PartyState({this.events = const [], this.activeId, this.shooting = false, this.pendingCode});

  /// Events joined or hosted, still kept (newest first).
  final List<PartyEvent> events;

  /// The event in hand: the one the camera shoots into, or offers Rejoin for.
  final String? activeId;

  /// Shots go to the active event (false: stepped out, shots are their own).
  final bool shooting;

  /// An invite opened but not joined yet (it waits across the store, a
  /// restart, the tour).
  final String? pendingCode;

  PartyEvent? get active => events.where((e) => e.id == activeId).firstOrNull;

  PartyState copyWith({
    List<PartyEvent>? events,
    String? activeId,
    bool clearActive = false,
    bool? shooting,
    String? pendingCode,
    bool clearPending = false,
  }) => PartyState(
    events: events ?? this.events,
    activeId: clearActive ? null : activeId ?? this.activeId,
    shooting: shooting ?? this.shooting,
    pendingCode: clearPending ? null : pendingCode ?? this.pendingCode,
  );
}

/// Darkroom Party Roll on this phone: joining, stepping out and back in, and
/// keeping it all (PartyVault) so a restart, an update or a reinstall finds
/// the same events.
class PartyNotifier extends Notifier<PartyState> {
  /// The clock (tests move it).
  static DateTime Function() now = DateTime.now;

  Timer? _endTimer;

  /// Something changed since start (a restore from the vault then stands back).
  bool _touched = false;

  PartyVault get _vault => PartyVault(prefsOf(ref));

  @override
  PartyState build() {
    final prefs = prefsOf(ref);
    final events = _decode(prefs?.getString(PrefKeys.partyEvents));
    final t = now();
    final kept = [
      for (final e in events)
        if (e.keptAt(t)) e,
    ];
    final activeId = prefs?.getString(PartyKeys.active);
    final s = PartyState(
      events: kept,
      activeId: kept.any((e) => e.id == activeId) ? activeId : null,
      shooting: prefs?.getBool(PrefKeys.partyShooting) ?? false,
      pendingCode: prefs?.getString(PrefKeys.partyPending),
    );
    ref.onDispose(() => _endTimer?.cancel());
    // A reinstall: the vault still has the events and the invite.
    if (events.isEmpty) unawaited(_restore());
    _armEnd(s);
    return s;
  }

  static List<PartyEvent> _decode(String? raw) {
    if (raw == null) return const [];
    try {
      return [
        for (final j in jsonDecode(raw) as List) PartyEvent.fromJson((j as Map).cast<String, Object?>()),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _restore() async {
    final saved = _decode(await _vault.read(PartyVault.events));
    final code = await _vault.read(PartyVault.invite);
    final t = now();
    final kept = [
      for (final e in saved)
        if (e.keptAt(t)) e,
    ];
    if (_touched || (kept.isEmpty && code == null)) return;
    _set(
      state.copyWith(events: kept.isEmpty ? null : kept, pendingCode: state.pendingCode ?? code),
      restoring: true,
    );
  }

  void _set(PartyState s, {bool restoring = false}) {
    if (!restoring) _touched = true;
    final ended = s.active != null && s.shooting && !s.active!.canShootAt(now());
    if (ended) s = s.copyWith(shooting: false);
    final eventsChanged = !identical(s.events, state.events);
    state = s;
    final prefs = prefsOf(ref);
    final json = jsonEncode([for (final e in s.events) e.toJson()]);
    unawaited(prefs?.setString(PrefKeys.partyEvents, json));
    if (s.activeId == null) {
      unawaited(prefs?.remove(PartyKeys.active));
    } else {
      unawaited(prefs?.setString(PartyKeys.active, s.activeId!));
    }
    unawaited(prefs?.setBool(PrefKeys.partyShooting, s.shooting));
    if (s.pendingCode == null) {
      unawaited(prefs?.remove(PrefKeys.partyPending));
    } else {
      unawaited(prefs?.setString(PrefKeys.partyPending, s.pendingCode!));
    }
    if (eventsChanged) unawaited(_vault.write(PartyVault.events, json));
    _armEnd(s);
  }

  /// At the event's end, shooting stops by itself.
  void _armEnd(PartyState s) {
    _endTimer?.cancel();
    final e = s.active;
    if (e == null || !s.shooting) return;
    final left = e.endsAt.difference(now());
    if (left.isNegative) return;
    _endTimer = Timer(left + const Duration(seconds: 1), () => _set(state));
  }

  // ---- invites --------------------------------------------------------------

  /// An invite was opened (a link, a QR, a typed code). It waits here and in
  /// the vault until it's joined or turned down.
  Future<void> remember(String code) async {
    _set(state.copyWith(pendingCode: code));
    await _vault.write(PartyVault.invite, code);
  }

  Future<void> forgetInvite() async {
    _set(state.copyWith(clearPending: true));
    await _vault.write(PartyVault.invite, null);
  }

  // ---- joining, stepping out -------------------------------------------------

  /// Joined [e] (or made it): it's the one in hand, and shots go to it.
  Future<void> joined(PartyEvent e) async {
    final events = [
      e,
      for (final x in state.events)
        if (x.id != e.id) x,
    ];
    _set(state.copyWith(events: events, activeId: e.id, clearPending: true));
    await _vault.write(PartyVault.invite, null);
    await shootIn();
  }

  /// Shots go to the event again: its first roll goes in the camera (the
  /// person's own camera is remembered for stepping out).
  Future<void> shootIn() async {
    final e = state.active;
    if (e == null || !e.canShootAt(now())) return;
    final rolls = e.knownRolls;
    final prefs = prefsOf(ref);
    final film = ref.read(selectedCameraProvider)[AppMode.film]!;
    if (!state.shooting && !rolls.contains(film)) await prefs?.setString(PrefKeys.partyOwnCamera, film);
    // The roll first, then shooting, then the mode: no camera change along
    // the way is taken for stepping out (followCamera).
    if (!rolls.contains(film)) {
      await ref.read(selectedCameraProvider.notifier).select(AppMode.film, rolls.first);
    }
    _set(state.copyWith(shooting: true));
    await ref.read(appModeProvider.notifier).set(AppMode.film);
  }

  /// Shots are the person's own again; their own film goes back in.
  Future<void> stepOut({bool restoreCamera = true}) async {
    if (!state.shooting) return;
    _set(state.copyWith(shooting: false));
    final own = prefsOf(ref)?.getString(PrefKeys.partyOwnCamera);
    if (restoreCamera && own != null && CameraCatalog.film.any((s) => s.id == own)) {
      final pro = ref.read(proProvider);
      if (!CameraCatalog.byId(own).pro || pro) {
        await ref.read(selectedCameraProvider.notifier).select(AppMode.film, own);
      }
    }
  }

  /// The camera in hand changed (SelectedCameraNotifier, AppModeNotifier):
  /// something other than one of the event's rolls steps out. The camera's
  /// providers call this; the event never depends on them.
  void followCamera(CameraSpec spec) {
    final e = state.active;
    if (!state.shooting || e == null) return;
    if (spec.mode != AppMode.film || !e.knownRolls.contains(spec.id)) {
      unawaited(stepOut(restoreCamera: false));
    }
  }

  /// The event as the server has it now.
  void update(PartyEvent e) {
    if (!state.events.any((x) => x.id == e.id)) return;
    // (its photos no longer kept: it goes from the phone)
    if (!e.keptAt(now())) {
      unawaited(forget(e.id));
      return;
    }
    _set(state.copyWith(events: [for (final x in state.events) x.id == e.id ? e : x]));
  }

  /// Makes [e] the one in hand without shooting into it (an event opened
  /// from the list).
  void select(PartyEvent e) => _set(state.copyWith(activeId: e.id, shooting: false));

  /// Takes an event off this phone (it's over, or they left it for good).
  Future<void> forget(String id) async {
    final events = [
      for (final x in state.events)
        if (x.id != id) x,
    ];
    _set(
      state.copyWith(
        events: events,
        clearActive: state.activeId == id,
        shooting: state.activeId == id ? false : null,
      ),
    );
  }
}

/// Keys only this file uses.
abstract final class PartyKeys {
  static const active = PrefKeys.partyActive;
}

final partyProvider = NotifierProvider<PartyNotifier, PartyState>(PartyNotifier.new);

/// The event the camera shoots into right now, or null.
final partyShootingProvider = Provider<PartyEvent?>((ref) {
  final s = ref.watch(partyProvider);
  final e = s.active;
  return s.shooting && e != null && e.canShootAt(PartyNotifier.now()) ? e : null;
});

/// The event the camera offers Rejoin for (stepped out, still running).
final partyRejoinProvider = Provider<PartyEvent?>((ref) {
  final s = ref.watch(partyProvider);
  final e = s.active;
  return !s.shooting && e != null && e.canShootAt(PartyNotifier.now()) ? e : null;
});

/// Party Roll is switched on (Debug > Party Roll preview, until the server
/// is live).
final partyEnabledProvider = NotifierProvider<PartyEnabledNotifier, bool>(PartyEnabledNotifier.new);

class PartyEnabledNotifier extends Notifier<bool> {
  @override
  bool build() => prefsOf(ref)?.getBool(PrefKeys.partyEnabled) ?? false;

  Future<void> set(bool on) async {
    state = on;
    await prefsOf(ref)?.setBool(PrefKeys.partyEnabled, on);
  }
}

/// Joins [code] as [name]: the server says yes, and the event is in hand.
Future<PartyEvent> joinParty(WidgetRef ref, String code, {required String name}) async {
  final e = await ref.read(partyApiProvider).join(code, name: name);
  await ref.read(partyProvider.notifier).joined(e);
  return e;
}
