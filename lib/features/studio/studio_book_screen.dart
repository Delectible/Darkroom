import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../../core/audio/sfx.dart';
import '../../core/device/haptics.dart';
import '../../core/device/upright.dart';
import '../../core/diagnostics/perf_recorder.dart';
import '../camera/application/camera_ui_state.dart' show userNameProvider;
import 'studio_book_order.dart';
import 'studio_flip_booklet.dart';
import 'studio_layout.dart';
import 'studio_make.dart';
import 'studio_page_turn.dart';
import 'studio_render.dart';
import 'studio_screen.dart';
import 'studio_store.dart';
import 'studio_ui.dart';

part 'studio_book_arrange.dart';

/// The photo-library album Studio pieces are saved to.
const studioAlbum = 'Darkroom Studio';

/// The album's colours: cream pages in a brown leather cover.
class _Album {
  static const page = Color(0xFFF2EADB);
  static const pageBack = Color(0xFFECE2CF);
  static const leather = Color(0xFF5B3520);
  static const corner = Color(0xFF2A1A10);
  static const number = Color(0xFF8A7258);
}

/// How wide each piece's picture is decoded for its page (by its id), set
/// as it's measured: the same for the page as for warming it beforehand.
final _decodeWidths = <String, int>{};

/// A piece's shape on the page: its picture's, or a flip book's booklet.
Future<double> _aspectOf(StudioWork w) async {
  if (w.kind == StudioKind.flipbook) return 0.8;
  try {
    final buffer = await ui.ImmutableBuffer.fromFilePath(w.path);
    final d = await ui.ImageDescriptor.encoded(buffer);
    final a = d.width / d.height;
    d.dispose();
    buffer.dispose();
    return a;
  } catch (_) {
    return 1;
  }
}

/// Everything made in the Studio, as an album: cream pages in a leather
/// cover, turned like paper; the pieces packed onto each page as many as
/// fit well, each stuck down by hand (a little turned, taped or cornered);
/// a scrapbook page is a page of the album by itself.
class StudioBookScreen extends ConsumerStatefulWidget {
  const StudioBookScreen({super.key});

  // (turns with the phone, like the corkboard)
  static Route<void> route() => PageRouteBuilder<void>(
    settings: UprightApp.landscape,
    transitionDuration: const Duration(milliseconds: 300),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) => const UprightPage(child: StudioBookScreen()),
    // (a fade both ways: sliding away, the turned cover was left standing over
    // the Studio until the slide ended, on iPhone)
    transitionsBuilder: (_, a, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
      child: child,
    ),
  );

  @override
  ConsumerState<StudioBookScreen> createState() => _StudioBookScreenState();
}

class _StudioBookScreenState extends ConsumerState<StudioBookScreen> with TickerProviderStateMixin {
  final _turn = GlobalKey<PageTurnState>();
  late final _arr = _Arranger(this)..addListener(_changed);
  final _overlay = GlobalKey();
  bool _disposed = false;

  /// "Hold a picture to move it", for a few seconds after the book opens,
  /// until something's been moved.
  bool _hint = false;
  bool _hinted = false;
  Timer? _hintTimer;

  void _changed() {
    if (!_disposed) setState(() {});
  }

  void _scheduleFrame() => WidgetsBinding.instance.scheduleFrame();

  /// The page the book is open at (the right-hand one, sideways the left
  /// when it has one).
  int get _atPage => _at;

  /// Open at page [p] (straight there, no turning).
  void _goTo(int p) => setState(() => _at = p);

  /// The book's pages: as arranged by hand ([kept], ids), the rest placed
  /// by `layBook`.
  List<BookPageLayout> _lay(List<StudioWork> works, BookPages kept) {
    final index = {for (var i = 0; i < works.length; i++) works[i].id: i};
    return layBook(
      [for (final w in works) (aspect: _aspects[w.id]!, fullPage: w.kind == StudioKind.scrapbook)],
      kept: [
        for (final p in kept) [for (final id in p) ?index[id]],
      ],
    );
  }

  /// Each page's own boundary (what Save takes), kept as the page moves so
  /// nothing on it is built again when a turn ends (a flip book on it
  /// changed its picture). Left and right apart: one page can be both
  /// while a leaf is turning.
  final _leftShots = <int, GlobalKey>{}, _rightShots = <int, GlobalKey>{};
  final _aspects = <String, double>{};
  final _asking = <String>{};
  int _at = 0;
  bool _saving = false;
  // (a page is up off the left, on its way back)
  /// The turn under way: forward (true), back (false), none (null). The
  /// blocks of pages change as it goes: the side a page lifts from at once,
  /// the side it lands on once it's down.
  bool? _turning;

