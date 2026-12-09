part of 'studio_book_screen.dart';

// Rearranging the book. Hold a piece and it lifts off the page into your
// hand; drop it on another piece and the two swap, on a page and it goes
// there (the page makes room as you hover; a full page says so), at the
// book's edge and the page turns. Up to the "All pages" pill at the top and
// the book zooms out to every page, the piece still in hand: drop it on
// any page or on a new one. There, holding a page moves the page.

/// What the hand is over.
enum _AimKind { home, swap, page, newPage, allPages, backToBook, next, previous, slot }

@immutable
class _Aim {
  const _Aim(this.kind, {this.work, this.page = -1, this.ok = true});

  static const home = _Aim(_AimKind.home);

  final _AimKind kind;
  final String? work;
  final int page;

  /// Whether letting go here does it (false: no room, it goes back).
  final bool ok;

  @override
  bool operator ==(Object other) =>
      other is _Aim && other.kind == kind && other.work == work && other.page == page && other.ok == ok;

  @override
  int get hashCode => Object.hash(kind, work, page, ok);
}

/// What's in hand: a piece from a page (or a scrapbook: its page), or in
/// All pages a whole page.
class _Held {
  _Held({
    required this.work,
    required this.page,
    required this.rect,
    required this.turn,
    required Offset point,
  }) : grab = point - rect.center,
       point = point;

  final StudioWork? work;

  /// The page it came from (a page held: that page).
  final int page;

  /// Where it lay (on screen, unturned) and its turn.
  final Rect rect;
  final double turn;

  /// The finger, and where it holds the piece (from its centre).
  Offset point;
  final Offset grab;

  /// A whole page (not a piece on one).
  bool get isPage => work == null || work!.kind == StudioKind.scrapbook;
}

/// A piece (or page) gliding to where it now lies.
class _Flight {
  _Flight({
    required this.child,
    required this.from,
    required this.to,
    required this.fromTurn,
    required this.toTurn,
    required this.hide,
    required this.controller,
  });

  final Widget child;
  final Rect from, to;
  final double fromTurn, toTurn;
  final String hide;
  final AnimationController controller;
}

/// A hole on a page: where the piece in hand came from, or where it will
/// go (the page making room).
enum _Hole { ghost, slot }

class _Arranger extends ChangeNotifier {
  _Arranger(this.s);

  final _StudioBookScreenState s;

  // Filled in by the screen each build.
  List<StudioWork> works = const [];
  List<double> aspects = const [];
  List<BookPageLayout> layout = const [];
  BookPages pages = const [];
  bool sideways = false;
  int open = 0, turns = 0;
  double pageWidth = 1;

  _Held? held;
  _Aim aim = _Aim.home;

  /// The book as it would be if the piece in hand were let go on the page
  /// it's over (that page's new layout, shown as a preview).
  List<BookPageLayout>? preview;
  int previewPage = -1;

  /// Pieces (and pages, `page:` and its first id) on their way: not drawn where
  /// they lie until they land.
  final hidden = <String>{};
  final flights = <_Flight>[];

  // All pages.
  late final AnimationController zoom = AnimationController(
    vsync: s,
    duration: const Duration(milliseconds: 420),
  )..addListener(notifyListeners);
  bool get overview => zoom.value > 0 || zoom.isAnimating;
  bool _overviewWanted = false;

  /// The pills only work once the finger has left the spot where one opened
  /// the other (they sit in the same place).
  bool _pillArmed = true;
  final scroll = ScrollController();
  final viewport = GlobalKey();
  final pill = GlobalKey();
  final backPill = GlobalKey();

  /// The thumbnails' boxes in All pages (in the scrolling list), by place
  /// shown, and which page shows in each place.
  List<Rect> thumbs = const [];
  List<int> thumbOrder = const [];
  Rect? newPageTile;
  double thumbWidth = 100;

  /// Holding a page in All pages: the place it would go.
  int? insertAt;

  // The edge of the book: held there, the page turns.
  late final AnimationController edge = AnimationController(
    vsync: s,
    duration: const Duration(milliseconds: 520),
  )..addListener(notifyListeners);
  Timer? _scrollTimer;
  double _tiltTarget = 0;
  Timer? _still;

  double get tilt => _tiltTarget;

  @override
  void dispose() {
    zoom.dispose();
    edge.dispose();
    scroll.dispose();
    _scrollTimer?.cancel();
    _still?.cancel();
    for (final f in flights) {
      f.controller.dispose();
    }
    super.dispose();
  }

