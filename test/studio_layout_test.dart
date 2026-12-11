import 'dart:math' as math;
import 'dart:typed_data';

import 'package:darkroom/features/studio/studio_book_order.dart';
import 'package:darkroom/features/studio/studio_layout.dart';
import 'package:darkroom/features/studio/studio_render.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('book layout: pages hold several pieces, a scrapbook alone, nothing tiny', () {
    BookPiece p(double a, [bool full = false]) => (aspect: a, fullPage: full);
    final pieces = [p(0.3), p(1.0), p(0.38), p(1.4), p(0.8), p(0.75), p(0.75, true), p(0.3), p(1.0)];
    final pages = layBook(pieces);
    for (final pg in pages) {
      // ignore: avoid_print
      print(
        '${pg.pieces} ${pg.rects.map((r) => '(${r.left.toStringAsFixed(2)},${r.top.toStringAsFixed(2)} ${r.width.toStringAsFixed(2)}x${r.height.toStringAsFixed(2)})').join(' ')}',
      );
    }
    expect(pages.first.pieces.length, greaterThanOrEqualTo(3));
    expect(pages.where((pg) => pg.pieces.contains(6)).single.pieces, [6]);
    expect([for (final pg in pages) ...pg.pieces]..sort(), List.generate(pieces.length, (i) => i));
    for (final pg in pages) {
      for (final r in pg.rects) {
        expect(r.left, greaterThanOrEqualTo(-1e-9));
        expect(r.right, lessThanOrEqualTo(1 + 1e-9));
        expect(r.bottom, lessThanOrEqualTo(4 / 3 + 1e-9));
      }
    }
  });

  test('book layout: a piece made after a scrapbook fills the page before it; rows step', () {
    BookPiece p(double a, [bool full = false]) => (aspect: a, fullPage: full);
    // a strip, a scrapbook, then two more strips: all three strips on page 1
    final pages = layBook([p(0.43), p(0.75, true), p(0.43), p(0.43)]);
    expect(
      [for (final pg in pages) pg.pieces],
      [
        [0, 2, 3],
        [1],
      ],
    );
    // three strips alone: a low triangle, the middle one raised
    final r = pages.first.rects;
    expect(r[1].top, lessThan(r[0].top - 0.03));
    expect(r[1].top, lessThan(r[2].top - 0.03));
    expect((r[0].top - r[2].top).abs(), lessThan(1e-9));
    // every mix of up to three pieces: one page, nothing over another or
    // over the page number, however it's turned
    const shapes = [0.434, 0.334, 1.95, 1.0, 1.48, 0.8];
    for (final a in shapes) {
      for (final b in shapes) {
        for (final c in shapes) {
          final pg = layBook([p(a), p(b), p(c)]);
          expect(pg.length, 1, reason: '$a $b $c');
          final placed = [for (var i = 0; i < 3; i++) placeOnPage(pg.first.rects[i], i * 7919 + 13)];
          for (final at in placed) {
            final c = math.cos(at.turn).abs(), s = math.sin(at.turn).abs();
            final reach = (at.rect.width * s + at.rect.height * c) / 2;
            expect(at.rect.center.dy + reach, lessThanOrEqualTo(bookFootLine + 1e-9));
          }
        }
      }
    }
  });

  test('book moved by hand: pages kept as arranged; swap, move, new page, page order', () {
    BookPiece p(double a, [bool full = false]) => (aspect: a, fullPage: full);
    final pieces = [p(0.43), p(0.43), p(1.0), p(0.75, true), p(1.4)];
    // kept pages stay as they are; a piece in none is placed on the first with room
    final pages = layBook(
      pieces,
      kept: [
        [2],
        [3],
        [0],
      ],
    );
    expect(
      [for (final pg in pages) pg.pieces],
      [
        [2, 1, 4],
        [3],
        [0],
      ],
    );
    bool fits(List<String> ids) =>
        !ids.contains('sb') && bookPageFits([for (final id in ids) id.startsWith('s') ? 0.43 : 1.0]) ||
        ids.length == 1;
    final book = [
      ['s1', 'c1'],
      ['sb'],
      ['s2'],
    ];
    expect(swapInBook(book, 's1', 's2', fits), [
      ['s2', 'c1'],
      ['sb'],
      ['s1'],
    ]);
    // (a scrapbook never shares a page)
    expect(swapInBook(book, 's1', 'sb', fits), isNull);
    expect(moveToPage(book, 's2', 0, fits), [
      ['s1', 'c1', 's2'],
      ['sb'],
    ]);
    expect(moveToPage(book, 's1', 1, fits), isNull);
    expect(moveToNewPage(book, 'c1', 3), [
      ['s1'],
      ['sb'],
      ['s2'],
      ['c1'],
    ]);
    expect(movePage(book, 2, 0), [
      ['s2'],
      ['s1', 'c1'],
      ['sb'],
    ]);
  });

  test('noise read back from the GPU is told from a picture', () {
    const w = 200, h = 160;
    final rnd = math.Random(4);
    final noise = Uint8List.fromList([for (var i = 0; i < w * h * 4; i++) rnd.nextInt(256)]);
    expect(looksScrambled(noise, w, h), isTrue);
    // a picture, grainy: a gradient with +-20 of grain
    final picture = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        for (var c = 0; c < 3; c++) {
          picture[i + c] = (x + y * (c + 1) ~/ 2 + rnd.nextInt(41) - 20).clamp(0, 255);
        }
        picture[i + 3] = 255;
      }
    }
    expect(looksScrambled(picture, w, h), isFalse);
    // half noise (the top of a frame): still caught
    final half = Uint8List.fromList(picture)..setRange(0, w * h * 2, noise);
    expect(looksScrambled(half, w, h), isTrue);
  });
}