  // The book arrives shut and its cover swings open once its pictures are
  // ready (0 shut .. 1 open).
  late final AnimationController _open =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1150))
        // (the buttons wake once it's open)
        ..addStatusListener((_) {
          if (mounted) setState(() {});
        });
  bool _opening = false;

  // (its own lines in Debug > Performance Report)
  late final String _wasScreen = PerfRecorder.screen;

  @override
  void initState() {
    super.initState();
    _wasScreen;
    PerfRecorder.screen = 'book';
    for (final s in Sfx.pageTurns) {
      unawaited(s.preload());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _hintTimer?.cancel();
    PerfRecorder.screen = _wasScreen;
    _arr.dispose();
    _open.dispose();
    super.dispose();
  }

  void _openWhenReady(bool ready) {
    if (!ready || _opening) return;
    _opening = true;
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 280), () {
        if (!mounted) return;
        PerfRecorder.mark('book opening', hold: const Duration(milliseconds: 1200));
        unawaited(
          _open.forward().whenComplete(() {
            if (!mounted) return;
            final moved = ref.read(studioPagesProvider).isNotEmpty;
            final pieces = ref.read(studioBookProvider).value?.length ?? 0;
            if (!mounted || moved || pieces < 2 || _hinted) return;
            _hinted = true;
            setState(() => _hint = true);
            _hintTimer = Timer(const Duration(seconds: 5), () {
              if (mounted) setState(() => _hint = false);
            });
          }),
        );
      }),
    );
  }

  void _measure(List<StudioWork> works) {
    for (final w in works) {
      if (_aspects.containsKey(w.id) || !_asking.add(w.id)) continue;
      unawaited(
        _aspectOf(w).then((a) async {
          // (decoded before the page shows it, at the size the page uses)
          if (mounted && w.kind != StudioKind.flipbook) {
            // (no bigger than it's shown: a scrapbook fills the page, a
            // piece at most two thirds of it; a tall strip is narrow)
            final size = _decodeWidths[w.id] = w.kind == StudioKind.scrapbook
                ? 1000
                : math.max(240, ((a >= 1 ? 640 : 640 * a) / 20).ceil() * 20);
            await precacheImage(
              ResizeImage(FileImage(File(w.path)), width: size),
              context,
              onError: (_, _) {},
            );
          }
          // a flip book shut on the page: its first photo, ready before the
          // page shows (drawn the moment it's there, no blank frame first)
          if (mounted && w.kind == StudioKind.flipbook) {
            if (w.pages.isNotEmpty) {
              await StapledFlipBook.warm(w);
            } else if (w.cover != null) {
              await precacheImage(FileImage(File(w.cover!)), context, onError: (_, _) {});
            }
          }
          if (mounted) setState(() => _aspects[w.id] = a);
        }),
      );
    }
  }

  Future<void> _savePage(double width, GlobalKey? which) async {
    final box = which?.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary) return;
    setState(() => _saving = true);
    String? error;
    try {
      final ok = await Gal.hasPermission(toAlbum: true) || await Gal.requestPermission(toAlbum: true);
      if (!ok) {
        error = 'Photo library access was denied';
      } else {
        final image = await box.toImage(pixelRatio: 2000 / width);
        final path = '${Directory.systemTemp.path}/studio_page_${DateTime.now().millisecondsSinceEpoch}.jpg';
        await writeStudioJpeg(image, path);
        image.dispose();
        await Gal.putImage(path, album: studioAlbum);
        unawaited(File(path).delete().then((_) {}, onError: (_) {}));
      }
    } on GalException catch (e) {
      error = e.type.message;
    } catch (e) {
      error = "Couldn't save it: $e";
    }
    if (!mounted) return;
    setState(() => _saving = false);
    studioNote(context, error ?? 'Page saved to Photos');
  }

  @override
  Widget build(BuildContext context) {
    final works = ref.watch(studioBookProvider).value ?? const <StudioWork>[];
    _measure(works);
    final ready = works.every((w) => _aspects.containsKey(w.id));
    final kept = ref.watch(studioPagesProvider);
    final pages = ready ? _lay(works, kept) : const <BookPageLayout>[];
    _arr
      ..works = works
      ..aspects = [for (final w in works) _aspects[w.id] ?? 1]
      ..layout = pages
      ..pages = [
        for (final pg in pages) [for (final k in pg.pieces) works[k].id],
      ];
    final n = pages.length;
    final at = n == 0 ? 0 : _at.clamp(0, n - 1);
    // Leaving: the book itself goes at once (only the table fades), so no
    // part of it can be left behind over the Studio.
    final leaving =
        ModalRoute.of(context)?.isActive == false ||
        (ModalRoute.of(context)?.animation?.status == AnimationStatus.reverse);
    if (leaving) {
      return const Scaffold(
        backgroundColor: StudioInk.table,
        body: StudioTable(child: SizedBox.expand()),
      );
    }
    final scaffold = Scaffold(
      // (text boxes move up out of the keyboard's way; the screen stays put)

      resizeToAvoidBottomInset: false,
      backgroundColor: StudioInk.table,
      body: StudioTable(
        child: SafeArea(
          child: Builder(
            builder: (context) {
              final screen = MediaQuery.sizeOf(context);
              final sideways = screen.width > screen.height * 1.2;
              // (sideways: the width of the heading's column and of the buttons')
              final side = (screen.width * 0.19).clamp(120.0, 164.0);
              final back = IconButton(
                tooltip: 'Back to the Studio',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.arrow_back, color: StudioInk.ink),
              );
              const title = Text(
                'YOUR BOOK',
                style: TextStyle(
                  color: StudioInk.label,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 4,
                  fontSize: 16,
                ),
              );
              // Sideways both pages are filled, as a book's are: page one
              // faces the cover's lining, then two and three, and so on.
              // [open] is how many leaves have been turned over.
              final open = sideways ? (at + 1) ~/ 2 : at;
              final turns = sideways ? n ~/ 2 + 1 : n;
              int rightOf(int i) => sideways ? 2 * i : i;
              // (the page Save takes: the right one, or the last, on the left)
              final shown = sideways ? math.min(2 * open, n - 1) : at;
              final count = pages.isEmpty
                  ? null
                  : Text(
                      !sideways || open == 0 || 2 * open >= n
                          ? 'page ${shown + 1} of $n'
                          : 'pages ${2 * open}–${2 * open + 1} of $n',
                      style: const TextStyle(color: StudioInk.muted, fontSize: 12),
                    );
              final Widget content = works.isEmpty
                  ? const _EmptyBook()
                  : LayoutBuilder(
                      builder: (context, box) {
                        _openWhenReady(ready);
                        // the open book: the right page as big as fits, a strip
                        // of the left page beside it (all of it, sideways)
                        final left = sideways ? 1.0 : 0.3;
                        // (sideways the buttons are beside it: all the height's the book's)
                        final pw = math.min(
                          (box.maxWidth - (sideways ? side + 40 : 24)) / (1 + left),
                          (box.maxHeight - (sideways ? 44 : 96)) * bookPageAspect,
                        );
                        final ph = pw / bookPageAspect;
                        final opened = _open.isCompleted;
                        _arr
                          ..sideways = sideways
                          ..open = open
                          ..turns = turns
                          ..pageWidth = pw;
                        bool full(int c) =>
                            _arr.aim.kind == _AimKind.page && _arr.aim.page == c && !_arr.aim.ok;
                        final book = Expanded(
                          // (upright the book runs off the left of the screen)
                          child: Align(
                            alignment: sideways ? Alignment.center : Alignment.centerLeft,
                            child: AnimatedBuilder(
                              animation: _open,
                              builder: (context, _) => _OpenBook(
                                // (a page on its way back isn't lying there)
                                leaves: open - (_turning == false ? 1 : 0),
                                rightLeaves: turns - 1 - open - (_turning == true ? 1 : 0),
                                totalLeaves: turns,
                                pageWidth: pw,
                                pageHeight: ph,
                                left: left,
                                open: Curves.easeInOutCubic.transform(_open.value),
                                pages: !ready || pages.isEmpty
                                    ? const Align(
                                        alignment: Alignment.centerRight,
                                        child: FractionallySizedBox(widthFactor: 0.5, child: _PaperPage()),
                                      )
                                    : PageTurn(
                                        key: _turn,
                                        count: turns,
                                        page: open,
                                        onPage: (i) =>
                                            setState(() => _at = sideways ? math.min(2 * i, n - 1) : i),
                                        onTurning: (forward) {
                                          if (forward != _turning) setState(() => _turning = forward);
                                        },
                                        left: (context, i) {
                                          // (facing page one: the front board's
                                          // lining, already there beneath)
                                          if (i == 0) return const SizedBox.shrink();
                                          if (!sideways) {
                                            return const ClipPath(
                                              clipper: _PageShape(left: true),
                                              child: _PaperPage(back: true, left: true),
                                            );
                                          }
                                          final c = 2 * i - 1;
                                          final pg = _arr.layoutOf(c);
                                          final page = _AlbumPage(
                                            number: c + 1,
                                            left: true,
                                            works: [for (final k in pg.pieces) works[k]],
                                            rects: pg.rects,
                                            page: c,
                                            arr: _arr,
                                            full: full(c),
                                          );
                                          return ClipPath(
                                            clipper: const _PageShape(left: true),
                                            child: RepaintBoundary(
                                              key: _leftShots.putIfAbsent(c, GlobalKey.new),
                                              child: page,
                                            ),
                                          );
                                        },
                                        builder: (context, i) {
                                          final c = rightOf(i);
                                          // (sideways the last page may be a left one)
                                          if (c >= n) {
                                            return const ClipPath(clipper: _PageShape(), child: _PaperPage());
                                          }
                                          final pg = _arr.layoutOf(c);
                                          final page = _AlbumPage(
                                            number: c + 1,
                                            works: [for (final k in pg.pieces) works[k]],
                                            rects: pg.rects,
                                            page: c,
                                            arr: _arr,
                                            full: full(c),
                                          );
                                          return ClipPath(
                                            clipper: const _PageShape(),
                                            child: RepaintBoundary(
                                              key: _rightShots.putIfAbsent(c, GlobalKey.new),
                                              child: page,
                                            ),
                                          );
                                        },
                                      ),
                              ),
                            ),
                          ),
                        );
                        final prev = _NavButton(
                          tooltip: 'Previous page',
                          icon: Icons.chevron_left,
                          onTap: !opened || open == 0 ? null : () => _turn.currentState?.previous(),
                        );
                        final next = _NavButton(
                          tooltip: 'Next page',
                          icon: Icons.chevron_right,
                          onTap: !opened || open >= turns - 1 ? null : () => _turn.currentState?.next(),
                        );
                        final save = FilledButton(
                          onPressed: _saving || !opened
                              ? null
                              : () async {
                                  // sideways, both pages showing: which one
                                  if (sideways && open > 0 && 2 * open < n) {
                                    final pick = await studioChoose(
                                      context,
                                      title: 'Save which page?',
                                      options: const ['Left Page', 'Right Page'],
                                    );
                                    if (pick == null) return;
                                    return _savePage(
                                      pw,
                                      pick == 0 ? _leftShots[2 * open - 1] : _rightShots[2 * open],
                                    );
                                  }
                                  final left = sideways && shown.isOdd;
                                  return _savePage(pw, left ? _leftShots[shown] : _rightShots[shown]);
                                },
                          style: FilledButton.styleFrom(
                            backgroundColor: StudioInk.brass,
                            foregroundColor: const Color(0xFF22150B),
                            minimumSize: const Size(0, 44),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            textStyle: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          child: Text(
                            _saving ? 'Saving…' : (sideways ? 'Save page' : 'Save page to Photos'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                        // While something's in hand the buttons give way to what
                        // letting go will do.
                        Widget orCaption(Widget buttons, double height) => SizedBox(
                          height: height,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            child: _arr.held == null || _arr.overviewWanted
                                ? buttons
                                : Center(
                                    key: ValueKey(_arr.caption),
                                    child: Text(
                                      _arr.caption,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: _arr.aim.ok ? StudioInk.label : const Color(0xFFE59A80),
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15,
                                      ),
                                    ),
                                  ),
                          ),
                        );
                        if (sideways) {
                          return Row(
                            children: [
                              book,
                              SizedBox(
                                width: side,
                                child: Center(
                                  child: orCaption(
                                    Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [prev, const SizedBox(width: 12), next],
                                        ),
                                        const SizedBox(height: 12),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 12),
                                          child: save,
                                        ),
                                      ],
                                    ),
                                    120,
                                  ),
                                ),
                              ),
                            ],
                          );
                        }
                        return Column(
                          children: [
                            book,
                            Padding(
                              padding: const EdgeInsets.fromLTRB(0, 6, 0, 14),
                              child: orCaption(
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    prev,
                                    const SizedBox(width: 12),
                                    Flexible(child: save),
                                    const SizedBox(width: 12),
                                    next,
                                  ],
                                ),
                                44,
                              ),
                            ),
                          ],
                        );
                      },
                    );
              // Sideways the heading stands in a column on the left and the
              // buttons on the right (see the book's own layout), so the
              // book has the screen's whole height.
              if (sideways) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: side,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 6, top: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            back,
                            const Padding(padding: EdgeInsets.only(left: 12, top: 4), child: title),
                            if (count != null)
                              Padding(padding: const EdgeInsets.only(left: 12, top: 4), child: count),
                            if (pages.length > 1)
                              Padding(
                                padding: const EdgeInsets.only(left: 2, top: 10),
                                child: TextButton.icon(
                                  onPressed: _arr.openOverview,
                                  icon: const Icon(Icons.grid_view_rounded, size: 18, color: StudioInk.brass),
                                  label: const Text(
                                    'All pages',
                                    style: TextStyle(color: StudioInk.brass, fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(child: content),
                  ],
                );
              }
              return Column(
                children: [
                  AnimatedOpacity(
                    opacity: _arr.held != null ? 0.15 : 1,
                    duration: const Duration(milliseconds: 180),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(6, 6, pages.length > 1 ? 4 : 18, 0),
                      child: Row(
                        children: [
                          back,
                          const Expanded(child: title),
                          ?count,
                          if (pages.length > 1)
                            IconButton(
                              tooltip: 'All pages',
                              onPressed: _arr.openOverview,
                              icon: const Icon(Icons.grid_view_rounded, color: StudioInk.brass, size: 22),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(child: content),
                ],
              );
            },
          ),
        ),
      ),
    );
    final z = Curves.easeInOutCubic.transform(_arr.zoom.value);
    final held = _arr.held;
    final overlayBox = _overlay.currentContext?.findRenderObject();
    final origin = overlayBox is RenderBox && overlayBox.hasSize
        ? overlayBox.localToGlobal(Offset.zero)
        : Offset.zero;
    Widget? edgeGlow;
    if (held != null && (_arr.aim.kind == _AimKind.next || _arr.aim.kind == _AimKind.previous)) {
      final forward = _arr.aim.kind == _AimKind.next;
      final shownPages = _arr.shownPages;
      final box = shownPages.isEmpty ? null : _arr.pageBox(forward ? shownPages.last : shownPages.first);
      if (box != null) {
        final w = box.width * 0.22;
        final r =
            (forward
                    ? Rect.fromLTWH(box.right - w, box.top, w, box.height)
                    : Rect.fromLTWH(box.left, box.top, w, box.height))
                .shift(-origin);
        edgeGlow = Positioned.fromRect(
          rect: r,
          // (the ring well above the finger, where the piece in hand doesn't hide it)
          child: _EdgeGlow(
            forward: forward,
            progress: _arr.edge.value,
            ringY: held.point.dy - origin.dy - r.top - held.rect.height * 0.5 - 40,
          ),
        );
      }
    }
    return PopScope(
      canPop: !_arr.overviewWanted,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _arr.closeOverview();
      },
      // (the finger, followed here once a piece is up: wherever it goes, and
      // whatever happens to the page it was lifted from)
      child: Listener(
        onPointerMove: (e) {
          if (_arr.held != null) _arr.move(e.position);
        },
        onPointerUp: (_) => _arr.drop(),
        onPointerCancel: (_) => _arr.cancel(),
        child: Stack(
          key: _overlay,
          children: [
            // the book, stepping back as All pages comes up
            Positioned.fill(
              child: Transform.scale(scale: 1 - 0.1 * z, child: scaffold),
            ),
            if (_arr.overview)
              Positioned.fill(
                child: Opacity(
                  opacity: z,
                  child: Transform.scale(
                    scale: 1.06 - 0.06 * z,
                    child: IgnorePointer(
                      ignoring: !_arr.overviewWanted,
                      child: Material(
                        type: MaterialType.transparency,
                        child: StudioTable(child: _AllPages(arr: _arr)),
                      ),
                    ),
                  ),
                ),
              ),
            ?edgeGlow,
            // hold a piece here to see every page
            Positioned(
              top: MediaQuery.paddingOf(context).top + 10,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: AnimatedSlide(
                    offset: held != null && !_arr.overviewWanted ? Offset.zero : const Offset(0, -2.2),
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    child: _DropPill(
                      key: _arr.pill,
                      icon: Icons.grid_view_rounded,
                      label: 'All pages',
                      hot: _arr.aim.kind == _AimKind.allPages,
                    ),
                  ),
                ),
              ),
            ),
            // the first times: how to move things
            Positioned(
              left: 0,
              right: 0,
              bottom:
                  MediaQuery.paddingOf(context).bottom +
                  (MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height * 1.2 ? 14 : 84),
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _hint && held == null && !_arr.overviewWanted ? 1 : 0,
                  duration: const Duration(milliseconds: 400),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xE62A1A10),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.pan_tool_alt_outlined, size: 16, color: StudioInk.label),
                          SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'Hold a picture to move it',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: StudioInk.label,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            for (final f in _arr.flights) _Flying(f: f, origin: origin),
            if (held != null) _Hand(arr: _arr, origin: origin),
          ],
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({required this.tooltip, required this.icon, this.onTap});

  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: onTap == null ? const Color(0x335A3A24) : const Color(0xFF5A3A24),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, color: onTap == null ? StudioInk.muted : StudioInk.ink),
        ),
      ),
    ),
  );
}

