import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/monetization/pro.dart';
import '../../camera/application/camera_ui_state.dart';
import '../../cameras/domain/camera_catalog.dart';
import '../../cameras/domain/camera_spec.dart';
import '../domain/party_event.dart';
import '../../../core/providers.dart' show notificationServiceProvider;
import 'party_api.dart';
import 'party_data.dart' show PartyMine;
import 'party_reminders.dart';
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
        if (e.keptAt(t) && !e.pending) e,
    ];
    final activeId = prefs?.getString(PartyKeys.active);
    final s = PartyState(
      events: kept,
      activeId: kept.any((e) => e.id == activeId) ? activeId : null,
      shooting: prefs?.getBool(PrefKeys.partyShooting) ?? false,
      pendingCode: prefs?.getString(PrefKeys.partyPending),
    );
    ref.onDispose(() => _endTimer?.cancel());
    // (deleted on the server: it goes from the phone too, or it would stay
    // forever, and a host has no Leave while it's on)
    final gone = PartyGone.stream.listen((id) {
      if (state.events.any((e) => e.id == id)) unawaited(forget(id));
    });
    ref.onDispose(gone.cancel);
    // A reinstall: the vault still has the events and the invite.
    if (events.isEmpty) unawaited(_restore());
    _armEnd(s);
    // Back after the phone died or the app was closed mid-party: straight
    // back in where it was (the event's camera, if the opening passed while
    // the app was shut).
    final a = s.active;
    if (s.shooting && a != null && a.liveAt(t)) Future.microtask(shootIn);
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
    if (!ref.mounted) return;
    // (what's kept on the phone for parties gone since: photo and guest lists)
    _prune({...kept.map((e) => e.id), ...state.events.map((e) => e.id)});
    if (_touched || (kept.isEmpty && code == null)) return;
    _set(
      state.copyWith(events: kept.isEmpty ? null : kept, pendingCode: state.pendingCode ?? code),
      restoring: true,
    );
    // A party on, coming up within a day, or out within the last day: the
    // phone's key loaded, the fastest address found and a connection open
    // as the app starts, so the first look at it skips all three. (Nothing
    // for a phone that isn't at a party: no request at all.)
    const day = Duration(days: 1);
    if (kept.any(
      (e) =>
          e.liveAt(t) ||
          (e.upcomingAt(t) && e.startsAt.difference(t) < day) ||
          t.difference(e.revealAt).abs() < day,
    )) {
      try {
        unawaited(ref.read(partyApiProvider).warmUp());
      } catch (_) {}
    }
  }

  void _set(PartyState s, {bool restoring = false}) {
    if (!restoring) _touched = true;
    // (shots stop at the end, or when a host removed this phone; before the
    // start, "shooting" is the wish, and the camera loads at the start)
    final a = s.active;
    final ended = a != null && s.shooting && (a.endedAt(now()) || a.removed || a.knownRolls.isEmpty);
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
    if (eventsChanged) {
      unawaited(_vault.write(PartyVault.events, json));
      _remind(s.events);
    }
    _armEnd(s);
  }

  /// The opening, the end and the photos, as notifications (set again with
  /// every change; none in tests or without notifications).
  void _remind(List<PartyEvent> events) {
    try {
      final service = ref.read(notificationServiceProvider);
      unawaited(PartyReminders.schedule(service, events));
    } catch (_) {
      // (no notification service here)
    }
  }

  /// At the start, the event's camera goes in; at the end, shooting stops.
  void _armEnd(PartyState s) {
    _endTimer?.cancel();
    final e = s.active;
    if (e == null || !s.shooting) return;
    final t = now();
    if (e.upcomingAt(t)) {
      _endTimer = Timer(e.startsAt.difference(t) + const Duration(milliseconds: 500), () {
        _set(state);
        unawaited(shootIn());
      });
      return;
    }
    final left = e.endsAt.difference(t);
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

  /// Shots go to the event again: one of its cameras goes in (in the mode
  /// in hand when the event has one there), and the person's own cameras
  /// are remembered for stepping out. Before the start, it's noted, and the
  /// camera goes in at the start.
  Future<void> shootIn() async {
    final e = state.active;
    if (e == null || e.endedAt(now()) || e.removed || e.knownRolls.isEmpty) return;
    if (e.upcomingAt(now())) {
      _set(state.copyWith(shooting: true));
      return;
    }
    final rolls = [for (final id in e.knownRolls) CameraCatalog.byId(id)];
    final selected = ref.read(selectedCameraProvider);
    final mode = ref.read(appModeProvider);
    final target = rolls.where((r) => r.mode == mode).firstOrNull ?? rolls.first;
    if (!state.shooting) {
      // (their own, for stepping out: the ones in hand that aren't the event's)
      await prefsOf(ref)?.setString(
        PrefKeys.partyOwnCamera,
        jsonEncode({
          for (final m in AppMode.values)
            if (!e.knownRolls.contains(selected[m])) m.name: selected[m],
        }),
      );
    }
    // The camera first, then shooting, then the mode: no change along the
    // way is taken for stepping out (followCamera).
    if (!e.knownRolls.contains(selected[target.mode])) {
      await ref.read(selectedCameraProvider.notifier).select(target.mode, target.id);
    }
    _set(state.copyWith(shooting: true));
    await ref.read(appModeProvider.notifier).set(target.mode);
  }

  /// Shots are the person's own again; their own cameras go back in.
  Future<void> stepOut({bool restoreCamera = true}) async {
    if (!state.shooting) return;
    _set(state.copyWith(shooting: false));
    if (!restoreCamera) return;
    Map<String, Object?> own;
    try {
      own = (jsonDecode(prefsOf(ref)?.getString(PrefKeys.partyOwnCamera) ?? '{}') as Map)
          .cast<String, Object?>();
    } catch (_) {
      return;
    }
    final pro = ref.read(proProvider);
    for (final m in AppMode.values) {
      final id = own[m.name];
      if (id is! String || !CameraCatalog.all.any((s) => s.id == id && s.mode == m)) continue;
      if (!CameraCatalog.byId(id).pro || pro) await ref.read(selectedCameraProvider.notifier).select(m, id);
    }
  }

  /// The camera in hand changed (SelectedCameraNotifier, AppModeNotifier).
  /// The other mode, when the event has a camera there: that one goes in.
  /// Anything else that isn't the event's steps out. The camera's providers
  /// call this; the event never depends on them.
  ///
  /// [modeSwitch]: the camera came with a switch of mode (the toss).
  void followCamera(CameraSpec spec, {bool modeSwitch = false}) {
    final e = state.active;
    if (!state.shooting || e == null || !e.liveAt(now()) || e.knownRolls.contains(spec.id)) return;
    final there = [
      for (final id in e.knownRolls)
        if (CameraCatalog.byId(id).mode == spec.mode) id,
    ];
    if (modeSwitch && there.isNotEmpty) {
      unawaited(ref.read(selectedCameraProvider.notifier).select(spec.mode, there.first));
    } else {
      unawaited(stepOut(restoreCamera: false));
    }
  }

  /// Shot counts this phone raised itself, and when (an older answer from
  /// the server doesn't take them back down for a minute).
  final _floors = <String, (int, DateTime)>{};

  /// A shot just went into [partyId]: its count goes up now, and the server
  /// hears at once (before the shot is developed or sent).
  void taken(String partyId, String shotId, DateTime at) {
    final e = state.events.where((x) => x.id == partyId).firstOrNull;
    if (e == null) return;
    _floors[partyId] = (e.shots + 1, DateTime.now());
    PartyMine.set(partyId, PartyMine.count(partyId) + 1);
    _set(
      state.copyWith(
        events: [for (final x in state.events) x.id == partyId ? x.copyWith(shots: e.shots + 1) : x],
      ),
    );
    unawaited(ref.read(partyApiProvider).said(partyId, shotId, at).then((_) {}, onError: (Object _) {}));
  }

  /// The live count from the photo list (everyone's shots as they're taken).
  void liveShots(String partyId, int n) {
    final e = state.events.where((x) => x.id == partyId).firstOrNull;
    if (e == null || e.shots == n) return;
    update(e.copyWith(shots: n));
  }

  /// The party's state as a photo list brought it along (x-dr-event: its
  /// end, reveal, guests, joining, this phone's role), merged in when it
  /// differs: the Corkboard, widgets and board stay right with no request
  /// of their own.
  void merge(String partyId, Map<String, Object?> st) {
    final e = state.events.where((x) => x.id == partyId).firstOrNull;
    if (e == null) return;
    DateTime? at(String k) =>
        st[k] is num ? DateTime.fromMillisecondsSinceEpoch((st[k]! as num).toInt()) : null;
    PartyRole? role;
    try {
      role = st['role'] is String ? PartyRole.values.byName(st['role']! as String) : null;
    } catch (_) {}
    final next = e.copyWith(
      endsAt: at('ends'),
      revealAt: at('reveal_at'),
      keptUntil: at('kept'),
      guests: (st['guests'] as num?)?.toInt(),
      shots: (st['shots'] as num?)?.toInt(),
      joiningOpen: st['open'] as bool?,
      role: role,
      removed: st['removed'] as bool?,
    );
    final same =
        next.endsAt == e.endsAt &&
        next.revealAt == e.revealAt &&
        next.keptUntil == e.keptUntil &&
        next.guests == e.guests &&
        next.shots == e.shots &&
        next.joiningOpen == e.joiningOpen &&
        next.role == e.role &&
        next.removed == e.removed;
    if (!same) update(next);
  }

  /// The event as the server has it now.
  void update(PartyEvent e) {
    if (!state.events.any((x) => x.id == e.id)) return;
    final floor = _floors[e.id];
    if (floor != null) {
      if (DateTime.now().difference(floor.$2) > const Duration(minutes: 1) || e.shots >= floor.$1) {
        _floors.remove(e.id);
      } else {
        e = e.copyWith(shots: floor.$1);
      }
    }
    // (its photos no longer kept: it goes from the phone)
    if (!e.keptAt(now())) {
      unawaited(forget(e.id));
      return;
    }
    _set(state.copyWith(events: [for (final x in state.events) x.id == e.id ? e : x]));
  }

  /// A new party, on screen at once: [pending] stands in (Working out the
  /// details…) while [made] finishes on the server, then the real one takes
  /// its place and the camera goes in. If the server says no, it goes and
  /// [onFailed] hears why.
  Future<void> create(
    PartyEvent pending,
    Future<PartyEvent> made, {
    void Function(String why)? onFailed,
  }) async {
    _set(state.copyWith(events: [pending, ...state.events], activeId: pending.id, shooting: false));
    try {
      final e = await made;
      final events = [
        e,
        for (final x in state.events)
          if (x.id != pending.id && x.id != e.id) x,
      ];
      _set(state.copyWith(events: events, activeId: e.id, clearPending: true));
      await shootIn();
    } catch (err) {
      await forget(pending.id);
      onFailed?.call(
        err is PartyApiException ? err.message : "Couldn't start it. Check your signal and try again.",
      );
    }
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
    _prune({for (final x in events) x.id});
  }

  void _prune(Set<String> keep) {
    try {
      unawaited(ref.read(partyApiProvider).prune(keep));
    } catch (_) {}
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

/// The event this phone joined that hasn't opened yet (the camera says
/// when it opens).
final partyUpcomingProvider = Provider<PartyEvent?>((ref) {
  final s = ref.watch(partyProvider);
  final e = s.active;
  return s.shooting && e != null && !e.removed && e.upcomingAt(PartyNotifier.now()) ? e : null;
});

/// Joins [code] as [name]: the server says yes, and the event is in hand.
Future<PartyEvent> joinParty(WidgetRef ref, String code, {required String name}) async {
  final e = await ref.read(partyApiProvider).join(code, name: name);
  await ref.read(partyProvider.notifier).joined(e);
  return e;
}