  // ---- where things are on screen

  /// Page [c]'s box on screen, if it's showing (null while a page turns).
  Rect? pageBox(int c) {
    if (s._turning != null) return null;
    final right = sideways ? 2 * open : open;
    final left = sideways ? 2 * open - 1 : -1;
    GlobalKey? key;
    if (c == right) key = s._rightShots[c];
    if (c == left) key = s._leftShots[c];
    final box = key?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  List<int> get shownPages => [
    if (sideways && 2 * open - 1 >= 0 && 2 * open - 1 < layout.length) 2 * open - 1,
    if ((sideways ? 2 * open : open) < layout.length) sideways ? 2 * open : open,
  ];

  Rect? _globalOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// Thumbnail [place]'s box on screen.
  Rect? thumbBox(int place) {
    final v = _globalOf(viewport);
    if (v == null || place >= thumbs.length) return null;
    return thumbs[place].shift(v.topLeft - Offset(0, scroll.hasClients ? scroll.offset : 0));
  }

  /// Where piece [id] lies on screen now (box unturned, its turn), if
  /// its page is showing (in the book, or in All pages).
  (Rect, double)? pieceOnScreen(String id) {
    final at = _layoutPlace(id);
    if (at == null) return null;
    final (p, k) = at;
    Rect? page;
    if (overview && !_closing) {
      final place = thumbOrder.indexOf(p);
      if (place >= 0) page = thumbBox(place);
    } else {
      page = pageBox(p);
    }
    if (page == null) return null;
    final w = works[layout[p].pieces[k]];
    if (w.kind == StudioKind.scrapbook) return (page, 0.0);
    final at2 = _placement(w, layout[p].rects[k]);
    final u = page.width;
    return (
      Rect.fromLTWH(
        page.left + at2.rect.left * u,
        page.top + at2.rect.top * u,
        at2.rect.width * u,
        at2.rect.height * u,
      ),
      at2.turn,
    );
  }

  bool get _closing => zoom.status == AnimationStatus.reverse;

  (int, int)? _layoutPlace(String id) {
    for (var p = 0; p < layout.length; p++) {
      for (var k = 0; k < layout[p].pieces.length; k++) {
        if (works[layout[p].pieces[k]].id == id) return (p, k);
      }
    }
    return null;
  }

  /// Which piece on page [c] (box [box]) is under [point], if any.
  String? _pieceAt(int c, Rect box, Offset point, List<BookPageLayout> from) {
    final u = box.width;
    final pg = from[c];
    for (var k = pg.pieces.length - 1; k >= 0; k--) {
      final w = works[pg.pieces[k]];
      if (w.kind == StudioKind.scrapbook) return w.id;
      final at = _placement(w, pg.rects[k]);
      final r = Rect.fromLTWH(
        box.left + at.rect.left * u,
        box.top + at.rect.top * u,
        at.rect.width * u,
        at.rect.height * u,
      );
      // (in its own turned frame)
      final d = point - r.center;
      final c0 = math.cos(-at.turn), s0 = math.sin(-at.turn);
      final q = Offset(d.dx * c0 - d.dy * s0, d.dx * s0 + d.dy * c0);
      if (q.dx.abs() <= r.width / 2 + 6 && q.dy.abs() <= r.height / 2 + 6) return w.id;
    }
    return null;
  }

  bool _fits(List<String> ids) {
    final byId = {for (var i = 0; i < works.length; i++) works[i].id: i};
    final idx = [for (final id in ids) ?byId[id]];
    if (idx.any((i) => works[i].kind == StudioKind.scrapbook)) return idx.length == 1;
    return bookPageFits([for (final i in idx) aspects[i]]);
  }

  // ---- picking up, moving, letting go

  void liftPiece(StudioWork w, int page, Rect rect, double turn, Offset point) {
    if (held != null || flights.isNotEmpty) return;
    held = _Held(work: w, page: page, rect: rect, turn: turn, point: point);
    aim = _Aim.home;
    s._hint = false;
    Haptics.cue('book.lift');
    notifyListeners();
  }

  void liftPage(int page, Rect rect, Offset point) {
    if (held != null || flights.isNotEmpty) return;
    held = _Held(work: null, page: page, rect: rect, turn: 0, point: point);
    insertAt = thumbOrder.indexOf(page);
    aim = _Aim(_AimKind.slot, page: insertAt!);
    Haptics.cue('book.lift');
    notifyListeners();
  }

  void move(Offset point) {
    final h = held;
    if (h == null) return;
    final dx = point.dx - h.point.dx;
    h.point = point;
    _tiltTarget = (dx * 0.012).clamp(-0.14, 0.14);
    _still?.cancel();
    _still = Timer(const Duration(milliseconds: 90), () {
      _tiltTarget = 0;
      notifyListeners();
    });
    _reaim();
    _autoScroll();
    notifyListeners();
  }

  void _reaim() {
    final h = held;
    if (h == null) return;
    final next = overview && !_closing ? _aimInOverview(h) : _aimInBook(h);
    if (next == aim) return;
    final wasEdge = aim.kind == _AimKind.next || aim.kind == _AimKind.previous;
    aim = next;
    if (next.kind == _AimKind.allPages && !_overviewWanted) {
      _openOverview();
    } else if (next.kind == _AimKind.backToBook && _overviewWanted) {
      closeOverview();
    }
    final isEdge = next.kind == _AimKind.next || next.kind == _AimKind.previous;
    if (isEdge && !wasEdge) {
      edge.forward(from: 0).whenComplete(_turnAtEdge);
    } else if (!isEdge && wasEdge) {
      edge.stop();
      edge.value = 0;
    }
    if (next.kind == _AimKind.swap || next.kind == _AimKind.page || next.kind == _AimKind.newPage) {
      Haptics.cue('book.hover');
    }
    _updatePreview();
  }

  void _turnAtEdge() {
    if (held == null || edge.value < 1) return;
    final forward = aim.kind == _AimKind.next;
    if (aim.kind != _AimKind.next && aim.kind != _AimKind.previous) return;
    if (forward) {
      s._turn.currentState?.next();
    } else {
      s._turn.currentState?.previous();
    }
    edge.value = 0;
    aim = _Aim.home;
    // (still there once it's over: the next one, after a moment)
    Future<void>.delayed(const Duration(milliseconds: 760), () {
      if (held != null) {
        _reaim();
        notifyListeners();
      }
    });
  }

  _Aim _aimInBook(_Held h) {
    final p = h.point;
    final zone = _globalOf(pill);
    final onPill = zone != null && zone.inflate(14).contains(p);
    if (!onPill) _pillArmed = true;
    if (onPill && _pillArmed) return const _Aim(_AimKind.allPages);
    if (s._turning != null) return _Aim.home;
    final shown = shownPages;
    if (shown.isEmpty) return _Aim.home;
    final right = pageBox(shown.last);
    if (right == null) return _Aim.home;
    final leftmost = sideways && shown.length == 2 ? pageBox(shown.first) : null;
    final u = right.width;
    final top = right.top - 30, bottom = right.bottom + 30;
    // the book's edges: hold there to turn
    if (p.dy > top && p.dy < bottom) {
      if (p.dx > right.right - u * 0.1 && open < turns - 1) return const _Aim(_AimKind.next);
      final leftEdge = leftmost?.left ?? right.left;
      if (p.dx < leftEdge + u * (leftmost == null ? 0.06 : 0.1) && open > 0) {
        return const _Aim(_AimKind.previous);
      }
    }
    if (h.isPage) return _Aim.home;
    for (final c in shown) {
      final box = pageBox(c);
      if (box == null || !box.contains(p)) continue;
      // (a scrapbook's page: a piece can't go on it)
      final onPiece = _pieceAt(c, box, p, layout);
      if (onPiece != null && onPiece != h.work!.id) {
        final other = works.firstWhere((w) => w.id == onPiece);
        if (other.kind == StudioKind.scrapbook) return _Aim(_AimKind.page, page: c, ok: false);
        final ok = swapInBook(pages, h.work!.id, onPiece, _fits) != null;
        return _Aim(_AimKind.swap, work: onPiece, page: c, ok: ok);
      }
      if (c == h.page) return _Aim.home;
      final ok = moveToPage(pages, h.work!.id, c, _fits) != null;
      return _Aim(_AimKind.page, page: c, ok: ok);
    }
    return _Aim.home;
  }

  _Aim _aimInOverview(_Held h) {
    final p = h.point;
    final back = _globalOf(backPill);
    final onBack = back != null && back.inflate(14).contains(p);
    if (!onBack) _pillArmed = true;
    if (!h.isPage && onBack && _pillArmed) return const _Aim(_AimKind.backToBook);
    final v = _globalOf(viewport);
    if (v == null || !v.contains(p)) return h.isPage ? aim : _Aim.home;
    if (h.isPage) {
      // the place nearest the finger
      var best = 0;
      var bestD = double.infinity;
      for (var i = 0; i < thumbs.length; i++) {
        final r = thumbBox(i)!;
        final d = (r.center - p).distanceSquared;
        if (d < bestD) {
          bestD = d;
          best = i;
        }
      }
      if (insertAt != best) {
        insertAt = best;
        Haptics.cue('book.hover');
      }
      return _Aim(_AimKind.slot, page: best);
    }
    if (newPageTile != null) {
      final r = newPageTile!.shift(v.topLeft - Offset(0, scroll.hasClients ? scroll.offset : 0));
      if (r.inflate(6).contains(p)) return const _Aim(_AimKind.newPage);
    }
    for (var i = 0; i < thumbs.length; i++) {
      final r = thumbBox(i)!;
      if (!r.inflate(6).contains(p)) continue;
      final c = thumbOrder[i];
      if (c == h.page) return _Aim.home;
      final ok = moveToPage(pages, h.work!.id, c, _fits) != null;
      return _Aim(_AimKind.page, page: c, ok: ok);
    }
    return _Aim.home;
  }

  void _updatePreview() {
    final h = held;
    if (h == null || h.isPage || aim.kind != _AimKind.page || !aim.ok) {
      preview = null;
      previewPage = -1;
      return;
    }
    final next = moveToPage(pages, h.work!.id, aim.page, _fits);
    if (next == null) {
      preview = null;
      return;
    }
    preview = s._lay(works, next);
    previewPage = aim.page;
  }

  /// Page [c]'s layout as drawn now (the page the hand is over: making room).
  BookPageLayout layoutOf(int c) {
    final pv = preview;
    final h = held;
    if (pv != null && c == previewPage && h?.work != null) {
      for (final pg in pv) {
        if (pg.pieces.any((i) => works[i].id == h!.work!.id)) return pg;
      }
    }
    return layout[c];
  }

  /// What shows in piece [id]'s place on page [c].
  _Hole? holeAt(int c, String id) {
    final h = held;
    if (h?.work?.id != id) return null;
    if (c == h!.page && !(preview != null && previewPage == c)) return _Hole.ghost;
    if (c == previewPage) return _Hole.slot;
    return null;
  }

  void drop() {
    final h = held;
    if (h == null) return;
    held = null;
    edge.stop();
    edge.value = 0;
    _scrollTimer?.cancel();
    final a = aim;
    aim = _Aim.home;
    preview = null;
    previewPage = -1;
    final s0 = handScale;
    final handRect = Rect.fromCenter(
      center: h.point - h.grab * s0,
      width: h.rect.width * s0,
      height: h.rect.height * s0,
    );
    final handTurn = h.turn * 0.4 + _tiltTarget;
    _tiltTarget = 0;
    if (h.work == null || (h.isPage && overview)) {
      // a page let go in All pages
      final to = insertAt ?? thumbOrder.indexOf(h.page);
      insertAt = null;
      final next = movePage(pages, h.page, to);
      final key = 'page:${pages[h.page].first}';
      if (next != null && to != h.page) {
        Haptics.cue('book.drop');
        _commit(next);
      }
      _flyTo(key, handRect, handTurn, () {
        final place = thumbOrder.indexOf(_pageIndexOfFirst(key.substring(5)));
        final r = place < 0 ? null : thumbBox(place);
        return r == null ? null : (r, 0.0);
      }, _pageThumb(h.page));
      notifyListeners();
      return;
    }
    final w = h.work!;
    BookPages? next;
    String? other;
    switch (a.kind) {
      case _AimKind.swap when a.ok:
        next = swapInBook(pages, w.id, a.work!, _fits);
        other = a.work;
      case _AimKind.page when a.ok:
        next = moveToPage(pages, w.id, a.page, _fits);
      case _AimKind.newPage:
        next = moveToNewPage(pages, w.id, pages.length);
      default:
        break;
    }
    if (!a.ok) Haptics.cue('book.full');
    // the other piece of a swap glides from where it was to the spot freed
    final otherFrom = other == null ? null : pieceOnScreen(other);
    if (next != null) {
      Haptics.cue('book.drop');
      _commit(next);
    }
    _flyTo(w.id, handRect, handTurn, () => pieceOnScreen(w.id), _pieceChild(w));
    if (other != null && otherFrom != null) {
      final o = works.firstWhere((x) => x.id == other);
      _flyTo(o.id, otherFrom.$1, otherFrom.$2, () => pieceOnScreen(o.id), _pieceChild(o));
    }
    notifyListeners();
  }

  int _pageIndexOfFirst(String id) {
    for (var p = 0; p < pages.length; p++) {
      if (pages[p].contains(id)) return p;
    }
    return -1;
  }

  void cancel() {
    if (held == null) return;
    aim = _Aim.home;
    drop();
  }

  void _commit(BookPages next) {
    pages = next;
    unawaited(s.ref.read(studioPagesProvider.notifier).set(next));
  }

  /// [hide] glides from [from] to wherever [to] says it now lies (asked
  /// once the screen has the new pages); hidden there until it lands.
  void _flyTo(String hide, Rect from, double fromTurn, (Rect, double)? Function() to, Widget child) {
    hidden.add(hide);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final dest = to();
      if (dest == null || s._disposed) {
        hidden.remove(hide);
        notifyListeners();
        return;
      }
      final c = AnimationController(vsync: s, duration: const Duration(milliseconds: 360));
      final f = _Flight(
        child: child,
        from: from,
        to: dest.$1,
        fromTurn: fromTurn,
        toTurn: dest.$2,
        hide: hide,
        controller: c,
      );
      flights.add(f);
      c.addListener(notifyListeners);
      c.forward().whenComplete(() {
        flights.remove(f);
        hidden.remove(hide);
        c.dispose();
        if (!s._disposed) notifyListeners();
      });
      notifyListeners();
    });
    s._scheduleFrame();
  }

  // ---- All pages

  void openOverview() {
    if (_overviewWanted) return;
    _openOverview();
  }

  void _openOverview() {
    _overviewWanted = true;
    _pillArmed = held == null;
    Haptics.cue('book.zoom');
    // (the page you're on, in view)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!scroll.hasClients) return;
      final place = thumbOrder.indexOf(s._atPage);
      if (place < 0 || place >= thumbs.length) return;
      final target = (thumbs[place].center.dy - scroll.position.viewportDimension / 2).clamp(
        0.0,
        scroll.position.maxScrollExtent,
      );
      scroll.jumpTo(target);
    });
    zoom.forward();
    notifyListeners();
  }

  void closeOverview({int? toPage}) {
    if (!_overviewWanted) return;
    _overviewWanted = false;
    _pillArmed = held == null;
    if (toPage != null) s._goTo(toPage);
    zoom.reverse();
    notifyListeners();
  }

  bool get overviewWanted => _overviewWanted;

  void _autoScroll() {
    _scrollTimer?.cancel();
    final h = held;
    if (h == null || !overview || !scroll.hasClients) return;
    final v = _globalOf(viewport);
    if (v == null) return;
    final y = h.point.dy;
    final speed = y < v.top + 64
        ? -(v.top + 64 - y) / 4
        : y > v.bottom - 64
        ? (y - (v.bottom - 64)) / 4
        : 0.0;
    if (speed == 0) return;
    _scrollTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (held == null || !scroll.hasClients) return _scrollTimer?.cancel();
      final to = (scroll.offset + speed).clamp(0.0, scroll.position.maxScrollExtent);
      if (to == scroll.offset) return;
      scroll.jumpTo(to);
      _reaim();
      notifyListeners();
    });
  }

  /// How big the hand holds it: lifted a touch in the book; in All pages
  /// about the thumbnails' scale (never too small to see).
  double get handScale {
    final h = held;
    if (h == null) return 1;
    if (!overview || _closing) return 1.06;
    final small = thumbWidth / pageWidth;
    if (h.work == null) return 1.04;
    // (about a thumbnail's scale, but never under 96 points long)
    final least = 96 / math.max(1, math.max(h.rect.width, h.rect.height));
    return math.min(1.0, math.max(small, least));
  }

  Widget _pieceChild(StudioWork w) => w.kind == StudioKind.scrapbook
      ? _ScrapbookInHand(work: w)
      : _StuckDown(work: w, unit: pageWidth, seed: _placement(w, Rect.zero).seed);

  Widget _pageThumb(int p) {
    final pg = layout[p];
    return _AlbumPage(
      number: p + 1,
      works: [for (final k in pg.pieces) works[k]],
      rects: pg.rects,
      thumb: true,
    );
  }

  /// What the hand shows.
  Widget handChild() {
    final h = held!;
    if (h.work == null) return _pageThumb(h.page);
    return _pieceChild(h.work!);
  }

  /// The words under the book while something's in hand (what letting go
  /// will do).
  String get caption {
    final h = held;
    if (h == null) return '';
    if (h.isPage && !overview) return 'Drag it up to All pages to move this page';
    return switch (aim.kind) {
      _AimKind.home => h.isPage ? 'Let go to move the page here' : 'Let go to put it back',
      _AimKind.swap => aim.ok ? 'Let go to swap these two' : 'These two don’t fit swapped',
      _AimKind.page => aim.ok ? 'Let go to put it on this page' : 'No room on this page',
      _AimKind.newPage => 'Let go to start a new page',
      _AimKind.allPages => 'All pages',
      _AimKind.backToBook => 'Back to the book',
      _AimKind.next => 'Hold to turn the page',
      _AimKind.previous => 'Hold to turn back',
      _AimKind.slot => 'Let go to move the page here',
    };
  }
}