/// How far the boards stand out past the pages, all round.
const _overhang = 12.0;

/// The front board's hinge is on the far side of the spine: shut, it's over
/// the pages' edge; open, half the spine's width (and the headbands') to
/// the left. It moves across as the board swings, and the spine and
/// headbands show only up to it, so the board uncovers them: they're never
/// seen growing, or over the board.
const _hinge = 10.0;

/// The album, built as a book is: a back board with the block of pages on
/// it, a spine with its headbands, and the front board, hinged at the
/// spine. [open] swings the front board up towards you and over (0 shut,
/// 1 lying open on the left, its lining up). The left page is where a
/// turned page lands: a strip of it shows upright (the book runs off the
/// screen), all of it sideways.
class _OpenBook extends StatelessWidget {
  const _OpenBook({
    required this.pageWidth,
    required this.pageHeight,
    required this.left,
    required this.open,
    required this.pages,
    required this.leaves,
    required this.rightLeaves,
    required this.totalLeaves,
  });

  final double pageWidth, pageHeight;

  /// How much of the left page shows, in page widths.
  final double left;
  final double open;
  final Widget pages;

  /// How many pages lie turned over on the left.
  final int leaves;

  /// How many lie beneath the right page, and how many the book has.
  final int rightLeaves, totalLeaves;

