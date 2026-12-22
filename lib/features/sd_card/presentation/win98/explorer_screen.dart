import 'dart:async';

import '../../../../core/diagnostics/probe.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../party/presentation/moderator_screen.dart';

import '../../../../core/audio/sfx.dart';
import '../../../../core/diagnostics/speed_test_run.dart';
import '../../../../core/diagnostics/screenshot_hide.dart';

import '../../../../core/db/media_repository.dart';
import '../../../../core/providers.dart';
import '../../../../core/review/review_prompt.dart';
import '../../../../core/support/support.dart';
import '../../../viewer/presentation/media_actions.dart';
import '../../application/sd_card_controller.dart';
import '../../../camera/application/camera_ui_state.dart' show PrefKeys, win98ThemeProvider;
import '../../../help/how_it_works_screen.dart';
import '../../../settings/application/settings_controllers.dart' show globalSettingsProvider;
import 'debug_menu.dart';
import 'explorer_dialogs.dart';
import 'explorer_panes.dart';
import '../../../cameras/domain/camera_catalog.dart';
import 'photo_room/photo_room.dart';
import 'photo_room/photo_room_render.dart' show repairPhotoRoomThumbs;
import 'party_window.dart';
import 'pixel_icons.dart';
import 'win98_viewer.dart';
import 'games/bricks.dart';
import 'games/minesweeper.dart';
import 'games/pinball.dart';
import 'games/solitaire.dart';
import 'win98_programs.dart';
import 'win98_shutdown.dart';
import 'win98_display.dart';
import 'win98_widgets.dart';
import 'win98_monitor.dart';
import 'win98_savers.dart';
import 'games/games_folder.dart';

export 'win98_monitor.dart' show ExplorerMonitor;
import '../../../../core/device/physical_orientation.dart';
import '../../../../core/device/system_gestures.dart';
import '../../../../core/device/upright.dart';

/// Digital Mode's file manager, styled after the 9x Explorer.
///
///  * SD Card (E:) — where new shots land. Files here are *locked*: opening
///    one offers to move it to C:.
///  * Local Disk (C:) — files moved off the card (and into the phone's photo
///    library). These open in the viewer.
///  * My Computer — the drives.
class ExplorerScreen extends ConsumerStatefulWidget {
  const ExplorerScreen({super.key, this.playGame = false, this.openId});

  /// A picture to open once the monitor is in (a widget's latest photo).
  final String? openId;

  /// Opened to pass the wait for prints (the corkboard's "Play a game"):
  /// a random game starts once the monitor has slid in.
  final bool playGame;

  /// The explorer arrives on its monitor: an off-white plastic set slides
  /// in from the right (the way the swipe went) and comes to rest against
  /// the left edge; however the explorer is closed, it slides back out.
  /// [openId] (a widget's photo): there at once, no slide, the photo
  /// opened straight away.
  static PageRouteBuilder<void> slideIn({bool playGame = false, String? openId}) => PageRouteBuilder<void>(
    settings: UprightApp.landscape,
    transitionDuration: openId != null ? Duration.zero : slideDuration,
    reverseTransitionDuration: const Duration(milliseconds: 460),
    pageBuilder: (context, _, _) {
      final off = GlobalKey<CrtSwitchOffState>();
      return UprightPage(
        child: _SwipeToClose(
          off: off,
          child: ExplorerMonitor(
            child: CrtSwitchOff(
              key: off,
              child: Win98SaverWatch(
                child: ExplorerScreen(playGame: playGame, openId: openId),
              ),
            ),
          ),
        ),
      );
    },
    transitionsBuilder: (context, a, _, child) => SlideTransition(
      position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(
        CurvedAnimation(parent: a, curve: const Cubic(0.3, 0.0, 0.5, 0.94), reverseCurve: Curves.easeInCubic),
      ),
      // The shadow it casts on the camera: a gradient strip, not a blur
      // (a full-screen blur cost slower phones a frame every frame).
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          const Positioned(
            left: -44,
            width: 44,
            top: 0,
            bottom: 0,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0x00000000), Color(0x66000000), Color(0xCC000000)],
                    stops: [0, 0.6, 1],
                  ),
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    ),
  );

  static const slideDuration = Duration(milliseconds: 820);

  @override
  ConsumerState<ExplorerScreen> createState() => _ExplorerScreenState();
}

class _ExplorerScreenState extends ConsumerState<ExplorerScreen> with SingleTickerProviderStateMixin {
  /// The explorer's window: its × shuts it (shrinking to the taskbar) and
  /// leaves the desktop; Start > My Pictures opens it again. Leaving
  /// Darkroom 98 and coming back opens it as usual.
  late final _window =
      AnimationController(
        vsync: this,
        value: 1,
        duration: const Duration(milliseconds: 160),
        reverseDuration: const Duration(milliseconds: 220),
      )..addStatusListener((s) {
        if (mounted && (s == AnimationStatus.dismissed || s == AnimationStatus.forward)) setState(() {});
      });

  void _closeWindow() {
    _closeStart();
    unawaited(_window.reverse());
  }

  void _openWindow() {
    if (_window.status == AnimationStatus.forward || _window.isCompleted) return;
    unawaited(_window.forward());
  }

  final _sdScroll = ScrollController();
  final _cScroll = ScrollController();
  final _aScroll = ScrollController();
  final Set<String> _selected = {};

  /// The Photo Room folder picked (first tap; the second opens it).
  bool _folderPicked = false;

  /// Edit > Multi-Select: taps add and remove files, nothing opens.
  bool _multi = false;
  ExplorerPlace? _place;

  /// Shut Down plays its own tune and switch-off, not the exit chime.
  bool _shutDown = false;

