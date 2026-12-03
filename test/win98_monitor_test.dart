import 'dart:io';
import 'dart:ui' as ui;

import 'package:darkroom/core/diagnostics/speed_tests.dart';
import 'package:darkroom/features/camera/application/camera_ui_state.dart';
import 'package:darkroom/features/sd_card/presentation/win98/explorer_screen.dart';
import 'package:darkroom/features/sd_card/presentation/win98/pixel_icons.dart';
import 'package:darkroom/features/sd_card/presentation/win98/win98_display.dart';
import 'package:darkroom/features/sd_card/presentation/win98/win98_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every monitor finish (Tools > Settings > Monitor) draws round the screen,
/// upright and turned. `SHOTS=dir` saves them.
void main() {
  final shots = Platform.environment['SHOTS'];
  for (final finish in MonitorFinish.all) {
    for (final land in [false, true]) {
      testWidgets('monitor ${finish.name}${land ? ' landscape' : ''}', (tester) async {
        tester.view.physicalSize = land ? const Size(2856, 1280) : const Size(1280, 2856);
        tester.view.devicePixelRatio = 3.1;
        addTearDown(tester.view.reset);
        final boundary = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [win98MonitorProvider.overrideWith(() => _Monitor(finish.name))],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              home: RepaintBoundary(
                key: boundary,
                child: ExplorerMonitor(child: ColoredBox(color: W98.desktop)),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        if (shots != null) {
          await tester.runAsync(() async {
            final ro = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
            final image = await ro.toImage(pixelRatio: 1);
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            await File('$shots/monitor_${finish.name}${land ? '_land' : ''}.png')
                .writeAsBytes(png!.buffer.asUint8List());
          });
        }
      });
    }
  }

  testWidgets('Run Speed Test switches flip over the monitor, glass and icons', (tester) async {
    tester.view.physicalSize = const Size(1280, 2856);
    tester.view.devicePixelRatio = 3.1;
    addTearDown(tester.view.reset);
    // a CRT at 640 (pixel blocks, scan lines, glass, bulge) in a warm colour
    Win98Display.current.value = const Win98Display(crt: true, res: Win98Res.vga, tint: Win98Tint.warm);
    addTearDown(() => Win98Display.current.value = const Win98Display());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          win98MonitorProvider.overrideWith(() => _Monitor(MonitorFinish.all.first.name)),
          win98DisplayProvider.overrideWith(() => _Display(Win98Display.current.value)),
        ],
        child: MaterialApp(
          home: ExplorerMonitor(
            child: Win98Glass(
              screen: true,
              child: ColoredBox(
                color: W98.desktop,
                child: Wrap(children: [for (final i in PixelIcon.values) PixelIconView(i, size: 32)]),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    SpeedTests.watch();
    for (final f in SpeedTests.all) {
      f.value = true;
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
      f.value = false;
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
    }
    expect(find.byType(PixelIconView), findsWidgets);
  });
}

class _Display extends Win98DisplayNotifier {
  _Display(this.d);
  final Win98Display d;

  @override
  Win98Display build() => d;
}

class _Monitor extends Win98MonitorNotifier {
  _Monitor(this.name);

  final String name;

  @override
  String? build() => name;
}
