import 'dart:io';

import 'package:darkroom/core/device/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The iPhone widgets (ios/DarkroomWidgets): their links, and that the
/// build still adds them with every icon's pictures.
void main() {
  test('widget links become routes', () {
    String? r(String s) => WidgetBridge.routeOf(Uri.parse(s));
    expect(r('darkroom://open/'), 'open');
    expect(r('darkroom://open/corkboard'), 'corkboard');
    expect(r('darkroom://open/camera/portra400'), 'camera:portra400');
    expect(r('darkroom://open/camera/nope'), 'open');
    // (as Flutter may hand over just the path)
    expect(r('/camera/super8'), 'camera:super8');
    expect(r('/corkboard'), 'corkboard');
    expect(r('darkroom://open/print/abc-123'), 'print:abc-123');
    expect(r('/photo/xyz'), 'photo:xyz');
    expect(r('/'), isNull);
    expect(r('https://example.com/camera/portra400'), isNull);
  });

  test("a print's tilt is its own, slight, never straight", () {
    for (final id in ['a', 'IMG_0001', 'f3c9e2a1-77aa-4c0e-9b1e-5d2f0c1e8a10', 'x' * 40]) {
      final t = WidgetBridge.tiltOf(id);
      expect(t, WidgetBridge.tiltOf(id));
      expect(t.abs(), inInclusiveRange(1.2, 5.7));
    }
  });

  test('the widgets are built with every icon', () {
    final swift = File('ios/DarkroomWidgets/DarkroomWidgets.swift').readAsStringSync();
    for (final look in ['classic', 'eyeless', 'instant', 'lens']) {
      for (final kind in ['Glyph', 'Mark']) {
        expect(
          File('ios/DarkroomWidgets/Assets.xcassets/$kind-$look.imageset/$kind-$look.png').existsSync(),
          isTrue,
          reason: '$kind-$look',
        );
      }
      expect(swift, contains('"$look"'));
    }
    expect(File('.github/workflows/build-apk.yml').readAsStringSync(), contains('tool/ios/add_widgets.rb'));
    for (final f in ['ios/Runner/Runner.entitlements', 'ios/DarkroomWidgets/DarkroomWidgets.entitlements']) {
      expect(File(f).readAsStringSync(), contains('com.dingo.darkroom.shared'), reason: f);
    }
    expect(File('ios/Runner/Info.plist').readAsStringSync(), contains('<string>darkroom</string>'));
    // Android: the widget, the tile and its picked-icon marks
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('.DarkroomWidget'));
    expect(manifest, contains('.DarkroomTile'));
    expect('flutter_deeplinking_enabled'.allMatches(manifest).length, 4);
    for (final look in ['classic', 'eyeless', 'instant', 'lens']) {
      expect(File('android/app/src/main/res/drawable-nodpi/widget_mark_$look.png').existsSync(), isTrue);
    }
    // previews never show the original's rabbit
    for (final f in ['layout/widget_small.xml', 'layout-v26/widget_medium.xml']) {
      expect(File('android/app/src/main/res/$f').readAsStringSync(), isNot(contains('widget_mark_classic')));
    }
  });
}