  @override
  Widget build(BuildContext context) {
    final pw = pageWidth, ph = pageHeight;
    final spine = pw * left;
    final lying = open >= 1;
    // The front board: the same one the whole way, so nothing changes as
    // it lands. Past upright its inside shows (the lining).
    final cover = Positioned(
      // (its hinge moves out across the spine as it opens: see [_hinge])
      left: spine - _hinge * open.clamp(0.0, 1.0),
      width: pw + _overhang,
      top: -_overhang,
      bottom: -_overhang,
      child: Transform(
        alignment: Alignment.centerLeft,
        transform: Matrix4.identity()
          ..setEntry(3, 2, lying ? 0 : 0.0011)
          // (positive: its free edge comes up off the table at you)
          ..rotateY(math.pi * open),
        child: open < 0.5
            ? const _FrontCover()
            : Transform(
                alignment: Alignment.center,
                transform: Matrix4.rotationY(math.pi),
                child: const _CoverInside(),
              ),
      ),
    );
    return SizedBox(
      width: pw * (1 + left),
      height: ph,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // the back board, under the pages
          Positioned(
            left: spine - 2,
            top: -_overhang,
            right: -_overhang,
            bottom: -_overhang,
            child: const _Board(stitchRight: true),
          ),
          // (past upright the front board is over the left side: beneath
          // the pages' layer, which has nothing there until it lands)
          if (open >= 0.5) cover,
          // the spine, the blocks of pages beneath the open ones, the
          // gutter where the pages curve down into it, the headbands
          Positioned.fill(
            child: CustomPaint(
              painter: _BookBody(
                spine: spine,
                pageWidth: pw,
                leaves: lying ? leaves : 0,
                rightLeaves: rightLeaves,
                totalLeaves: totalLeaves,
                open: open,
              ),
            ),
          ),
          // the pages: the right one, and (once the book's open) the left.
          // A turning page may reach above and below the book.
          Positioned.fill(
            child: ClipRect(
              clipper: _TallClip(ph, from: lying ? 0 : spine),
              child: Stack(
                clipBehavior: Clip.none,
                children: [Positioned(left: spine - pw, width: pw * 2, top: 0, bottom: 0, child: pages)],
              ),
            ),
          ),
          if (open < 0.5) cover,
        ],
      ),
    );
  }
}

/// A leather board with its shadow on the table.
class _Board extends StatelessWidget {
  const _Board({this.stitchLeft = false, this.stitchRight = false});

  final bool stitchLeft, stitchRight;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      borderRadius: BorderRadius.all(Radius.circular(8)),
      boxShadow: [BoxShadow(color: Color(0xA6000000), blurRadius: 26, offset: Offset(0, 14))],
    ),
    child: ClipRRect(
      borderRadius: const BorderRadius.all(Radius.circular(8)),
      child: RepaintBoundary(
        child: CustomPaint(
          // (baked: see [Baked])
          painter: Baked(
            'leather $stitchLeft $stitchRight',
            _LeatherPainter(stitchLeft: stitchLeft, stitchRight: stitchRight).paint,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    ),
  );
}

/// Everything above and below the book kept; cut at [from] on the left.
class _TallClip extends CustomClipper<Rect> {
  const _TallClip(this.pageHeight, {required this.from});

  final double pageHeight, from;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(from, -pageHeight, size.width * 3, pageHeight * 2);

  @override
  bool shouldReclip(_TallClip old) => old.pageHeight != pageHeight || old.from != from;
}

/// How deep and how long the dip is where a page curves into the gutter
/// (in page widths).
const _dip = 0.02, _dipLength = 0.2;

/// A page's outline: its gutter-side corner dips at the head, as pages do
/// curving down into the spine; its foot is straight, like the edges of
/// the pages beneath it ([left]: a left-hand page, its gutter on the right).
class _PageShape extends CustomClipper<Path> {
  const _PageShape({this.left = false});

  final bool left;

  @override
  Path getClip(Size size) {
    final w = size.width, h = size.height;
    final n = w * _dip, g = w * _dipLength;
    final p = Path()
      ..moveTo(0, n)
      ..quadraticBezierTo(g * 0.35, 0, g, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    return left
        ? p.transform(
            (Matrix4.identity()
                  ..translateByDouble(w, 0, 0, 1)
                  ..scaleByDouble(-1, 1, 1, 1))
                .storage,
          )
        : p;
  }

  @override
  bool shouldReclip(_PageShape old) => old.left != left;
}

/// What lies under the open pages: the spine (rounded leather, seen above
/// and below the pages), the blocks of pages beneath (each leaf a line,
/// the top page's shadow on them), the dark of the gutter where the pages
/// dip, and the headbands at the head and tail of the spine.
class _BookBody extends CustomPainter {
  const _BookBody({
    required this.spine,
    required this.pageWidth,
    required this.leaves,
    required this.rightLeaves,
    required this.totalLeaves,
    required this.open,
  });

  final double spine, pageWidth;

  /// How many pages lie on the left (the top one drawn by the pages' layer;
  /// the rest a block beneath it).
  final int leaves;

  /// How many lie beneath the right page, and how many the whole book has:
  /// each side's block is as deep as its share of the book's pages.
  final int rightLeaves, totalLeaves;

  /// The whole book's pages as an edge: a few pixels.
  double get _fullDepth => (pageWidth * 0.018).clamp(2.5, 7.0);

  /// One leaf's share of that, but never more than a thin step (a book of
  /// a few leaves grew a lump with each turn).
  double get _step =>
      math.min(_fullDepth / math.max(1, totalLeaves - 1), (pageWidth * 0.0012).clamp(0.3, 0.7));

  double _depthOf(int pages) => pages <= 0 ? 0 : _step * pages;

  /// How far the front board has swung (1: down on the left).
  final double open;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final lying = open >= 1, leftPage = leaves > 0;
    // The spine and the headbands show as far as the board's hinge has
    // moved (see [_hinge]): uncovered by it, never over it.
    final from = spine - _hinge * open.clamp(0.0, 1.0);
    final shown = Rect.fromLTRB(from, -_overhang * 2, size.width + _overhang * 2, h + _overhang * 2);
    // the spine: a rounded back between the boards
    canvas.save();
    canvas.clipRect(shown);
    final back = Rect.fromLTRB(spine - 9, -_overhang, spine + 9, h + _overhang);
    canvas.drawRRect(
      RRect.fromRectAndRadius(back, const Radius.circular(5)),
      Paint()
        ..shader = ui.Gradient.linear(
          back.centerLeft,
          back.centerRight,
          const [
            Color(0xFF2E1A0E),
            Color(0xFF6A3F26),
            Color(0xFF7A4A2C),
            Color(0xFF6A3F26),
            Color(0xFF2E1A0E),
          ],
          const [0, 0.25, 0.5, 0.75, 1],
        ),
    );
    canvas.restore();

    void block(Rect page, double depth, {required bool right}) {
      if (depth <= 0.05) return;
      // the pages' edges: thin paper, a fine line a leaf or so
      final r = right
          ? Rect.fromLTRB(page.left, page.top + depth * 0.4, page.right + depth, page.bottom + depth)
          : Rect.fromLTRB(page.left - depth, page.top + depth * 0.4, page.right, page.bottom + depth);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          r,
          topRight: right ? const Radius.circular(3) : Radius.zero,
          bottomRight: right ? const Radius.circular(4) : Radius.zero,
          topLeft: right ? Radius.zero : const Radius.circular(3),
          bottomLeft: right ? Radius.zero : const Radius.circular(4),
        ),
        Paint()..color = const Color(0xFFE2D7C1),
      );
      final line = Paint()
        ..color = const Color(0x2A6B5434)
        ..strokeWidth = 0.6;
      for (var k = 1.1; k < depth; k += 1.1) {
        if (right) {
          canvas.drawLine(Offset(page.left, page.bottom + k), Offset(page.right + k, page.bottom + k), line);
          canvas.drawLine(
            Offset(page.right + k, page.top + k * 0.4),
            Offset(page.right + k, page.bottom + k),
            line,
          );
        } else {
          canvas.drawLine(Offset(page.left - k, page.bottom + k), Offset(page.right, page.bottom + k), line);
          canvas.drawLine(
            Offset(page.left - k, page.top + k * 0.4),
            Offset(page.left - k, page.bottom + k),
            line,
          );
        }
      }
      // the top page's shadow on the block's edges: a little, close under
      // it (paper still, not a grey line)
      canvas.drawRect(
        Rect.fromLTRB(
          page.left - (right ? 0 : depth),
          page.bottom,
          page.right + (right ? depth : 0),
          page.bottom + depth,
        ),
        Paint()
          ..shader = ui.Gradient.linear(Offset(0, page.bottom), Offset(0, page.bottom + depth), const [
            Color(0x38402510),
            Color(0x08402510),
          ]),
      );
      final sideX = right ? page.right : page.left;
      canvas.drawRect(
        right
            ? Rect.fromLTRB(sideX, page.top, sideX + depth, page.bottom)
            : Rect.fromLTRB(sideX - depth, page.top, sideX, page.bottom),
        Paint()
          ..shader = ui.Gradient.linear(Offset(sideX, 0), Offset(sideX + (right ? depth : -depth), 0), const [
            Color(0x30402510),
            Color(0x08402510),
          ]),
      );
    }

    // each side as deep as its share of the book (the right loses a page the
    // moment it lifts; the left gains it once it's down, and back again)
    block(Rect.fromLTRB(spine, 0, spine + pageWidth, h), _depthOf(rightLeaves), right: true);
    if (leaves > 0) {
      block(Rect.fromLTRB(spine - pageWidth, 0, spine, h), _depthOf(leaves - 1), right: false);
    }

    // the gutter: dark where the pages dip into the spine, head and tail
    // (shut, or with the front board still in the air, only the right half:
    // the rest is under the board)
    final n = pageWidth * _dip, g = pageWidth * _dipLength;
    for (final top in [true, false]) {
      final y = top ? 0.0 : h, dir = top ? 1.0 : -1.0;
      // (the gutter's dark shows at the head only, where the pages dip: at
      // the tail they're cut straight, like the pages beneath them)
      canvas.save();
      if (!lying) canvas.clipRect(Rect.fromLTRB(spine, -_overhang, size.width + _overhang, h + _overhang));
      final wedge = Path()
        ..moveTo(spine - (leftPage ? g : 0), y)
        ..lineTo(spine + g, y)
        ..lineTo(spine + g, y + dir * 0.5)
        ..quadraticBezierTo(spine + g * 0.35, y + dir * 0.5, spine, y + dir * (n + 1))
        ..lineTo(spine - (leftPage ? 0.01 : 0), y + dir * (n + 1));
      if (leftPage) wedge.quadraticBezierTo(spine - g * 0.35, y + dir * 0.5, spine - g, y + dir * 0.5);
      wedge.close();
      if (top) canvas.drawPath(wedge, Paint()..color = const Color(0xFF24150C));
      canvas.restore();
      // the headband: a little striped silk roll across the spine (at the
      // head in the pages' dip; at the tail below the whole block of pages)
      final bandHeight = math.max(4.0, math.min(n * 0.9, 5.5));
      final band = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(spine, top ? n * 0.5 - 1 : h + _fullDepth + bandHeight / 2 - 1),
          width: 20,
          height: bandHeight,
        ),
        const Radius.circular(2.5),
      );
      canvas.save();
      canvas.clipRect(shown);
      canvas.clipRRect(band);
      canvas.drawRRect(band, Paint()..color = const Color(0xFFE9DFC8));
      final stripe = Paint()..color = const Color(0xFFA5281F);
      for (var x = band.left; x < band.right; x += 4) {
        canvas.drawRect(Rect.fromLTWH(x, band.top, 2, band.height), stripe);
      }
      // (round: light along its top, dark beneath)
      canvas.drawRect(
        band.outerRect,
        Paint()
          ..shader = ui.Gradient.linear(
            band.outerRect.topCenter,
            band.outerRect.bottomCenter,
            const [Color(0x40FFFFFF), Color(0x00000000), Color(0x59000000)],
            const [0, 0.45, 1],
          ),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_BookBody old) =>
      old.spine != spine ||
      old.pageWidth != pageWidth ||
      old.leaves != leaves ||
      old.rightLeaves != rightLeaves ||
      old.totalLeaves != totalLeaves ||
      old.open != open;
}