  @override
  void initState() {
    super.initState();
    SpeedTestRun.explorerShow = _speedTestShow;
    SpeedTestRun.explorerScroll = _speedTestScroll;
    // The saved colour scheme (Tools > Settings > Themes), before anything draws.
    W98.scheme = Win98Scheme.byName(ref.read(win98ThemeProvider));
    for (final s in Sfx.windows98) {
      unawaited(s.preload());
    }
    final openId = widget.openId;
    // (straight to a widget's photo: no login chime)
    if (openId == null) Sfx.w98Login.play();
    if (openId != null) {
      // Opened from a widget's photo: that picture, at once.
      unawaited(() async {
        final item = await ref.read(sdCardRepositoryProvider).byId(openId);
        if (item == null || !mounted) return;
        // (its folder's list may still be loading: a moment for it, no more)
        final drive = CameraCatalog.isPhotoRoom(item.cameraId) ? Drive.photoRoom : Drive.c;
        for (var i = 0; i < 40 && mounted; i++) {
          if (ref.read(explorerItemsProvider(drive)).any((m) => m.id == openId) || item.onSdCard) break;
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        if (mounted) await _open(item);
      }());
    }
    if (widget.playGame) {
      // (no gallery check: its message would land on the game)
      _galleryTimer = Timer(ExplorerScreen.slideDuration + const Duration(milliseconds: 250), () {
        if (!mounted) return;
        final games = [showSolitaire, showBricks, showPinball, showMinesweeper];
        unawaited(games[math.Random().nextInt(games.length)](context));
      });
      return;
    }
    // After the login chime: any C: file deleted from the phone's photos?
    _galleryTimer = Timer(const Duration(milliseconds: 1600), () async {
      try {
        await _checkGallery();
      } catch (e) {
        debugPrint('Gallery check skipped: $e');
      }
    });
  }

  /// Files on C: whose copy in the phone's Darkroom album was deleted:
  /// offered to copy back (No: they're just marked not copied, and File >
  /// Copy to Photos does it later).
  Timer? _galleryTimer;

  Future<void> _checkGallery() async {
    if (!mounted) return;
    final repo = ref.read(sdCardRepositoryProvider);
    final onC = (await repo.readyItems()).where((m) => !m.onSdCard).toList();
    // (the ones an older version unmarked when their copy left the phone,
    // and the user waved off: saved again)
    final waved = ref.read(sharedPrefsProvider).getStringList(PrefKeys.galleryDismissed) ?? const [];
    final unmarked = [
      for (final m in onC)
        if (!m.isSaved && waved.contains(m.id)) m.id,
    ];
    if (unmarked.isNotEmpty) await repo.markSaved(unmarked);
    if (!mounted || !onC.any((m) => m.isSaved || unmarked.contains(m.id))) return;
    final prefs = ref.read(sharedPrefsProvider);
    final allowed = await galleryCheckAllowed(
      alreadyAsked: prefs.getBool(PrefKeys.galleryAsked) ?? false,
      markAsked: () => unawaited(prefs.setBool(PrefKeys.galleryAsked, true)),
      explain: () async =>
          mounted &&
          await _box(
                'Darkroom',
                "If you delete a picture from your phone's photos, Darkroom can notice and offer to copy it "
                    'back from C:. To do that it needs to see your photo library. It only looks in its own albums.',
                icon: Win98MessageIcon.question,
                buttons: const ['Continue', 'Not now'],
              ) ==
              0,
    );
    if (!allowed || !mounted) return;
    // A copy renamed in the phone's own files app keeps its place: C: takes
    // the new name too.
    final missing = await missingFromGallery(
      onC,
      digitalAlbum,
      links: ref.read(galleryLinksProvider),
      onRenamed: (m, name) => renameMedia(repo, m, name),
    );
    if (missing == null || missing.isEmpty || !mounted) return;
    // Once saved, always saved (2.1.1): a copy that left the phone (deleted,
    // or a backup app freed up space) doesn't make the file unsaved, so
    // nothing gets copied twice. Files the user already said No to stay
    // quiet (File > Copy to Photos still works on them).
    final dismissed = prefs.getStringList(PrefKeys.galleryDismissed) ?? const [];
    final ask = [
      for (final m in missing)
        if (!dismissed.contains(m.id)) m,
    ];
    if (ask.isEmpty || !mounted) return;
    final n = ask.length;
    final what = n == 1 ? "'${ask.first.fileName}' is" : '$n files on Local Disk (C:) are';
    final r = await _box(
      'Missing from Photos',
      "$what no longer in your phone's Darkroom album: deleted, or moved to the cloud by a "
          "backup app. Copy ${n == 1 ? 'it' : 'them'} back?",
      icon: Win98MessageIcon.question,
      buttons: const ['Yes', 'No'],
    );
    if (r == 0) {
      if (mounted) await _copyToPhotos(ask);
      return;
    }
    // No (or closed): don't ask about these again.
    final now = prefs.getStringList(PrefKeys.galleryDismissed) ?? const [];
    await prefs.setStringList(PrefKeys.galleryDismissed, {...now, for (final m in ask) m.id}.toList());
  }

  /// Copies C: files (back) into the phone's Darkroom album.
  Future<void> _copyToPhotos(List<MediaItem> items) async {
    final repo = ref.read(sdCardRepositoryProvider);
    var failed = 0;
    for (final m in items) {
      if (await keepMedia(repo, m, album: digitalAlbum, moveToC: true) != null) failed++;
    }
    if (failed > 0 && mounted) {
      await _box('Copy to Photos', "$failed file(s) couldn't be copied.", icon: Win98MessageIcon.warning);
    }
  }

  /// Run Speed Test: the drive with the most files, its window open, in
  /// [view]; the view it was in.
  String? _speedTestShow(String? view) {
    if (!mounted) return null;
    // (no screen saver halfway through: the run's scrolling has no finger)
    Win98Idle.poke();
    final prefs = ref.read(explorerPrefsProvider);
    final was = prefs.view.name;
    _closeStart();
    _openWindow();
    final sd = ref.read(sdCardFilesProvider).length, c = ref.read(cDriveFilesProvider).length;
    final place = sd > c ? ExplorerPlace.sd : ExplorerPlace.c;
    if (_current != place) _go(place);
    final want = switch (view) {
      'large' || 'largeIcons' => ExplorerView.largeIcons,
      'small' || 'smallIcons' => ExplorerView.smallIcons,
      'details' => ExplorerView.details,
      _ => null,
    };
    if (want != null && want != prefs.view) ref.read(explorerPrefsProvider.notifier).setView(want);
    return was;
  }

  ScrollController? _speedTestScroll() => switch (_current) {
    ExplorerPlace.sd => _sdScroll,
    ExplorerPlace.floppy => _aScroll,
    _ => _cScroll,
  };

  @override
  void dispose() {
    if (SpeedTestRun.explorerShow == _speedTestShow) {
      SpeedTestRun.explorerShow = null;
      SpeedTestRun.explorerScroll = null;
    }
    _galleryTimer?.cancel();
    _window.dispose();
    if (!_shutDown) Sfx.w98Exit.play();
    _sdScroll.dispose();
    _cScroll.dispose();
    _aScroll.dispose();
    super.dispose();
  }

  static const _waitingDot = Color(0xFFE02020);
  static const _newDot = Color(0xFF2070F0);

  ExplorerPlace get _current {
    if (_place != null) return _place!;
    if (ref.read(sdCardFilesProvider).isNotEmpty) return ExplorerPlace.sd;
    if (ref.read(floppyFilesProvider).isNotEmpty) return ExplorerPlace.floppy;
    if (ref.read(cDriveFilesProvider).isNotEmpty) return ExplorerPlace.c;
    return ExplorerPlace.myComputer;
  }

  void _go(ExplorerPlace p) {
    setState(() {
      _place = p;
      _selected.clear();
      _folderPicked = false;
    });
    if (p == ExplorerPlace.photoRoom) {
      // (thumbnails from before 2.3.7 drawn again from their files, once)
      unawaited(
        repairPhotoRoomThumbs(ref.read(photoRoomFolderProvider)).then((changed) {
          if (!changed || !mounted) return;
          PaintingBinding.instance.imageCache
            ..clear()
            ..clearLiveImages();
          setState(() {});
        }),
      );
    }
  }

  Future<int?> _box(
    String title,
    String msg, {
    Win98MessageIcon icon = Win98MessageIcon.info,
    List<String> buttons = const ['OK'],
  }) => win98Box(context, title, msg, icon: icon, buttons: buttons);

  // ---- actions ---------------------------------------------------------------

  Future<void> _open(MediaItem item) async {
    if (item.isStuck) {
      final r = await _box(
        item.fileName,
        "This file couldn't be written. The original is safe, and it's tried again after the next update "
        'of Darkroom.\n\n${item.error ?? 'Unknown error'}',
        icon: Win98MessageIcon.error,
        buttons: const ['Retry', 'Save Original', 'Delete', 'Copy', 'Close'],
      );
      switch (r) {
        case 0:
          await ref.read(captureProcessorProvider).retry(ref.read(sdCardRepositoryProvider), item);
        case 1:
          final error = await saveOriginal(item);
          if (mounted) await _box(item.fileName, error ?? 'The original was saved to your photos.');
        case 2:
          await deleteMedia(ref.read(sdCardRepositoryProvider), item);
        case 3:
          await Clipboard.setData(ClipboardData(text: errorReport(item)));
      }
      return;
    }
    if (item.status == MediaStatus.failed) {
      final r = await _box(
        item.fileName,
        'The file is corrupt and cannot be opened.\n\n${item.error ?? 'Unknown error'}\n\nDelete it?',
        icon: Win98MessageIcon.error,
        buttons: const ['Delete', 'Keep', 'Copy'],
      );
      if (r == 0) await deleteMedia(ref.read(sdCardRepositoryProvider), item);
      if (r == 2) await Clipboard.setData(ClipboardData(text: errorReport(item)));
      return;
    }
    if (!item.isReady) {
      await _box(
        item.fileName,
        'This file is still being written to the card.\n\nPlease wait a moment.',
        icon: Win98MessageIcon.warning,
      );
      return;
    }
    if (item.onSdCard && ref.read(floppyFilesProvider).any((m) => m.id == item.id)) {
      final r = await _box(
        '3½ Floppy (A:)',
        "'${item.fileName}' was captured from tape onto ${floppiesFor(item.bytes)} floppy disk(s).\n\n"
            "Copy it to Local Disk (C:) to play it? It will also be copied to your phone's photo library.",
        icon: Win98MessageIcon.question,
        buttons: const ['Copy', 'Cancel'],
      );
      if (r != 0 || !await _copyFromFloppy([item]) || !mounted) return;
      _go(ExplorerPlace.c);
      final list = ref.read(explorerItemsProvider(Drive.c));
      final i = list.indexWhere((m) => m.id == item.id);
      if (i >= 0) await _view(list, i);
      return;
    }
    if (item.onSdCard) {
      final others = ref.read(sdCardFilesProvider).where((m) => m.isReady).length;
      final r = await _box(
        'SD Card (E:)',
        "'${item.fileName}' is on the SD card.\n\nMove it to Local Disk (C:) to open it? "
            "It will also be copied to your phone's photo library.",
        icon: Win98MessageIcon.question,
        buttons: [if (others > 1) 'Move All', 'Move', 'Cancel'],
      );
      final moveAll = others > 1 && r == 0;
      final moveOne = r == (others > 1 ? 1 : 0);
      if (!moveAll && !moveOne) return;
      final ok = await _transfer(ids: moveAll ? null : [item.id], quiet: true);
      if (!ok || !mounted) return;
      _go(ExplorerPlace.c);
      final list = ref.read(explorerItemsProvider(Drive.c));
      final i = list.indexWhere((m) => m.id == item.id);
      if (i >= 0) await _view(list, i);
      return;
    }
    // (its own folder's list: a Photo Room piece pages through Photo Room)
    final drive = CameraCatalog.isPhotoRoom(item.cameraId) ? Drive.photoRoom : Drive.c;
    final list = ref.read(explorerItemsProvider(drive));
    final i = list.indexWhere((m) => m.id == item.id);
    if (i < 0) return;
    await _view(list, i);
  }

  /// Where the last touch came down (global): opening a file zooms its
  /// window out from there.
  Offset? _lastTap;

  Future<void> _view(List<MediaItem> items, int index) {
    // The viewer's screen sits inside the monitor's bezel.
    final bezel = ExplorerMonitor.bezelOf(context);
    final tap = _lastTap;
    return _push(items, index, tap == null ? null : tap - Offset(bezel.left, bezel.top));
  }

  Future<void> _push(List<MediaItem> items, int index, Offset? origin) => Navigator.of(context).push(
    PageRouteBuilder<void>(
      settings: UprightApp.landscape,
      // See-through while it zooms: the explorer stays on the screen under
      // the growing outline (the same bezel is drawn over the old one).
      opaque: false,
      transitionDuration: const Duration(milliseconds: 160),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      // Inside the same monitor: the window zooms open on its screen from
      // the file, the bezel stays where it is.
      pageBuilder: (_, a, _) => UprightPage(
        child: ExplorerMonitor(
          inPlace: true,
          child: Win98ZoomTransition(
            animation: a,
            origin: origin,
            child: Win98ViewerScreen(items: items, initialIndex: index),
          ),
        ),
      ),
      transitionsBuilder: (_, _, _, child) => child,
    ),
  );

  /// Camcorder clips: swap through the floppies, then move them to C:.
  Future<bool> _copyFromFloppy(List<MediaItem> items) async {
    final ready = items.where((m) => m.isReady && m.onSdCard).toList();
    if (ready.isEmpty) return false;
    final disks = ready.fold<int>(0, (s, m) => s + floppiesFor(m.bytes));
    final label = ready.length == 1 ? ready.first.fileName : '${ready.length} clips';
    if (!await showFloppySpan(context, disks: disks, label: label)) {
      if (mounted) {
        await _box(
          '3½ Floppy (A:)',
          'Copy cancelled. The clips are still on the floppies.',
          icon: Win98MessageIcon.warning,
        );
      }
      return false;
    }
    if (!mounted) return false;
    return _transfer(ids: [for (final m in ready) m.id], fromFloppy: true);
  }

  /// Moves files from the card to C: ([ids] null = everything ready on the
  /// card). Returns true if at least the requested files made it.
  Future<bool> _transfer({List<String>? ids, bool quiet = false, bool fromFloppy = false}) async {
    final sd = fromFloppy ? ref.read(floppyFilesProvider) : ref.read(sdCardFilesProvider);
    if (sd.isEmpty) return false;
    if (ids == null && sd.any((m) => m.status == MediaStatus.processing)) {
      final r = await _box(
        'SD Card (E:)',
        'Some files are still being written. They will stay on the card.\n\nMove the finished files now?',
        icon: Win98MessageIcon.question,
        buttons: const ['Yes', 'No'],
      );
      if (r != 0) return false;
    }
    // Only this drive's files (the floppies have their own copy routine).
    ids ??= [
      for (final m in sd)
        if (m.isReady) m.id,
    ];
    if (!mounted) return false;
    final notifier = ref.read(sdTransferProvider.notifier);
    final dialog = showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black12,
      transitionDuration: const Duration(milliseconds: 120),
      transitionBuilder: (context, a, _, child) => Win98ZoomTransition(animation: a, child: child),
      pageBuilder: (_, _, _) => Win98Scale(
        child: Win98Glass(child: CopyingDialog(fromFloppy: fromFloppy)),
      ),
    );
    final outcome = await notifier.moveToC(ids: ids);
    if (mounted) Navigator.of(context).pop();
    await dialog;
    final t = ref.read(sdTransferProvider);
    notifier.reset();
    setState(_selected.clear);
    if (!mounted) return false;
    switch (outcome) {
      case TransferOutcome.done:
        if (!quiet) {
          await _box(
            'Transfer Complete',
            "${t?.total ?? 0} file(s) moved to C:\\My Pictures\\Darkroom and copied to your photo library "
                "(album 'Darkroom').",
          );
        }
        return true;
      case TransferOutcome.partial:
        await _box(
          'Error Moving File',
          'Cannot move ${t!.failures.join(', ')}: Access is denied.\n\nThe other files were moved.',
          icon: Win98MessageIcon.error,
        );
        return false;
      case TransferOutcome.accessDenied:
        await _box(
          'SD Card (E:)',
          'Access is denied.\n\nAllow photo library access in Settings to move your files.',
          icon: Win98MessageIcon.error,
        );
        return false;
      case TransferOutcome.cancelled:
        await _box(
          'SD Card (E:)',
          'The operation was cancelled. Remaining files are still on the card.',
          icon: Win98MessageIcon.warning,
        );
        return false;
      case TransferOutcome.nothingToDo:
        return false;
    }
  }

