import 'dart:convert';

import '../../../core/diagnostics/probe.dart';
import '../../party/presentation/party_colors.dart';
import '../../party/presentation/party_cork_panel.dart';
import '../../party/presentation/party_home_screen.dart';
import '../../../core/ui/baked_shadow.dart';

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../sd_card/presentation/win98/explorer_screen.dart';
import '../../studio/studio_screen.dart';
import '../../studio/studio_store.dart';
import '../../settings/application/settings_controllers.dart';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/diagnostics/develop_pace.dart';
import '../../../core/processing/capture_processor.dart';
import '../../../core/processing/fe2/fe2_engine.dart';
import '../../../core/processing/photo_pipeline.dart' show PhotoJob;
import '../../../core/theme/note_box.dart';
import '../../../core/db/favourites.dart';
import '../../../core/diagnostics/screenshot_hide.dart';
import '../../../core/device/gallery_check.dart';
import '../../../core/device/system_gestures.dart';
import '../../../core/theme/darkroom_mark.dart';
import '../../../core/db/media_repository.dart';
import '../../../core/providers.dart';
import '../../../core/shaders/shader_library.dart';
import '../../camera/application/camera_ui_state.dart' show PrefKeys, userNameProvider;
import '../../camera/presentation/lens_preview.dart';
import '../../cameras/domain/camera_catalog.dart';
import '../../cameras/domain/camera_spec.dart';
import '../../viewer/presentation/media_actions.dart';
import 'instant_print.dart';
import '../../../core/processing/filter_glass.dart';
import '../../../core/processing/instant_frame.dart';
import 'print_frames.dart';
import '../application/sample_prints.dart';
import 'print_viewer.dart';
import 'projector_screen.dart';
import 'reel_painter.dart';
import '../../../core/device/haptics.dart';
import '../../../core/device/shake.dart';
import '../../../core/diagnostics/perf_recorder.dart';
import '../../../core/diagnostics/speed_test_run.dart';
import '../../../core/diagnostics/speed_tests.dart';
import '../../../core/device/upright.dart';
import '../../../core/processing/paper_wear.dart';

/// Film gallery: developed prints and Super 8 reels pinned to a cork board,
/// with the darkroom (still developing) in a red safelight strip on top.
///
/// Nothing reaches the phone's photo library until it is saved — per print,
/// or with "Save all".
class CorkboardScreen extends ConsumerStatefulWidget {
  /// The board slides in from the left in its wooden frame, unhurried, and
  /// comes to rest against the right edge without overshooting it (and
  /// slides back out).
  /// [openId] (a widget's print): there at once, no slide, the print
  /// opened straight away.
  static PageRouteBuilder<void> slideIn({String? openId}) => PageRouteBuilder<void>(
    settings: UprightApp.landscape,
    transitionDuration: openId != null ? Duration.zero : slideDuration,
    reverseTransitionDuration: const Duration(milliseconds: 460),
    pageBuilder: (context, _, _) => UprightPage(child: CorkboardScreen(openId: openId)),
    transitionsBuilder: (context, a, _, child) => SlideTransition(
      // Eases off, but still arrives with a little weight behind it.
      position: Tween(
        begin: const Offset(-1, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: a, curve: _arrive, reverseCurve: Curves.easeInCubic)),
      // The shadow it casts on the camera: a gradient strip along its right
      // edge, not a blur (a full-height blur dropped a fifth of the slide's
      // frames on a slow tablet; Darkroom 98 does the same on its left).
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          const Positioned(
            right: -48,
            width: 48,
            top: 0,
            bottom: 0,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xD9000000), Color(0x6B000000), Color(0x00000000)],
                    stops: [0, 0.4, 1],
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

  static const slideDuration = Duration(milliseconds: 860);
  static const _arrive = Cubic(0.3, 0.0, 0.5, 0.94);

  const CorkboardScreen({super.key, this.openId});

  /// A print to open once the board is in (a widget's latest print).
  final String? openId;

  @override
  ConsumerState<CorkboardScreen> createState() => _CorkboardScreenState();
}

class _CorkboardScreenState extends ConsumerState<CorkboardScreen> with TickerProviderStateMixin {
  bool _saving = false;

  /// [CorkboardScreen.openId] has been opened (or given up on).
  bool _openedLink = false;

  /// Prints built so far: the board opens with a few and adds more each
  /// frame while it slides in (all at once cost a 130 ms stall on a full
  /// board, 2.4.9 Performance Report). The rest are blank spots meanwhile.
  int _built = 6;

  void _buildMore() {
    if (!mounted || _built > 1000) return;
    setState(() => _built = _built >= 48 ? 1 << 30 : _built + 6);
    if (_built < 1000) WidgetsBinding.instance.addPostFrameCallback((_) => _buildMore());
  }

  /// The board's filters: one film (or reels) and one month; null = all.
  String? _stockFilter;
  String? _monthFilter;

  /// "Event": '' = not from a Party Roll (shot here), else the Party Roll event a print was
  /// saved from.
  String? _originFilter;
  bool _starredOnly = false;

  /// Prints whose tiny copy has been asked for (BoardPhoto.warm).
  final _previewed = <String>{};

  /// Wakes the board when the next print comes out of the darkroom (it used
  /// to be built again every second, a whole board for a clock's tick).
  Timer? _nextOut;
  late final _scroll = ScrollController()
    ..addListener(() => PerfRecorder.mark('corkboard scroll', hold: const Duration(milliseconds: 150)));

  ScrollController? _boardScroll() => _scroll;

  /// Prints whose share file has been queued (id:note).
  final _warmed = <String>{};

  /// Swipe left to put the board away (it slides back out to the left).
  /// Like the swipe that brings it in, it doesn't follow the thumb: a clear
  /// swipe triggers it. Touches from the screen's side strips are left to
  /// the phone's back gesture.
  double? _swipeFrom;
  double _swipeDx = 0;

  void _swipeStart(DragStartDetails d) {
    _swipeDx = 0;
    _swipeFrom = SystemGestureZones.startsInEdge(context, d.globalPosition) ? null : d.globalPosition.dx;
  }

  void _swipeEnd(DragEndDetails d) {
    if (_swipeFrom == null) return;
    _swipeFrom = null;
    // (sideways the board goes away with a pull down only: see _pullToClose)
    final size = MediaQuery.sizeOf(context);
    if (size.width > size.height) return;
    final v = d.primaryVelocity ?? 0;
    if (v < -700 || (_swipeDx < -110 && v < 200)) Navigator.of(context).maybePop();
  }

  /// Held sideways, the swipe that opened the board runs along the phone's
  /// long side, which is now up/down: pulling down past the top of the
  /// board puts it away again. Only a finger's pull at the top counts, not
  /// a fling that runs into an end.
  double _pull = 0;

  bool _pullToClose(ScrollNotification n) {
    final mq = MediaQuery.of(context);
    if (mq.size.width <= mq.size.height) return false;
    if (n is ScrollStartNotification) _pull = 0;
    if (n is OverscrollNotification && n.dragDetails != null && n.overscroll < 0) {
      _pull -= n.overscroll;
      if (_pull > 110) {
        _pull = double.negativeInfinity;
        Navigator.of(context).maybePop();
      }
    }
    return false;
  }

  @override
  void dispose() {
    if (_DarkroomCloseUp.handoff == _handoff) _DarkroomCloseUp.handoff = null;
    _nextOut?.cancel();
    _galleryTimer?.cancel();
    if (SpeedTestRun.boardScroll == _boardScroll) SpeedTestRun.boardScroll = null;
    _scroll.dispose();
    _shaker.stop();
    _shake.dispose();
    _gridFade.dispose();
    _boardFade.dispose();
    super.dispose();
  }

  /// Pin-in animations only play as the board opens and for prints that come
  /// out of the darkroom while it is open. Prints scrolled into view appear
  /// at once (they used to fade in late, leaving blank gaps).
  DateTime _openedAt = DateTime.now();

  bool _animatePin(MediaItem m, int index) =>
      m.readyAt.isAfter(_openedAt) ||
      (index < 12 && DateTime.now().difference(_openedAt) < const Duration(milliseconds: 900));