/// No pieces yet: the book lying shut, a note on a lined card below it.
class _EmptyBook extends StatelessWidget {
  const _EmptyBook();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = math.min(box.maxWidth * 0.6, box.maxHeight * 0.5 * bookPageAspect);
      final note = math.min(box.maxWidth * 0.78, 320.0);
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: const BoxDecoration(
                boxShadow: [BoxShadow(color: Color(0x99000000), blurRadius: 18, offset: Offset(4, 10))],
              ),
              child: SizedBox(width: w, height: w / bookPageAspect, child: const _FrontCover()),
            ),
            SizedBox(height: w * 0.16),
            Transform.rotate(angle: -0.035, child: _NoteCard(width: note)),
          ],
        ),
      );
    },
  );
}

/// A little lined index card, written on by hand.
class _NoteCard extends StatelessWidget {
  const _NoteCard({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    padding: EdgeInsets.fromLTRB(width * 0.1, width * 0.05, width * 0.06, width * 0.06),
    decoration: const BoxDecoration(
      color: Color(0xFFF8F3E6),
      boxShadow: [BoxShadow(color: Color(0x80000000), blurRadius: 8, offset: Offset(2, 4))],
    ),
    child: CustomPaint(
      painter: _CardLines(),
      child: Text(
        'Create some projects to start collecting them in your book',
        textAlign: TextAlign.left,
        style: TextStyle(
          fontFamily: 'Caveat',
          color: const Color(0xFF2B3A67),
          fontSize: width * 0.075,
          height: 1.25,
        ),
      ),
    ),
  );
}

class _CardLines extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // ruled lines under the writing, the red margin down the left
    final line = Paint()
      ..color = const Color(0x557A9CC6)
      ..strokeWidth = 1;
    final step = size.width * 0.075 * 1.25;
    for (var y = step * 0.98; y < size.height + step * 0.5; y += step) {
      canvas.drawLine(Offset(-size.width * 0.06, y), Offset(size.width * 1.04, y), line);
    }
    canvas.drawLine(
      Offset(-size.width * 0.04, -size.width * 0.05),
      Offset(-size.width * 0.04, size.height + size.width * 0.06),
      Paint()
        ..color = const Color(0x77D0605A)
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(_CardLines old) => false;
}

/// The album's front cover: leather, a gold rule, its name stamped in gold.
class _FrontCover extends ConsumerWidget {
  const _FrontCover();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owner = ref.watch(userNameProvider)?.trim() ?? '';
    return Stack(
      fit: StackFit.expand,
      children: [
        const _Board(stitchRight: true),
        LayoutBuilder(
          builder: (context, box) {
            final u = box.maxWidth;
            const gold = Color(0xFFD9B26A);
            return Padding(
              padding: EdgeInsets.all(u * 0.08),
              child: DecoratedBox(
                decoration: BoxDecoration(border: Border.all(color: gold.withValues(alpha: 0.7), width: 1.5)),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'DARKROOM',
                        style: TextStyle(
                          fontFamily: 'BookSerif',
                          color: gold,
                          fontSize: u * 0.085,
                          letterSpacing: u * 0.02,
                          shadows: const [Shadow(color: Color(0x99000000), offset: Offset(1, 1.5))],
                        ),
                      ),
                      SizedBox(height: u * 0.03),
                      Container(width: u * 0.3, height: 1.2, color: gold.withValues(alpha: 0.7)),
                      SizedBox(height: u * 0.03),
                      Text(
                        'photographs',
                        style: TextStyle(
                          fontFamily: 'BookSerif',
                          fontStyle: FontStyle.italic,
                          color: gold.withValues(alpha: 0.85),
                          fontSize: u * 0.045,
                        ),
                      ),
                      if (owner.isNotEmpty) ...[
                        SizedBox(height: u * 0.09),
                        // stamped like the title; a long name shrinks to fit
                        // the frame (never wraps or runs off)
                        SizedBox(
                          width: u * 0.7,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              owner.toUpperCase().endsWith('S')
                                  ? "${owner.toUpperCase()}'"
                                  : "${owner.toUpperCase()}'S",
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                fontFamily: 'BookSerif',
                                color: gold,
                                fontSize: u * 0.05,
                                letterSpacing: u * 0.012,
                                shadows: const [Shadow(color: Color(0x99000000), offset: Offset(1, 1.5))],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// The inside of the front board: the leather turned in round its outer
/// edges, the lining paper pasted over the rest, up to the hinge (drawn
/// for the board lying open on the left: its hinge on the right).
class _CoverInside extends StatelessWidget {
  const _CoverInside();

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const _Board(stitchLeft: true),
      Padding(
        padding: const EdgeInsets.fromLTRB(_overhang, _overhang, 0, _overhang),
        child: RepaintBoundary(child: CustomPaint(painter: Baked('lining', const _LiningPainter().paint))),
      ),
    ],
  );
}

class _LiningPainter extends CustomPainter {
  const _LiningPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRect(r, Paint()..color = const Color(0xFF5E1F1B));
    final dot = Paint()..color = const Color(0x40D9B26A);
    final step = math.max(10.0, size.width / 18);
    for (var y = step / 2; y < size.height; y += step) {
      for (var x = step / 2; x < size.width; x += step) {
        final o = Offset(x + ((y / step).floor().isOdd ? step / 2 : 0), y);
        canvas.drawPath(
          Path()
            ..moveTo(o.dx, o.dy - 2.4)
            ..lineTo(o.dx + 2.4, o.dy)
            ..lineTo(o.dx, o.dy + 2.4)
            ..lineTo(o.dx - 2.4, o.dy)
            ..close(),
          dot,
        );
      }
    }
    // into the spine on its right
    canvas.drawRect(
      Rect.fromLTWH(size.width - size.width * 0.09, 0, size.width * 0.09, size.height),
      Paint()
        ..shader = ui.Gradient.linear(Offset(size.width, 0), Offset(size.width * 0.91, 0), const [
          Color(0x80000000),
          Color(0x00000000),
        ]),
    );
  }

  @override
  bool shouldRepaint(_LiningPainter old) => false;
}

class _LeatherPainter extends CustomPainter {
  const _LeatherPainter({this.stitchLeft = false, this.stitchRight = false});

  /// Stitching down that edge (along the top and bottom always).
  final bool stitchLeft, stitchRight;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRect(
      r,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.3, -0.5),
          radius: 1.3,
          colors: [Color(0xFF6E4229), _Album.leather, Color(0xFF3E2414)],
        ).createShader(r),
    );
    // the grain: fine pits and creases
    final rnd = math.Random(7);
    final dot = Paint();
    final n = (size.width * size.height / 14).round().clamp(500, 30000);
    for (var i = 0; i < n; i++) {
      dot.color = rnd.nextBool() ? const Color(0x1A000000) : const Color(0x0DFFE0C0);
      canvas.drawCircle(
        Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height),
        0.4 + rnd.nextDouble() * 0.9,
        dot,
      );
    }
    // a stitched line round the edge
    final stitch = Paint()
      ..color = const Color(0x55E8C9A0)
      ..strokeWidth = 1;
    final s = r.deflate(5);
    for (var x = s.left; x < s.right; x += 7) {
      canvas.drawLine(Offset(x, s.top), Offset(x + 3.5, s.top), stitch);
      canvas.drawLine(Offset(x, s.bottom), Offset(x + 3.5, s.bottom), stitch);
    }
    for (var y = s.top; y < s.bottom; y += 7) {
      if (stitchRight) canvas.drawLine(Offset(s.right, y), Offset(s.right, y + 3.5), stitch);
      if (stitchLeft) canvas.drawLine(Offset(s.left, y), Offset(s.left, y + 3.5), stitch);
    }
  }

  @override
  bool shouldRepaint(_LeatherPainter old) => old.stitchLeft != stitchLeft || old.stitchRight != stitchRight;
}

/// A bare album page: cream paper with a fine grain, the spine's shadow
/// down its left edge (the back of a page: plain, a touch darker).
class _PaperPage extends StatelessWidget {
  const _PaperPage({this.back = false, this.left = false});