  List<MediaItem> _selectedItems() {
    final all = [
      ...ref.read(sdCardFilesProvider),
      ...ref.read(floppyFilesProvider),
      ...ref.read(cDriveFilesProvider),
    ];
    return all.where((m) => _selected.contains(m.id)).toList();
  }

  Future<void> _deleteSelected() async {
    final items = _selectedItems();
    if (items.isEmpty) return;
    final onC = items.any((m) => !m.onSdCard);
    final what = items.length == 1 ? "'${items.first.fileName}'" : 'these ${items.length} items';
    final r = await _box(
      'Confirm File Delete',
      'Are you sure you want to delete $what?'
          '${onC ? "\n\nCopies already in your phone's photo library are not affected." : ''}',
      icon: Win98MessageIcon.question,
      buttons: const ['Yes', 'No'],
    );
    if (r != 0) return;
    final repo = ref.read(sdCardRepositoryProvider);
    for (final m in items) {
      await deleteMedia(repo, m);
    }
    setState(_selected.clear);
  }

  Future<void> _formatCard() async {
    final sd = ref.read(sdCardFilesProvider).where((m) => m.status != MediaStatus.processing).toList();
    if (sd.isEmpty) {
      await _box('Format SD Card (E:)', 'The card is already empty.');
      return;
    }
    final r = await _box(
      'Format SD Card (E:)',
      'WARNING: Formatting will ERASE ALL ${sd.length} file(s) on the SD card that have not been moved to C:.\n\n'
          'To format the card, click OK. To quit, click Cancel.',
      icon: Win98MessageIcon.warning,
      buttons: const ['OK', 'Cancel'],
    );
    if (r != 0) return;
    final repo = ref.read(sdCardRepositoryProvider);
    for (final m in sd) {
      await deleteMedia(repo, m);
    }
    if (mounted) {
      await _box(
        'Format Results',
        'Format complete.\n\n134,217,728 bytes total disk space\n134,217,728 bytes available on disk',
      );
    }
  }

