/// Moves in the Studio book, on its pages as lists of piece ids (every
/// piece on exactly one page). Each returns the new pages, or null when the
/// move can't be made ([fits]: whether pieces with these ids go on one page;
/// a scrapbook only ever alone).
library;

typedef BookPages = List<List<String>>;

typedef PageFits = bool Function(List<String> ids);

/// Where [id] is: (page, place on it), or null.
(int, int)? findInBook(BookPages pages, String id) {
  for (var p = 0; p < pages.length; p++) {
    final i = pages[p].indexOf(id);
    if (i >= 0) return (p, i);
  }
  return null;
}

BookPages _copy(BookPages pages) => [
  for (final p in pages) [...p],
];

BookPages _tidy(BookPages pages) => [
  for (final p in pages)
    if (p.isNotEmpty) p,
];

/// [a] and [b] trade places (each takes the other's spot on its page).
BookPages? swapInBook(BookPages pages, String a, String b, PageFits fits) {
  final at = findInBook(pages, a), bt = findInBook(pages, b);
  if (at == null || bt == null || a == b) return null;
  final out = _copy(pages);
  out[at.$1][at.$2] = b;
  out[bt.$1][bt.$2] = a;
  if (!fits(out[at.$1]) || !fits(out[bt.$1])) return null;
  return out;
}

/// [id] onto page [page] (after what's there), its old page closing up.
BookPages? moveToPage(BookPages pages, String id, int page, PageFits fits) {
  final at = findInBook(pages, id);
  if (at == null || page < 0 || page >= pages.length || at.$1 == page) return null;
  final out = _copy(pages);
  out[at.$1].removeAt(at.$2);
  out[page].add(id);
  if (!fits(out[page])) return null;
  return _tidy(out);
}

/// [id] on a page of its own, put before page [before] (at the end if
/// that's past the last).
BookPages? moveToNewPage(BookPages pages, String id, int before) {
  final at = findInBook(pages, id);
  if (at == null) return null;
  // (alone on its page already: that's just moving the page)
  if (pages[at.$1].length == 1) return movePage(pages, at.$1, before > at.$1 ? before - 1 : before);
  final out = _copy(pages);
  out[at.$1].removeAt(at.$2);
  out.insert(before.clamp(0, out.length), [id]);
  return _tidy(out);
}

/// Page [from] moved to [to] (its place in the list without it).
BookPages? movePage(BookPages pages, int from, int to) {
  if (from < 0 || from >= pages.length) return null;
  final out = _copy(pages);
  final p = out.removeAt(from);
  out.insert(to.clamp(0, out.length), p);
  return out;
}
