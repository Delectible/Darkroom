import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../../../../core/device/haptics.dart';
import 'pixel_icons.dart';
import 'win98_widgets.dart';

/// Debug > Haptics Lab: every haptic moment with a play button, to feel and
/// tune them. The moments come from `assets/haptics/moments.json` on the
/// `speed-plan` branch when it has one (edit it there, Reload, feel the
/// change: no build), else the app's own. A strength slider (as a dial
/// spun fast will play its ticks lighter), the old presets for comparison,
/// and a test dial.
Future<void> showHapticsLab(BuildContext context) => showWin98Window<void>(
  context,
  title: 'Haptics Lab',
  width: 340,
  icon: const PixelIconView(PixelIcon.joystick),
  builder: (context) => const _Lab(),
);

class _Lab extends StatefulWidget {
  const _Lab();

  @override
  State<_Lab> createState() => _LabState();
}

class _LabState extends State<_Lab> {
  var _loading = true;
  var _scale = 1.0;
  var _old = false;
  String? _last;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    await Haptics.init();
    final remote = await HapticMoments.fromRepository();
    if (remote != null && remote.all.isNotEmpty) {
      await Haptics.use(remote);
    } else if (Haptics.moments.fromGitHub || Haptics.moments.all.isEmpty) {
      // (GitHub gone: back to the app's own)
      try {
        await Haptics.use(HapticMoments.parse(await rootBundle.loadString(HapticMoments.asset)));
      } catch (_) {}
    }
    if (mounted) setState(() => _loading = false);
  }

  void _play(HapticMoment m) {
    setState(() => _last = m.name);
    unawaited(_old ? Haptics.preset(m.preset) : Haptics.play(m.name, scale: _scale));
  }

  @override
  Widget build(BuildContext context) {
    final moments = Haptics.moments;
    final groups = <String, List<HapticMoment>>{};
    for (final m in moments.all) {
      (groups[m.group] ??= []).add(m);
    }
    final engine = switch (Haptics.engine) {
      'core haptics' => 'Core Haptics',
      'primitives' => 'vibration primitives',
      'waveform' => 'a strength waveform (no primitives on this phone)',
      'basic' => 'basic clicks only (this phone\'s motor can\'t vary its strength)',
      _ => 'none here: the old presets play',
    };
    final source = _loading
        ? 'Loading the patterns...'
        : moments.fromGitHub
        ? 'Patterns from GitHub (the speed-plan branch).'
        : 'Patterns built into the app (GitHub has none).';
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Engine: $engine. $source', style: W98.text),
          if (moments.problems.isNotEmpty)
            Text('Not used: ${moments.problems.join('; ')}', style: W98.text.copyWith(fontSize: 11)),
          const SizedBox(height: 6),
          Row(
            children: [
              Text('Strength ${(_scale * 100).round()}%', style: W98.text),
              const SizedBox(width: 8),
              Expanded(
                child: Win98Slider(
                  value: (_scale - 0.2) / 0.8,
                  ticks: 8,
                  onChanged: (v) => setState(() => _scale = 0.2 + 0.8 * v),
                ),
              ),
            ],
          ),
          Win98Checkbox(
            value: _old,
            label: 'Play the old presets instead (to compare)',
            onChanged: (v) => setState(() => _old = v),
          ),
          const SizedBox(height: 4),
          Text('Test dial: drag along it. Whole stops every 4, ends at both sides.', style: W98.text),
          const SizedBox(height: 4),
          _TestDial(old: _old, scale: _scale),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final MapEntry(key: group, value: list) in groups.entries) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 2),
                      child: Text(group, style: W98.text.copyWith(fontWeight: FontWeight.bold)),
                    ),
                    for (final m in list)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Win98Button(
                          onPressed: () => _play(m),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${m.name}${_last == m.name ? '  < played' : ''}',
                                  style: W98.text.copyWith(fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  m.about,
                                  textAlign: TextAlign.left,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: W98.text.copyWith(fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Win98Button(minWidth: 64, onPressed: _loading ? null : _load, child: const Text('Reload')),
              const SizedBox(width: 6),
              Win98Button(
                minWidth: 64,
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A strip of detents to drag along: dial.half per step, dial.stop every 4th,
/// dial.end at either end. Spun fast, the ticks play lighter and never
/// closer than 18 ms (as the real dials will).
class _TestDial extends StatefulWidget {
  const _TestDial({required this.old, required this.scale});

  final bool old;
  final double scale;

  @override
  State<_TestDial> createState() => _TestDialState();
}

class _TestDialState extends State<_TestDial> {
  static const _step = 14.0, _steps = 40;
  var _pos = _step * _steps / 2;
  var _detent = _steps ~/ 2;
  var _atEnd = false;
  final _clock = Stopwatch()..start();
  var _lastTick = 0;
  var _lastMove = 0;

  void _drag(double dx, double width) {
    final now = _clock.elapsedMilliseconds;
    final dt = (now - _lastMove).clamp(1, 100);
    _lastMove = now;
    final speed = dx.abs() / dt; // px per ms
    final max = _step * _steps;
    final next = (_pos - dx).clamp(0.0, max);
    final end = next == 0 || next == max;
    setState(() => _pos = next);
    if (end && !_atEnd) {
      _fire('dial.end', 1);
    } else {
      final d = (next / _step).round();
      if (d != _detent && !end) {
        final light = (1.15 - speed * 0.5).clamp(0.45, 1.0);
        if (now - _lastTick >= 18) _fire(d % 4 == 0 ? 'dial.stop' : 'dial.half', light);
      }
      _detent = (next / _step).round();
    }
    _atEnd = end;
  }

  void _fire(String name, double scale) {
    _lastTick = _clock.elapsedMilliseconds;
    final m = Haptics.moments[name];
    if (widget.old) {
      if (m != null) unawaited(Haptics.preset(m.preset));
    } else {
      unawaited(Haptics.play(name, scale: scale * widget.scale));
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (d) => _drag(d.delta.dx, box.maxWidth),
      child: Win98Bevel(
        style: BevelStyle.sunken,
        color: W98.window,
        child: SizedBox(
          height: 40,
          width: double.infinity,
          child: CustomPaint(painter: _DialPainter(_pos, _step, _steps, W98.windowInk)),
        ),
      ),
    ),
  );
}

class _DialPainter extends CustomPainter {
  _DialPainter(this.pos, this.step, this.steps, this.ink);

  final double pos;
  final double step;
  final int steps;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.width / 2;
    final p = Paint()
      ..color = ink
      ..strokeWidth = 1;
    for (var i = 0; i <= steps; i++) {
      final x = mid + i * step - pos;
      if (x < 0 || x > size.width) continue;
      final h = i % 4 == 0 ? 16.0 : 8.0;
      canvas.drawLine(Offset(x, size.height - 4 - h), Offset(x, size.height - 4), p);
    }
    final m = Paint()
      ..color = ink
      ..strokeWidth = 2;
    canvas.drawLine(Offset(mid, 2), Offset(mid, 12), m);
  }

  @override
  bool shouldRepaint(_DialPainter old) => old.pos != pos || old.ink != ink;
}