  Future<void> _formatFloppy() async {
    final a = ref.read(floppyFilesProvider).where((m) => m.status != MediaStatus.processing).toList();
    final r = await _box(
      'Format 3½ Floppy (A:)',
      a.isEmpty
          ? 'Formatting will erase the disk in drive A:.\n\nTo format the disk, click OK. To quit, click Cancel.'
          : 'WARNING: Formatting will ERASE ALL ${a.length} clip(s) on the floppy disk that have not been '
                'copied to C:.\n\nTo format the disk, click OK. To quit, click Cancel.',
      icon: Win98MessageIcon.warning,
      buttons: const ['OK', 'Cancel'],
    );
    if (r != 0) return;
    final repo = ref.read(sdCardRepositoryProvider);
    for (final m in a) {
      await deleteMedia(repo, m);
    }
    if (mounted) {
      await _box(
        'Format Results',
        'Format complete.\n\n1,457,664 bytes total disk space\n1,457,664 bytes available on disk',
      );
    }
  }

  /// While the Start menu is open: completes with the item, or null.
  Completer<StartAction?>? _startPick;

  void _closeStart([StartAction? a]) {
    final pick = _startPick;
    if (pick == null) return;
    setState(() => _startPick = null);
    pick.complete(a);
  }

  Future<void> _start() async {
    if (_startPick != null) return _closeStart();
    final pick = _startPick = Completer<StartAction?>();
    setState(() {});
    final a = await pick.future;
    if (!mounted || a == null) return;
    switch (a) {
      case StartAction.camera:
        Navigator.of(context).pop();
      case StartAction.pictures:
        _go(ExplorerPlace.c);
        _openWindow();
      case StartAction.photoRoom:
        await _photoRoom();
      case StartAction.party:
        await showPartyWindow(context);
      case StartAction.options:
        await showExplorerOptions(context);
      case StartAction.help:
        await showTipOfTheDay(context);
      case StartAction.run:
        await _run();
      case StartAction.profile:
        await showUserProfile(context);
      case StartAction.shutDown:
        _shutDown = true;
        await showShutDownSequence(context);
        if (mounted) Navigator.of(context).pop();
    }
  }

  /// The tabs along the top, in order.
  static const _tabs = [ExplorerPlace.sd, ExplorerPlace.floppy, ExplorerPlace.c, ExplorerPlace.myComputer];

  /// Photo Room's wizard; afterwards, its folder if asked.
  Future<void> _photoRoom() async {
    final open = await showPhotoRoom(context);
    if (open == true && mounted) {
      _go(ExplorerPlace.photoRoom);
      _openWindow();
    }
  }

  Future<void> _run() async {
    final typed = (await showRunDialog(context))?.trim();
    if (!mounted || typed == null || typed.isEmpty) return;
    final cmd = typed.toLowerCase();
    // RABBIT, rabbit.exe and c:\rabbit.exe all run the same program.
    final name = cmd.split(RegExp(r'[\\/]')).last.replaceFirst(RegExp(r'\.(exe|bat|com|txt)$'), '');
    switch (name) {
      case 'rabbit' || 'bunny':
        return showRabbitExe(context);
      case 'develop':
        return showDosPrompt(context, command: 'DEVELOP', lines: developLines);
      case 'ping':
        return showDosPrompt(context, command: 'PING CORKBOARD', lines: pingLines);
      case 'readme' || 'notepad':
        return showNotepad(context, file: 'README.TXT', text: readmeText);
      case 'sol' || 'solitaire':
        return showSolitaire(context);
      case 'bricks' || 'breakout' || 'brickbreaker':
        return showBricks(context);
      case 'pinball' || 'spacecadet' || 'space cadet' || 'spacerabbit':
        return showPinball(context);
      case 'mines' || 'minefield' || 'minesweeper' || 'winmine':
        return showMinesweeper(context);
    }
    if (!mounted) return;
    switch (cmd) {
      case 'defrag' || 'defrag.exe':
        await showDefragmenter(context, files: ref.read(cDriveFilesProvider).length);
      case 'winver' || 'about':
        await showAboutDarkroom(context);
      case 'c:' || 'c:\\' || 'explorer':
        _go(ExplorerPlace.c);
      case 'e:' || 'e:\\':
        _go(ExplorerPlace.sd);
      case 'a:' || 'a:\\':
        _go(ExplorerPlace.floppy);
      case 'camera' || 'darkroom':
        Navigator.of(context).pop();
      case 'format c:':
        await _box('Format', 'Nice try.', icon: Win98MessageIcon.warning);
      default:
        await _box(
          cmd,
          "Cannot find the file '$typed' (or one of its components). Make sure the path and filename are "
          'correct. (Stuck? Try README.)',
          icon: Win98MessageIcon.error,
        );
    }
  }