  /// A print the darkroom close-up watched develop: opened in the viewer
  /// as if tapped, lifted from where the close-up held it (then, going
  /// back, onto its spot on the board).
  void _handoff(String id, PrintSpot spot) {
    var list = _developed.where((m) => !m.isVideo).toList();
    var i = list.indexWhere((m) => m.id == id);
    if (i < 0) {
      final m = (ref.read(filmItemsProvider).value ?? const <MediaItem>[])
          .where((x) => x.id == id)
          .firstOrNull;
      if (m == null) return;
      list = [m, ...list];
      i = 0;
    }
    final opened = DateTime.now();
    PerfRecorder.mark('print viewer open');
    unawaited(
      Navigator.of(context).push(
        PrintViewerScreen.route(
          list,
          i,
          originOf: (x) => x == id && DateTime.now().difference(opened) < const Duration(milliseconds: 700)
              ? spot
              : _spotOf(x),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    // (Run Speed Test scrolls the board from the top each pass)
    SpeedTestRun.boardScroll = _boardScroll;
    _DarkroomCloseUp.handoff = _handoff;
    WidgetsBinding.instance.addPostFrameCallback((_) => _buildMore());
    // Looking at the board clears "new print" badges and the notification.
    Future.microtask(() => ref.read(darkroomEngineProvider).markSeen());
    _shaker.start();
    // Once it's up: any saved print deleted from the phone's photos? (Best
    // effort: never in the way.)
    _galleryTimer = Timer(const Duration(milliseconds: 900), () async {
      try {
        await _checkGallery();
      } catch (e) {
        debugPrint('Gallery check skipped: $e');
      }
    });
  }

  /// Prints whose saved copy has left the phone's photos (deleted, or a
  /// backup app freed up space) stay saved, with one offer to save them
  /// again (see PrefKeys.galleryGone).
  Timer? _galleryTimer;

  Future<void> _checkGallery() async {
    if (!mounted) return;
    final repo = ref.read(filmRepositoryProvider);
    final items = await repo.readyItems();
    if (!mounted || !items.any((m) => m.isSaved)) return;
    final prefs = ref.read(sharedPrefsProvider);
    final allowed = await galleryCheckAllowed(
      alreadyAsked: prefs.getBool(PrefKeys.galleryAsked) ?? false,
      markAsked: () => unawaited(prefs.setBool(PrefKeys.galleryAsked, true)),
      explain: () async =>
          mounted &&
          await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Keep an eye on your saved prints?'),
                  content: const Text(
                    'If you delete a print from Photos, Darkroom can notice and offer to save it again. '
                    'To do that it needs to see your photo library. It only looks in its own albums.',
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Not now')),
                    TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Continue')),
                  ],
                ),
              ) ==
              true,
    );
    if (!allowed || !mounted) return;
    // (2.1.1: once saved, always saved. Before, a print whose copy left the
    // phone went back to unsaved, and Save all saved it twice for anyone
    // whose backup app frees up space; the ones waved off then are saved
    // again here.)
    final waved = prefs.getStringList(PrefKeys.galleryDismissed) ?? const [];
    final unmarked = [
      for (final m in items)
        if (!m.isSaved && waved.contains(m.id)) m.id,
    ];
    if (unmarked.isNotEmpty) await repo.markSaved(unmarked);
    final missing = await missingFromGallery(items, filmAlbum, links: GalleryLinks(prefs));
    if (missing == null || !mounted) return;
    // A saved print whose copy isn't on the phone stays saved (it may well
    // be in the user's cloud backup): Save all leaves it alone, the viewer
    // offers Save again.
    await prefs.setStringList(PrefKeys.galleryGone, [for (final m in missing) m.id]);
    if (missing.isEmpty) return;
    // Ones the user already waved off stay quiet (Save again still works).
    final dismissed = prefs.getStringList(PrefKeys.galleryDismissed) ?? const [];
    final tell = [
      for (final m in missing)
        if (!dismissed.contains(m.id)) m,
    ];
    if (tell.isEmpty || !mounted) return;
    final n = tell.length;
    final what = n == 1 ? (tell.first.isVideo ? 'A reel' : 'A print') : '$n prints';
    final closed = Completer<bool>();
    // (the phone can't tell a deleted copy from one a backup app moved to
    // the cloud to free up space)
    Notes.show(
      "$what you saved ${n == 1 ? 'is' : 'are'} no longer on your phone, maybe in your cloud backup. "
      "${n == 1 ? 'It still counts' : 'They still count'} as saved.",
      action: 'Save again',
      duration: const Duration(seconds: 7),
      onAction: () async {
        for (final m in tell) {
          final latest = (await repo.readyItems()).where((x) => x.id == m.id);
          if (latest.isEmpty) continue;
          await keepMedia(repo, latest.first, album: filmAlbum);
        }
      },
      onClosed: (byUser) {
        if (!closed.isCompleted) closed.complete(byUser);
      },
      // (left behind when the board slides away)
      context: context,
    );
    // Closed by a tap on it: don't bring these up again (a time-out or
    // Save again doesn't count).
    if (await closed.future) {
      final now = prefs.getStringList(PrefKeys.galleryDismissed) ?? const [];
      await prefs.setStringList(PrefKeys.galleryDismissed, {...now, for (final m in tell) m.id}.toList());
    }
  }

  /// Shake the phone: every print and reel that hasn't been saved comes off
  /// the board (after asking). The board judders, they unpin and fall, and
  /// the rest pin themselves back up in their new places.
  late final _shaker = ShakeDetector(() => unawaited(_shakeOff()));
  late final _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
  List<MediaItem> _developed = const [];
  bool _asking = false;

  Future<void> _shakeOff() async {
    if (_asking || !mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final off = _developed.where((m) => !m.isSaved && !_falling.contains(m.id)).toList();
    Haptics.cue('board.shake.ask');
    if (off.isEmpty) {
      unawaited(_shake.forward(from: 0));
      Notes.show('Nothing shook loose: everything on the board is saved.');
      return;
    }
    _asking = true;
    final reels = off.where((m) => m.isVideo).length;
    final prints = off.length - reels;
    final what = [
      if (prints > 0) '$prints ${prints == 1 ? 'print' : 'prints'}',
      if (reels > 0) '$reels ${reels == 1 ? 'reel' : 'reels'}',
    ].join(' and ');
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Shake off the unsaved ones?'),
        content: Text("$what haven't been saved to your photo library. They'll fall off the board for good."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep them')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Shake them off')),
        ],
      ),
    );
    _asking = false;
    if (ok != true || !mounted) return;
    unawaited(_shake.forward(from: 0));
    for (var i = 0; i < 4; i++) {
      Future<void>.delayed(Duration(milliseconds: 130 * i), () => Haptics.cue('board.shake'));
    }
    // The ones on screen drop together, once; the rest just go. Then they
    // all come off in one go and the board fades round to its new order.
    final ids = {for (final m in off) m.id};
    _batch.addAll(ids);
    final rnd = math.Random();
    for (final m in off.where((m) => _onScreen(m.id))) {
      Future<void>.delayed(Duration(milliseconds: 60 + rnd.nextInt(140)), () {
        if (mounted) setState(() => _falling.add(m.id));
      });
    }
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    if (!mounted) return;
    _wholeBoard = true;
    final repo = ref.read(filmRepositoryProvider);
    await Future.wait([for (final m in off) deleteMedia(repo, m)]);
    _batch.removeAll(ids);
  }

  /// Whether the print [id] is on screen now.
  bool _onScreen(String id) {
    final box = _keys[id]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final r = box.localToGlobal(Offset.zero) & box.size;
    return r.overlaps(Offset.zero & MediaQuery.sizeOf(context));
  }

  /// The prints as drawn: they change only through [_reflow], which fades
  /// them out, swaps in the new order and fades them back (rather than
  /// jumping when one is taken down or a new one comes up).
  List<MediaItem>? _shown;
  bool _reflowing = false;

  /// The next reflow fades the whole board (cork too), as after a shake.
  bool _wholeBoard = false;
  late final _gridFade = AnimationController(vsync: this, value: 1);
  late final _boardFade = AnimationController(vsync: this, value: 1);

  /// Prints in a shake's batch (they come off together, not one by one).
  final _batch = <String>{};
  final _keys = <String, GlobalKey>{};

  static bool _sameIds(List<MediaItem> a, List<MediaItem> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  Future<void> _reflow() async {
    // Near the end the scroll may have to give: fade the cork too.
    final p = _scroll.hasClients ? _scroll.position : null;
    final whole =
        _wholeBoard ||
        (p != null && p.pixels > 0 && p.extentAfter < 300 && _developed.length < (_shown?.length ?? 0));
    final fade = whole ? _boardFade : _gridFade;
    await fade.animateTo(0, duration: const Duration(milliseconds: 180), curve: Curves.easeIn);
    if (!mounted) return;
    final before = p?.pixels ?? 0;
    setState(() {
      _shown = _developed;
      final left = {for (final m in _developed) m.id};
      _falling.removeWhere((id) => !left.contains(id));
      _keys.removeWhere((id, _) => !left.contains(id));
    });
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    // Past the end now: start again from the top.
    if (_scroll.hasClients && _scroll.position.pixels < before - 0.5) _scroll.jumpTo(0);
    if (_wholeBoard) setState(() => _openedAt = DateTime.now()); // the rest pin themselves back up
    _wholeBoard = false;
    await fade.animateTo(1, duration: const Duration(milliseconds: 260), curve: Curves.easeOut);
    _reflowing = false;
    // Changed again meanwhile?
    if (mounted && !_sameIds(_shown!, _developed)) setState(() {});
  }

  Future<void> _saveAll(List<MediaItem> developed) async {
    final todo = developed.where((m) => !m.isSaved).toList();
    if (todo.isEmpty || _saving) return;
    setState(() => _saving = true);
    final repo = ref.read(filmRepositoryProvider);
    var ok = 0;
    String? error;
    for (final m in todo) {
      final err = await keepMedia(repo, m, album: filmAlbum);
      if (err == null) {
        ok++;
      } else {
        error ??= err;
        if (err.contains('denied')) break;
      }
    }
    if (!mounted) return;
    setState(() => _saving = false);
    Haptics.cue('board.saved');
    Notes.show(
      error == null ? 'Saved $ok to your photo library ($filmAlbum).' : 'Saved $ok of ${todo.length}. $error',
    );
  }

  /// Prints being taken down (pin popped, falling off the board).
  final _falling = <String>{};

  /// Easter egg: tap a pin to take the print down.
  Future<void> _unpin(MediaItem item) async {
    Haptics.cue('board.unpin.ask');
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          item.isVideo ? 'Would you like to discard this reel?' : 'Would you like to discard this image?',
        ),
        content: Text(
          item.isSaved
              ? 'It comes off the board. The copy in your photo library stays.'
              : "It hasn't been saved to your photo library. This cannot be undone.",
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Discard')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    Haptics.cue('board.unpin'); // pin pops
    setState(() => _falling.add(item.id));
  }

  /// Off the board for good (it stays fallen until the board fades round
  /// to its new order: see [_reflow]).
  Future<void> _discard(MediaItem item) => deleteMedia(ref.read(filmRepositoryProvider), item);

  /// Each print's own box (untilted), for the viewer's zoom.
  final _spots = <String, GlobalKey>{};

  /// Where a print hangs on screen: its untilted rect (global) and tilt, if
  /// it's on the board and in view.
  PrintSpot? _spotOf(String id) {
    final box = _spots[id]?.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    final rect = Rect.fromPoints(
      box.localToGlobal(Offset.zero),
      box.localToGlobal(box.size.bottomRight(Offset.zero)),
    );
    if (!rect.overlaps(Offset.zero & MediaQuery.sizeOf(context))) return null;
    final item = _developed.where((m) => m.id == id).firstOrNull;
    if (item == null) return null;
    final angle = CameraCatalog.byId(item.cameraId).isInstant
        ? PinnedInstant.angleOf(item)
        : PinnedPrint.angleOf(item);
    return (rect: rect, angle: angle);
  }

  /// A print in the Studio, its empty spot tapped: bring it back?
  Future<void> _bringBack(MediaItem m) async {
    final back = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bring it back?'),
        content: const Text('This print is in the Studio. Bring it back to its spot on the board?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Leave it')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Bring back')),
        ],
      ),
    );
    if (back == true) await ref.read(studioProvider.notifier).remove([m.id]);
  }

  void _open(BuildContext context, List<MediaItem> developed, MediaItem item, {bool lift = true}) {
    final reels = developed.where((m) => m.isVideo).toList();
    final prints = developed.where((m) => !m.isVideo).toList();
    // (by id: the board reloads its prints as new copies, and a widget's
    // link opens one after the board has landed)
    int at(List<MediaItem> list) => math.max(0, list.indexWhere((m) => m.id == item.id));
    final route = item.isVideo
        ? ProjectorScreen.route(reels, at(reels))
        : PrintViewerScreen.route(prints, at(prints), originOf: lift ? _spotOf : null);
    PerfRecorder.mark(item.isVideo ? 'projector open' : 'print viewer open');
    Navigator.of(context).push(route);
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(filmItemsProvider).value ?? const <MediaItem>[];
    final now = DateTime.now();
    final hide = ref.watch(photosToHideProvider);
    final onBoard = items.where((m) => m.isDevelopedAt(now) && !hide.contains(m.id)).toList();
    // (a filter whose last print is gone lets go)
    if (_stockFilter != null && !onBoard.any((m) => m.cameraId == _stockFilter)) _stockFilter = null;
    if (_monthFilter != null && !onBoard.any((m) => _monthKey(m) == _monthFilter)) _monthFilter = null;
    if (_originFilter != null && !onBoard.any((m) => (m.origin ?? '') == _originFilter)) _originFilter = null;
    final stars = ref.watch(favouritesProvider);
    if (_starredOnly && !onBoard.any((m) => stars.contains(m.id))) _starredOnly = false;
    final developed = onBoard
        .where((m) => !_starredOnly || stars.contains(m.id))
        .where(
          (m) =>
              (_stockFilter == null || m.cameraId == _stockFilter) &&
              (_monthFilter == null || _monthKey(m) == _monthFilter) &&
              (_originFilter == null || (m.origin ?? '') == _originFilter),
        )
        .toList();
    // (the ones that won't develop after those that will)
    bool failed(MediaItem m) => m.status == MediaStatus.failed;
    final inDarkroom = items.where((m) => !m.isDevelopedAt(now)).toList()
      ..sort((a, b) => failed(a) != failed(b) ? (failed(a) ? 1 : -1) : a.readyAt.compareTo(b.readyAt));
    // (built again when the next one's ready, not on every tick: the
    // darkroom strip keeps its own clock)
    _nextOut?.cancel();
    // (only times still to come: a late or stuck one rebuilt the board
    // without end; a late one's print coming in rebuilds it anyway)
    final next = inDarkroom.where((m) => !failed(m) && m.readyAt.isAfter(now)).firstOrNull;
    if (next != null) {
      _nextOut = Timer(next.readyAt.difference(now) + const Duration(milliseconds: 50), () {
        if (mounted) setState(() {});
      });
    }
    final unsaved = developed.where((m) => !m.isSaved).length;
    // (prints in the Studio: their spot shows the pin and a note)
    final inStudio = ref.watch(studioProvider).toSet();
    _developed = developed;
    // (an empty board just fills: on opening, the prints load in)
    if (_shown == null || _shown!.isEmpty || _sameIds(_shown!, developed)) {
      _shown = developed;
    } else if (!_reflowing) {
      _reflowing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_reflow()));
    }
    final shown = _shown!;
    // Opened from a widget's print: that print, at once.
    if (widget.openId != null && !_openedLink) {
      final m = shown.where((m) => m.id == widget.openId).firstOrNull;
      if (m != null) {
        _openedLink = true;
        // (no slide to wait for: straight to it, faded in, not lifted off
        // the board)
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _open(this.context, _shown ?? shown, m, lift: false);
        });
      }
    }
    // Every print's tiny copy, decoded ahead (see BoardPhoto): a fast
    // scroll never meets a blank print.
    final unseen = [
      for (final m in developed)
        if (m.thumbPath case final t? when _previewed.add(t)) t,
    ];
    if (unseen.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(BoardPhoto.warm(context, unseen));
      });
    }
    // Polaroids need their framed share file made: do it in the background
    // now, so holding one brings the share sheet up straight away.
    final cold = developed.where((m) => _warmed.add('${m.id}:${m.note}')).toList();
    if (cold.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final m in cold) {
          warmShareExport(m);
        }
      });
    }

    // Prints that came out while the board is open are "seen" too.
    ref.listen(filmItemsProvider, (prev, next) {
      final unseen = next.value?.any((m) => m.isDevelopedAt(DateTime.now()) && !m.seen) ?? false;
      if (unseen) unawaited(ref.read(darkroomEngineProvider).markSeen());
    });

    // System bars overlap the board: start the content clear of them, but
    // let it scroll out under them to the frame.
    final insets = MediaQuery.paddingOf(context);
    final topInset = math.max(0.0, insets.top - _WoodFrame.width);
    final bottomInset = math.max(0.0, insets.bottom - _WoodFrame.width);
    // Turned to landscape, the bars and the camera cutout sit at the sides.
    final leftInset = math.max(0.0, insets.left - _WoodFrame.width);
    final rightInset = math.max(0.0, insets.right - _WoodFrame.width);

    return GestureDetector(
      onHorizontalDragStart: _swipeStart,
      onHorizontalDragUpdate: (d) => _swipeDx += d.primaryDelta ?? 0,
      onHorizontalDragEnd: _swipeEnd,
      onHorizontalDragCancel: () => _swipeFrom = null,
      child: Scaffold(
        backgroundColor: const Color(0xFF4A3220),
        // A wooden frame round the whole board.
        body: Probe(
          'board',
          child: CustomPaint(
            foregroundPainter: SpeedTests.noWoodFrame.value
                ? null
                : const _WoodFrame(thickness: _WoodFrame.width),
            child: Padding(
              padding: const EdgeInsets.all(_WoodFrame.width),
              child: ClipRect(
                // (judders when shaken: see _shakeOff)
                child: AnimatedBuilder(
                  animation: _shake,
                  builder: (context, child) {
                    final t = _shake.value;
                    final dx = _shake.isAnimating ? math.sin(t * math.pi * 9) * 14 * (1 - t) : 0.0;
                    return Transform.translate(offset: Offset(dx, 0), child: child);
                  },
                  child: FadeTransition(
                    opacity: _boardFade,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: Probe('board.cork', child: _CorkWall(scroll: _scroll)),
                        ),
                        // The prints are pinned to the cork: no bounce or stretch
                        // past the ends, or they'd slide off the wall. They scroll
                        // right up to the frame, under the status bar and the home
                        // bar, rather than vanishing a strip short of the edges.
                        Padding(
                          padding: EdgeInsets.only(left: leftInset, right: rightInset),
                          child: NotificationListener<ScrollNotification>(
                            onNotification: _pullToClose,
                            child: ScrollConfiguration(
                              behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
                              child: Probe(
                                'board.prints',
                                child: CustomScrollView(
                                  controller: _scroll,
                                  physics: const ClampingScrollPhysics(),
                                  // Build (and decode) prints well before they scroll into view.
                                  scrollCacheExtent: const ScrollCacheExtent.viewport(1.5),
                                  slivers: [
                                    SliverToBoxAdapter(child: SizedBox(height: topInset)),
                                    SliverToBoxAdapter(
                                      child: Probe(
                                        'board.header',
                                        child: _Header(
                                          onBack: () => Navigator.of(context).pop(),
                                          unsaved: unsaved,
                                          total: developed.length,
                                          saving: _saving,
                                          onSaveAll: () => _saveAll(developed),
                                        ),
                                      ),
                                    ),
                                    // The Studio's door, and Party Roll's beside it.
                                    SliverToBoxAdapter(
                                      child: _Doors(
                                        inStudio: inStudio.length,
                                        onStudio: () => Navigator.of(context).push(StudioScreen.route()),
                                      ),
                                    ),
                                    // Darkroom Party Roll: the event in hand.
                                    if (!SpeedTests.noStrips.value)
                                      SliverToBoxAdapter(
                                        child: _OnScreen(
                                          child: Probe(
                                            'board.party',
                                            child: PartyCorkPanel(
                                              tray: (m, now) => _Tray(item: m, now: now),
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (_BoardFilters.worthShowing(onBoard, stars))
                                      SliverToBoxAdapter(
                                        child: _BoardFilters(
                                          items: onBoard,
                                          starred: _starredOnly,
                                          hasStars: onBoard.any((m) => stars.contains(m.id)),
                                          onStarred: (v) => setState(() => _starredOnly = v),
                                          stock: _stockFilter,
                                          month: _monthFilter,
                                          origin: _originFilter,
                                          onStock: (v) => setState(() => _stockFilter = v),
                                          onMonth: (v) => setState(() => _monthFilter = v),
                                          onOrigin: (v) => setState(() => _originFilter = v),
                                        ),
                                      ),
                                    if (inDarkroom.isNotEmpty && !SpeedTests.noStrips.value)
                                      SliverToBoxAdapter(
                                        child: Consumer(
                                          builder: (context, ref, _) => _OnScreen(
                                            child: Probe(
                                              'board.darkroom',
                                              child: _DarkroomStrip(
                                                items: inDarkroom,
                                                now: ref.watch(secondTickerProvider).value ?? DateTime.now(),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (shown.isEmpty)
                                      const SliverFillRemaining(hasScrollBody: false, child: _EmptyBoard())
                                    else
                                      SliverFadeTransition(
                                        opacity: _gridFade,
                                        sliver: SliverPadding(
                                          padding: const EdgeInsets.fromLTRB(18, 18, 18, 40),
                                          sliver: SliverGrid(
                                            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                                              maxCrossAxisExtent: 220,
                                              mainAxisSpacing: 26,
                                              crossAxisSpacing: 22,
                                              childAspectRatio: 0.78,
                                            ),
                                            delegate: SliverChildBuilderDelegate(childCount: shown.length, (
                                              context,
                                              i,
                                            ) {
                                              if (i >= _built) return const SizedBox.shrink();
                                              final m = shown[i];
                                              void open() => ref.read(hideModeProvider)
                                                  ? ref.read(hiddenPhotosProvider.notifier).toggle(m.id)
                                                  : _open(context, shown, m);
                                              void unpin() => _unpin(m);
                                              final falling = _falling.contains(m.id);
                                              final pinned = inStudio.contains(m.id) && !m.isVideo
                                                  ? StudioSpot(
                                                      pin:
                                                          _pinColors[math.Random(m.id.hashCode)
                                                              .nextInt(_pinColors.length)],
                                                      onTap: () => _bringBack(m),
                                                    )
                                                  : m.isVideo
                                                  ? PinnedReel(
                                                      item: m,
                                                      onOpen: open,
                                                      onPinTap: unpin,
                                                      showPin: !falling,
                                                    )
                                                  : CameraCatalog.byId(m.cameraId).isInstant
                                                  ? PinnedInstant(
                                                      item: m,
                                                      spotKey: _spots.putIfAbsent(m.id, GlobalKey.new),
                                                      onOpen: open,
                                                      onPinTap: unpin,
                                                      showPin: !falling,
                                                    )
                                                  : PinnedPrint(
                                                      item: m,
                                                      spotKey: _spots.putIfAbsent(m.id, GlobalKey.new),
                                                      onOpen: open,
                                                      onPinTap: unpin,
                                                      showPin: !falling,
                                                    );
                                              final marked = ref.watch(markedHiddenProvider(m.id));
                                              final shownPin = marked
                                                  ? Stack(
                                                      alignment: Alignment.center,
                                                      children: [
                                                        ColorFiltered(
                                                          colorFilter: const ColorFilter.mode(
                                                            Color(0xB0000000),
                                                            BlendMode.srcATop,
                                                          ),
                                                          child: pinned,
                                                        ),
                                                        const IgnorePointer(
                                                          child: Icon(
                                                            Icons.visibility_off,
                                                            color: Color(0xFFF3E9D8),
                                                            size: 40,
                                                          ),
                                                        ),
                                                      ],
                                                    )
                                                  : pinned;
                                              final child = _Falling(
                                                falling: falling,
                                                pinColor:
                                                    _pinColors[math.Random(m.id.hashCode)
                                                        .nextInt(_pinColors.length)],
                                                pinAt: m.isVideo
                                                    ? const Alignment(-0.5, 0.72)
                                                    : Alignment.topCenter,
                                                onFallen: () {
                                                  if (!_batch.contains(m.id)) unawaited(_discard(m));
                                                },
                                                child: KeyedSubtree(
                                                  key: _keys.putIfAbsent(m.id, GlobalKey.new),
                                                  child: shownPin,
                                                ),
                                              );
                                              if (!_animatePin(m, i)) {
                                                return KeyedSubtree(key: ValueKey(m.id), child: child);
                                              }
                                              return _PinIn(
                                                key: ValueKey(m.id),
                                                delay: Duration(milliseconds: 40 * math.min(i, 8)),
                                                child: child,
                                              );
                                            }),
                                          ),
                                        ),
                                      ),
                                    SliverToBoxAdapter(child: SizedBox(height: bottomInset)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        // More than a screen down: a tag pinned at the foot
                        // takes you back up.
                        Positioned(
                          left: 14 + leftInset,
                          bottom: 12 + bottomInset,
                          child: AnimatedBuilder(
                            animation: _scroll,
                            builder: (context, _) {
                              final far =
                                  _scroll.hasClients &&
                                  _scroll.position.hasViewportDimension &&
                                  _scroll.offset > _scroll.position.viewportDimension;
                              return IgnorePointer(
                                ignoring: !far,
                                child: AnimatedSlide(
                                  offset: far ? Offset.zero : const Offset(0, 1.6),
                                  duration: const Duration(milliseconds: 260),
                                  curve: far ? Curves.easeOutBack : Curves.easeIn,
                                  child: _BackToTop(
                                    onTap: () => unawaited(
                                      _scroll.animateTo(
                                        0,
                                        duration: Duration(
                                          milliseconds: (300 + _scroll.offset / 6).clamp(300, 900).round(),
                                        ),
                                        curve: Curves.easeInOutCubic,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        // A note tucked in the corner of the frame: the shake.
                        if (developed.isNotEmpty)
                          Positioned(
                            right: 10 + rightInset,
                            bottom: 10 + bottomInset,
                            child: const IgnorePointer(child: _ShakeNote()),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A plain wooden picture frame: mitred corners, a little grain, a lighter
/// bevel on the inside edge.
class _WoodFrame extends CustomPainter {
  const _WoodFrame({required this.thickness});

  static const width = 14.0;
  final double thickness;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, t = thickness;
    final sides = <(Path, Alignment, Alignment)>[
      (
        Path()..addPolygon([Offset.zero, Offset(w, 0), Offset(w - t, t), Offset(t, t)], true),
        Alignment.topCenter,
        Alignment.bottomCenter,
      ),
      (
        Path()..addPolygon([Offset(0, h), Offset(w, h), Offset(w - t, h - t), Offset(t, h - t)], true),
        Alignment.bottomCenter,
        Alignment.topCenter,
      ),
      (
        Path()..addPolygon([Offset.zero, Offset(t, t), Offset(t, h - t), Offset(0, h)], true),
        Alignment.centerLeft,
        Alignment.centerRight,
      ),
      (
        Path()..addPolygon([Offset(w, 0), Offset(w - t, t), Offset(w - t, h - t), Offset(w, h)], true),
        Alignment.centerRight,
        Alignment.centerLeft,
      ),
    ];
    for (final (path, outside, inside) in sides) {
      final bounds = path.getBounds();
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: outside,
            end: inside,
            colors: const [Color(0xFF3B2414), Color(0xFF7A4F2E), Color(0xFFA77446)],
            stops: const [0, 0.55, 1],
          ).createShader(bounds),
      );
      // Grain running along each side.
      canvas.save();
      canvas.clipPath(path);
      final grain = Paint()
        ..color = const Color(0x33200F05)
        ..strokeWidth = 1;
      final horizontal = bounds.width > bounds.height;
      for (var k = 0; k < 7; k++) {
        final f = (k + 0.5) / 7;
        final p = Path();
        if (horizontal) {
          final y = bounds.top + bounds.height * f;
          p.moveTo(bounds.left, y);
          for (var x = bounds.left; x <= bounds.right; x += 12) {
            p.lineTo(x, y + 0.9 * math.sin(x * 0.045 + k * 1.7));
          }
        } else {
          final x = bounds.left + bounds.width * f;
          p.moveTo(x, bounds.top);
          for (var y = bounds.top; y <= bounds.bottom; y += 12) {
            p.lineTo(x + 0.9 * math.sin(y * 0.045 + k * 1.7), y);
          }
        }
        canvas.drawPath(p, grain..style = PaintingStyle.stroke);
      }
      canvas.restore();
    }
    // Mitre joints and the inner lip.
    final joint = Paint()
      ..color = const Color(0x66000000)
      ..strokeWidth = 1;
    canvas.drawLine(Offset.zero, Offset(t, t), joint);
    canvas.drawLine(Offset(w, 0), Offset(w - t, t), joint);
    canvas.drawLine(Offset(0, h), Offset(t, h - t), joint);
    canvas.drawLine(Offset(w, h), Offset(w - t, h - t), joint);
    canvas.drawRect(
      Rect.fromLTRB(t, t, w - t, h - t),
      Paint()
        ..color = const Color(0x88000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_WoodFrame old) => old.thickness != thickness;
}

/// Items land on the board with a small "pressed in" settle.
class _PinIn extends StatefulWidget {
  const _PinIn({super.key, required this.delay, required this.child});

  final Duration delay;
  final Widget child;

  @override
  State<_PinIn> createState() => _PinInState();
}

class _PinInState extends State<_PinIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void initState() {
    super.initState();
    Future.delayed(widget.delay, () {
      if (mounted) _c.forward();
    });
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
      child: widget.child,
      builder: (context, child) {
        final t = Curves.easeOutBack.transform(_c.value);
        return Opacity(
          opacity: _c.value.clamp(0.0, 1.0),
          child: Transform.scale(scale: 1.08 - 0.08 * t, child: child),
        );
      },
    );
  }
}

/// "2026-11": the month a print was taken in (the board's month filter).
String _monthKey(MediaItem m) => '${m.capturedAt.year}-${m.capturedAt.month.toString().padLeft(2, '0')}';

/// Filters along the top of a well-filled board: the films on it (each
/// stock by name) and the months they were taken in. One of each at most;
/// All clears both.
class _BoardFilters extends StatelessWidget {
  const _BoardFilters({
    required this.items,
    required this.stock,
    required this.month,
    required this.origin,
    required this.onStock,
    required this.onMonth,
    required this.onOrigin,
    required this.starred,
    required this.hasStars,
    required this.onStarred,
  });

  final bool starred;
  final bool hasStars;
  final ValueChanged<bool> onStarred;
  final List<MediaItem> items;
  final String? stock;
  final String? month;
  final String? origin;
  final ValueChanged<String?> onStock;
  final ValueChanged<String?> onMonth;
  final ValueChanged<String?> onOrigin;

  /// Only once there's something to sort: a dozen prints, more than one
  /// film, month or source among them.
  static bool worthShowing(List<MediaItem> items, Set<String> stars) {
    if (items.any((m) => stars.contains(m.id))) return true;
    // (an Event choice: two events, or one and your own prints)
    final events = items.map((m) => m.origin).toSet();
    if (events.length > 1) return true;
    if (items.length < 12) return false;
    return items.map((m) => m.cameraId).toSet().length > 1 || items.map(_monthKey).toSet().length > 1;
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  @override
  Widget build(BuildContext context) {
    // films by how many prints they have, months newest first
    final counts = <String, int>{};
    for (final m in items) {
      counts[m.cameraId] = (counts[m.cameraId] ?? 0) + 1;
    }
    final stocks = counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    final months = items.map(_monthKey).toSet().toList()..sort((a, b) => b.compareTo(a));
    final origins = items.map((m) => m.origin).nonNulls.toSet().toList()..sort();
    final thisYear = DateTime.now().year;
    String monthLabel(String k) {
      final y = int.parse(k.substring(0, 4)), mo = int.parse(k.substring(5));
      return y == thisYear ? _months[mo - 1] : "${_months[mo - 1]} '${(y % 100).toString().padLeft(2, '0')}";
    }

    Widget chip(String label, bool on, VoidCallback tap, {IconData? icon, bool menu = false}) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Semantics(
        button: true,
        selected: on,
        child: GestureDetector(
          onTap: () {
            Haptics.cue('board.chip');
            tap();
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: on ? const Color(0xFFF3E3C8) : const Color(0x8C3A2414),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: on ? const Color(0xFFF3E3C8) : const Color(0x55F3E3C8)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 14, color: on ? const Color(0xFF3A2414) : const Color(0xFFF2C46D)),
                  const SizedBox(width: 4),
                ],
                Text(
                  label,
                  style: TextStyle(
                    color: on ? const Color(0xFF3A2414) : const Color(0xFFF3E3C8),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (menu) ...[
                  const SizedBox(width: 4),
                  Icon(
                    Icons.expand_more,
                    size: 15,
                    color: on ? const Color(0xFF3A2414) : const Color(0xFFF3E3C8),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    // One button per kind of filter: a list to pick from, "All" on top.
    void pick(String title, List<(String?, String)> options, String? current, ValueChanged<String?> done) {
      unawaited(
        showUprightSheet<void>(
          context,
          backgroundColor: const Color(0xFF2A1A10),
          builder: (c, {required landscape}) => SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .7),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                    child: Text(
                      title,
                      style: const TextStyle(
                        color: Color(0xFFF3E3C8),
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.only(bottom: 12),
                      children: [
                        for (final (value, label) in options)
                          ListTile(
                            title: Text(
                              label,
                              style: TextStyle(
                                color: value == null ? const Color(0xFFF2C46D) : const Color(0xFFF3E3C8),
                                fontWeight: value == current ? FontWeight.w800 : FontWeight.w500,
                              ),
                            ),
                            trailing: value == current && value != null
                                ? const Icon(Icons.check, color: Color(0xFFF2C46D))
                                : null,
                            onTap: () {
                              Navigator.of(c).pop();
                              done(value);
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
        children: [
          chip('All', stock == null && month == null && origin == null && !starred, () {
            onStock(null);
            onMonth(null);
            onOrigin(null);
            onStarred(false);
          }),
          if (hasStars) chip('Favourites', starred, () => onStarred(!starred), icon: Icons.star),
          if (stock != null || stocks.length > 1)
            chip(
              stock == null ? 'Film' : CameraCatalog.byId(stock!).name,
              stock != null,
              menu: true,
              () => pick(
                'Film',
                [
                  if (stock != null) (null, 'All films'),
                  for (final id in stocks) (id, '${CameraCatalog.byId(id).name} (${counts[id]})'),
                ],
                stock,
                onStock,
              ),
            ),
          if (month != null || months.length > 1)
            chip(
              month == null ? 'Month' : monthLabel(month!),
              month != null,
              menu: true,
              () => pick(
                'Month',
                [if (month != null) (null, 'All months'), for (final k in months) (k, monthLabel(k))],
                month,
                onMonth,
              ),
            ),
          // (only when there's a choice: two events, or one and your own)
          if (origin != null ||
              origins.length > 1 ||
              origins.isNotEmpty && items.any((m) => m.origin == null))
            chip(
              origin == null ? 'Event' : (origin!.isEmpty ? 'Not from an event' : origin!),
              origin != null,
              menu: true,
              () => pick(
                'Event',
                [
                  if (origin != null) (null, 'All prints'),
                  ('', 'Not from an event'),
                  for (final o in origins) (o, '$o (Party Roll)'),
                ],
                origin,
                onOrigin,
              ),
            ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.onBack,
    required this.unsaved,
    required this.total,
    required this.saving,
    required this.onSaveAll,
  });

  final VoidCallback onBack;
  final int unsaved;
  final int total;
  final bool saving;
  final VoidCallback onSaveAll;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFFF3E3C8);
    final allSaved = total > 0 && unsaved == 0 && !saving;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        gradient: const LinearGradient(colors: [Color(0xFF6B4423), Color(0xFF8A5A33), Color(0xFF5C3A1E)]),
        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 6, offset: Offset(0, 3))],
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back, color: ink),
            tooltip: 'Back to camera',
          ),
          // Debug > Marketing > Hide Photos
          Consumer(
            builder: (context, ref, _) => ref.watch(hidePhotosButtonProvider)
                ? IconButton(
                    onPressed: () => ref.read(hideModeProvider.notifier).toggle(),
                    icon: Icon(
                      ref.watch(hideModeProvider) ? Icons.check_circle : Icons.visibility_off_outlined,
                      color: ref.watch(hideModeProvider) ? const Color(0xFFFFD27A) : ink,
                    ),
                    tooltip: ref.watch(hideModeProvider) ? 'Done hiding' : 'Hide photos',
                  )
                : const SizedBox.shrink(),
          ),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'THE CORKBOARD',
                    maxLines: 1,
                    style: TextStyle(color: ink, fontWeight: FontWeight.w900, letterSpacing: 3, fontSize: 16),
                  ),
                ),
                Text(
                  'tap to inspect · hold to share',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Color(0xFFD8C3A0), fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          // Save all, on the right.
          if (total > 0)
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: allSaved
                  ? const Padding(
                      key: ValueKey('saved'),
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.check_circle, size: 15, color: Color(0xFFB9E3A0)),
                          SizedBox(width: 5),
                          Text('All saved', style: TextStyle(color: Color(0xFFD8C3A0), fontSize: 12.5)),
                        ],
                      ),
                    )
                  : FilledButton.icon(
                      key: const ValueKey('save'),
                      onPressed: saving ? null : onSaveAll,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFF3E3C8),
                        foregroundColor: const Color(0xFF4A3220),
                        disabledBackgroundColor: const Color(0xAAF3E3C8),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: saving
                          ? const SizedBox(
                              width: 13,
                              height: 13,
                              child: CircularProgressIndicator(strokeWidth: 1.6, color: Color(0xFF4A3220)),
                            )
                          : const Icon(Icons.download, size: 17),
                      label: Text(
                        saving ? 'Saving…' : 'Save all ($unsaved)',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                      ),
                    ),
            ),
        ],
      ),
    );
  }
}

/// Under the header: the Studio's door, and Party Roll's beside it.
class _Doors extends ConsumerWidget {
  const _Doors({required this.inStudio, required this.onStudio});

  /// Prints in the Studio (the badge on its door).
  final int inStudio;
  final VoidCallback onStudio;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ButtonStyle style(Color bg, Color fg) => FilledButton.styleFrom(
      backgroundColor: bg,
      foregroundColor: fg,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    );
    final studio = Badge(
      isLabelVisible: inStudio > 0,
      label: Text('$inStudio'),
      backgroundColor: const Color(0xFFF2A65A),
      textColor: const Color(0xFF3A2010),
      largeSize: 21,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900),
      offset: const Offset(-2, -8),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: onStudio,
          style: style(const Color(0xFFF3E3C8), const Color(0xFF4A3220)),
          icon: const StudioHouseIcon(),
          label: const Text('Studio'),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
      child: Row(
        children: [
          Expanded(child: studio),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton.icon(
              onPressed: () => Navigator.of(context).push(PartyHomeScreen.route()),
              style: style(PartyColors.safelight, PartyColors.ink),
              icon: const Icon(Icons.celebration_outlined, size: 19),
              label: const Text('Party Roll'),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyBoard extends StatelessWidget {
  const _EmptyBoard();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Transform.rotate(
        angle: -0.04,
        child: Container(
          width: 230,
          padding: const EdgeInsets.all(18),
          decoration: const BoxDecoration(
            color: Color(0xFFFFF59D),
            boxShadow: [BoxShadow(color: Colors.black38, blurRadius: 8, offset: Offset(2, 4))],
          ),
          child: const Text(
            "Nothing pinned yet.\n\nShoot a few frames in Film Mode — they'll develop in the darkroom and end up here.",
            style: TextStyle(color: Color(0xFF4E342E), fontSize: 14, height: 1.3),
          ),
        ),
      ),
    );
  }
}

/// Procedural cork painted by cork_board.frag once per screen size into an
/// image; every frame afterwards (e.g. while scrolling) only blits it.
/// The cork wall itself. It scrolls with the prints pinned to it (you slide
/// the whole board along), so it is rendered in tiles keyed to the scroll
/// position: the shader is continuous across tiles, each tile is rendered
/// once and reused, and only the ones on screen are kept.
class _CorkWall extends ConsumerStatefulWidget {
  const _CorkWall({required this.scroll});

  final ScrollController scroll;

  @override
  ConsumerState<_CorkWall> createState() => _CorkWallState();
}

class _CorkWallState extends ConsumerState<_CorkWall> {
  @override
  Widget build(BuildContext context) {
    final programs = ref.watch(shaderProgramsProvider).value;
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        if (programs == null || !size.isFinite || size.isEmpty || SpeedTests.flatCork.value) {
          return const ColoredBox(color: Color(0xFFB4875A));
        }
        return CustomPaint(
          size: size,
          painter: _CorkWallPainter(
            scroll: widget.scroll,
            tileH: size.height,
            tile: (i) => CorkTiles.tile(programs.cork, i, size),
          ),
        );
      },
    );
  }
}

/// The cork wall's rendered tiles, kept between visits (the shader is
/// expensive on slower GPUs: painting a tile in the board's first frame made
/// the slide-in stutter) and drawn ahead of time by [warm].
class CorkTiles {
  CorkTiles._();

  static const _scale = 2.0; // texture px per logical px: keeps the granules crisp
  static final _tiles = <int, ui.Image>{};
  static Size? _forSize;

  static ui.Image tile(ui.FragmentProgram program, int index, Size size) {
    if (_forSize != size) {
      for (final t in _tiles.values) {
        t.dispose();
      }
      _tiles.clear();
      _forSize = size;
    }
    return _tiles.putIfAbsent(index, () {
      // Keep a small window of tiles around the current one.
      if (_tiles.length > 4) {
        final far = _tiles.keys.reduce((a, b) => (a - index).abs() > (b - index).abs() ? a : b);
        _tiles.remove(far)?.dispose();
      }
      return _render(program, index, size.width, size.height);
    });
  }

  /// Draws the first tiles for the board on a [screen] of this size (inside
  /// its wooden frame), so the first slide-in only blits them.
  static void warm(ui.FragmentProgram program, Size screen) {
    final size = Size(screen.width - 2 * _WoodFrame.width, screen.height - 2 * _WoodFrame.width);
    if (size.isEmpty) return;
    for (var i = 0; i < 2; i++) {
      tile(program, i, size);
    }
  }

  static ui.Image _render(ui.FragmentProgram program, int index, double w, double tileH) {
    final pw = (w * _scale).round(), ph = (tileH * _scale).round();
    final shader = program.fragmentShader()
      ..setFloat(0, pw.toDouble())
      ..setFloat(1, ph.toDouble())
      ..setFloat(2, _scale)
      ..setFloat(3, 7.0)
      ..setFloat(4, index * ph.toDouble());
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(Rect.fromLTWH(0, 0, pw.toDouble(), ph.toDouble()), Paint()..shader = shader);
    final image = recorder.endRecording().toImageSync(pw, ph);
    shader.dispose();
    return image;
  }
}

class _CorkWallPainter extends CustomPainter {
  _CorkWallPainter({required this.scroll, required this.tileH, required this.tile}) : super(repaint: scroll);

  final ScrollController scroll;
  final double tileH;
  final ui.Image Function(int index) tile;

  @override
  void paint(Canvas canvas, Size size) {
    final offset = scroll.hasClients ? scroll.offset : 0.0;
    final first = (offset / tileH).floor();
    final last = ((offset + size.height) / tileH).floor();
    final paint = Paint()..filterQuality = FilterQuality.low;
    for (var i = first; i <= last; i++) {
      final img = tile(i);
      final dst = Rect.fromLTWH(0, i * tileH - offset, size.width, tileH);
      canvas.drawImageRect(img, Offset.zero & Size(img.width.toDouble(), img.height.toDouble()), dst, paint);
    }
  }

  @override
  bool shouldRepaint(_CorkWallPainter old) => old.tileH != tileH || old.scroll != scroll;
}

/// A print's spot while it's in the Studio: its pin, a dashed outline and
/// a note saying where it went. A tap asks to bring it back.
class StudioSpot extends StatelessWidget {
  const StudioSpot({super.key, required this.pin, required this.onTap});

  final Color pin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'In studio. Bring it back',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const Positioned.fill(top: 14, child: CustomPaint(painter: _DashedSpot())),
          Align(alignment: Alignment.topCenter, child: PinImage(pin)),
          Center(
            child: Transform.rotate(
              angle: -0.06,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: const BoxDecoration(
                  color: Color(0xFFFFF6C8),
                  boxShadow: [BoxShadow(color: Color(0x44000000), blurRadius: 4, offset: Offset(1, 2))],
                ),
                child: const Text(
                  'In studio',
                  style: TextStyle(
                    fontFamily: 'Caveat',
                    fontWeight: FontWeight.w600,
                    fontSize: 20,
                    color: Color(0xFF3A2A1A),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _DashedSpot extends CustomPainter {
  const _DashedSpot();

  @override
  void paint(Canvas canvas, Size size) {
    final r = (Offset.zero & size).deflate(4);
    canvas.drawRect(r, Paint()..color = const Color(0x1F3C230F));
    final dash = Paint()
      ..color = const Color(0x734A2814)
      ..strokeWidth = 2;
    void line(Offset a, Offset b) {
      final d = b - a;
      final n = (d.distance / 12).floor();
      for (var i = 0; i < n; i++) {
        canvas.drawLine(a + d * (i / n), a + d * ((i + 0.55) / n), dash);
      }
    }

    line(r.topLeft, r.topRight);
    line(r.topRight, r.bottomRight);
    line(r.bottomRight, r.bottomLeft);
    line(r.bottomLeft, r.topLeft);
  }

  @override
  bool shouldRepaint(_DashedSpot old) => false;
}

/// The little label on a print that didn't come from this phone's own
/// camera: yellow PARTY ROLL (saved from a Party Roll), grey SAMPLE (the
/// three the Corkboard starts with). On its front: it turns over with it.
class PartyTag extends StatelessWidget {
  const PartyTag({super.key, this.sample = false});

  final bool sample;

  /// [print] with its label in the bottom corner, if it has one.
  static Widget on(MediaItem item, Widget print) {
    final sample = SamplePrints.isSample(item);
    if (!item.fromParty && !sample) return print;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        print,
        Positioned(left: 3, bottom: 3, child: PartyTag(sample: sample)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final ink = sample ? const Color(0xFF3A3A3A) : const Color(0xFF2A1E10);
    return Transform.rotate(
      angle: -.06,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 3.5, vertical: 1.5),
        decoration: BoxDecoration(
          color: sample ? const Color(0xFFC9C6C0) : const Color(0xFFF2C14E),
          borderRadius: BorderRadius.circular(1.5),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 1.5, offset: Offset(0, .5))],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(sample ? Icons.auto_awesome : Icons.celebration, size: 7, color: ink),
            const SizedBox(width: 2),
            Text(
              sample ? 'SAMPLE' : 'PARTY ROLL',
              style: TextStyle(
                color: ink,
                fontSize: 6,
                fontWeight: FontWeight.w900,
                letterSpacing: .6,
                height: 1.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const _pinColors = [
  Color(0xFFD32F2F),
  Color(0xFF1976D2),
  Color(0xFFFBC02D),
  Color(0xFF388E3C),
  Color(0xFF7B1FA2),
];

/// A print with a white border, a slight random tilt and a push pin through
/// the top border — positioned on the *print*, whatever its shape, never on
/// the cork above it.
const _boardShadow = [BoxShadow(color: Colors.black45, blurRadius: 7, offset: Offset(3, 5))];

class PinnedPrint extends StatelessWidget {
  const PinnedPrint({
    super.key,
    required this.item,
    required this.onOpen,
    this.onPinTap,
    this.showPin = true,
    this.spotKey,
  });

  /// On the print itself, untilted (the viewer zooms it up from there).
  final GlobalKey? spotKey;

  /// How far the print hangs off straight (radians), the same every time.
  static double angleOf(MediaItem item) => (math.Random(item.id.hashCode).nextDouble() - 0.5) * 0.14;

  final MediaItem item;
  final VoidCallback onOpen;

  /// Tapping the pin offers to take the print down (see _CorkboardScreen).
  final VoidCallback? onPinTap;
  final bool showPin;

  @override
  Widget build(BuildContext context) {
    final rnd = math.Random(item.id.hashCode);
    final tilt = (rnd.nextDouble() - 0.5) * 0.14;
    final angle = SpeedTests.noTilt.value ? 0.0 : tilt;
    final dx = (rnd.nextDouble() - 0.5) * 10;
    final pick = _pinColors[rnd.nextInt(_pinColors.length)];
    // (Party Roll prints: the party's yellow)
    final pin = item.fromParty ? _pinColors[2] : pick;
    final aspect = (item.width != null && item.height != null && item.height! > 0)
        ? item.width! / item.height!
        : 2 / 3;
    final thumb = item.thumbPath;

    return Builder(
      builder: (anchor) => GestureDetector(
        onTap: onOpen,
        onLongPress: SamplePrints.isSample(item)
            ? null
            : () {
                Haptics.cue('board.hold');
                unawaited(shareMedia(anchor, item));
              },
        child: Transform.translate(
          offset: Offset(dx, 0),
          child: Center(
            child: AspectRatio(
              aspectRatio: aspect,
              child: KeyedSubtree(
                key: spotKey,
                child: Transform.rotate(
                  angle: angle,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: _FlipCard(
                          seed: item.id.hashCode,
                          back: _PrintBack(item: item),
                          // (a frame chosen in the viewer, else the lab's white border)
                          front: Consumer(
                            builder: (context, ref, _) {
                              final photo = Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (thumb != null) BoardPhoto(path: thumb),
                                  // Glossy paper sheen.
                                  if (!SpeedTests.noSheen.value)
                                    const DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: [Color(0x22FFFFFF), Color(0x00FFFFFF), Color(0x14000000)],
                                        ),
                                      ),
                                    ),
                                ],
                              );
                              final frame = ref.watch(printFramesProvider.select((m) => m[item.id]));
                              final chosen = PrintFrame.values.asNameMap()[frame];
                              // (none chosen: the lab's white border)
                              return PartyTag.on(
                                item,
                                FramedPrint(
                                  frame: chosen ?? PrintFrame.classic,
                                  photo: photo,
                                  seed: item.id.hashCode,
                                  shadows: SpeedTests.noPrintShadows.value ? const [] : _boardShadow,
                                  wear: PaperWear.of(item.id, item.readyAt),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      // The pin: head centred in the top border of the print.
                      Positioned(
                        top: -7,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: _Pin(color: pin, visible: showPin, onTap: onPinTap),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An instant print pinned through its top border, note and all.
class PinnedInstant extends StatelessWidget {
  const PinnedInstant({
    super.key,
    required this.item,
    required this.onOpen,
    this.onPinTap,
    this.showPin = true,
    this.spotKey,
  });

  /// On the print itself, untilted (the viewer zooms it up from there).
  final GlobalKey? spotKey;

  /// How far the print hangs off straight (radians), the same every time.
  static double angleOf(MediaItem item) => (math.Random(item.id.hashCode).nextDouble() - 0.5) * 0.12;

  final MediaItem item;
  final VoidCallback onOpen;

  /// Tapping the pin offers to take the print down (see _CorkboardScreen).
  final VoidCallback? onPinTap;
  final bool showPin;

  @override
  Widget build(BuildContext context) {
    final rnd = math.Random(item.id.hashCode);
    final tilt = (rnd.nextDouble() - 0.5) * 0.12;
    final angle = SpeedTests.noTilt.value ? 0.0 : tilt;
    final dx = (rnd.nextDouble() - 0.5) * 10;
    final pick = _pinColors[rnd.nextInt(_pinColors.length)];
    // (Party Roll prints: the party's yellow)
    final pin = item.fromParty ? _pinColors[2] : pick;
    final thumb = item.thumbPath;
    return Builder(
      builder: (anchor) => GestureDetector(
        onTap: onOpen,
        onLongPress: SamplePrints.isSample(item)
            ? null
            : () {
                Haptics.cue('board.hold');
                unawaited(shareMedia(anchor, item));
              },
        child: Transform.translate(
          offset: Offset(dx, 0),
          child: Center(
            child: KeyedSubtree(
              key: spotKey,
              child: Transform.rotate(
                angle: angle,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _FlipCard(
                      seed: item.id.hashCode,
                      instant: true,
                      back: _PrintBack(item: item, instant: true),
                      front: Consumer(
                        builder: (context, ref, child) => PartyTag.on(
                          item,
                          InstantPrint(
                            note: item.note,
                            wear: PaperWear.of(item.id, item.readyAt),
                            style:
                                InstantStyle.named(
                                  ref.watch(printFramesProvider.select((m) => m[item.id])),
                                ) ??
                                InstantStyle.classic,
                            picture: child!,
                          ),
                        ),
                        child: thumb == null
                            ? const ColoredBox(color: Colors.black12)
                            : BoardPhoto(path: thumb),
                      ),
                    ),
                    Positioned(
                      top: -9,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: _Pin(color: pin, visible: showPin, onTap: onPinTap),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A Super 8 reel hung on the board by a pin through its hub.
class PinnedReel extends StatelessWidget {
  const PinnedReel({super.key, required this.item, required this.onOpen, this.onPinTap, this.showPin = true});

  final MediaItem item;
  final VoidCallback onOpen;

  /// Tapping the pin offers to take the print down (see _CorkboardScreen).
  final VoidCallback? onPinTap;
  final bool showPin;

  @override
  Widget build(BuildContext context) {
    final rnd = math.Random(item.id.hashCode);
    final tilt = (rnd.nextDouble() - 0.5) * 0.6;
    final angle = SpeedTests.noTilt.value ? 0.0 : tilt;
    final pick = _pinColors[rnd.nextInt(_pinColors.length)];
    // (Party Roll prints: the party's yellow)
    final pin = item.fromParty ? _pinColors[2] : pick;
    return Builder(
      builder: (anchor) => GestureDetector(
        onTap: onOpen,
        onLongPress: SamplePrints.isSample(item)
            ? null
            : () {
                Haptics.cue('board.hold');
                unawaited(shareMedia(anchor, item));
              },
        child: Center(
          child: AspectRatio(
            aspectRatio: 1,
            child: LayoutBuilder(
              builder: (context, box) {
                final size = box.biggest;
                final thumb = item.thumbPath;
                // The spool render: reel radius 100 of a 240 canvas, centred.
                final s = size.width, r = s * 100 / 240;
                final cardW = s * 0.42;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: Transform.rotate(
                        angle: angle,
                        child: Image.asset(
                          'assets/corkboard/reel.webp',
                          cacheWidth: 480,
                          filterQuality: FilterQuality.medium,
                        ),
                      ),
                    ),
                    // It rests on two pins under the rim.
                    for (final side in const [-1.0, 1.0])
                      Positioned(
                        left: s / 2 + side * r * 0.62 - 13,
                        top: s / 2 + r * 0.8 + 1,
                        child: _Pin(color: pin, visible: showPin, onTap: onPinTap),
                      ),
                    // An instant photo of the first frame taped on the front.
                    Positioned(
                      left: s * 0.52 - cardW / 2,
                      top: s * 0.27,
                      width: cardW,
                      child: Transform.rotate(
                        angle: angle * 0.4 + 0.08,
                        alignment: Alignment.topCenter,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            _ReelCard(item: item, thumb: thumb),
                            Positioned(
                              left: cardW * 0.22,
                              top: -cardW * 0.08,
                              width: cardW * 0.56,
                              height: cardW * 0.17,
                              child: Transform.rotate(angle: -0.09, child: const _Tape()),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// A strip of masking tape: creamy, a little see-through, its ends torn.
class _Tape extends StatelessWidget {
  const _Tape();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _TapePainter());
  }
}

class _TapePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    // Torn ends: small zigzags down each short side.
    final path = Path()..moveTo(0, 0);
    path.lineTo(w, 0);
    for (var i = 1; i <= 4; i++) {
      path.lineTo(w - (i.isOdd ? h * 0.12 : 0), h * i / 4);
    }
    path.lineTo(0, h);
    for (var i = 3; i >= 0; i--) {
      path.lineTo(i.isOdd ? h * 0.12 : 0, h * i / 4);
    }
    path.close();
    canvas.drawShadow(path, const Color(0x55000000), 1.2, false);
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xDDF3EBCF), Color(0xD0E7DCB8)],
        ).createShader(Offset.zero & size),
    );
    // Crepe texture: faint lines along the tape.
    final line = Paint()
      ..color = const Color(0x14000000)
      ..strokeWidth = 0.6;
    for (var y = h * 0.2; y < h; y += h * 0.22) {
      canvas.drawLine(Offset(h * 0.15, y), Offset(w - h * 0.15, y), line);
    }
  }

  @override
  bool shouldRepaint(_TapePainter old) => false;
}

/// The little instant photo taped on a reel: its first frame, the file
/// name written under it.
class _ReelCard extends StatelessWidget {
  const _ReelCard({required this.item, required this.thumb});

  final MediaItem item;
  final String? thumb;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth, pad = w * 0.06;
        return BakedBoxShadow(
          shadows: const [BoxShadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(2, 3))],
          child: DecoratedBox(
            decoration: const BoxDecoration(color: InstantFrame.paper),
            child: Padding(
              padding: EdgeInsets.fromLTRB(pad, pad, pad, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(
                    aspectRatio: 1,
                    child: thumb == null
                        ? const ColoredBox(color: Color(0xFF2A211B))
                        : Image.file(
                            File(thumb!),
                            fit: BoxFit.cover,
                            cacheWidth: 200,
                            gaplessPlayback: true,
                            errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFF2A211B)),
                          ),
                  ),
                  SizedBox(
                    height: w * 0.26,
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          reelLabel(item),
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: 'Caveat',
                            fontSize: w * 0.17,
                            height: 1,
                            color: const Color(0xFF2B2A4A),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A traditional plastic push pin stuck in the cork, its shadow on the
/// board: a render per colour (`tool/render/blender/pin.py`, 40 x 40 dp, the
/// needle in at (20, 16)), laid out in the old 26 x 30 box with the needle
/// at (13, 10).
class PinImage extends StatelessWidget {
  const PinImage(this.color, {super.key});

  static const _pinScale = 1.15;

  final Color color;

  @override
  Widget build(BuildContext context) {
    final i = _pinColors.indexOf(color);
    return SizedBox(
      width: 26,
      height: 30,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 13 - 20 * _pinScale,
            top: 10 - 16 * _pinScale,
            width: 40 * _pinScale,
            height: 40 * _pinScale,
            child: Image.asset(
              'assets/corkboard/pin_${i < 0 ? 0 : i}.webp',
              cacheWidth: 160,
              filterQuality: FilterQuality.medium,
            ),
          ),
        ],
      ),
    );
  }
}

/// Red-safelight darkroom: trays with a latent image slowly coming up.
class _DarkroomStrip extends ConsumerWidget {
  const _DarkroomStrip({required this.items, required this.now});

  final List<MediaItem> items;
  final DateTime now;

  /// How long until all of them are out, by this phone's own pace. Null
  /// when it's only seconds, for a single print still on its own clock, or
  /// with nothing to go by yet.
  String? _readyIn({required bool late}) {
    final coming = items.where((m) => m.status != MediaStatus.failed).toList();
    if (coming.length < 2 && !late) return null;
    final line = CaptureProcessor.line;
    final jobs = line.values.toList();
    final finishes = DevelopPace.finishes(jobs, slots: Fe2Engine.atOnce, now: now);
    if (finishes == null) return null;
    var last = now;
    for (final m in coming) {
      var at = m.readyAt;
      if (m.status == MediaStatus.processing) {
        final i = jobs.indexWhere((j) => identical(j, line[m.id]));
        if (i < 0) return null;
        at = finishes[i];
      }
      if (at.isAfter(last)) last = at;
    }
    return DevelopPace.words(last.difference(now));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // (none with Debug > Darkroom Development off: there's no time to run over)
    final late = ref.watch(globalSettingsProvider.select((s) => s.darkroomEnabled))
        ? items.where((m) => _Tray.overdue(m, now)).length
        : 0;
    final stuck = items.where((m) => m.status == MediaStatus.failed).length;
    final developing = items.length - stuck;
    final ready = _readyIn(late: late > 0);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: const Color(0xFF1A0505),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF5C1010)),
        boxShadow: const [BoxShadow(color: Color(0x88FF1744), blurRadius: 18, spreadRadius: -6)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.light, size: 14, color: Color(0xFFFF5252)),
              const SizedBox(width: 6),
              Text(
                'DARKROOM · ${[if (developing > 0) '$developing developing', if (stuck > 0) '$stuck stuck'].join(' · ')}',
                style: const TextStyle(
                  color: Color(0xFFFF8A80),
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          if (ready != null)
            Padding(
              padding: const EdgeInsets.only(left: 20, top: 2),
              child: Text(
                'Ready in $ready',
                style: const TextStyle(color: Color(0xCCFF8A80), fontSize: 12, height: 1.3),
              ),
            ),
          const SizedBox(height: 10),
          SizedBox(
            height: 112,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, i) => _Tray(item: items[i], now: now),
            ),
          ),
          if (late > 0) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Flexible(
                  child: Text(
                    'The lab has requested more time on ${late == 1 ? 'this photo' : 'these $late photos'}.',
                    style: const TextStyle(color: Color(0xCCFF8A80), fontSize: 12, height: 1.3),
                  ),
                ),
                // Why, and something to do meanwhile.
                Semantics(
                  button: true,
                  label: 'Why it takes longer',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => unawaited(_explainLate(context)),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      child: Icon(Icons.info_outline, size: 16, color: Color(0xCCFF8A80)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Prints past their time: the app only develops while it's open. Offers a
/// game in Darkroom 98 to pass the wait (it slides in over the board).
Future<void> _explainLate(BuildContext context) async {
  final play = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.light, color: Color(0xFFE57373)),
      title: const Text('Still in the darkroom'),
      content: const Text(
        "Darkroom can't develop photos while the app is closed. It does its best to get them done "
        "quickly, but now and then they won't be ready in time. Leave the app open for a little while "
        'and your photos will develop.\n\nHow about a game in Darkroom 98 while you wait?',
      ),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('OK')),
        FilledButton.icon(
          icon: const Icon(Icons.videogame_asset_outlined, size: 18),
          label: const Text('Play a game'),
          onPressed: () => Navigator.pop(context, true),
        ),
      ],
    ),
  );
  if (play != true || !context.mounted) return;
  await Navigator.of(context).push(ExplorerScreen.slideIn(playGame: true));
}

class _Tray extends ConsumerWidget {
  const _Tray({required this.item, required this.now});

  final MediaItem item;
  final DateTime now;

  /// Past its time and still being processed (a big frame on a slow phone,
  /// or on an iPhone the app was closed: it only develops while it runs).
  /// A short grace first: a print usually lands within seconds of its time.
  static bool overdue(MediaItem item, DateTime now) =>
      item.status == MediaStatus.processing && now.difference(item.readyAt) > const Duration(seconds: 15);

  /// What went wrong in the darkroom, as the darkroom would tell it. The
  /// real (technical) error is one tap away: Copy error report.
  static const _printExcuses = [
    'Someone opened the darkroom door halfway through. The light got in and fogged it.',
    'The developer was tired. So was the person minding it. It came out blank.',
    'The fixer ran out partway, and the picture slipped away with it.',
    'A cat knocked the tray over. We are choosing to blame the cat.',
    'The safelight flickered white for a second. That second was enough.',
  ];
  static const _reelExcuses = [
    'The reel jumped its sprockets in the tank and never quite got wet.',
    'Light leaked into the tank. The whole reel came out a lovely shade of nothing.',
    'The film kinked on the spiral and stuck to itself.',
  ];

  /// A print that wouldn't develop, its original kept: what now.
  Future<void> _stuck(BuildContext context, WidgetRef ref) async {
    final what = item.isVideo ? 'reel' : 'photo';
    void copy() {
      unawaited(Clipboard.setData(ClipboardData(text: errorReport(item))));
      Notes.show('Error report copied. Paste it into a message.');
    }

    final pick = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        // (a phone held sideways)
        scrollable: true,
        icon: const Icon(Icons.light, color: Color(0xFFE57373)),
        title: const Text('Stuck at the lab'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              "This $what wouldn't develop, but the original is safe. The lab tries again by itself "
              'after the next app update.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton(onPressed: () => Navigator.pop(context, 'again'), child: const Text('Try again')),
            const SizedBox(height: 4),
            OutlinedButton(
              onPressed: () => Navigator.pop(context, 'save'),
              child: const Text('Save the original'),
            ),
            TextButton(onPressed: copy, child: const Text('Copy error report')),
          ],
        ),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, 'away'), child: const Text('Throw away')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
    final film = ref.read(filmRepositoryProvider);
    switch (pick) {
      case 'again':
        await ref.read(captureProcessorProvider).retry(film, item);
      case 'save':
        final error = await saveOriginal(item);
        Notes.show(error ?? 'Original saved to your photos.');
      case 'away':
        await deleteMedia(film, item);
    }
  }

  /// Shows why a print was ruined (the processing error is kept on the row).
  Future<void> _explainRuined(BuildContext context, WidgetRef ref) async {
    final excuses = item.isVideo ? _reelExcuses : _printExcuses;
    final excuse = excuses[item.id.hashCode.abs() % excuses.length];
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.light, color: Color(0xFFE57373)),
        title: Text(item.isVideo ? "This reel didn't make it" : "This one didn't develop"),
        content: Text(excuse, textAlign: TextAlign.center),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copy error report'),
            onPressed: () {
              unawaited(Clipboard.setData(ClipboardData(text: errorReport(item))));
              Notes.show('Error report copied. Paste it into a message.');
            },
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
              TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Throw away')),
            ],
          ),
        ],
      ),
    );
    if (discard == true) await deleteMedia(ref.read(filmRepositoryProvider), item);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spec = CameraCatalog.byId(item.cameraId);
    final total = item.readyAt.difference(item.capturedAt).inMilliseconds.clamp(1, 1 << 31);
    final left = item.readyAt.difference(now);
    // Debug > Darkroom Development off: no wait, so the picture shows from
    // the start and the clock counts up (how long the processing takes).
    final instantDev = !ref.watch(globalSettingsProvider.select((s) => s.darkroomEnabled));
    final progress = instantDev ? 1.0 : (1 - left.inMilliseconds / total).clamp(0.0, 1.0);
    final failed = item.status == MediaStatus.failed;
    final processing = item.status == MediaStatus.processing;
    final late = !instantDev && _Tray.overdue(item, now);
    final mm = left.inMinutes.clamp(0, 99).toString();
    final ss = (left.inSeconds % 60).clamp(0, 59).toString().padLeft(2, '0');
    final taking = _clock(now.difference(item.capturedAt));
    final thumb = _trayPicture(item);

    // Tap a print, Polaroid or reel for a close look at it developing.
    Widget closeUp(Widget tray) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showDarkroomCloseUp(context, item.id),
      child: tray,
    );

    if (item.isVideo && !failed) {
      return closeUp(
        SizedBox(
          width: 84,
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: _TankTray(progress: processing && !instantDev ? 0 : progress),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                instantDev
                    ? taking
                    : late
                    ? 'extra time'
                    : processing && left.isNegative
                    ? 'fixing…'
                    : '${DevelopingTankPainter.stageFor(progress)} $mm:$ss',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      );
    }

    if (spec.isInstant && !failed) {
      // Instant film develops in the light: the picture surfaces through the
      // blue-grey sheet in front of you (eased between the 1 s ticks).
      return closeUp(
        SizedBox(
          width: 84,
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: instantDev ? 1.0 : _instantDevelop(item, progress)),
                    duration: const Duration(seconds: 1),
                    builder: (context, p, _) => InstantPrint(
                      develop: p,
                      shadow: false,
                      picture: _instantPicture(item, 160),
                      wear: PaperWear(seed: item.id.hashCode),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                instantDev
                    ? taking
                    : late
                    ? 'extra time'
                    : '0:${left.inSeconds.clamp(0, 59).toString().padLeft(2, '0')}',
                style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      );
    }

    if (!item.isVideo && !failed) {
      final stage = PrintTrayPainter.stageFor(progress);
      return closeUp(
        SizedBox(
          width: 84,
          child: Column(
            children: [
              Expanded(
                // (the photo as taken while the print is still being made:
                // monochrome under the safelight, the two look alike)
                child: _PrintTray(progress: progress, thumb: thumb, still: instantDev),
              ),
              const SizedBox(height: 4),
              Text(
                instantDev
                    ? taking
                    : late
                    ? 'extra time'
                    : processing && left.isNegative
                    ? 'fixing…'
                    : '${stage.label} $mm:$ss',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: failed ? () => item.isStuck ? _stuck(context, ref) : _explainRuined(context, ref) : null,
      // (never the original of one that may still develop)
      onLongPress: failed && !item.isStuck
          ? () => unawaited(deleteMedia(ref.read(filmRepositoryProvider), item))
          : null,
      child: SizedBox(
        width: 84,
        child: Column(
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF2B0A0A),
                  border: Border.all(color: const Color(0xFF6D1B1B), width: 2),
                  borderRadius: BorderRadius.circular(item.isVideo ? 42 : 4),
                ),
                padding: const EdgeInsets.all(5),
                clipBehavior: Clip.antiAlias,
                child: failed
                    ? Center(
                        child: Text(
                          item.isStuck ? 'STUCK\nat the lab\ntap to help' : 'RUINED\ntap for\ndetails',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 10),
                        ),
                      )
                    : Stack(
                        fit: StackFit.expand,
                        children: [
                          const ColoredBox(color: Color(0xFFF2E9E4)),
                          // The latent image surfaces as development proceeds,
                          // seen through the red safelight.
                          if (thumb != null && !processing)
                            // (the fade in the colour filter itself: one layer, not two)
                            ColorFiltered(
                              colorFilter: ColorFilter.matrix([
                                0.5, 0.3, 0.1, 0, 0, //
                                0.05, 0.05, 0.02, 0, 0, //
                                0.03, 0.03, 0.02, 0, 0, //
                                0, 0, 0, Curves.easeIn.transform(progress) * 0.85, 0,
                              ]),
                              child: Image.file(File(thumb), fit: BoxFit.cover, cacheWidth: 160),
                            ),
                          const ColoredBox(color: Color(0x66B71C1C)),
                          if (item.isVideo)
                            const Center(
                              child: Icon(
                                Icons.motion_photos_on_outlined,
                                color: Color(0xAAFF8A80),
                                size: 28,
                              ),
                            ),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              failed
                  ? spec.name
                  : late
                  ? 'extra time'
                  : (processing && left.isNegative ? 'fixing…' : '$mm:$ss'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 11, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

/// A close look at one print (or Polaroid, or reel) in the darkroom: the
/// board greys out a little behind it and it carries on developing in
/// front of you. Tap anywhere to go back.
Future<void> showDarkroomCloseUp(BuildContext context, String id) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'Back to the corkboard',
  barrierColor: Colors.black45,
  transitionDuration: const Duration(milliseconds: 240),
  pageBuilder: (context, _, _) => _DarkroomCloseUp(id: id),
  transitionBuilder: (context, a, _, child) => FadeTransition(
    opacity: a,
    child: ScaleTransition(
      scale: Tween(begin: 0.85, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
      child: child,
    ),
  ),
);

/// The board opens a print the close-up hands over once it's developed
/// (set by the Corkboard while it's up): the viewer lifts it from [spot].
typedef DevelopedHandoff = void Function(String id, PrintSpot spot);

class _DarkroomCloseUp extends ConsumerStatefulWidget {
  const _DarkroomCloseUp({required this.id});

  final String id;

  static DevelopedHandoff? handoff;

  @override
  ConsumerState<_DarkroomCloseUp> createState() => _DarkroomCloseUpState();
}

class _DarkroomCloseUpState extends ConsumerState<_DarkroomCloseUp> {
  String get id => widget.id;

  /// Developed while watched: the tray print turned into a plain print
  /// ([_card]), then handed to the viewer ([_gone]: this copy hidden).
  bool _card = false;
  bool _gone = false;
  final _cardKey = GlobalKey();

  void _developed(MediaItem item, {required bool tray}) {
    if (_card || _DarkroomCloseUp.handoff == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _card) return;
      setState(() => _card = true);
      // (the tray washes into a plain print first; an instant print is one)
      await Future<void>.delayed(Duration(milliseconds: tray ? 700 : 350));
      if (!mounted) return;
      final box = _cardKey.currentContext?.findRenderObject() as RenderBox?;
      final open = _DarkroomCloseUp.handoff;
      if (box == null || !box.hasSize || open == null) return;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      setState(() => _gone = true);
      Navigator.of(context).pop();
      open(item.id, (rect: rect, angle: 0.0));
    });
  }

  /// The developed print, plain (its photo in a cream border), fitted to
  /// the tray's space.
  Widget _plain(MediaItem item, double w, double h) {
    final path = item.outputPath;
    final aspect = (item.width ?? 4) / (item.height ?? 5);
    return Center(
      child: AspectRatio(
        aspectRatio: aspect,
        child: Container(
          key: _cardKey,
          padding: EdgeInsets.all(w * 0.03),
          decoration: const BoxDecoration(
            color: Color(0xFFF4EFE6),
            boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 12, offset: Offset(0, 4))],
          ),
          child: path == null
              ? const SizedBox.expand()
              : Image.file(File(path), fit: BoxFit.cover, cacheWidth: 900, gaplessPlayback: true),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(filmItemsProvider).value ?? const <MediaItem>[];
    final now = ref.watch(secondTickerProvider).value ?? DateTime.now();
    final item = items.where((m) => m.id == id).firstOrNull;
    const ink = Color(0xFFFF8A80);
    Widget body;
    var label = '';
    if (item == null) {
      body = const SizedBox.shrink();
    } else {
      final spec = CameraCatalog.byId(item.cameraId);
      final total = item.readyAt.difference(item.capturedAt).inMilliseconds.clamp(1, 1 << 31);
      final left = item.readyAt.difference(now);
      final processing = item.status == MediaStatus.processing;
      final instantDev = !ref.watch(globalSettingsProvider.select((s) => s.darkroomEnabled));
      final progress = instantDev ? 1.0 : (1 - left.inMilliseconds / total).clamp(0.0, 1.0);
      final thumb = _trayPicture(item);
      final mm = left.inMinutes.clamp(0, 99).toString();
      final ss = (left.inSeconds % 60).clamp(0, 59).toString().padLeft(2, '0');
      final done = instantDev ? !processing : (!left.isNegative ? false : !processing);
      final taking = 'Developing  ${_clock(now.difference(item.capturedAt))}';
      // Landscape is short: keep the close-up within the height too.
      final screen = MediaQuery.sizeOf(context);
      final width = math.min(math.min(screen.width * 0.82, screen.height * 0.62), 420.0);
      if (item.isVideo) {
        label = done
            ? 'Developed'
            : instantDev
            ? taking
            : '${DevelopingTankPainter.nameFor(progress)}  $mm:$ss';
        body = SizedBox.square(
          dimension: width * 0.8,
          child: _TankTray(progress: processing && !instantDev ? 0 : progress),
        );
      } else if (spec.isInstant) {
        label = done
            ? 'Developed'
            : instantDev
            ? taking
            : 'Developing  0:${left.inSeconds.clamp(0, 59).toString().padLeft(2, '0')}';
        if (done && item.outputPath != null) _developed(item, tray: false);
        body = SizedBox(
          key: _cardKey,
          width: width * 0.8,
          child: TweenAnimationBuilder<double>(
            tween: Tween(
              end: instantDev || done
                  ? 1.0
                  : _instantDevelop(item, (1 - left.inMilliseconds / total).clamp(0.0, 1.0)),
            ),
            duration: const Duration(seconds: 1),
            builder: (context, p, _) => InstantPrint(
              develop: p,
              picture: _instantPicture(item, 720),
              wear: PaperWear(seed: item.id.hashCode),
            ),
          ),
        );
      } else {
        final stage = PrintTrayPainter.stageFor(progress);
        label = done
            ? 'Developed'
            : instantDev
            ? taking
            : (processing && left.isNegative ? 'Fixing…' : '${stage.name}  $mm:$ss');
        if (done && item.outputPath != null) _developed(item, tray: true);
        // (developed while watched: the tray print fades into the plain
        // print in the same place, then goes to the viewer)
        body = SizedBox(
          width: width,
          height: width * 1.25,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 600),
            switchInCurve: Curves.easeOut,
            child: _card
                ? KeyedSubtree(key: const ValueKey('plain'), child: _plain(item, width, width * 1.25))
                : _PrintTray(
                    key: const ValueKey('tray'),
                    progress: progress,
                    thumb: thumb,
                    cacheWidth: 900,
                    large: true,
                    still: instantDev,
                  ),
          ),
        );
      }
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).pop(),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Opacity(opacity: _gone ? 0 : 1, child: body),
            const SizedBox(height: 14),
            if (label.isNotEmpty && !_card)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: ink,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A reel turning in its developing tank (agitation), eased between ticks.
class _TankTray extends StatefulWidget {
  const _TankTray({required this.progress});

  final double progress;

  @override
  State<_TankTray> createState() => _TankTrayState();
}

class _TankTrayState extends State<_TankTray> {
  final _spin = SlowLoop(const Duration(seconds: 6));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _spin.active = TickerMode.valuesOf(context).enabled;
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: widget.progress),
      duration: const Duration(seconds: 1),
      builder: (context, p, _) => AnimatedBuilder(
        animation: _spin,
        builder: (context, _) => CustomPaint(
          painter: DevelopingTankPainter(
            progress: p,
            // Inversion-style agitation: a few turns one way, then back.
            spin: math.sin(_spin.value * math.pi * 2) * 2.4,
          ),
        ),
      ),
    );
  }
}

/// A pin you can tap (it sits on top of the print's own gesture area).
class _Pin extends StatelessWidget {
  const _Pin({required this.color, required this.visible, this.onTap});

  final Color color;
  final bool visible;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (!visible || SpeedTests.noPins.value) return const SizedBox(width: 26, height: 30);
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: PinImage(color));
  }
}

/// Taking a print down: the pin pops out toward you and away, the print
/// tips and drops off the bottom of the screen.
class _Falling extends StatefulWidget {
  const _Falling({
    required this.falling,
    required this.pinColor,
    required this.pinAt,
    required this.onFallen,
    required this.child,
  });

  final bool falling;
  final Color pinColor;
  final Alignment pinAt;
  final VoidCallback onFallen;
  final Widget child;

  @override
  State<_Falling> createState() => _FallingState();
}

class _FallingState extends State<_Falling> with SingleTickerProviderStateMixin {
  /// Which way it tips: picked once per fall.
  final double _spin = (math.Random().nextBool() ? 1 : -1) * 0.9;

  late final AnimationController _t =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 950))..addStatusListener((s) {
        if (s == AnimationStatus.completed) widget.onFallen();
      });

  @override
  void initState() {
    super.initState();
    if (widget.falling) _t.forward();
  }

  @override
  void didUpdateWidget(_Falling old) {
    super.didUpdateWidget(old);
    if (widget.falling && !old.falling) _t.forward(from: 0);
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.falling && !_t.isAnimating) return widget.child;
    final screenH = MediaQuery.sizeOf(context).height;
    return AnimatedBuilder(
      animation: _t,
      child: widget.child,
      builder: (context, child) {
        final v = _t.value;
        // The print hangs a beat (the pin's gone), then gravity takes it.
        final fall = Curves.easeIn.transform(((v - 0.12) / 0.88).clamp(0.0, 1.0));
        final pin = Curves.easeOut.transform((v / 0.4).clamp(0.0, 1.0));
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Transform.translate(
              offset: Offset(0, fall * screenH * 1.1),
              child: Transform.rotate(angle: fall * _spin, child: child),
            ),
            // The pin flying out of the cork.
            Positioned.fill(
              child: IgnorePointer(
                child: Align(
                  alignment: widget.pinAt,
                  child: Opacity(
                    opacity: (1 - pin).clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(pin * 40, -pin * 60 + (widget.pinAt == Alignment.topCenter ? -7 : 0)),
                      child: Transform.scale(scale: 1 + pin * 0.8, child: PinImage(widget.pinColor)),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Front of a print, plus a dog-eared corner: tap the corner and the print
/// turns over to show the lab's stamp on the back; tap the back to turn it
/// round again.
class _FlipCard extends StatefulWidget {
  const _FlipCard({required this.front, required this.back, required this.seed, this.instant = false});

  final Widget front;
  final Widget back;

  /// Each print's own fold (size, slant, curl), the same every time.
  final int seed;

  /// An instant print: black backing (the flap on the front shows it).
  final bool instant;

  @override
  State<_FlipCard> createState() => _FlipCardState();
}

class _FlipCardState extends State<_FlipCard> with SingleTickerProviderStateMixin {
  late final AnimationController _flip = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  bool _back = false;

  @override
  void dispose() {
    _flip.dispose();
    super.dispose();
  }

  void _toggle() {
    Haptics.cue('board.flip');
    _back = !_back;
    if (_back) {
      _flip.forward();
    } else {
      _flip.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _flip,
      builder: (context, _) {
        final a = Curves.easeInOut.transform(_flip.value) * math.pi;
        final showBack = a > math.pi / 2;
        final ear = _Ear.of(widget.seed);
        // the flap shows the paper's other side: the back's from the
        // front, the picture side's (its border) from the back
        final backPaper = widget.instant ? const Color(0xFF222222) : const Color(0xFFE9E3D6);
        final dpr = MediaQuery.devicePixelRatioOf(context);
        // (Run Speed Test: the dog-ear's parts, off one at a time)
        final ears = !SpeedTests.noEars.value, old = SpeedTests.oldEars.value;
        final cut = ears && !SpeedTests.noCornerClip.value ? Clip.antiAlias : Clip.none;
        final card = Stack(
          fit: StackFit.passthrough,
          children: [
            // The front always sets the card's size (invisible while the
            // back shows), so turning it over never changes its shape.
            Visibility(
              visible: !showBack,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              // (the folded corner cut away, so the cork shows under the fold)
              child: showBack
                  ? widget.front
                  : ClipPath(clipper: _CornerCut(ear), clipBehavior: cut, child: widget.front),
            ),
            if (!showBack) ...[
              // The folded corner: the tap target for the easter egg.
              Positioned(
                right: 0,
                bottom: 0,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _toggle,
                  // Generous target round a small corner: easy to hit
                  // without the fold itself getting bigger.
                  child: SizedBox(
                    width: 46,
                    height: 46,
                    child: Align(
                      alignment: Alignment.bottomRight,
                      child: CustomPaint(
                        size: Size.square(ear.box),
                        painter: !ears
                            ? null
                            : old
                            ? _DogEar(ear, backPaper)
                            : _BakedEar(ear, dpr, paper: backPaper),
                      ),
                    ),
                  ),
                ),
              ),
            ] else
              // Mirror the back so its text reads correctly after the turn.
              Positioned.fill(
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()..rotateY(math.pi),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _toggle,
                    // the same corner from behind: folded away from you,
                    // so only the crease's edge, the flap out of sight
                    child: Stack(
                      fit: StackFit.passthrough,
                      children: [
                        ClipPath(clipper: _CornerCut(ear, mirrored: true), child: widget.back),
                        Positioned(
                          left: 0,
                          bottom: 0,
                          child: Transform(
                            alignment: Alignment.center,
                            transform: Matrix4.identity()..rotateY(math.pi),
                            child: CustomPaint(size: Size.square(ear.box), painter: _BakedEar(ear, dpr)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
        // Lying flat (nearly always): no 3D transform round every print
        // (an identity is drawn as no transform at all; still a Transform,
        // so turning it over keeps what's inside).
        return Transform(
          alignment: Alignment.center,
          transform: a == 0
              ? Matrix4.identity()
              : (Matrix4.identity()
                  ..setEntry(3, 2, 0.0012)
                  ..rotateY(a)),
          child: card,
        );
      },
    );
  }
}

/// A dog-ear drawn once into a small picture and reused: its soft shadows
/// were live blurs on every print, every frame, and Impeller redoes each
/// blur offscreen (most of the Pixel's GPU time scrolling the board,
/// 2.5.13 Performance Report). [paper] null: the corner seen from behind.
class _BakedEar extends CustomPainter {
  const _BakedEar(this.ear, this.dpr, {this.paper});

  final _Ear ear;
  final double dpr;
  final Color? paper;

  /// Room round the box for the shadows' blur.
  static const _pad = 7.0;
  static final _cache = <(_Ear, int, double), ui.Image>{};

  @override
  void paint(Canvas canvas, Size size) {
    final key = (ear, paper?.toARGB32() ?? 0, dpr);
    var image = _cache.remove(key);
    if (image == null) {
      final rec = ui.PictureRecorder();
      final c = Canvas(rec)
        ..scale(dpr)
        ..translate(_pad, _pad);
      final p = paper;
      (p == null ? _FoldedIn(ear) : _DogEar(ear, p)).paint(c, size);
      final px = ((size.width + _pad * 2) * dpr).ceil();
      image = rec.endRecording().toImageSync(px, px);
      // a few hundred prints at most on screen and scrolled past: keep the
      // most recent, let the oldest go
      if (_cache.length > 300) _cache.remove(_cache.keys.first)?.dispose();
    }
    _cache[key] = image; // (re-added: most recently used last)
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(-_pad, -_pad, image.width / dpr, image.height / dpr),
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_BakedEar old) => old.ear != ear || old.paper != paper || old.dpr != dpr;
}

/// One print's dog-ear: how far the fold runs up the side ([up]) and
/// along the foot ([along]), so the crease slants its own way; how much it
/// curls ([curl]) and how worn its tip is ([wear]). From the print's id:
/// each its own, never formulaic, the same every time.
class _Ear {
  _Ear._(this.up, this.along, this.curl, this.wear);

  factory _Ear.of(int seed) => _made.putIfAbsent(seed, () => _Ear._make(seed));

  static final _made = <int, _Ear>{};

  factory _Ear._make(int seed) {
    final r = math.Random(seed ^ 0x5eed);
    final size = 9 + r.nextDouble() * 9; // 9-18 px
    final slant = 0.6 + r.nextDouble() * 0.8; // up : along
    return _Ear._(
      size * math.sqrt(slant),
      size / math.sqrt(slant),
      (r.nextDouble() - 0.3) * 0.35,
      r.nextDouble(),
    );
  }

  final double up, along, curl, wear;

  /// The painted box (the folded flap reaches no further than this).
  double get box => math.max(up, along) * 1.15;

  /// In a box [b] with the corner at its bottom right: the crease's ends,
  /// and the corner folded over it.
  (Offset, Offset, Offset) points(double b) {
    final c = Offset(b, b);
    final p1 = Offset(b, b - up), p2 = Offset(b - along, b);
    // the corner reflected across the crease, drawn back a touch (paper
    // doesn't lie perfectly flat once folded)
    final d = p2 - p1;
    final t = ((c - p1).dx * d.dx + (c - p1).dy * d.dy) / (d.dx * d.dx + d.dy * d.dy);
    final foot = p1 + d * t;
    final tip = Offset.lerp(c, foot * 2 - c, 0.9 - 0.08 * wear)!;
    return (p1, p2, tip);
  }
}

/// Everything round a print (its shadow too) but the folded corner:
/// bottom right, or bottom left [mirrored] (the back).
class _CornerCut extends CustomClipper<Path> {
  const _CornerCut(this.ear, {this.mirrored = false});

  final _Ear ear;
  final bool mirrored;

  @override
  Path getClip(Size size) {
    final w = size.width, h = size.height;
    final cut = mirrored
        ? (Path()
            ..moveTo(0, h - ear.up)
            ..lineTo(-40, h - ear.up)
            ..lineTo(-40, h + 40)
            ..lineTo(ear.along, h + 40)
            ..lineTo(ear.along, h)
            ..close())
        : (Path()
            ..moveTo(w, h - ear.up)
            ..lineTo(w + 40, h - ear.up)
            ..lineTo(w + 40, h + 40)
            ..lineTo(w - ear.along, h + 40)
            ..lineTo(w - ear.along, h)
            ..close());
    return Path.combine(PathOperation.difference, Path()..addRect((Offset.zero & size).inflate(40)), cut);
  }

  @override
  bool shouldReclip(_CornerCut old) => old.ear != ear || old.mirrored != mirrored;
}

/// The dog-ear seen from behind: the corner gone, folded away; only the
/// crease's rounded edge catching the light, a little shade beside it.
class _FoldedIn extends CustomPainter {
  const _FoldedIn(this.ear);

  final _Ear ear;

  @override
  void paint(Canvas canvas, Size size) {
    final b = size.width;
    final (p1, p2, tip) = ear.points(b);
    final mid = Offset.lerp(p1, p2, 0.5)!;
    final bow = mid + (tip - mid) * ear.curl * 0.3;
    final crease = Path()
      ..moveTo(p1.dx, p1.dy)
      ..quadraticBezierTo(bow.dx, bow.dy, p2.dx, p2.dy);
    // the fold's shadow on the cork beyond it
    canvas.drawPath(
      Path()
        ..moveTo(p1.dx, p1.dy)
        ..lineTo(b + 1.2, b + 1.2)
        ..lineTo(p2.dx, p2.dy)
        ..close(),
      Paint()
        ..color = const Color(0x30000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2),
    );
    // shade on the paper just inside the fold, then its lit edge
    canvas.drawPath(
      crease.shift(Offset((mid - tip).dx * 0.08, (mid - tip).dy * 0.08)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = const Color(0x1F000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1),
    );
    canvas.drawPath(
      crease,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = const Color(0x55FFFFFF),
    );
  }

  @override
  bool shouldRepaint(_FoldedIn old) => old.ear != ear;
}

/// A turned-up paper corner: the flap folded over onto the print (a little
/// curled, its tip worn soft), its shadow on the cork where the corner was.
class _DogEar extends CustomPainter {
  const _DogEar(this.ear, this.paper);

  final _Ear ear;

  /// The flap's side of the paper.
  final Color paper;

  @override
  void paint(Canvas canvas, Size size) {
    final b = size.width;
    final (p1, p2, tip) = ear.points(b);
    // the crease bows a little: the flap isn't pressed flat
    final mid = Offset.lerp(p1, p2, 0.5)!;
    final bow = mid + (tip - mid) * ear.curl * 0.3;
    final flap = Path()
      ..moveTo(p1.dx, p1.dy)
      ..quadraticBezierTo(bow.dx, bow.dy, p2.dx, p2.dy)
      ..quadraticBezierTo(
        Offset.lerp(p2, tip, 0.6)!.dx + ear.curl * 2,
        Offset.lerp(p2, tip, 0.6)!.dy,
        tip.dx,
        tip.dy,
      )
      ..quadraticBezierTo(
        Offset.lerp(p1, tip, 0.6)!.dx,
        Offset.lerp(p1, tip, 0.6)!.dy - ear.curl * 2,
        p1.dx,
        p1.dy,
      )
      ..close();
    // its shadow: on the cork beyond the crease, and on the print under it
    canvas.drawPath(
      Path()
        ..moveTo(p1.dx, p1.dy)
        ..lineTo(b + 1.5, b + 1.5)
        ..lineTo(p2.dx, p2.dy)
        ..close(),
      Paint()
        ..color = const Color(0x40000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2),
    );
    canvas.drawPath(
      flap.shift(const Offset(0.8, 1.0)),
      Paint()
        ..color = const Color(0x33000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.4),
    );
    // the flap: lighter at its tip, shaded into the crease
    final dark = Color.lerp(paper, const Color(0xFF000000), 0.14)!;
    canvas.drawPath(
      flap,
      Paint()
        ..shader = ui.Gradient.linear(tip, mid, [
          Color.lerp(paper, const Color(0xFFFFFFFF), 0.12 * (1 - ear.wear))!,
          dark,
        ]),
    );
    // a worn tip: a little grey where it's been handled
    if (ear.wear > 0.55) {
      canvas.drawCircle(
        tip,
        1.6 + ear.wear,
        Paint()
          ..color = Color.fromRGBO(120, 110, 95, 0.12 * ear.wear)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1),
      );
    }
    canvas.drawPath(
      Path()
        ..moveTo(p1.dx, p1.dy)
        ..quadraticBezierTo(bow.dx, bow.dy, p2.dx, p2.dy),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = const Color(0x45000000)
        ..strokeWidth = 0.7,
    );
  }

  @override
  bool shouldRepaint(_DogEar old) => old.ear != ear || old.paper != paper;
}

/// The back of a print: the paper maker's watermark and the lab's stamp
/// (frame, stock, date). Instant prints have their black backing instead.
class _PrintBack extends ConsumerWidget {
  const _PrintBack({required this.item, this.instant = false});

  final MediaItem item;
  final bool instant;

  static const _months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spec = CameraCatalog.byId(item.cameraId);
    final owner = ref.watch(userNameProvider);
    final d = item.readyAt;
    final date = '${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]} ${d.year}';
    final frame = item.fileName.replaceAll(RegExp(r'\.[A-Za-z0-9]+$'), '');
    // A Party Roll print: the event and who took it, instead of whose it is.
    final party = item.fromParty
        ? 'PARTY ROLL\n${item.origin!.toUpperCase()}\nTAKEN BY ${(item.takenBy ?? 'you').toUpperCase()}\n'
        : null;
    if (instant) {
      return Container(
        color: const Color(0xFF151515),
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'DARKROOM INSTANT FILM',
              style: TextStyle(
                color: Color(0xFF8A8A8A),
                fontSize: 8,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.4,
              ),
            ),
            const SizedBox(height: 2),
            const Text(
              'Do not cut, puncture or heat.',
              style: TextStyle(color: Color(0xFF6A6A6A), fontSize: 7),
            ),
            const Spacer(),
            if (party != null)
              Text(
                party.trim(),
                style: const TextStyle(
                  color: Color(0xFFF2C14E),
                  fontSize: 7.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                  height: 1.3,
                ),
              ),
            Text(
              '$frame · $date',
              style: const TextStyle(color: Color(0xFF8A8A8A), fontSize: 8, letterSpacing: 1),
            ),
          ],
        ),
      );
    }
    return ClipRect(
      child: Container(
        color: const Color(0xFFF4F1EA),
        child: Stack(
          children: [
            // Paper maker's watermark, repeated diagonally.
            Positioned.fill(
              child: Transform.rotate(
                angle: -0.5,
                child: OverflowBox(
                  maxWidth: 600,
                  maxHeight: 600,
                  child: Text(
                    List.filled(40, 'DARKROOM PHOTO PAPER  ').join(),
                    style: const TextStyle(
                      color: Color(0x14000000),
                      fontSize: 9,
                      letterSpacing: 2,
                      height: 2.2,
                    ),
                  ),
                ),
              ),
            ),
            // The lab's stamp, slightly crooked, in blue ink.
            Center(
              child: Transform.rotate(
                angle: -0.07,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  decoration: BoxDecoration(border: Border.all(color: const Color(0xAA2B4C8C), width: 1.2)),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // The lab's rabbit, inked with the stamp.
                      const DarkroomMark(size: 14, color: Color(0xCC2B4C8C)),
                      const SizedBox(height: 2),
                      Text(
                        '${party ?? (owner == null ? '' : 'FOR ${owner.toUpperCase()}\n')}$frame\n${spec.name.toUpperCase()}\nDEV $date',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xCC2B4C8C),
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2,
                          height: 1.3,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One stage of black-and-white print processing.
class PrintStage {
  const PrintStage(this.label, this.name, this.until, this.tray, this.liquid);

  /// Short, for the little trays in the strip.
  final String label;

  /// In full, for the close-up.
  final String name;

  /// Fraction of the darkroom time this stage ends at.
  final double until;
  final Color tray;
  final Color liquid;
}

/// A print going through the trays under the safelight: developer (the
/// image comes up), stop bath, fixer, then a running-water wash.
class PrintTrayPainter extends CustomPainter {
  PrintTrayPainter({required this.progress, required this.ripple, required this.stage});

  final double progress;
  final double ripple;
  final PrintStage stage;

  static const stages = [
    PrintStage('DEV', 'Developing', 0.55, Color(0xFF8E2A22), Color(0xFF3A1A12)),
    PrintStage('STOP', 'Stop bath', 0.65, Color(0xFFD6CEC2), Color(0xFF4A3A22)),
    PrintStage('FIX', 'Fixing', 0.90, Color(0xFF6A6A6A), Color(0xFF2E2E30)),
    PrintStage('WASH', 'Washing', 1.01, Color(0xFF3F5D78), Color(0xFF1E3446)),
  ];

  static PrintStage stageFor(double p) => stages.firstWhere((s) => p < s.until, orElse: () => stages.last);

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn for the little strip trays; the close-up scales everything up.
    final k = (size.shortestSide / 84).clamp(1.0, 6.0);
    final r = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(6 * k));
    // Tray body (lip lighter than the well).
    canvas.drawRRect(r, Paint()..color = stage.tray);
    final well = RRect.fromRectAndRadius((Offset.zero & size).deflate(4 * k), Radius.circular(4 * k));
    canvas.drawRRect(well, Paint()..color = stage.liquid);
    // Ridges on the tray floor, seen through the chemistry.
    final ridge = Paint()
      ..color = Colors.black.withValues(alpha: 0.18)
      ..strokeWidth = k;
    for (var x = well.left + 6 * k; x < well.right - 4 * k; x += 7 * k) {
      canvas.drawLine(Offset(x, well.top + 3 * k), Offset(x, well.bottom - 3 * k), ridge);
    }
    // Gentle rocking: highlights drift across the surface (faster under the
    // running water of the wash).
    final speed = stage.label == 'WASH' ? 2.4 : 1.0;
    final glint = Paint()
      ..color = Colors.white.withValues(alpha: 0.10)
      ..strokeWidth = 1.2 * k
      ..style = PaintingStyle.stroke;
    for (var n = 0; n < 3; n++) {
      final y = well.top + well.height * ((ripple * speed + n / 3) % 1.0);
      final path = Path()..moveTo(well.left + 2 * k, y);
      for (var x = well.left + 2 * k; x <= well.right - 2 * k; x += 4 * k) {
        path.lineTo(x, y + math.sin(x / k * 0.25 + ripple * math.pi * 2 * speed) * 1.4 * k);
      }
      canvas.drawPath(path, glint);
    }
    // Bamboo tongs resting on the lip.
    final tongs = Paint()
      ..color = const Color(0xFFD9B77A)
      ..strokeWidth = 2 * k
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(size.width - 6 * k, 2 * k),
      Offset(size.width - 20 * k, size.height * 0.42),
      tongs,
    );
    canvas.drawLine(
      Offset(size.width - 2 * k, 6 * k),
      Offset(size.width - 16 * k, size.height * 0.46),
      tongs,
    );
  }

  @override
  bool shouldRepaint(PrintTrayPainter old) =>
      old.progress != progress || old.ripple != ripple || old.stage != stage;
}

/// A thin film of liquid moving over the print: broad soft sheen bands that
/// slosh to and fro with the rocking tray (or stream steadily across in the
/// wash), and fine wavy caustic lines riding on them.
class _WaterOverPaper extends CustomPainter {
  _WaterOverPaper(this.t, {required this.flowing}) : super(repaint: t);

  final ValueListenable<double> t;
  final bool flowing;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final w = size.width, h = size.height;
    final phase = t.value * math.pi * 2;
    // Where the water front is: rocking back and forth, or streaming.
    final shift = flowing ? (t.value * 3 % 1.0) * w * 1.6 - w * 0.3 : math.sin(phase) * w * 0.35;
    for (var i = 0; i < 3; i++) {
      final x = (shift + i * w * 0.55) % (w * 1.6) - w * 0.3;
      final band = Rect.fromLTWH(x - w * 0.18, -h * 0.1, w * 0.36, h * 1.2);
      canvas.save();
      canvas.translate(band.center.dx, band.center.dy);
      canvas.rotate(0.35);
      canvas.translate(-band.center.dx, -band.center.dy);
      canvas.drawRect(
        band,
        Paint()
          ..shader = LinearGradient(
            colors: [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: 0.09),
              Colors.white.withValues(alpha: 0),
            ],
          ).createShader(band),
      );
      canvas.restore();
    }
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = Colors.white.withValues(alpha: 0.10);
    for (var n = 0; n < 7; n++) {
      final y0 = h * (n + 0.5) / 7;
      final path = Path()..moveTo(0, y0);
      for (var x = 0.0; x <= w; x += 6) {
        path.lineTo(
          x,
          y0 +
              math.sin(x * 0.045 + phase * (flowing ? 3 : 1) + n * 1.7) * 3 +
              math.sin(x * 0.11 - phase + n) * 1.5,
        );
      }
      canvas.drawPath(path, line);
    }
  }

  @override
  bool shouldRepaint(_WaterOverPaper old) => old.flowing != flowing;
}

/// The print in its tray: paper floating in the chemistry, the latent image
/// surfacing during the developer stage, all seen by red safelight.
class _PrintTray extends StatefulWidget {
  const _PrintTray({
    super.key,
    required this.progress,
    required this.thumb,
    this.cacheWidth = 160,
    this.large = false,
    this.still = false,
  });

  final double progress;

  /// The picture shown at once, not coming up (no wait in the darkroom).
  final bool still;
  final String? thumb;
  final int cacheWidth;

  /// The close-up: a roomier tray, and the chemistry visibly washing over
  /// the paper.
  final bool large;

  @override
  State<_PrintTray> createState() => _PrintTrayState();
}

class _PrintTrayState extends State<_PrintTray> {
  final _rock = SlowLoop(const Duration(seconds: 4));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rock.active = TickerMode.valuesOf(context).enabled;
  }

  @override
  void dispose() {
    _rock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final thumb = widget.thumb;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: widget.progress),
      duration: const Duration(seconds: 1),
      builder: (context, p, _) {
        final stage = PrintTrayPainter.stageFor(p);
        // The image comes up during the developer and is fixed after that.
        final dev = widget.still
            ? 1.0
            : Curves.easeIn.transform((p / PrintTrayPainter.stages.first.until).clamp(0.0, 1.0));
        return AnimatedBuilder(
          animation: _rock,
          builder: (context, child) => Container(
            // Everything in here is seen by red safelight.
            foregroundDecoration: BoxDecoration(
              color: const Color(0x38C62828),
              borderRadius: BorderRadius.circular(widget.large ? 20 : 6),
            ),
            child: CustomPaint(
              painter: PrintTrayPainter(progress: p, ripple: _rock.value, stage: stage),
              child: child,
            ),
          ),
          child: Padding(
            padding: widget.large
                ? const EdgeInsets.fromLTRB(36, 42, 36, 46)
                : const EdgeInsets.fromLTRB(10, 12, 10, 14),
            child: Transform.rotate(
              angle: -0.04,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Wet paper.
                  const BakedBoxShadow(
                    shadows: [BoxShadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(1, 2))],
                    child: ColoredBox(color: Color(0xFFF2E9E4)),
                  ),
                  if (thumb != null)
                    Padding(
                      padding: EdgeInsets.all(widget.large ? 12 : 3),
                      // Monochrome under the safelight, coming up as it
                      // develops: the fade in the filter (one layer, not two),
                      // and kept apart from the rocking tray's repaints.
                      child: RepaintBoundary(
                        child: ColorFiltered(
                          colorFilter: ColorFilter.matrix([
                            0.33, 0.5, 0.17, 0, 0, //
                            0.33, 0.5, 0.17, 0, 0, //
                            0.33, 0.5, 0.17, 0, 0, //
                            0, 0, 0, dev, 0,
                          ]),
                          child: Image.file(
                            File(thumb),
                            fit: BoxFit.cover,
                            cacheWidth: widget.cacheWidth,
                            gaplessPlayback: true,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ),
                  // The chemistry washing over the paper as the tray rocks
                  // (a running stream in the wash).
                  if (widget.large)
                    IgnorePointer(
                      child: CustomPaint(painter: _WaterOverPaper(_rock, flowing: stage.label == 'WASH')),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// "shake to clear", handwritten on a scrap of paper tucked into the board's
/// corner.
/// "Back to top": a kraft tag pinned to the cork, an arrow drawn on it.
class _BackToTop extends StatelessWidget {
  const _BackToTop({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Back to top',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        Haptics.cue('board.top');
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Transform.rotate(
          angle: 0.06,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.topCenter,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.fromLTRB(12, 10, 14, 6),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFD8B98A), Color(0xFFC29E6C)],
                  ),
                  borderRadius: BorderRadius.circular(2),
                  boxShadow: const [BoxShadow(color: Color(0x77000000), blurRadius: 6, offset: Offset(2, 4))],
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '↑',
                      style: TextStyle(
                        fontFamily: 'Caveat',
                        fontSize: 24,
                        height: 1,
                        color: Color(0xFF3A2614),
                      ),
                    ),
                    SizedBox(width: 5),
                    Text(
                      'back to top',
                      style: TextStyle(
                        fontFamily: 'Caveat',
                        fontSize: 19,
                        height: 1,
                        color: Color(0xFF3A2614),
                      ),
                    ),
                  ],
                ),
              ),
              // its pin
              Container(
                width: 11,
                height: 11,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    center: Alignment(-0.35, -0.35),
                    colors: [Color(0xFFF08A7A), Color(0xFFB0281E)],
                  ),
                  boxShadow: [BoxShadow(color: Color(0x88000000), blurRadius: 2, offset: Offset(1, 2))],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ShakeNote extends StatelessWidget {
  const _ShakeNote();

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: -0.07,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
        decoration: BoxDecoration(
          color: const Color(0xFFF4EBD6),
          borderRadius: BorderRadius.circular(1.5),
          boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 5, offset: Offset(2, 3))],
        ),
        child: const Text(
          'shake to clear',
          style: TextStyle(fontFamily: 'Caveat', fontSize: 19, height: 1, color: Color(0xFF2B2A4A)),
        ),
      ),
    );
  }
}

/// The picture in a developing print: the finished one, or the photo as
/// taken while it's still being made (a big frame on a slow phone could
/// leave the tray blank for most of its time).
String? _trayPicture(MediaItem item) =>
    item.thumbPath ?? (item.status == MediaStatus.processing ? _queuedPicture(item) : null);

/// A queued shot's picture: its preview (lens and every exposure in, made
/// moments after the shutter), or the photo as taken until that's ready.
String? _queuedPicture(MediaItem item) {
  final raw = item.rawPath;
  if (raw == null) return null;
  final preview = PhotoJob.previewPathOf(raw);
  return File(preview).existsSync() ? preview : raw;
}

/// m:ss.
String _clock(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// How far an instant print has come up. While its grain is still being
/// formed it keeps developing on the original photo, short of the end.
double _instantDevelop(MediaItem item, double progress) =>
    item.status == MediaStatus.processing ? math.min(progress, 0.85) : progress;

/// The picture in an instant print: the finished print, or the original
/// photo while the print is still being made (it swaps in when ready).
Widget _instantPicture(MediaItem item, int cacheWidth) {
  final processing = item.status == MediaStatus.processing;
  final path = processing ? _queuedPicture(item) : item.thumbPath;
  final raw = processing && path == item.rawPath;
  if (path == null || item.status == MediaStatus.failed) return const SizedBox.shrink();
  final image = Image.file(
    File(path),
    fit: BoxFit.cover,
    cacheWidth: cacheWidth,
    gaplessPlayback: true,
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );
  // (the photo as taken has no lens yet: the print's lens goes over it,
  // as the viewfinder showed it, until the finished print swaps in)
  final (lens, glass) = raw ? _lensOf(item) : (LensKind.standard, null);
  return lens == LensKind.standard ? image : LensFilter(lens: lens, glass: glass, child: image);
}

/// The lens a print was taken with, and its colour filter's glass (from its
/// queued job).
(LensKind, FilterGlass?) _lensOf(MediaItem item) {
  final job = item.job;
  if (job == null || !job.contains('"lens"')) return (LensKind.standard, null);
  try {
    final j = jsonDecode(job) as Map<String, Object?>;
    return (
      LensKind.values.asNameMap()[j['lens']] ?? LensKind.standard,
      FilterGlass.values.asNameMap()[j['glass']],
    );
  } catch (_) {
    return (LensKind.standard, null);
  }
}

/// A slow loop (0..1 over [period], round and round) moved on 30 times a
/// second: the trays' rocking and the tank's turning are slow enough that
/// the screen's full 90/120 Hz looked no different, and each step redraws
/// the board (they ran the corkboard at 60+ frames a second while prints
/// developed).
class SlowLoop extends ChangeNotifier implements ValueListenable<double> {
  SlowLoop(this.period);

  final Duration period;
  final _clock = Stopwatch();
  bool _on = false;

  // One beat for every loop on the screen: four trays each on its own
  // 30 fps timer asked for frames out of step, up to 120 a second between
  // them, so the whole board was drawn at the screen's full rate. Now they
  // all move on the same tick, 30 times a second.
  static final _loops = <SlowLoop>{};
  static Timer? _beat;

  @override
  double get value => (_clock.elapsedMicroseconds / period.inMicroseconds) % 1;

  /// Off while the screen is covered (as an AnimationController's ticker).
  set active(bool on) {
    if (on == _on) return;
    _on = on;
    if (on) {
      _clock.start();
      _loops.add(this);
      _beat ??= Timer.periodic(const Duration(microseconds: 33333), (_) {
        for (final l in _loops.toList()) {
          l.notifyListeners();
        }
      });
    } else {
      _clock.stop();
      _leave();
    }
  }

  void _leave() {
    _loops.remove(this);
    if (_loops.isEmpty) {
      _beat?.cancel();
      _beat = null;
    }
  }

  @override
  void dispose() {
    _leave();
    super.dispose();
  }
}

/// A print's photo on the board: a tiny copy first (decoded in a moment and
/// kept for every print, [warm]), the sharp one over it once it's decoded.
/// A fast scroll shows the real picture, soft for a moment, never blank paper.
class BoardPhoto extends StatelessWidget {
  const BoardPhoto({super.key, required this.path});

  final String path;

  /// The tiny copy's width (px): about 20 KB a print in memory.
  static const previewWidth = 64;

  static ImageProvider _preview(String path) => ResizeImage(FileImage(File(path)), width: previewWidth);

  /// Decodes the tiny copies of [paths] ahead (a few at a time, in order).
  static Future<void> warm(BuildContext context, Iterable<String> paths) async {
    final todo = paths.toList();
    for (var i = 0; i < todo.length; i += 4) {
      if (!context.mounted) return;
      await Future.wait([
        for (final p in todo.skip(i).take(4)) precacheImage(_preview(p), context, onError: (_, _) {}),
      ]);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // decoded at the size it's shown (in steps, so a print keeps one size)
      final px = box.maxWidth.isFinite ? box.maxWidth * MediaQuery.devicePixelRatioOf(context) : 420.0;
      return _photo((px / 40).ceil().clamp(3, 12) * 40);
    },
  );

  Widget _photo(int cacheWidth) {
    if (SpeedTests.noPhotos.value) return const ColoredBox(color: Color(0xFF9A8C7A));
    final file = File(path);
    return Image.file(
      file,
      fit: BoxFit.cover,
      cacheWidth: cacheWidth,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, sync) => frame == null && !sync
          ? Image(
              image: _preview(path),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
              // Developing-paper tone until even that's decoded, not a hole.
              frameBuilder: (context, child, frame, sync) =>
                  frame == null && !sync ? const ColoredBox(color: Color(0xFFE9E2D3)) : child,
              errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFFE9E2D3)),
            )
          : child,
      errorBuilder: (_, _, _) => const ColoredBox(color: Colors.black12),
    );
  }
}

/// Stops [child]'s animations (TickerMode, which the trays' and tank's
/// loops follow) while it's scrolled out of sight: a rocking tray above the
/// screen still asked for a new frame 30 times a second, and every frame
/// redraws the whole board.
class _OnScreen extends StatefulWidget {
  const _OnScreen({required this.child});

  final Widget child;

  @override
  State<_OnScreen> createState() => _OnScreenState();
}

class _OnScreenState extends State<_OnScreen> {
  ScrollPosition? _position;
  bool _visible = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = Scrollable.maybeOf(context)?.position;
    if (p != _position) {
      _position?.removeListener(_check);
      _position = p?..addListener(_check);
    }
  }

  @override
  void dispose() {
    _position?.removeListener(_check);
    super.dispose();
  }

  void _check() {
    final box = context.findRenderObject() as RenderBox?;
    final view = Scrollable.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    if (box == null || view == null || !box.attached || !view.attached || !box.hasSize) return;
    final top = box.localToGlobal(Offset.zero, ancestor: view).dy;
    final visible = top < view.size.height && top + box.size.height > 0;
    if (visible != _visible) setState(() => _visible = visible);
  }

  @override
  Widget build(BuildContext context) => TickerMode(enabled: _visible, child: widget.child);
}