  final bool back;

  /// A left-hand page: curving into the spine on its right.
  final bool left;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: Baked('paper $back $left', _GrainPainter(back, spine: !back && !left).paint),
      foregroundPainter: left ? const _LeftSpine() : null,
    ),
  );
}

class _LeftSpine extends CustomPainter {
  const _LeftSpine();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width, 0);
    canvas.scale(-1, 1);
    _spine(canvas, size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LeftSpine old) => false;
}

class _GrainPainter extends CustomPainter {
  const _GrainPainter(this.back, {required this.spine});

  final bool back, spine;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRect(r, Paint()..color = back ? _Album.pageBack : _Album.page);
    final rnd = math.Random(back ? 5 : 3);
    // soft blotches and fine specks
    for (var i = 0; i < 18; i++) {
      final rad = size.shortestSide * (0.1 + rnd.nextDouble() * 0.25);
      canvas.drawCircle(
        Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height),
        rad,
        Paint()
          ..color = (rnd.nextBool() ? const Color(0xFF8A6A40) : const Color(0xFFFFFFFF)).withValues(
            alpha: 0.05,
          )
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, rad * 0.6),
      );
    }
    final speck = Paint();
    final n = (size.width * size.height / 30).round().clamp(300, 20000);
    for (var i = 0; i < n; i++) {
      speck.color = const Color(0xFF6A5030).withValues(alpha: 0.04 + rnd.nextDouble() * 0.07);
      canvas.drawCircle(
        Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height),
        0.3 + rnd.nextDouble() * 0.5,
        speck,
      );
    }
    if (spine) _spine(canvas, size);
  }

  @override
  bool shouldRepaint(_GrainPainter old) => old.back != back || old.spine != spine;
}

/// The page curving into the spine: dark at the left edge.
void _spine(Canvas canvas, Size size) {
  final w = size.width * 0.09;
  canvas.drawRect(
    Rect.fromLTWH(0, 0, w, size.height),
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(w, 0),
        const [Color(0x70402510), Color(0x20402510), Color(0x00402510)],
        const [0, 0.35, 1],
      ),
  );
}

class _SpinePainter extends CustomPainter {
  const _SpinePainter();

  @override
  void paint(Canvas canvas, Size size) => _spine(canvas, size);

  @override
  bool shouldRepaint(_SpinePainter old) => false;
}

/// One page of the album: its pieces where the layout put them, each a
/// little turned and off true, as if stuck down by hand (the same each
/// time). A scrapbook is the page.
class _AlbumPage extends StatelessWidget {
  const _AlbumPage({
    required this.number,
    required this.works,
    required this.rects,
    this.left = false,
    this.thumb = false,
    this.page = -1,
    this.arr,
    this.full = false,
  });

  /// A left-hand page: the spine on its right.
  final bool left;
  final int number;
  final List<StudioWork> works;
  final List<Rect> rects;

  /// Small, in All pages: nothing on it opens or lifts.
  final bool thumb;

  /// Which page of the book it is, and the hand that moves its pieces.
  final int page;
  final _Arranger? arr;

  /// A piece in hand is over it and it has no room: it says so.
  final bool full;

  @override
  Widget build(BuildContext context) {
    final scrapbook = works.length == 1 && works.first.kind == StudioKind.scrapbook;
    return LayoutBuilder(
      builder: (context, box) {
        final u = box.maxWidth;
        if (scrapbook) {
          final w = works.first;
          final pageKey = 'page:${w.id}';
          if (arr != null && !thumb && (arr!.held?.work?.id == w.id || arr!.hidden.contains(pageKey))) {
            return const _PaperPage();
          }
          final picture = Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: _Album.page),
              Image.file(
                File(w.path),
                fit: BoxFit.cover,
                cacheWidth: _decodeWidths[w.id] ?? 1000,
                gaplessPlayback: true,
                frameBuilder: studioFadeIn,
              ),
              // its page number, faint on the paper; its pieces over it
              // (pages from before: the number lies on top)
              _number(u, faint: true),
              if (w.layer != null)
                Image.file(
                  File(w.layer!),
                  fit: BoxFit.cover,
                  cacheWidth: 700,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              IgnorePointer(child: CustomPaint(painter: left ? const _LeftSpine() : const _SpinePainter())),
            ],
          );
          if (thumb) return IgnorePointer(child: picture);
          return _Hold(
            onTap: () => _open(context, w),
            onStart: arr == null
                ? null
                : (g) {
                    final r = context.findRenderObject();
                    if (r is RenderBox) arr!.liftPiece(w, page, r.localToGlobal(Offset.zero) & r.size, 0, g);
                  },
            child: picture,
          );
        }
        final page0 = Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            _PaperPage(left: left),
            for (var i = 0; i < works.length; i++) _placed(context, works[i], rects[i], u),
            _number(u),
            if (full)
              Positioned(
                left: 0,
                right: 0,
                top: u * 0.04,
                child: Center(
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: u * 0.035, vertical: u * 0.015),
                    decoration: BoxDecoration(
                      color: const Color(0xEE3A2418),
                      borderRadius: BorderRadius.circular(u * 0.05),
                    ),
                    child: Text(
                      'No room on this page',
                      style: TextStyle(
                        color: StudioInk.label,
                        fontWeight: FontWeight.w700,
                        fontSize: math.max(9, u * 0.04),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
        return thumb ? IgnorePointer(child: page0) : page0;
      },
    );
  }

  /// "— 3 —" at the page's foot ([faint]: over a picture, barely there).
  Widget _number(double u, {bool faint = false}) => Positioned(
    left: 0,
    right: 0,
    bottom: u * 0.025,
    child: IgnorePointer(
      child: Text(
        '— $number —',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: 'Georgia',
          fontFamilyFallback: const ['serif', 'Times New Roman'],
          fontStyle: FontStyle.italic,
          color: faint ? _Album.number.withValues(alpha: 0.45) : _Album.number,
          fontSize: math.max(thumb ? 6 : 11, u * 0.034),
        ),
      ),
    ),
  );

