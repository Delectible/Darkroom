import 'dart:math' as math;
import 'dart:ui';

/// The book's page shape: 3:4, the scrapbook's own, so a scrapbook page
/// fills a page of the book edge to edge.
const bookPageAspect = 3 / 4;

/// One piece to place: its shape (width / height) and whether it takes a
/// page to itself (a scrapbook).
typedef BookPiece = ({double aspect, bool fullPage});

/// A page: which pieces (by index) and where, as rects on a page 1 wide
/// and 1 / [bookPageAspect] tall.
typedef BookPageLayout = ({List<int> pieces, List<Rect> rects});

const _margin = 0.07, _gap = 0.05;

/// The page's foot is kept clear for its number: nothing is laid out, or
/// lies (turned and nudged), below this (page widths from the top).
const bookFootLine = 1 / bookPageAspect - 0.125;

/// The bottom of the space pieces are laid out in, a little above
/// [bookFootLine] (room for a piece's turn and nudge).
const _bottom = bookFootLine - 0.03;

/// No piece smaller than this across its longest side (page widths), so
/// everything stays big enough to make out.
const _minSide = 0.34;

const _maxPerPage = 6;

/// ...and none bigger than this (page widths).
const _maxSide = 0.68;

/// How far pieces in a row step up and down (page widths, at most): three
/// strips make a low triangle, two a step, more an arch.
const _stepMax = 0.085;

/// The book's pages. A scrapbook takes a page of its own; everything else
/// goes on the first page with room for it (so a strip made after a
/// scrapbook fills the page before it rather than starting a page alone).
/// A page has room when its pieces and the new one still lay out with
/// none too small, covering the paper about as well. Each page is then
/// laid out every way its pieces go in rows (or columns), the one covering
/// the most paper winning (the pieces' own order, unless another is
/// clearly better).
///
/// [kept]: pages as arranged by hand (indexes into [pieces]), kept as they
/// are and in that order; pieces in none of them are placed as above.
List<BookPageLayout> layBook(List<BookPiece> pieces, {List<List<int>> kept = const []}) {
  final groups = <List<int>>[];
  final full = <bool>[];
  final scores = <double>[];
  final aspects = [for (final p in pieces) p.aspect];
  final placedAlready = <int>{};
  for (final page in kept) {
    final g = [
      for (final i in page)
        if (i >= 0 && i < pieces.length && placedAlready.add(i)) i,
    ];
    // (a scrapbook kept with others: a page of its own after them)
    final books = [
      for (final i in g)
        if (pieces[i].fullPage) i,
    ];
    g.removeWhere(books.contains);
    if (g.isNotEmpty) {
      groups.add(g);
      full.add(false);
      scores.add((_bestOf(g, aspects) ?? _bestOf(g, aspects, strict: false))?.score ?? 0);
    }
    for (final b in books) {
      groups.add([b]);
      full.add(true);
      scores.add(0);
    }
  }
  for (var i = 0; i < pieces.length; i++) {
    if (placedAlready.contains(i)) continue;
    if (pieces[i].fullPage) {
      groups.add([i]);
      full.add(true);
      scores.add(0);
      continue;
    }
    var placed = false;
    for (var g = 0; g < groups.length && !placed; g++) {
      if (full[g] || groups[g].length >= _maxPerPage) continue;
      final t = _bestOf([...groups[g], i], aspects);
      // (an extra piece adds 0.2 to the score; cramming one in that
      // shrinks the rest a lot doesn't pay)
      if (t != null && t.score > scores[g]) {
        groups[g].add(i);
        scores[g] = t.score;
        placed = true;
      }
    }
    if (!placed) {
      groups.add([i]);
      full.add(false);
      scores.add(_bestOf([i], aspects)?.score ?? 0);
    }
  }
  return [
    for (var g = 0; g < groups.length; g++)
      if (full[g])
        (pieces: groups[g], rects: [Offset.zero & const Size(1, 1 / bookPageAspect)])
      else
        () {
          final t =
              _bestOf(groups[g], aspects, mirror: g.isOdd) ??
              _bestOf(groups[g], aspects, strict: false, mirror: g.isOdd)!;
          return (pieces: t.pieces, rects: t.rects);
        }(),
  ];
}

class _Try {
  _Try(this.pieces, this.rects, this.score);

  final List<int> pieces;
  final List<Rect> rects;
  final double score;
}