/// A scrapbook page held (its picture, as a page).
class _ScrapbookInHand extends StatelessWidget {
  const _ScrapbookInHand({required this.work});

  final StudioWork work;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const ColoredBox(color: _Album.page),
      Image.file(
        File(work.path),
        fit: BoxFit.cover,
        cacheWidth: _decodeWidths[work.id] ?? 700,
        gaplessPlayback: true,
      ),
      if (work.layer != null)
        Image.file(
          File(work.layer!),
          fit: BoxFit.cover,
          cacheWidth: 700,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
    ],
  );
}

/// Long-pressed sooner than the system's half second: holding a picture
/// to move it should feel quick, not like waiting for a menu.
class _Hold extends StatelessWidget {
  const _Hold({required this.child, this.onTap, this.onStart});

  final Widget child;
  final VoidCallback? onTap;

  /// Held long enough: picked up (moving and letting go are followed by
  /// the screen).
  final void Function(Offset global)? onStart;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.opaque,
    gestures: {
      if (onTap != null)
        TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
          TapGestureRecognizer.new,
          (r) => r.onTap = onTap,
        ),
      if (onStart != null)
        LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
          () => LongPressGestureRecognizer(duration: const Duration(milliseconds: 320)),
          (r) => r.onLongPressStart = ((d) => onStart!(d.globalPosition)),
        ),
    },
    child: child,
  );
}

