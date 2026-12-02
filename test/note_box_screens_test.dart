import 'dart:io';
import 'dart:ui' as ui;

import 'package:darkroom/core/theme/note_box.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The passing messages in both looks (label tape: film; amber display:
/// digital), plain, with an action, long with an action and a close: each
/// lays out without overflow. `SHOTS=dir` saves a PNG.
void main() {
  final shots = Platform.environment['SHOTS'];
  for (final look in NoteLook.values) {
    testWidgets('notes: ${look.name}', (tester) async {
      tester.view.physicalSize = const Size(1080, 1500);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      NoteBox.look.value = look;
      addTearDown(() => NoteBox.look.value = NoteLook.tape);
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: RepaintBoundary(
            key: key,
            child: Container(
              color: const Color(0xFF6B5638),
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  const NoteBox(text: 'Loading film…'),
                  NoteBox(
                    text: 'Saved to your photo library (Darkroom Film).',
                    action: 'Undo',
                    onAction: () {},
                  ),
                  NoteBox(
                    text:
                        'Nothing shook loose: everything on the board is saved. Have a look in your photos.',
                    action: 'Open',
                    onAction: () {},
                    onClose: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (shots != null) {
        await tester.runAsync(() async {
          final ro = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await ro.toImage(pixelRatio: 2);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('$shots/notes_${look.name}.png').writeAsBytes(png!.buffer.asUint8List());
        });
      }
    });
  }
}