  Widget _placed(BuildContext context, StudioWork w, Rect unit, double u) {
    final at = _placement(w, unit);
    final shown = Rect.fromLTWH(at.rect.left * u, at.rect.top * u, at.rect.width * u, at.rect.height * u);
    final a = arr;
    final hole = a?.holeAt(page, w.id);
    final hidden = a != null && a.hidden.contains(w.id);
    final hot = a != null && a.aim.kind == _AimKind.swap && a.aim.work == w.id;
    Widget child;
    if (hole != null) {
      // where it came from (faint), or where it will go (the page making room)
      child = CustomPaint(
        painter: _Dashes(
          color: hole == _Hole.slot ? StudioInk.brass : _Album.number.withValues(alpha: 0.6),
          width: math.max(1.2, u * 0.005),
        ),
        child: ColoredBox(color: hole == _Hole.slot ? const Color(0x22D9A35B) : const Color(0x0F5B3520)),
      );
    } else if (hidden) {
      child = const SizedBox.expand();
    } else {
      child = _StuckDown(work: w, unit: u, seed: at.seed);
      if (a != null) {
        // over it with a piece in hand: it leans aside, outlined, to swap
        child = AnimatedScale(
          scale: hot ? 0.94 : 1,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutBack,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: hot
                  ? Border.all(
                      color: a.aim.ok ? StudioInk.brass : const Color(0xFFD9785B),
                      width: math.max(2, u * 0.008),
                    )
                  : null,
            ),
            child: child,
          ),
        );
      }
      if (!thumb) {
        child = _Hold(
          onTap: () => _open(context, w),
          onStart: a == null
              ? null
              : (g) {
                  final r = context.findRenderObject();
                  if (r is! RenderBox) return;
                  final o = r.localToGlobal(Offset.zero);
                  a.liftPiece(w, page, (o + shown.topLeft) & shown.size, at.turn, g);
                },
          child: child,
        );
      }
    }
    return AnimatedPositioned(
      key: ValueKey(w.id),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      left: shown.left,
      top: shown.top,
      width: shown.width,
      height: shown.height,
      child: Transform.rotate(angle: at.turn, child: child),
    );
  }
}

/// Where a piece lies on its page (its spot [unit]): stuck down a little
/// turned and nudged, the same every time ([seed]: for its tape).
({Rect rect, double turn, int seed}) _placement(StudioWork w, Rect unit) {
  final rnd = math.Random(w.id.hashCode);
  final at = placeOnPage(unit, rnd.nextInt(1 << 30));
  return (rect: at.rect, turn: at.turn, seed: rnd.nextInt(1 << 30));
}

void _open(BuildContext context, StudioWork w) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    settings: UprightApp.landscape,
    builder: (_) => UprightPage(
      child: w.kind == StudioKind.flipbook ? FlipBookViewer(work: w) : StudioWorkViewer(work: w),
    ),
  ),
);

/// A piece as it sits on the page: strips taped at the top, collages held
/// by photo corners, a flip book as a little stapled book, its pages
/// flicking over.
class _StuckDown extends StatelessWidget {
  const _StuckDown({required this.work, required this.unit, required this.seed});

  final StudioWork work;
  final double unit;
  final int seed;

  @override
  Widget build(BuildContext context) {
    if (work.kind == StudioKind.flipbook) {
      // (shut until it's opened: nothing flicking on the page)
      return Center(child: StapledFlipBook(work: work, still: true));
    }
    final rnd = math.Random(seed);
    final picture = DecoratedBox(
      decoration: const BoxDecoration(
        boxShadow: [BoxShadow(color: Color(0x59000000), blurRadius: 6, offset: Offset(1.5, 3.5))],
      ),
      child: Image.file(
        File(work.path),
        fit: BoxFit.fill,
        cacheWidth: _decodeWidths[work.id] ?? 640,
        gaplessPlayback: true,
        frameBuilder: studioFadeIn,
      ),
    );
    final c = unit * 0.045;
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        picture,
        if (work.kind == StudioKind.strip)
          Positioned(
            top: -unit * 0.018,
            left: 0,
            right: 0,
            child: Center(
              child: Transform.rotate(
                angle: (rnd.nextDouble() - 0.5) * 0.3,
                child: Container(
                  width: unit * 0.13,
                  height: unit * 0.04,
                  decoration: const BoxDecoration(
                    color: Color(0xBFF0E1B4),
                    boxShadow: [BoxShadow(color: Color(0x22000000), blurRadius: 1.5, offset: Offset(0, 1))],
                  ),
                ),
              ),
            ),
          )
        else ...[
          for (final (a, at) in [
            (0.0, Alignment.topLeft),
            (math.pi / 2, Alignment.topRight),
            (math.pi, Alignment.bottomRight),
            (-math.pi / 2, Alignment.bottomLeft),
          ])
            Positioned(
              left: at.x < 0 ? -c * 0.25 : null,
              right: at.x > 0 ? -c * 0.25 : null,
              top: at.y < 0 ? -c * 0.25 : null,
              bottom: at.y > 0 ? -c * 0.25 : null,
              child: Transform.rotate(
                angle: a,
                child: CustomPaint(size: Size.square(c), painter: const _PhotoCorner()),
              ),
            ),
        ],
      ],
    );
  }
}

/// A black paper photo corner (drawn for the top left).
class _PhotoCorner extends CustomPainter {
  const _PhotoCorner();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawShadow(path, const Color(0xFF000000), 1.5, false);
    canvas.drawPath(path, Paint()..color = _Album.corner);
    canvas.drawLine(
      Offset(size.width * 0.9, size.height * 0.05),
      Offset(size.width * 0.05, size.height * 0.9),
      Paint()
        ..color = const Color(0x22FFFFFF)
        ..strokeWidth = 0.8,
    );
  }

  @override
  bool shouldRepaint(_PhotoCorner old) => false;
}

/// A flip book held big: the booklet flicking through its pages at the
/// speed you pick, replay, and Save or Share as a video (made again at the
/// new speed if you changed it). One from before its pages were kept plays
/// its video in the booklet.
class FlipBookViewer extends ConsumerStatefulWidget {
  const FlipBookViewer({super.key, required this.work});

  final StudioWork work;

  @override
  ConsumerState<FlipBookViewer> createState() => _FlipBookViewerState();
}

class _FlipBookViewerState extends ConsumerState<FlipBookViewer> {
  late final StudioWork _work = widget.work;
  int _replays = 0;
  String? _busy;
  VideoPlayerController? _video;

  bool get _hasPages => _work.pages.length > 1;

  @override
  void initState() {
    super.initState();
    if (!_hasPages) {
      final v = _video = VideoPlayerController.file(File(_work.path));
      unawaited(
        v.initialize().then((_) async {
          await v.setLooping(true);
          await v.play();
          if (mounted) setState(() {});
        }),
      );
    }
  }

  @override
  void dispose() {
    unawaited(_video?.dispose());
    super.dispose();
  }