/// The best arrangement of these pieces (indexes into [all]) on one page,
/// or null if none keeps every piece big enough. [mirror]: the steps the
/// other way (every other page).
_Try? _bestOf(List<int> idx, List<double> all, {bool strict = true, bool mirror = false}) {
  const w = 1 - 2 * _margin, h = _bottom - _margin;
  final aspects = [for (final j in idx) all[j]];
  _Try? best;
  // (in their own order, and tall to wide: strips side by side; equal
  // shapes keep their order)
  final inOrder = [for (var j = 0; j < idx.length; j++) j];
  final sorted = [...inOrder]
    ..sort((a, b) {
      final c = aspects[a].compareTo(aspects[b]);
      return c != 0 ? c : a.compareTo(b);
    });
  final orders = [inOrder, if (!_same(sorted, inOrder)) sorted];
  _Try? mine;
  final n = idx.length;
  for (final order in orders) {
    // every split of the order into consecutive rows
    for (var mask = 0; mask < 1 << (n - 1); mask++) {
      final groups = <List<int>>[[]];
      for (var j = 0; j < n; j++) {
        groups.last.add(order[j]);
        if (j < n - 1 && mask & (1 << j) != 0) groups.add([]);
      }
      for (final byColumns in [false, true]) {
        // (strips end to end down a column read as one long strip)
        if (byColumns && groups.any((g) => g.where((j) => aspects[j] < 0.5).length > 1)) continue;
        final rects = _arrange(groups, aspects, w, h, byColumns, mirror);
        if (rects == null) continue;
        final small = rects.any((r) => math.max(r.width, r.height) < _minSide);
        if (strict && small) continue;
        final covered = rects.fold<double>(0, (a, r) => a + r.width * r.height) / (w * h);
        // (more pieces to a page beats one big one; the space still counts)
        // (and pieces of a shape the same size: three strips as a row, not
        // one big and two small)
        var even = 0.0, pairs = 0;
        for (var a = 0; a < n; a++) {
          for (var b = a + 1; b < n; b++) {
            final ra = aspects[a], rb = aspects[b];
            if (math.min(ra, rb) / math.max(ra, rb) < 0.9) continue;
            final la = math.max(rects[a].width, rects[a].height),
                lb = math.max(rects[b].width, rects[b].height);
            even += 1 - math.min(la, lb) / math.max(la, lb);
            pairs++;
          }
        }
        // (and nothing dwarfed by the rest)
        final sides = [for (final r in rects) math.max(r.width, r.height)];
        final spread = 1 - sides.reduce(math.min) / sides.reduce(math.max);
        final score = covered * 0.6 + 0.2 * n - (pairs == 0 ? 0 : 0.3 * even / pairs) - 0.15 * spread;
        final t = _Try([for (final o in order) idx[o]], [for (final o in order) rects[o]], score);
        if (best == null || score > best.score + 1e-9) best = t;
        if (identical(order, inOrder) && (mine == null || score > mine.score + 1e-9)) mine = t;
      }
    }
  }
  // (their own order, unless another is clearly better: moved by hand,
  // a piece goes where it was put)
  if (mine != null && best != null && mine.score >= best.score - 0.04) return mine;
  return best;
}

