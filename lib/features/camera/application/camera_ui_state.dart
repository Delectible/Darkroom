import 'package:camera/camera.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../party/application/party_state.dart';
import '../../../core/device/gallery_check.dart';
import '../../../core/diagnostics/develop_stats.dart';
import '../../../core/monetization/pro.dart';
import '../../../core/processing/photo_pipeline.dart';
import '../../../core/providers.dart';
import '../../../core/settings/settings_repository.dart';
import '../../cameras/domain/camera_catalog.dart';
import '../../cameras/domain/camera_spec.dart';
import '../../settings/application/settings_controllers.dart';

/// SharedPreferences keys (the cache allow-list is built from this set).
class PrefKeys {
  const PrefKeys._();

  static const mode = 'ui.mode';
  static const cameraFilm = 'ui.camera.film';
  static const cameraDigital = 'ui.camera.digital';
  static const flashFilm = 'ui.flash.film';
  static const flashDigital = 'ui.flash.digital';
  static const explorerView = 'ui.explorer.view';
  static const explorerSort = 'ui.explorer.sort';
  static const explorerSortAsc = 'ui.explorer.sortAsc';
  static const explorerFilter = 'ui.explorer.filter';
  static const explorerTree = 'ui.explorer.tree';

  /// Starred photos and reels (ids): the Favourites filters.
  static const favourites = 'media.favourites';

  /// First-run tour seen (and the name the user gave, if any).
  static const onboarded = 'user.onboarded';
  static const userName = 'user.name';

  /// Skipped the tour before its moves: the camera says "New here?" once.
  static const tourSkipped = 'user.tourSkipped';

  /// The sample prints have been put up on the corkboard (once).
  static const samplesSeeded = 'corkboard.samples';

  /// The last few launches' timings (LaunchTimer, Debug > Performance Report).
  static const launchTimes = 'debug.launchTimes';

  /// Film Engine 2 (Debug switch), and this phone's GPU check for it
  /// (Fe2Engine: the app version it ran on and how it went, JSON).
  static const fe2 = 'debug.fe2';
  static const fe2Probe = 'debug.fe2Probe';
  static const fe2Log = 'debug.fe2Log';

  /// A GPU print under way (the version); still set at a start = it crashed.
  static const fe2GpuBusy = 'debug.fe2GpuBusy';
  static const fe2Cpu = 'debug.fe2Cpu';
  static const captureDecode = 'debug.captureDecode';

  /// How long the last few shots of each film took to develop (DevelopPace).
  static const developPace = 'stats.pace';

  /// The first start began with Fancy graphics off (a slow phone): say so
  /// once the tour is done.
  static const lowGraphicsNote = 'ui.lowGraphicsNote';

  /// The digital body's finish (the live 3D model's skins).
  static const bodyFinish = 'ui.body.finish';

  /// The film body's finish (see CameraSkins).
  static const filmFinish = 'ui.film.finish';

  /// Camera skins earned in the mini games.
  static const skinsUnlocked = 'skins.unlocked';

  /// The games' counts toward the skins (`stat=value` strings).
  static const skinProgress = 'skins.progress';

  /// The Win98 colour scheme's name (Tools > Options > Themes).
  static const win98Theme = 'ui.win98.theme';
  static const win98Monitor = 'ui.win98.monitor';

  /// Darkroom 98's display settings (JSON, `Win98Display`).
  static const win98Display = 'ui.win98.display';

  /// iOS: the reason for full photo-library access was shown (once).
  static const galleryAsked = 'gallery.asked';

  /// Prints whose "no longer in your photos" note was dismissed: never
  /// mentioned again.
  static const galleryDismissed = 'gallery.dismissed';

  /// Saved prints whose copy isn't on the phone now (deleted, or moved to
  /// the cloud by a backup app): still saved, Save again offered.
  static const galleryGone = 'gallery.gone';

  /// Each print's frame, if not the classic white border (print_frames.dart).
  static const printFrames = 'print.frames';

  /// Darkroom Pro unlocked (bought, restored, or switched on in Debug).
  static const pro = 'pro.unlocked';

  /// Pro came from the store (so a refund can take it back; Debug's switch
  /// is left alone).
  static const proBought = 'pro.bought';

  /// The free version's film roll and battery for today (JSON).
  static const allowance = 'allowance.today';