  /// The video (at the speed the book was made at: that's how it plays).
  /// A new book's is made a little after the book: if it isn't there yet
  /// this waits for it, saying so.
  Future<String?> _ready() async {
    if (!_hasPages || File(_work.path).existsSync()) return _work.path;
    setState(() => _busy = 'Making video…');
    try {
      return await StudioMake.flipVideo(_work);
    } catch (e) {
      if (mounted) studioNote(context, "Couldn't make the video: $e");
      return null;
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _save() async {
    final path = await _ready();
    if (path == null || !mounted) return;
    setState(() => _busy = 'Saving…');
    String? error;
    try {
      final ok = await Gal.hasPermission(toAlbum: true) || await Gal.requestPermission(toAlbum: true);
      if (!ok) {
        error = 'Photo library access was denied';
      } else {
        await Gal.putVideo(path, album: studioAlbum);
      }
    } on GalException catch (e) {
      error = e.type.message;
    }
    if (!mounted) return;
    setState(() => _busy = null);
    studioNote(context, error ?? 'Saved to Photos');
  }

  Future<void> _share(BuildContext anchor) async {
    final box = anchor.findRenderObject() as RenderBox?;
    final origin = box != null && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
    final path = await _ready();
    if (path == null) return;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path, mimeType: 'video/mp4')],
        sharePositionOrigin: origin,
      ),
    );
  }

  Future<void> _delete() async {
    final ok = await studioAsk(
      context,
      title: 'Take it out of the book?',
      message: 'A copy you saved to Photos stays there.',
      yes: 'Take it out',
      no: 'Keep',
    );
    if (ok != true) return;
    await ref.read(studioBookProvider.notifier).delete(_work);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final v = _video;
    final n = _work.pages.length;
    return Scaffold(
      // (text boxes move up out of the keyboard's way; the screen stays put)

      resizeToAvoidBottomInset: false,
      backgroundColor: const Color(0xFF17120E),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Back to the book',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back, color: StudioInk.ink),
                  ),
                  const Expanded(
                    child: Text(
                      'FLIP BOOK',
                      style: TextStyle(
                        color: StudioInk.label,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 4,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  if (n > 0) Text('$n pages', style: const TextStyle(color: StudioInk.muted, fontSize: 12)),
                  IconButton(
                    tooltip: 'Take it out of the book',
                    onPressed: _delete,
                    icon: const Icon(Icons.delete_outline, color: StudioInk.muted),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Builder(
                builder: (context) {
                  final size = MediaQuery.sizeOf(context);
                  final sideways = size.width > size.height * 1.2;
                  // the booklet as big as fits (it's 4:5, a little edge round it)
                  final booklet = LayoutBuilder(
                    builder: (context, box) => Center(
                      child: SizedBox(
                        width: math.min(box.maxWidth * (sideways ? 0.86 : 0.72), (box.maxHeight - 24) * 0.74),
                        child: FlipBooklet(
                          key: ValueKey(_replays),
                          work: _work,
                          riffle: Riffle.loop,
                          sound: !_work.silent,
                          cacheWidth: 800,
                          face: _hasPages
                              ? null
                              : (v != null && v.value.isInitialized
                                    ? FittedBox(
                                        fit: BoxFit.cover,
                                        child: SizedBox(
                                          width: v.value.size.width,
                                          height: v.value.size.height,
                                          child: VideoPlayer(v),
                                        ),
                                      )
                                    : const ColoredBox(color: Color(0xFFF7F4EE))),
                        ),
                      ),
                    ),
                  );
                  final controls = <Widget>[
                    // (shrinks to fit a narrow side panel)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _BigAction(
                              icon: Icons.replay,
                              label: 'Replay',
                              onTap: () {
                                setState(() => _replays++);
                                unawaited(_video?.seekTo(Duration.zero));
                              },
                            ),
                            const SizedBox(width: 12),
                            Builder(
                              builder: (anchor) => _BigAction(
                                icon: Icons.ios_share,
                                label: 'Share',
                                onTap: _busy != null ? null : () => unawaited(_share(anchor)),
                              ),
                            ),
                            const SizedBox(width: 12),
                            _BigAction(
                              icon: Icons.download,
                              label: _busy ?? 'Save video',
                              primary: true,
                              onTap: _busy != null ? null : _save,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ];
                  if (sideways) {
                    return Row(
                      children: [
                        Expanded(child: booklet),
                        SizedBox(
                          width: math.min(400, size.width * 0.42),
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: controls),
                        ),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      Expanded(child: booklet),
                      ...controls,
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BigAction extends StatelessWidget {
  const _BigAction({required this.icon, required this.label, this.onTap, this.primary = false});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final fg = primary ? const Color(0xFF22150B) : StudioInk.ink;
    return Material(
      color: primary ? StudioInk.brass : const Color(0xFF2A221B),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          width: primary ? 112 : 86,
          height: 62,
          child: Opacity(
            opacity: onTap == null ? 0.5 : 1,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: fg, size: 22),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One piece, big: save to Photos, share, throw away. A flip book plays.
class StudioWorkViewer extends ConsumerStatefulWidget {
  const StudioWorkViewer({super.key, required this.work});

  final StudioWork work;

  @override
  ConsumerState<StudioWorkViewer> createState() => _StudioWorkViewerState();
}

class _StudioWorkViewerState extends ConsumerState<StudioWorkViewer> {
  VideoPlayerController? _video;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.work.isVideo) {
      final v = _video = VideoPlayerController.file(File(widget.work.path));
      unawaited(
        v.initialize().then((_) async {
          await v.setLooping(true);
          await v.play();
          if (mounted) setState(() {});
        }),
      );
    }
  }

  @override
  void dispose() {
    unawaited(_video?.dispose());
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    String? error;
    try {
      final ok = await Gal.hasPermission(toAlbum: true) || await Gal.requestPermission(toAlbum: true);
      if (!ok) {
        error = 'Photo library access was denied';
      } else if (widget.work.isVideo) {
        await Gal.putVideo(widget.work.path, album: studioAlbum);
      } else {
        await Gal.putImage(widget.work.path, album: studioAlbum);
      }
    } on GalException catch (e) {
      error = e.type.message;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    studioNote(context, error ?? 'Saved to Photos');
  }

  Future<void> _share(BuildContext anchor) async {
    final box = anchor.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(widget.work.path, mimeType: widget.work.isVideo ? 'video/mp4' : 'image/jpeg')],
        sharePositionOrigin: box != null && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null,
      ),
    );
  }

  Future<void> _delete() async {
    final ok = await studioAsk(
      context,
      title: 'Take it out of the book?',
      message: 'A copy you saved to Photos stays there.',
      yes: 'Take it out',
      no: 'Keep',
    );
    if (ok != true) return;
    await ref.read(studioBookProvider.notifier).delete(widget.work);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final v = _video;
    final (name, _) = studioKindLook(widget.work.kind);
    return Scaffold(
      // (text boxes move up out of the keyboard's way; the screen stays put)

      resizeToAvoidBottomInset: false,
      backgroundColor: const Color(0xFF17120E),
      appBar: StudioTitleBar(
        title: name,
        subtitle: 'Made ${MaterialLocalizations.of(context).formatMediumDate(widget.work.createdAt)}',
        background: const Color(0xFF17120E),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: widget.work.isVideo
                  ? Center(
                      child: v != null && v.value.isInitialized
                          ? AspectRatio(aspectRatio: v.value.aspectRatio, child: VideoPlayer(v))
                          : const CircularProgressIndicator(color: StudioInk.brass),
                    )
                  // (the zoom works over the whole screen, not just the picture's box)
                  : InteractiveViewer(
                      maxScale: 6,
                      child: SizedBox.expand(child: Image.file(File(widget.work.path), fit: BoxFit.contain)),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  Builder(
                    builder: (anchor) => TextButton.icon(
                      onPressed: () => unawaited(_share(anchor)),
                      style: TextButton.styleFrom(foregroundColor: StudioInk.ink),
                      icon: const Icon(Icons.ios_share),
                      label: const Text('Share'),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: StudioInk.brass,
                      foregroundColor: const Color(0xFF22150B),
                      textStyle: const TextStyle(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        fontSize: 15,
                      ),
                    ),
                    icon: const Icon(Icons.download),
                    label: Text(_saving ? 'Saving…' : 'Save to Photos'),
                  ),
                  TextButton.icon(
                    onPressed: _delete,
                    style: TextButton.styleFrom(foregroundColor: StudioInk.muted),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Remove'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