  // ---- build ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final sdFiles = ref.watch(sdCardFilesProvider);
    final floppyFiles = ref.watch(floppyFilesProvider);
    final cFiles = ref.watch(cDriveFilesProvider);
    final place = _current;
    // Opening C: (or new files landing while it's open) clears its blue dot.
    if (place == ExplorerPlace.c && ref.watch(cHasNewProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(cSeenProvider.notifier).seeAll();
      });
    }
    final drive = switch (place) {
      ExplorerPlace.sd => Drive.sd,
      ExplorerPlace.floppy => Drive.floppy,
      ExplorerPlace.c || ExplorerPlace.myComputer => Drive.c,
      ExplorerPlace.photoRoom => Drive.photoRoom,
    };
    final onFloppy = place == ExplorerPlace.floppy;
    final visible = place == ExplorerPlace.myComputer
        ? const <MediaItem>[]
        : ref
              .watch(explorerItemsProvider(drive))
              .where((m) => !ref.watch(photosToHideProvider).contains(m.id))
              .toList();
    final floppyBytes = floppyFiles.fold<int>(0, (s, m) => s + (m.bytes ?? 0));
    final readyOnFloppy = floppyFiles.where((m) => m.isReady).length;
    final prefs = ref.watch(explorerPrefsProvider);
    final prefsN = ref.read(explorerPrefsProvider.notifier);
    final sdBytes = sdFiles.fold<int>(0, (s, m) => s + (m.bytes ?? 0));
    final cBytes = cFiles.fold<int>(0, (s, m) => s + (m.bytes ?? 0));
    final readyOnSd = sdFiles.where((m) => m.isReady).length;
    // The big Transfer button, toolbar and File menu act on the open drive.
    final readyHere = onFloppy ? readyOnFloppy : readyOnSd;
    Future<bool> transferAll() => onFloppy ? _copyFromFloppy(floppyFiles) : _transfer();
    _selected.removeWhere((id) => !visible.any((m) => m.id == id));
    final selectedBytes = visible
        .where((m) => _selected.contains(m.id))
        .fold<int>(0, (s, m) => s + (m.bytes ?? 0));
    final selectedSdReady = visible
        .where((m) => _selected.contains(m.id) && m.onSdCard && m.isReady)
        .map((m) => m.id)
        .toList();
    Future<bool> moveSelected() => onFloppy
        ? _copyFromFloppy(visible.where((m) => selectedSdReady.contains(m.id)).toList())
        : _transfer(ids: selectedSdReady);

    final (title, pathIcon, path) = switch (place) {
      ExplorerPlace.sd => ('Exploring - SD Card (E:)', PixelIcon.removableDrive, r'E:\DCIM\100DRKRM'),
      ExplorerPlace.floppy => ('Exploring - 3½ Floppy (A:)', PixelIcon.floppy, r'A:\TAPE01'),
      ExplorerPlace.c => ('Exploring - Local Disk (C:)', PixelIcon.hardDrive, r'C:\My Pictures\Darkroom'),
      ExplorerPlace.photoRoom => (
        'Exploring - Photo Room',
        PixelIcon.photoRoom,
        r'C:\My Pictures\Photo Room',
      ),
      ExplorerPlace.myComputer => ('My Computer', PixelIcon.computer, 'My Computer'),
    };

    final land = MediaQuery.sizeOf(context).aspectRatio > 1;
    // The Start menu sits on this screen (not a route over the phone), so
    // it stays inside the monitor and bulges with the CRT.
    final menu = _startPick == null
        ? null
        : [
            Positioned.fill(
              child: GestureDetector(behavior: HitTestBehavior.opaque, onTapDown: (_) => _closeStart()),
            ),
            Positioned(
              left: 6,
              bottom: 32,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 12, end: 0),
                duration: const Duration(milliseconds: 120),
                builder: (context, dy, child) => Transform.translate(offset: Offset(0, dy), child: child),
                child: StartMenuPanel(onPick: _closeStart),
              ),
            ),
          ];
    final explorer = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => _lastTap = e.position,
      child: Win98Scale(
        child: Scaffold(
          backgroundColor: W98.desktop,
          body: Stack(
            fit: StackFit.expand,
            children: [
              DefaultTextStyle(
                style: W98.text,
                // (on its monitor, whose bezel keeps clear of the system's insets)
                child: SafeArea(
                  child: Column(
                    children: [
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // The desktop's icons (seen when the window's shut).
                            // (all of the desktop: a tap on its empty space
                            // clears the selection)
                            Positioned.fill(
                              child: Probe(
                                'win98.desktop',
                                child: _DesktopIcons(
                                  onPictures: () {
                                    _go(ExplorerPlace.c);
                                    _openWindow();
                                  },
                                  onCamera: () => Navigator.of(context).pop(),
                                  onGames: () => showGamesFolder(context),
                                  onPhotoRoom: _photoRoom,
                                  onSettings: () => showExplorerOptions(context),
                                  onParty: () => showPartyWindow(context),
                                ),
                              ),
                            ),
                            Padding(
                              // a little of the desktop round the window
                              padding: land
                                  ? const EdgeInsets.fromLTRB(5, 4, 5, 3)
                                  : const EdgeInsets.fromLTRB(6, 6, 6, 4),
                              child: _ShuttableWindow(
                                animation: _window,
                                child: Win98Window(
                                  title: title,
                                  icon: PixelIconView(pathIcon),
                                  onClose: _closeWindow,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      Win98MenuBar(
                                        menus: {
                                          'File': () => [
                                            Win98MenuItem(
                                              'Open',
                                              onSelected: _selected.length == 1
                                                  ? () => _open(
                                                      visible.firstWhere((m) => m.id == _selected.first),
                                                    )
                                                  : null,
                                            ),
                                            Win98MenuItem(
                                              'Move to C:',
                                              onSelected: selectedSdReady.isEmpty ? null : moveSelected,
                                            ),
                                            Win98MenuItem(
                                              'Transfer All to C:',
                                              onSelected: readyHere == 0 ? null : transferAll,
                                            ),
                                            Win98MenuItem(
                                              'Copy to Photos',
                                              onSelected: () {
                                                // (saved ones too: a copy that left the phone
                                                // can be put back by hand)
                                                final todo = _selectedItems()
                                                    .where((m) => !m.onSdCard)
                                                    .toList();
                                                return todo.isEmpty
                                                    ? null
                                                    : () => unawaited(_copyToPhotos(todo));
                                              }(),
                                            ),
                                            Win98MenuItem(
                                              'Delete',
                                              onSelected: _selected.isEmpty ? null : _deleteSelected,
                                            ),
                                            Win98MenuItem(
                                              'Rename',
                                              onSelected: _selected.length == 1
                                                  ? () => unawaited(
                                                      renameWithDialog(
                                                        context,
                                                        ref,
                                                        visible.firstWhere((m) => m.id == _selected.first),
                                                      ),
                                                    )
                                                  : null,
                                            ),
                                            const Win98MenuItem.separator(),
                                            Win98MenuItem(
                                              'Properties',
                                              onSelected: place == ExplorerPlace.myComputer
                                                  ? null
                                                  : () => showDriveProperties(
                                                      context,
                                                      label: switch (place) {
                                                        ExplorerPlace.sd => 'SD Card (E:)',
                                                        ExplorerPlace.floppy => '3½ Floppy (A:)',
                                                        _ => 'Local Disk (C:)',
                                                      },
                                                      used: switch (place) {
                                                        ExplorerPlace.sd => sdBytes,
                                                        ExplorerPlace.floppy => floppyBytes,
                                                        _ => cBytes,
                                                      },
                                                      capacity: switch (place) {
                                                        ExplorerPlace.sd => sdCardCapacityBytes,
                                                        // Spanned: as many disks as it takes.
                                                        ExplorerPlace.floppy =>
                                                          floppyCapacityBytes *
                                                              floppyFiles.fold<int>(
                                                                0,
                                                                (s, m) => s + floppiesFor(m.bytes),
                                                              ),
                                                        _ => 0,
                                                      },
                                                    ),
                                            ),
                                            const Win98MenuItem.separator(),
                                            Win98MenuItem(
                                              'Close',
                                              onSelected: () => Navigator.of(context).pop(),
                                            ),
                                          ],
                                          'Edit': () => [
                                            Win98MenuItem(
                                              'Select All',
                                              onSelected: visible.isEmpty
                                                  ? null
                                                  : () => setState(
                                                      () => _selected.addAll(visible.map((m) => m.id)),
                                                    ),
                                            ),
                                            Win98MenuItem(
                                              'Deselect All',
                                              onSelected: _selected.isEmpty
                                                  ? null
                                                  : () => setState(_selected.clear),
                                            ),
                                            Win98MenuItem(
                                              'Invert Selection',
                                              onSelected: visible.isEmpty
                                                  ? null
                                                  : () => setState(() {
                                                      for (final m in visible) {
                                                        if (!_selected.remove(m.id)) _selected.add(m.id);
                                                      }
                                                    }),
                                            ),
                                            const Win98MenuItem.separator(),
                                            Win98MenuItem(
                                              'Multi-Select',
                                              checked: _multi,
                                              onSelected: () => setState(() => _multi = !_multi),
                                            ),
                                          ],
                                          'View': () => [
                                            for (final v in ExplorerView.values)
                                              Win98MenuItem(
                                                _viewLabel(v),
                                                radio: true,
                                                checked: prefs.view == v,
                                                onSelected: () => prefsN.setView(v),
                                              ),
                                            const Win98MenuItem.separator(),
                                            for (final s in ExplorerSort.values)
                                              Win98MenuItem(
                                                'Sort by ${_sortLabel(s)}',
                                                radio: true,
                                                checked: prefs.sort == s,
                                                onSelected: () => prefsN.sortBy(s),
                                              ),
                                            const Win98MenuItem.separator(),
                                            Win98MenuItem.cascade('Filters', [
                                              for (final f in ExplorerFilter.values)
                                                Win98MenuItem(
                                                  _filterLabel(f),
                                                  radio: true,
                                                  checked: prefs.filter == f,
                                                  onSelected: () => prefsN.setFilter(f),
                                                ),
                                            ]),
                                            const Win98MenuItem.separator(),
                                            Win98MenuItem(
                                              'Folders',
                                              checked: prefs.showTree,
                                              onSelected: prefsN.toggleTree,
                                            ),
                                          ],
                                          'Tools': () => [
                                            Win98MenuItem('Photo Room...', onSelected: _photoRoom),
                                            // (a moderator device: Party Roll's reports and the server)
                                            if (ref.read(partyModeratorProvider))
                                              Win98MenuItem(
                                                'Moderation...',
                                                onSelected: () => unawaited(
                                                  Navigator.of(context).push(ModeratorScreen.route()),
                                                ),
                                              ),
                                            const Win98MenuItem.separator(),
                                            Win98MenuItem(
                                              'Settings...',
                                              onSelected: () => showExplorerOptions(context),
                                            ),
                                            const Win98MenuItem.separator(),
                                            // (only a hard disk gets defragmented)
                                            Win98MenuItem(
                                              'Defragment Local Disk (C:)...',
                                              onSelected: () => showDefragmenter(
                                                context,
                                                files: ref.read(cDriveFilesProvider).length,
                                              ),
                                            ),
                                            Win98MenuItem('Format SD Card...', onSelected: _formatCard),
                                            Win98MenuItem(
                                              'Format 3½ Floppy (A:)...',
                                              onSelected: _formatFloppy,
                                            ),
                                            const Win98MenuItem.separator(),
                                            Win98MenuItem('Run...', onSelected: _run),
                                          ],
                                          'Help': () => [
                                            Win98MenuItem(
                                              'Tip of the Day...',
                                              onSelected: () => showTipOfTheDay(context),
                                            ),
                                            Win98MenuItem(
                                              'How It Works...',
                                              onSelected: () =>
                                                  Navigator.of(context).push(HowItWorksScreen.route()),
                                            ),
                                            Win98MenuItem(
                                              'How Do I...',
                                              onSelected: () => _box(
                                                'Darkroom Help',
                                                'New pictures are saved to the SD Card (E:).\n\n'
                                                    'Files on the card are locked: open one, or press Transfer, to move it to '
                                                    "Local Disk (C:). Moving also copies it to your phone's photo library.\n\n"
                                                    'On C:, tap a file twice to open it, hold it to send it, and use the arrows in '
                                                    'the viewer to flip through your pictures. File > Rename renames a file (and '
                                                    "its copy in your phone's photos).\n\n"
                                                    'A red dot on a drive: files still to transfer. A blue dot on C:: new pictures '
                                                    "you haven't opened yet.",
                                              ),
                                            ),
                                            const Win98MenuItem.separator(),
                                            Win98MenuItem(
                                              'Contact Us...',
                                              onSelected: () async {
                                                if (!await Support.sendFeedback() && mounted) {
                                                  await _box(
                                                    'Contact Us',
                                                    'No mail program was found.\n\nWrite to ${Support.email} (the address '
                                                        'is on the clipboard).',
                                                  );
                                                }
                                              },
                                            ),
                                            Win98MenuItem(
                                              'Darkroom Support on the Web',
                                              onSelected: () => Support.openSupport(),
                                            ),
                                            Win98MenuItem(
                                              'Darkroom on Instagram',
                                              onSelected: () async {
                                                if (!await Support.openInstagram() && mounted) {
                                                  await _box(
                                                    'Darkroom on Instagram',
                                                    'Find us at ${Support.instagram}.',
                                                  );
                                                }
                                              },
                                            ),
                                            Win98MenuItem(
                                              'Rate Darkroom...',
                                              onSelected: () async {
                                                if (!await openStorePage() && mounted) {
                                                  await _box(
                                                    'Rate Darkroom',
                                                    "The store couldn't open its rating box right now.",
                                                  );
                                                }
                                              },
                                            ),
                                            Win98MenuItem(
                                              'Privacy Policy',
                                              onSelected: () => Support.openPrivacy(),
                                            ),
                                            const Win98MenuItem.separator(),
                                            Win98MenuItem(
                                              'Crash Reports...',
                                              onSelected: () => showCrashReports(context),
                                            ),
                                            Win98MenuItem(
                                              'Debug...',
                                              onSelected: () => showDebugMenu(context),
                                            ),
                                            const Win98MenuItem.separator(),
                                            Win98MenuItem(
                                              'About Darkroom',
                                              onSelected: () => showAboutDarkroom(context),
                                            ),
                                          ],
                                        },
                                      ),
                                      _Toolbar(
                                        canMove: selectedSdReady.isNotEmpty,
                                        canDelete: _selected.isNotEmpty,
                                        canTransfer: readyHere > 0,
                                        onUp: () => _go(
                                          place == ExplorerPlace.photoRoom
                                              ? ExplorerPlace.c
                                              : ExplorerPlace.myComputer,
                                        ),
                                        onMove: moveSelected,
                                        onTransfer: transferAll,
                                        onDelete: _deleteSelected,
                                        onFolders: prefsN.toggleTree,
                                        foldersOn: prefs.showTree,
                                      ),
                                      ExplorerAddressBar(path: path, icon: pathIcon),
                                      const SizedBox(height: 4),
                                      Win98TabStrip(
                                        tabs: [
                                          // Red: files still to transfer. Blue: new on C:, not opened yet.
                                          Win98Tab(
                                            'SD Card (E:)',
                                            icon: const PixelIconView(PixelIcon.removableDrive),
                                            dot: ref.watch(sdCardFilesProvider).isEmpty ? null : _waitingDot,
                                          ),
                                          Win98Tab(
                                            'A:',
                                            icon: const PixelIconView(PixelIcon.floppy),
                                            dot: ref.watch(floppyFilesProvider).isEmpty ? null : _waitingDot,
                                          ),
                                          Win98Tab(
                                            'C:',
                                            icon: const PixelIconView(PixelIcon.hardDrive),
                                            dot: ref.watch(cHasNewProvider) ? _newDot : null,
                                          ),
                                          const Win98Tab(
                                            'My Computer',
                                            icon: PixelIconView(PixelIcon.computer),
                                          ),
                                        ],
                                        // (the Photo Room folder is on C:)
                                        selected: _tabs.indexOf(
                                          place == ExplorerPlace.photoRoom ? ExplorerPlace.c : place,
                                        ),
                                        onSelect: (i) => _go(_tabs[i]),
                                      ),
                                      // (so files not opening is no surprise)
                                      if (_multi && place != ExplorerPlace.myComputer)
                                        _MultiSelectBar(onDone: () => setState(() => _multi = false)),
                                      Expanded(
                                        child: Win98Bevel(
                                          style: BevelStyle.window,
                                          padding: const EdgeInsets.all(4),
                                          child: Row(
                                            crossAxisAlignment: CrossAxisAlignment.stretch,
                                            children: [
                                              if (prefs.showTree) ...[
                                                SizedBox(
                                                  width: 132,
                                                  child: ExplorerFolderTree(place: place, onSelect: _go),
                                                ),
                                                const SizedBox(width: 3),
                                              ],
                                              Expanded(
                                                child: Win98Bevel(
                                                  style: BevelStyle.sunken,
                                                  color: W98.window,
                                                  padding: const EdgeInsets.all(2),
                                                  child: AnimatedSwitcher(
                                                    duration: const Duration(milliseconds: 120),
                                                    child: KeyedSubtree(
                                                      key: ValueKey(place),
                                                      child: place == ExplorerPlace.myComputer
                                                          ? ExplorerMyComputerPane(
                                                              sdBytes: sdBytes,
                                                              cBytes: cBytes,
                                                              sdCount: sdFiles.length,
                                                              floppyCount: floppyFiles.length,
                                                              onOpenSd: () => _go(ExplorerPlace.sd),
                                                              onOpenC: () => _go(ExplorerPlace.c),
                                                              onOpenFloppy: () => _go(ExplorerPlace.floppy),
                                                            )
                                                          : Win98Scrollbar(
                                                              controller: switch (place) {
                                                                ExplorerPlace.sd => _sdScroll,
                                                                ExplorerPlace.floppy => _aScroll,
                                                                _ => _cScroll,
                                                              },
                                                              child: Probe(
                                                                'win98.files',
                                                                child: ExplorerFilePane(
                                                                  items: visible,
                                                                  // (Photo Room's folder, always first in C:)
                                                                  folders: place == ExplorerPlace.c
                                                                      ? [
                                                                          (
                                                                            name: 'Photo Room',
                                                                            files: ref
                                                                                .watch(
                                                                                  photoRoomFolderProvider,
                                                                                )
                                                                                .length,
                                                                            selected: _folderPicked,
                                                                            onSelect: () => setState(() {
                                                                              _selected.clear();
                                                                              _folderPicked = true;
                                                                            }),
                                                                            onOpen: () {
                                                                              setState(
                                                                                () => _folderPicked = false,
                                                                              );
                                                                              _go(ExplorerPlace.photoRoom);
                                                                            },
                                                                          ),
                                                                        ]
                                                                      : const [],
                                                                  view: prefs.view,
                                                                  prefs: prefs,
                                                                  controller: switch (place) {
                                                                    ExplorerPlace.sd => _sdScroll,
                                                                    ExplorerPlace.floppy => _aScroll,
                                                                    _ => _cScroll,
                                                                  },
                                                                  selected: _selected,
                                                                  locked:
                                                                      place == ExplorerPlace.sd || onFloppy,
                                                                  emptyText: onFloppy
                                                                      ? 'There are no files on the floppy disk.'
                                                                      : null,
                                                                  // (Save to Photos automatically: new files
                                                                  // go straight to C:, the card stays empty)
                                                                  emptyNote:
                                                                      (place == ExplorerPlace.sd ||
                                                                              onFloppy) &&
                                                                          ref.watch(
                                                                            globalSettingsProvider.select(
                                                                              (s) => s.autoSave,
                                                                            ),
                                                                          )
                                                                      ? 'Auto Transfer is Enabled'
                                                                      : null,
                                                                  multi: _multi,
                                                                  marked: ref.watch(hideModeProvider)
                                                                      ? ref.watch(hiddenPhotosProvider)
                                                                      : const {},
                                                                  onSelect: (m) => setState(() {
                                                                    if (ref.read(hideModeProvider)) {
                                                                      ref
                                                                          .read(hiddenPhotosProvider.notifier)
                                                                          .toggle(m.id);
                                                                      return;
                                                                    }
                                                                    _folderPicked = false;
                                                                    if (_multi) {
                                                                      if (!_selected.remove(m.id)) {
                                                                        _selected.add(m.id);
                                                                      }
                                                                    } else {
                                                                      _selected
                                                                        ..clear()
                                                                        ..add(m.id);
                                                                    }
                                                                  }),
                                                                  onOpen: (m) => ref.read(hideModeProvider)
                                                                      ? ref
                                                                            .read(
                                                                              hiddenPhotosProvider.notifier,
                                                                            )
                                                                            .toggle(m.id)
                                                                      : _open(m),
                                                                  // (a stray tap on the blank part
                                                                  // doesn't throw away what's picked)
                                                                  onClearSelection: () {
                                                                    if (!_multi) {
                                                                      setState(() {
                                                                        _selected.clear();
                                                                        _folderPicked = false;
                                                                      });
                                                                    }
                                                                  },
                                                                  onSort: prefsN.sortBy,
                                                                ),
                                                              ),
                                                            ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      // Landscape is short: the toolbar's Transfer does the job.
                                      if (!land) const SizedBox(height: 4),
                                      if (!land)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 2),
                                          child: SizedBox(
                                            height: 30,
                                            child: Win98Button(
                                              onPressed: readyHere == 0 ? null : transferAll,
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  PixelIconView(
                                                    onFloppy ? PixelIcon.floppy : PixelIcon.transfer,
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Flexible(
                                                    child: Text(
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      onFloppy
                                                          ? (readyHere == 0
                                                                ? 'No Disk in Drive A:'
                                                                : 'Copy $readyHere Clip(s) to Local Disk (C:)')
                                                          : (readyHere == 0
                                                                ? 'SD Card Empty'
                                                                : 'Transfer $readyHere File(s) to Local Disk (C:)'),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      const SizedBox(height: 3),
                                      ExplorerStatusBar(
                                        cells: [
                                          _selected.isEmpty
                                              ? '${place == ExplorerPlace.myComputer ? 3 : visible.length} object(s)'
                                              : '${_selected.length} object(s) selected',
                                          formatBytes(
                                            _selected.isEmpty
                                                ? switch (place) {
                                                    ExplorerPlace.c || ExplorerPlace.photoRoom => cBytes,
                                                    ExplorerPlace.floppy => floppyBytes,
                                                    _ => sdBytes,
                                                  }
                                                : selectedBytes,
                                          ),
                                          switch (place) {
                                            ExplorerPlace.sd => 'SD Card',
                                            ExplorerPlace.floppy => '3½ Floppy',
                                            ExplorerPlace.c || ExplorerPlace.photoRoom => 'Local Disk',
                                            ExplorerPlace.myComputer => 'My Computer',
                                          },
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Probe(
                        'win98.taskbar',
                        child: _Taskbar(
                          title: _window.isDismissed ? null : title,
                          icon: pathIcon,
                          onStart: _start,
                          onClockHold: () => showBlueScreen(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ...?menu,
            ],
          ),
        ),
      ),
    );
    return PopScope(
      canPop: _startPick == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeStart();
      },
      child: explorer,
    );
  }

  static String _viewLabel(ExplorerView v) => switch (v) {
    ExplorerView.largeIcons => 'Large Icons',
    ExplorerView.smallIcons => 'Small Icons',
    ExplorerView.details => 'Details',
  };

  static String _sortLabel(ExplorerSort s) => switch (s) {
    ExplorerSort.name => 'Name',
    ExplorerSort.date => 'Date',
    ExplorerSort.size => 'Size',
  };

  static String _filterLabel(ExplorerFilter f) => switch (f) {
    ExplorerFilter.all => 'Show All Files',
    ExplorerFilter.photos => 'Show Pictures Only',
    ExplorerFilter.videos => 'Show Movies Only',
    ExplorerFilter.favourites => 'Show Favourites Only',
  };
}

class _Toolbar extends ConsumerWidget {
  const _Toolbar({
    required this.canMove,
    required this.canDelete,
    required this.canTransfer,
    required this.onUp,
    required this.onMove,
    required this.onTransfer,
    required this.onDelete,
    required this.onFolders,
    required this.foldersOn,
  });

  final bool canMove;
  final bool canDelete;
  final bool canTransfer;
  final VoidCallback onUp;
  final VoidCallback onMove;
  final VoidCallback onTransfer;
  final VoidCallback onDelete;
  final VoidCallback onFolders;
  final bool foldersOn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(explorerPrefsProvider);
    final n = ref.read(explorerPrefsProvider.notifier);
    Widget tool(PixelIcon icon, String label, VoidCallback? onTap, {bool toggled = false}) => Padding(
      padding: const EdgeInsets.only(right: 2),
      child: Win98Button(
        onPressed: onTap,
        toggled: toggled,
        minWidth: 44,
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PixelIconView(icon, size: 22),
            Text(label, style: const TextStyle(fontSize: 10)),
          ],
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 2),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: W98.white),
          bottom: BorderSide(color: W98.shadow),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            tool(PixelIcon.upFolder, 'Up', onUp),
            if (ref.watch(hidePhotosButtonProvider))
              tool(
                PixelIcon.imageFile,
                'Hide',
                () => ref.read(hideModeProvider.notifier).toggle(),
                toggled: ref.watch(hideModeProvider),
              ),
            tool(PixelIcon.folderOpen, 'Folders', onFolders, toggled: foldersOn),
            Builder(
              builder: (anchor) => tool(PixelIcon.views, 'Views', () {
                unawaited(
                  showWin98Menu(anchor, [
                    for (final v in ExplorerView.values)
                      Win98MenuItem(
                        _ExplorerScreenState._viewLabel(v),
                        radio: true,
                        checked: prefs.view == v,
                        onSelected: () => n.setView(v),
                      ),
                  ]),
                );
              }),
            ),
            Builder(
              builder: (anchor) => tool(PixelIcon.imageFile, 'Show', () {
                unawaited(
                  showWin98Menu(anchor, [
                    for (final f in ExplorerFilter.values)
                      Win98MenuItem(
                        _ExplorerScreenState._filterLabel(f),
                        radio: true,
                        checked: prefs.filter == f,
                        onSelected: () => n.setFilter(f),
                      ),
                  ]),
                );
              }),
            ),
            tool(PixelIcon.hardDrive, 'Move to C:', canMove ? onMove : null),
            tool(PixelIcon.delete, 'Delete', canDelete ? onDelete : null),
            tool(PixelIcon.transfer, 'Transfer', canTransfer ? onTransfer : null),
          ],
        ),
      ),
    );
  }
}

class _Taskbar extends StatefulWidget {
  const _Taskbar({required this.title, required this.icon, required this.onStart, required this.onClockHold});

  /// The open window's task button (null: no window open).
  final String? title;
  final PixelIcon icon;
  final VoidCallback onStart;
  final VoidCallback onClockHold;

  @override
  State<_Taskbar> createState() => _TaskbarState();
}

class _TaskbarState extends State<_Taskbar> {
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 20), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = TimeOfDay.now();
    final h = now.hourOfPeriod == 0 ? 12 : now.hourOfPeriod;
    final time = '$h:${now.minute.toString().padLeft(2, '0')} ${now.period == DayPeriod.am ? 'AM' : 'PM'}';
    return Win98Bevel(
      padding: const EdgeInsets.fromLTRB(2, 3, 2, 2),
      child: SizedBox(
        height: 26,
        child: Row(
          children: [
            Win98Button(
              onPressed: widget.onStart,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                children: [
                  const PixelIconView(PixelIcon.rabbit),
                  const SizedBox(width: 3),
                  Text('Start', style: W98.text.copyWith(fontWeight: FontWeight.w700)),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: widget.title == null
                    ? null
                    : Win98Button(
                        toggled: true,
                        onPressed: () {},
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            PixelIconView(widget.icon),
                            const SizedBox(width: 4),
                            Flexible(child: Text(widget.title!, overflow: TextOverflow.ellipsis)),
                          ],
                        ),
                      ),
              ),
            ),
            GestureDetector(
              onLongPress: widget.onClockHold,
              child: Win98Bevel(
                style: BevelStyle.shallow,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(time),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Darkroom 98's desktop: My Pictures, Camera, Photo Room, Games and Settings, down
/// the left like a 9x desktop.
class _DesktopIcons extends StatelessWidget {
  const _DesktopIcons({
    required this.onPictures,
    required this.onCamera,
    required this.onGames,
    required this.onPhotoRoom,
    required this.onSettings,
    this.onParty,
  });

  /// Darkroom Party Roll's program (with the preview switch on).
  final VoidCallback? onParty;

  final VoidCallback onPictures;
  final VoidCallback onCamera;
  final VoidCallback onGames;
  final VoidCallback onPhotoRoom;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) => IconGroup(
    items: [
      (PixelIcon.folder, 'My Pictures', onPictures),
      (PixelIcon.camera, 'Camera', onCamera),
      (PixelIcon.photoRoom, 'Photo Room', onPhotoRoom),
      (PixelIcon.joystick, 'Games', onGames),
      (PixelIcon.settings, 'Settings', onSettings),
      if (onParty != null) (PixelIcon.party, 'Party Roll', onParty!),
    ],
    builder: (icons) => Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 0, 0),
        child: Wrap(direction: Axis.vertical, spacing: 14, runSpacing: 6, children: icons),
      ),
    ),
  );
}

/// The explorer's window, zooming shut to the taskbar's corner (and open
/// from it); shut, the desktop shows.
class _ShuttableWindow extends StatelessWidget {
  const _ShuttableWindow({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => AnimatedBuilder(
      animation: animation,
      builder: (context, _) => animation.isDismissed
          ? const SizedBox.expand()
          : Win98ZoomTransition(animation: animation, origin: Offset(60, box.maxHeight), child: child),
    ),
  );
}

/// Swipe right to put the explorer away: the monitor switches off ([off]),
/// then it slides back out to the right (the phone's back does the same),
/// like the corkboard's swipe left. A clear swipe triggers it; it doesn't
/// follow the thumb. Sideways drags inside (scrollbars, sliders, games)
/// win their own touch; touches from the side strips are left to the
/// phone's back gesture.
class _SwipeToClose extends ConsumerStatefulWidget {
  const _SwipeToClose({required this.off, required this.child});

  final GlobalKey<CrtSwitchOffState> off;
  final Widget child;

  @override
  ConsumerState<_SwipeToClose> createState() => _SwipeToCloseState();
}

class _SwipeToCloseState extends ConsumerState<_SwipeToClose> {
  double? _from;
  double _d = 0;
  bool _closing = false, _canPop = false;

  /// The screen starts switching off and the monitor slides away at once,
  /// the switch-off playing on as it goes.
  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    final off = widget.off.currentState?.run();
    if (off != null) unawaited(off);
    setState(() => _canPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  void _start(DragStartDetails d) {
    _d = 0;
    _from = SystemGestureZones.startsInEdge(context, d.globalPosition) ? null : 0;
  }

  /// [sign] is the closing direction along the drag's axis.
  void _end(DragEndDetails d, double sign) {
    if (_from == null) return;
    _from = null;
    final v = (d.primaryVelocity ?? 0) * sign;
    if (v > 700 || (_d * sign > 110 && v > -200)) unawaited(_close());
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    // Held sideways, the swipe that opened it runs along the phone's long
    // side, now up/down: the reverse closes it. Lists that can scroll keep
    // their own vertical drags (the innermost recogniser wins the touch), so
    // this only fires on the parts that don't scroll.
    final land = mq.size.width > mq.size.height;
    final up = ref.watch(physicalOrientationProvider) == DeviceOrientation.landscapeLeft;
    return PopScope(
      canPop: _canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_close());
      },
      child: GestureDetector(
        onHorizontalDragStart: _start,
        onHorizontalDragUpdate: (d) => _d += d.primaryDelta ?? 0,
        onHorizontalDragEnd: (d) => _end(d, 1),
        onVerticalDragStart: land ? _start : null,
        onVerticalDragUpdate: land ? (d) => _d += d.primaryDelta ?? 0 : null,
        onVerticalDragEnd: land ? (d) => _end(d, up ? -1 : 1) : null,
        child: widget.child,
      ),
    );
  }
}

/// Shown over the files while Edit > Multi-Select is on: what taps do now,
/// and the way out.
class _MultiSelectBar extends StatelessWidget {
  const _MultiSelectBar({required this.onDone});

  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => Container(
    color: W98.navy,
    padding: const EdgeInsets.fromLTRB(6, 2, 2, 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            'Multi-Select is on: tap files to pick them',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: W98.text.copyWith(color: W98.selectInk),
          ),
        ),
        const SizedBox(width: 4),
        Win98Button(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          onPressed: onDone,
          child: const Text('Done'),
        ),
      ],
    ),
  );
}