bool _same(List<int> a, List<int> b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Whether pieces of these shapes go on one page, none too small (a
/// scrapbook's page: never with others).
bool bookPageFits(List<double> aspects) =>
    aspects.isNotEmpty &&
    aspects.length <= _maxPerPage &&
    _bestOf([for (var i = 0; i < aspects.length; i++) i], aspects) != null;

/// How far each of a row's [n] pieces sits from the row's top (or a
/// column's left), as a share of the step: three, the middle one raised
/// (a low triangle); two, one higher than the other; more, an arch.
List<double> _steps(int n, bool mirror) {
  if (n < 2) return List.filled(n, 0);
  if (n == 2) return mirror ? [1, 0] : [0, 1];
  final mid = (n - 1) / 2;
  return [for (var j = 0; j < n; j++) math.pow((j - mid) / mid, 2).toDouble()];
}

/// [groups] as rows across the page (or columns down it), each row as tall
/// as fills the width, all shrunk to fit if too tall; centred. Where there's
/// room to spare, a row's pieces step up and down ([_steps]) rather than
/// line up, and a row of one moves a little to the side. Rects come back
/// by piece (indexes into [aspects]).
List<Rect>? _arrange(
  List<List<int>> groups,
  List<double> aspects,
  double w,
  double h,
  bool byColumns, [
  bool mirror = false,
]) {
  // (columns: the same sum with the axes swapped)
  final across = byColumns ? h : w, along = byColumns ? w : h;
  double shape(int j) => byColumns ? 1 / aspects[j] : aspects[j];
  final sizes = <double>[];
  for (final g in groups) {
    final sum = g.fold<double>(0, (a, j) => a + shape(j));
    // (no piece in it bigger than about two thirds of the page: a row of
    // one sits on the page rather than spanning it)
    final longest = g.fold<double>(0, (a, j) => math.max(a, math.max(shape(j), 1.0)));
    sizes.add(math.min((across - _gap * (g.length - 1)) / sum, _maxSide / longest));
  }
  final total = sizes.fold<double>(0, (a, s) => a + s);
  final room = along - _gap * (groups.length - 1);
  if (room <= 0) return null;
  var k = math.min(1.0, room / total);
  // (and none bigger than about two thirds of the page: a lone piece sits
  // on the page rather than filling it)
  var biggest = 0.0;
  for (var gi = 0; gi < groups.length; gi++) {
    for (final j in groups[gi]) {
      biggest = math.max(biggest, math.max(shape(j), 1.0) * sizes[gi]);
    }
  }
  if (biggest * k > _maxSide) k = _maxSide / biggest;
  // The room left over goes to the steps: shared by the rows that step,
  // each at most a fifth of its row (so pieces still read as one row).
  final stepping = groups.where((g) => g.length > 1).length;
  final spare = room - total * k;
  final step = [
    for (var gi = 0; gi < groups.length; gi++)
      groups[gi].length > 1 ? math.min(_stepMax, math.min(spare / stepping, sizes[gi] * k * 0.2)) : 0.0,
  ];
  final out = List<Rect>.filled(aspects.length, Rect.zero);
  final used = total * k + step.fold<double>(0, (a, s) => a + s) + _gap * (groups.length - 1);
  var y = _margin + (along - used) / 2;
  for (var gi = 0; gi < groups.length; gi++) {
    final g = groups[gi];
    final s = sizes[gi] * k;
    final rowLen = g.fold<double>(0, (a, j) => a + shape(j) * s) + _gap * (g.length - 1);
    var x = _margin + (across - rowLen) / 2;
    // (a row of one, with others on the page: off centre, alternately)
    if (g.length == 1 && groups.length > 1) {
      final side = (across - rowLen) / 2;
      x += math.min(side * 0.6, 0.06) * ((gi.isEven ^ mirror) ? -1 : 1);
    }
    final steps = _steps(g.length, mirror ^ gi.isOdd);
    for (var p = 0; p < g.length; p++) {
      final j = g[p];
      final len = shape(j) * s;
      final at = y + steps[p] * step[gi];
      out[j] = byColumns ? Rect.fromLTWH(at, x, s, len) : Rect.fromLTWH(x, at, len, s);
      x += len + _gap;
    }
    y += s + step[gi] + _gap;
  }
  return out;
}

/// Where a piece lies on the page, stuck down by hand: a touch smaller than
/// its spot [unit] (on a page 1 wide), turned a little ([seed]), nudged a
/// little, and kept on the page and off its number however it's turned.
/// Its rect (page widths, before the turn) and the turn.
({Rect rect, double turn}) placeOnPage(Rect unit, int seed) {
  final rnd = math.Random(seed);
  final turn = (rnd.nextDouble() - 0.5) * 0.13;
  final nudge = Offset((rnd.nextDouble() - 0.5) * 0.025, (rnd.nextDouble() - 0.5) * 0.025);
  // (a touch smaller than its spot: room to turn without touching)
  var wide = unit.width * 0.93, tall = unit.height * 0.93;
  // measured as it lies, turned (its corners reach further than its box)
  const page = Rect.fromLTRB(0.04, 0.04, 0.96, bookFootLine);
  final c = math.cos(turn).abs(), s = math.sin(turn).abs();
  final fit = math.min(
    1.0,
    math.min(page.width / (wide * c + tall * s), page.height / (wide * s + tall * c)),
  );
  wide *= fit;
  tall *= fit;
  final reachX = (wide * c + tall * s) / 2, reachY = (wide * s + tall * c) / 2;
  final centre = unit.center + nudge;
  return (
    rect: Rect.fromCenter(
      center: Offset(
        centre.dx.clamp(page.left + reachX, page.right - reachX),
        centre.dy.clamp(page.top + reachY, page.bottom - reachY),
      ),
      width: wide,
      height: tall,
    ),
    turn: turn,
  );
}