  /// The store rating prompt: app launches, prints developed, and whether
  /// it was asked (once, ever).
  static const launches = 'review.launches';
  static const developed = 'review.developed';
  static const reviewAsked = 'review.asked';

  /// The launch screen's last line (the next launch shows another).
  static const launchLine = 'launch.line';

  /// The "Things feeling slow?" sheet was shown (it asks once, ever).
  static const lagAsked = 'lag.asked';

  /// Notes from the lab waiting for their prints to develop (shot id ->
  /// note, JSON); shown with the print as it comes out.
  static const labNotes = 'lab.notes';

  /// Development stats (Debug window) and whether the slow-phone note was shown.
  static const developStats = DevelopStats.key;

  /// Which photo-library entry holds each saved file (survives renames).
  static const galleryLinks = GalleryLinks.key;

  /// C: files opened in the viewer, and when tracking began (older files
  /// count as seen): the blue dot on the C: tab.
  static const cSeen = 'explorer.c.seen';
  static const cSeenSince = 'explorer.c.seenSince';

  /// Party Roll (lib/features/party): the preview switch (Debug), the
  /// events joined, the one in hand and whether shots go to it, an invite
  /// waiting to be opened, the camera to go back to on stepping out, and the
  /// on-phone stand-in for the server until it exists.
  static const partyEnabled = 'party.enabled';
  static const partyEvents = 'party.events';
  static const partyActive = 'party.active';
  static const partyShooting = 'party.shooting';
  static const partyPending = 'party.pending';
  static const partyOwnCamera = 'party.ownCamera';
  static const partyLocal = 'party.local';

  /// This phone is a Party Roll moderator device (enrolled in Debug), and
  /// the push topic its alerts come on.
  static const moderator = 'party.moderator';

  /// The Party Roll rules were agreed to (once per phone).
  static const partyRules = 'party.rules';
  static const moderatorTopic = 'party.moderatorTopic';

  /// Parties the viewfinder has already said "your photos now go to" for.
  static const partyAnnounced = 'party.announced';

  /// Android: the Live Update (developing, Party Roll) on the lock screen.
  static const liveUpdate = 'live.update';

  /// The Debug window was opened with the password on this phone (its key).
  static const debugUnlocked = 'debug.unlocked';

  static const all = <String>{
    developPace,
    debugUnlocked,
    moderator,
    moderatorTopic,
    partyRules,
    partyEnabled,
    partyEvents,
    partyActive,
    partyShooting,
    partyPending,
    partyOwnCamera,
    partyLocal,
    partyAnnounced,
    liveUpdate,
    'party.vault.key', // (PartyVault.prefKeys)
    'party.vault.invite',
    'party.vault.events',
    mode,
    cameraFilm,
    cameraDigital,
    flashFilm,
    flashDigital,
    explorerView,
    explorerSort,
    explorerSortAsc,
    explorerFilter,
    explorerTree,
    onboarded,
    userName,
    tourSkipped,
    samplesSeeded,
    launchTimes,
    fe2,
    fe2Probe,
    fe2Log,
    fe2GpuBusy,
    fe2Cpu,
    captureDecode,
    'quality.v2.gpu', // (Quality.keys; checked by test/pref_keys_test.dart)
    'quality.v2.ui',
    'quality.gpu', // (Quality.oldKeys: dropped at start)
    'quality.ui',
    lowGraphicsNote,
    bodyFinish,
    filmFinish,
    skinsUnlocked,
    skinProgress,
    win98Theme,
    win98Monitor,
    win98Display,
    galleryAsked,
    galleryDismissed,
    galleryGone,
    favourites,
    printFrames,
    pro,
    proBought,
    allowance,
    launches,
    developed,
    reviewAsked,
    launchLine,
    lagAsked,
    labNotes,
    developStats,
    galleryLinks,
    cSeen,
    cSeenSince,
    ...highScores,
    studioItems,
    studioPages,
  };

  /// The prints sent to the Studio (their ids), in the order they went.
  static const studioItems = 'studio.items';

  /// The Studio book's pages as arranged by hand (JSON: a list of pages,
  /// each a list of piece ids); empty until something is moved.
  static const studioPages = 'studio.pages';