/// The piece in hand: lifted (bigger, a deeper shadow, straightened a
/// little), leaning the way it's moved.
class _Hand extends StatelessWidget {
  const _Hand({required this.arr, required this.origin});

  final _Arranger arr;

  /// The overlay's top left on screen.
  final Offset origin;

  @override
  Widget build(BuildContext context) {
    final h = arr.held!;
    final target = arr.handScale;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: target),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (context, scale, child) {
        final c = h.point - h.grab * scale - origin;
        final w = h.rect.width * scale, ht = h.rect.height * scale;
        return Positioned(
          left: c.dx - w / 2,
          top: c.dy - ht / 2,
          width: w,
          height: ht,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: h.turn, end: h.turn * 0.4 + arr.tilt),
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            builder: (context, turn, child) => Transform.rotate(angle: turn, child: child),
            child: child,
          ),
        );
      },
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: const BoxDecoration(
            boxShadow: [BoxShadow(color: Color(0x73000000), blurRadius: 22, offset: Offset(4, 16))],
          ),
          child: SizedBox.expand(child: arr.handChild()),
        ),
      ),
    );
  }
}

/// A piece or page gliding into place.
class _Flying extends StatelessWidget {
  const _Flying({required this.f, required this.origin});

  final _Flight f;
  final Offset origin;