  /// Darkroom 98's high scores (HighScores, games/high_scores.dart). Every
  /// key the app reads or writes must be in [all] (the cache refuses the
  /// rest: High Scores came up blank, 2.2.13).
  static const hsSolitaireTime = 'hs.solitaire.time';
  static const hsSolitaireWins = 'hs.solitaire.wins';
  static const hsMinesBeginner = 'hs.mines.beginner';
  static const hsMinesIntermediate = 'hs.mines.intermediate';
  static const hsBricks = 'hs.bricks';
  static const hsPinball = 'hs.pinball';
  static const hsPinballRank = 'hs.pinball.rank';
  static const hsPinballRankN = 'hs.pinball.rank.n';
  static const highScores = <String>{
    hsSolitaireTime,
    hsSolitaireWins,
    hsMinesBeginner,
    hsMinesIntermediate,
    hsBricks,
    hsPinball,
    hsPinballRank,
    hsPinballRankN,
  };
}

/// What the user asked to be called (first-run tour), or null.
class UserNameNotifier extends Notifier<String?> {
  @override
  String? build() {
    final v = ref.read(sharedPrefsProvider).getString(PrefKeys.userName)?.trim();
    return v == null || v.isEmpty ? null : v;
  }

  Future<void> set(String? name) async {
    final v = name?.trim() ?? '';
    state = v.isEmpty ? null : v;
    final p = ref.read(sharedPrefsProvider);
    if (v.isEmpty) {
      await p.remove(PrefKeys.userName);
    } else {
      await p.setString(PrefKeys.userName, v);
    }
  }
}

final userNameProvider = NotifierProvider<UserNameNotifier, String?>(UserNameNotifier.new);

/// The Win98 colour scheme's name (null: Standard).
class Win98ThemeNotifier extends Notifier<String?> {
  @override
  String? build() => ref.read(sharedPrefsProvider).getString(PrefKeys.win98Theme);

  Future<void> set(String name) async {
    state = name;
    await ref.read(sharedPrefsProvider).setString(PrefKeys.win98Theme, name);
  }
}

final win98ThemeProvider = NotifierProvider<Win98ThemeNotifier, String?>(Win98ThemeNotifier.new);

/// The Darkroom 98 monitor's plastic (Tools > Options > Monitor; null: Beige).
class Win98MonitorNotifier extends Notifier<String?> {
  @override
  String? build() {
    try {
      return ref.read(sharedPrefsProvider).getString(PrefKeys.win98Monitor);
    } catch (_) {
      return null; // tests without prefs
    }
  }

  Future<void> set(String name) async {
    state = name;
    await ref.read(sharedPrefsProvider).setString(PrefKeys.win98Monitor, name);
  }
}

final win98MonitorProvider = NotifierProvider<Win98MonitorNotifier, String?>(Win98MonitorNotifier.new);

class AppModeNotifier extends Notifier<AppMode> {
  @override
  AppMode build() {
    final v = ref.read(sharedPrefsProvider).getString(PrefKeys.mode);
    return v == AppMode.digital.name ? AppMode.digital : AppMode.film;
  }

  Future<void> set(AppMode mode) async {
    if (mode == state) return;
    state = mode;
    // (a Party Roll event steps out on the digital cameras)
    ref
        .read(partyProvider.notifier)
        .followCamera(CameraCatalog.byId(ref.read(selectedCameraProvider)[mode]!), modeSwitch: true);
    await ref.read(sharedPrefsProvider).setString(PrefKeys.mode, mode.name);
  }

  Future<void> toggle() => set(state == AppMode.film ? AppMode.digital : AppMode.film);
}

final appModeProvider = NotifierProvider<AppModeNotifier, AppMode>(AppModeNotifier.new);

/// Selected camera per mode (each mode remembers its own stock/body).
class SelectedCameraNotifier extends Notifier<Map<AppMode, String>> {
  @override
  Map<AppMode, String> build() {
    final prefs = ref.read(sharedPrefsProvider);
    String pick(String key, List<CameraSpec> list) {
      final id = prefs.getString(key);
      return list.any((c) => c.id == id) ? id! : list.first.id;
    }

    return {
      AppMode.film: pick(PrefKeys.cameraFilm, CameraCatalog.film),
      AppMode.digital: pick(PrefKeys.cameraDigital, CameraCatalog.digital),
    };
  }