  @override
  Widget build(BuildContext context) {
    final t = Curves.easeOutCubic.transform(f.controller.value);
    final r = Rect.lerp(f.from, f.to, t)!.shift(-origin);
    // (a little lift in the middle of the way: it's set down, not slid)
    final lift = math.sin(t * math.pi) * 0.03;
    return Positioned.fromRect(
      rect: r,
      child: IgnorePointer(
        child: Transform.rotate(
          angle: f.fromTurn + (f.toTurn - f.fromTurn) * t,
          child: Transform.scale(
            scale: 1 + lift,
            child: DecoratedBox(
              decoration: BoxDecoration(
                boxShadow: [
                  BoxShadow(
                    color: Color.fromRGBO(0, 0, 0, 0.45 * (1 - t) + 0.2 * t),
                    blurRadius: 22 * (1 - t) + 4 * t,
                    offset: Offset(2, 14 * (1 - t) + 2 * t),
                  ),
                ],
              ),
              child: SizedBox.expand(child: f.child),
            ),
          ),
        ),
      ),
    );
  }
}

/// The pill at the top while a piece is in hand: hold it there to see every
/// page (or, in All pages, to go back to the book).
class _DropPill extends StatelessWidget {
  const _DropPill({super.key, required this.icon, required this.label, required this.hot});