  Future<void> select(AppMode mode, String id) async {
    if (state[mode] == id) return;
    state = {...state, mode: id};
    // (a Party Roll event steps out for anything but its rolls)
    if (ref.read(appModeProvider) == mode) {
      ref.read(partyProvider.notifier).followCamera(CameraCatalog.byId(id));
    }
    await ref
        .read(sharedPrefsProvider)
        .setString(mode == AppMode.film ? PrefKeys.cameraFilm : PrefKeys.cameraDigital, id);
  }

  /// Next / previous stock or body in catalog order (wraps around). Without
  /// Pro it only shuffles through the free ones (the picker shows the rest).
  Future<void> step(AppMode mode, int delta) {
    final pro = ref.read(proProvider);
    // In a Party Roll event: through its cameras in this mode only.
    final party = [
      for (final id in ref.read(partyShootingProvider)?.knownRolls ?? const <String>[])
        if (CameraCatalog.byId(id).mode == mode) CameraCatalog.byId(id),
    ];
    final list = party.isNotEmpty
        ? party
        : [
            for (final c in CameraCatalog.forMode(mode))
              if (pro || !c.pro) c,
          ];
    final i = list.indexWhere((c) => c.id == state[mode]);
    if (i < 0) return select(mode, (delta > 0 ? list.first : list.last).id);
    return select(mode, list[(i + delta) % list.length].id);
  }
}

final selectedCameraProvider = NotifierProvider<SelectedCameraNotifier, Map<AppMode, String>>(
  SelectedCameraNotifier.new,
);

final activeSpecProvider = Provider<CameraSpec>((ref) {
  final mode = ref.watch(appModeProvider);
  final id = ref.watch(selectedCameraProvider)[mode]!;
  return CameraCatalog.byId(id);
});

final activeCameraSettingsProvider = Provider<CameraLocalSettings>((ref) {
  final spec = ref.watch(activeSpecProvider);
  return ref.watch(cameraSettingsProvider)[spec.id] ?? CameraLocalSettings.defaultsFor(spec);
});

class FlashNotifier extends Notifier<Map<AppMode, FlashSetting>> {
  @override
  Map<AppMode, FlashSetting> build() {
    final prefs = ref.read(sharedPrefsProvider);
    FlashSetting read(String k) => FlashSetting.values.asNameMap()[prefs.getString(k)] ?? FlashSetting.auto;
    return {AppMode.film: read(PrefKeys.flashFilm), AppMode.digital: read(PrefKeys.flashDigital)};
  }

  Future<void> cycle(AppMode mode) async {
    const order = [FlashSetting.auto, FlashSetting.on, FlashSetting.off];
    final next = order[(order.indexOf(state[mode]!) + 1) % order.length];
    state = {...state, mode: next};
    await ref
        .read(sharedPrefsProvider)
        .setString(mode == AppMode.film ? PrefKeys.flashFilm : PrefKeys.flashDigital, next.name);
  }
}

final flashProvider = NotifierProvider<FlashNotifier, Map<AppMode, FlashSetting>>(FlashNotifier.new);

final activeFlashProvider = Provider<FlashSetting>((ref) {
  return ref.watch(flashProvider)[ref.watch(appModeProvider)]!;
});

class LensNotifier extends Notifier<CameraLensDirection> {
  @override
  CameraLensDirection build() => CameraLensDirection.back;

  void toggle() =>
      state = state == CameraLensDirection.back ? CameraLensDirection.front : CameraLensDirection.back;
}

final lensProvider = NotifierProvider<LensNotifier, CameraLensDirection>(LensNotifier.new);

/// The plugin preset a body opens the camera with.
///
/// The camera plugin uses one preset for the live preview and the capture,
/// and changing it means closing and reopening the camera (the viewfinder
/// drops out). So bodies share as few presets as possible: every stills
/// body takes `max` (on Android, CameraX gives the still the full sensor
/// and keeps the preview preview-sized; digital looks shrink the still
/// anyway), every video body `veryHigh` (1080p recordings; `max` would
/// record 4K for the filters to chew through). Only a switch between a
/// stills body and a video body reopens the camera.
ResolutionPreset presetFor(CameraSpec spec) =>
    spec.recordsVideo ? ResolutionPreset.veryHigh : ResolutionPreset.max;

final activeGlobalSettingsProvider = Provider<GlobalSettings>((ref) => ref.watch(globalSettingsProvider));