  final IconData icon;
  final String label;
  final bool hot;

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: hot ? 1.08 : 1,
    duration: const Duration(milliseconds: 180),
    curve: Curves.easeOutBack,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(
        color: hot ? StudioInk.brass : const Color(0xE62A1A10),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: StudioInk.brass, width: 1.5),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 14, offset: Offset(0, 6))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: hot ? const Color(0xFF22150B) : StudioInk.label),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              color: hot ? const Color(0xFF22150B) : StudioInk.label,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              fontSize: 14,
            ),
          ),
        ],
      ),
    ),
  );
}

/// The book's edge, shading in as a held piece waits there to turn the
/// page, a ring filling above the finger ([ringY]: its height in the box).
class _EdgeGlow extends StatelessWidget {
  const _EdgeGlow({required this.forward, required this.progress, required this.ringY});

  final bool forward;
  final double progress, ringY;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: LayoutBuilder(
      builder: (context, box) => Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: forward ? Alignment.centerRight : Alignment.centerLeft,
                  end: forward ? Alignment.centerLeft : Alignment.centerRight,
                  colors: [
                    const Color(0xFF8A5A2B).withValues(alpha: 0.25 + 0.35 * progress),
                    const Color(0x008A5A2B),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: forward ? null : 6,
            right: forward ? 6 : null,
            top: (ringY - 21).clamp(0.0, math.max(0.0, box.maxHeight - 42)),
            child: Container(
              width: 42,
              height: 42,
              padding: const EdgeInsets.all(4),
              decoration: const BoxDecoration(color: Color(0xE62A1A10), shape: BoxShape.circle),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CircularProgressIndicator(
                    value: progress,
                    strokeWidth: 3,
                    color: StudioInk.brass,
                    backgroundColor: const Color(0x33FFFFFF),
                  ),
                  Icon(forward ? Icons.chevron_right : Icons.chevron_left, color: StudioInk.label, size: 22),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Every page at once, small, on the table: tap one to open the book there,
/// hold one to move it. With a piece in hand, drop it on any page (or a new
/// one).
class _AllPages extends StatelessWidget {
  const _AllPages({required this.arr});

  final _Arranger arr;

  @override
  Widget build(BuildContext context) {
    final h = arr.held;
    final holdingPiece = h != null && !h.isPage;
    return SafeArea(
      child: Column(
        children: [
          SizedBox(
            height: 64,
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedOpacity(
                  opacity: holdingPiece ? 0 : 1,
                  duration: const Duration(milliseconds: 160),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Back to the book',
                          onPressed: holdingPiece ? null : arr.closeOverview,
                          icon: const Icon(Icons.arrow_back, color: StudioInk.ink),
                        ),
                        const Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'ALL PAGES',
                                style: TextStyle(
                                  color: StudioInk.label,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 4,
                                  fontSize: 16,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Tap a page to open it · hold one to move it',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: StudioInk.muted, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: holdingPiece ? null : arr.closeOverview,
                          child: const Text(
                            'Done',
                            style: TextStyle(
                              color: StudioInk.brass,
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: holdingPiece ? 1 : 0,
                    duration: const Duration(milliseconds: 160),
                    child: _DropPill(
                      key: arr.backPill,
                      icon: Icons.menu_book_rounded,
                      label: 'Back to the book',
                      hot: arr.aim.kind == _AimKind.backToBook,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(child: _grid(context, h, holdingPiece)),
                // what letting go will do
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 12,
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: h == null ? 0 : 1,
                      duration: const Duration(milliseconds: 160),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                          decoration: BoxDecoration(
                            color: const Color(0xE62A1A10),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            arr.caption,
                            style: TextStyle(
                              color: arr.aim.ok ? StudioInk.label : const Color(0xFFE59A80),
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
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
        ],
      ),
    );
  }

  Widget _grid(BuildContext context, _Held? h, bool holdingPiece) => LayoutBuilder(
    builder: (context, box) {
      const gap = 18.0, pad = 18.0, label = 0.0;
      final cols = (box.maxWidth / 150).floor().clamp(2, 6);
      final tw = (box.maxWidth - 2 * pad - gap * (cols - 1)) / cols;
      final th = tw / bookPageAspect;
      arr.thumbWidth = tw;
      final n = arr.layout.length;
      // the order shown: as the book, or (a page in hand) with it
      // moved to where it would go
      final order = [for (var i = 0; i < n; i++) i];
      if (h != null && h.isPage && arr.insertAt != null) {
        order
          ..remove(h.page)
          ..insert(arr.insertAt!.clamp(0, n - 1), h.page);
      }
      Rect place(int i) =>
          Rect.fromLTWH(pad + (i % cols) * (tw + gap), pad + (i ~/ cols) * (th + gap + label), tw, th);
      arr.thumbs = [for (var i = 0; i < n; i++) place(i)];
      arr.thumbOrder = order;
      arr.newPageTile = holdingPiece ? place(n) : null;
      final rows = ((n + (holdingPiece ? 1 : 0)) / cols).ceil();
      final height = 2 * pad + rows * (th + gap + label) - gap;
      return SingleChildScrollView(
        key: arr.viewport,
        controller: arr.scroll,
        physics: h != null ? const NeverScrollableScrollPhysics() : null,
        child: SizedBox(
          height: math.max(height, box.maxHeight),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (var i = 0; i < n; i++) _thumb(context, order[i], place(i), i),
              if (holdingPiece)
                Positioned.fromRect(
                  rect: place(n),
                  child: _NewPageTile(hot: arr.aim.kind == _AimKind.newPage),
                ),
            ],
          ),
        ),
      );
    },
  );

  Widget _thumb(BuildContext context, int p, Rect r, int placeShown) {
    final h = arr.held;
    final pg = arr.layoutOf(p);
    final pageKey = 'page:${arr.pages[p].first}';
    final lifted = h != null && h.isPage && h.page == p;
    final hot = arr.aim.kind == _AimKind.page && arr.aim.page == p;
    final ok = arr.aim.ok;
    final hidden = arr.hidden.contains(pageKey);
    return AnimatedPositioned(
      key: ValueKey(pageKey),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      left: r.left,
      top: r.top,
      width: r.width,
      height: r.height,
      child: lifted || hidden
          ? const _DashedPage(text: '')
          : _Hold(
              onTap: h != null ? null : () => arr.closeOverview(toPage: p),
              onStart: (g) {
                final box = arr.thumbBox(placeShown);
                if (box != null) arr.liftPage(p, box, g);
              },
              child: AnimatedScale(
                scale: hot ? 1.05 : 1,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutBack,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    border: hot
                        ? Border.all(color: ok ? StudioInk.brass : const Color(0xFFD9785B), width: 3)
                        : null,
                  ),
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      boxShadow: [BoxShadow(color: Color(0x80000000), blurRadius: 10, offset: Offset(0, 5))],
                    ),
                    child: _AlbumPage(
                      number: p + 1,
                      works: [for (final k in pg.pieces) arr.works[k]],
                      rects: pg.rects,
                      thumb: true,
                      page: p,
                      arr: arr,
                      full: hot && !ok,
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// The empty page at the end of All pages while a piece is in hand.
class _NewPageTile extends StatelessWidget {
  const _NewPageTile({required this.hot});

  final bool hot;

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: hot ? 1.05 : 1,
    duration: const Duration(milliseconds: 180),
    curve: Curves.easeOutBack,
    child: _DashedPage(text: 'New page', icon: Icons.add, hot: hot),
  );
}

/// A page's outline in dashes: where a page will go, or a new one.
class _DashedPage extends StatelessWidget {
  const _DashedPage({required this.text, this.icon, this.hot = false});

  final String text;
  final IconData? icon;
  final bool hot;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _Dashes(
      color: hot ? StudioInk.brass : StudioInk.muted.withValues(alpha: 0.7),
      radius: 6,
      width: 2,
    ),
    child: Container(
      color: hot ? const Color(0x22D9A35B) : const Color(0x14000000),
      alignment: Alignment.center,
      child: text.isEmpty
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) Icon(icon, color: hot ? StudioInk.brass : StudioInk.muted, size: 28),
                const SizedBox(height: 4),
                Text(
                  text,
                  style: TextStyle(
                    color: hot ? StudioInk.brass : StudioInk.muted,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
    ),
  );
}

/// A dashed rounded outline.
class _Dashes extends CustomPainter {
  const _Dashes({required this.color, this.radius = 4, this.width = 1.6});

  final Color color;
  final double radius, width;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)).deflate(width / 2));
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 10) {
        canvas.drawPath(m.extractPath(d, math.min(d + 6, m.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashes old) => old.color != color || old.radius != radius || old.width != width;
}
