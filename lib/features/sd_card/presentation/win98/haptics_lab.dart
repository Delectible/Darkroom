import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../core/audio/sfx.dart';
import '../../../../core/device/haptics.dart';
import 'pixel_icons.dart';
import 'win98_widgets.dart';

/// Debug > Haptics Lab: every event in the app (cue) with what it plays,
/// and every pattern (moment), each with a play button, to feel and tune
/// them. An event plays with its sound, lined up as in the app, so the
/// sync slider can be set by ear and hand. The profile comes from
/// `assets/haptics/profile.json` on the `speed-plan` branch when it has
/// one (edit it there, Reload, feel the change: no build), laid over the
/// app's own; it can be kept for the whole app on this phone. A strength
/// slider, the old presets for comparison, and a test dial.
Future<void> showHapticsLab(BuildContext context) => showWin98Window<void>(
  context,
  title: 'Haptics Lab',
  // (held sideways: twice as wide, the list beside the controls)
  width: MediaQuery.sizeOf(context).aspectRatio > 1.2 ? 680 : 340,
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
  var _events = true;
  var _keep = false;
  String? _text;
  String? _last;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    Haptics.syncOverride = null;
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    await Haptics.init();
    _keep = await Haptics.kept;
    final text = await HapticProfile.fetch();
    HapticProfile? remote;
    try {
      if (text != null) remote = HapticProfile.parse(text, fromGitHub: true);
    } catch (_) {}
    _text = remote == null ? null : text;
    await Haptics.use(remote == null ? Haptics.builtIn : Haptics.builtIn.under(remote));
    if (_keep && _text != null) await Haptics.keep(_text);
    if (mounted) setState(() => _loading = false);
  }

  void _playMoment(HapticMoment m) {
    setState(() => _last = m.name);
    unawaited(_old ? Haptics.preset(m.preset) : Haptics.play(m.name, scale: _scale));
  }

  void _playCue(HapticCue c) {
    setState(() => _last = c.name);
    Haptics.cue(c.name, sound: c.sound == null ? null : Sfx.named(c.sound!), scale: _scale);
  }

  Widget _entry(String name, String about, String? line, VoidCallback onTap) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Win98Button(
      onPressed: onTap,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$name${_last == name ? '  < played' : ''}',
              style: W98.text.copyWith(fontWeight: FontWeight.bold),
            ),
            if (line != null) Text(line, style: W98.text.copyWith(fontSize: 11)),
            Text(
              about,
              textAlign: TextAlign.left,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: W98.text.copyWith(fontSize: 11),
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = Haptics.profile;
    final platform = Haptics.platform;
    final engine = switch (Haptics.engine) {
      'core haptics' => 'Core Haptics',
      'primitives' => 'vibration primitives',
      'waveform' => 'a strength waveform (no primitives on this phone)',
      'basic' => 'basic clicks only (this phone\'s motor can\'t vary its strength)',
      _ => 'none here: the old presets play',
    };
    final source = _loading
        ? 'Loading the profile...'
        : p.fromGitHub
        ? 'Profile from GitHub (the speed-plan branch).'
        : 'Profile built into the app (GitHub has none).';
    final problems = [...p.problems, ...p.missing];
    final sync = Haptics.syncOverride ?? p.syncFor(platform);

    final groups = <String, List<Widget>>{};
    if (_events) {
      for (final c in p.cues.values) {
        final m = c.momentFor(platform);
        final delay = c.delayFor(platform);
        final line = [
          m ?? 'off',
          if (c.sound != null) 'with ${c.sound}',
          if (delay != 0) '+$delay ms',
          if (c.gap > 0) 'gap ${c.gap} ms',
        ].join(', ');
        (groups[c.group] ??= []).add(_entry(c.name, c.about, line, () => _playCue(c)));
      }
    } else {
      for (final m in p.moments.values) {
        (groups[m.group] ??= []).add(_entry(m.name, m.about, null, () => _playMoment(m)));
      }
    }

    final controls = [
      Text('Engine: $engine. $source', style: W98.text),
      if (problems.isNotEmpty)
        Text('Not used: ${problems.join('; ')}', style: W98.text.copyWith(fontSize: 11)),
      const SizedBox(height: 4),
      Row(
        children: [
          SizedBox(width: 118, child: Text('Strength ${(_scale * 100).round()}%', style: W98.text)),
          Expanded(
            child: Win98Slider(
              value: (_scale - 0.2) / 0.8,
              ticks: 8,
              onChanged: (v) => setState(() => _scale = 0.2 + 0.8 * v),
            ),
          ),
        ],
      ),
      Row(
        children: [
          SizedBox(width: 118, child: Text('Sound sync $sync ms', style: W98.text)),
          Expanded(
            child: Win98Slider(
              value: sync / 150,
              ticks: 15,
              onChanged: (v) => setState(() => Haptics.syncOverride = (v * 150 / 5).round() * 5),
            ),
          ),
        ],
      ),
      Text(
        'How long after a sound starts its haptic lands. Play an event with a sound and move it till '
        'they hit together; then put the number in "sync" for $platform.',
        style: W98.text.copyWith(fontSize: 11),
      ),
      Win98Checkbox(
        value: _old,
        label: 'Patterns: play the old presets (to compare)',
        onChanged: (v) => setState(() => _old = v),
      ),
      Win98Checkbox(
        value: _keep,
        label: 'Use GitHub\'s profile in the whole app, after restarts too',
        onChanged: _text == null && !_keep
            ? null
            : (v) async {
                setState(() => _keep = v);
                await Haptics.keep(v ? _text : null);
              },
      ),
      const SizedBox(height: 4),
      Text('Test dial: drag along it. Steps, whole stops every 4, ends.', style: W98.text),
      const SizedBox(height: 4),
      _TestDial(scale: _scale),
      const SizedBox(height: 6),
      Row(
        children: [
          Expanded(
            child: Win98Button(
              toggled: _events,
              onPressed: () => setState(() => _events = true),
              child: Text('Events (${p.cues.length})'),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Win98Button(
              toggled: !_events,
              onPressed: () => setState(() => _events = false),
              child: Text('Patterns (${p.moments.length})'),
            ),
          ),
        ],
      ),
    ];
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > 600 && size.width > size.height;
    final list = ConstrainedBox(
      // (sideways: as tall as the screen leaves, beside the controls)
      constraints: BoxConstraints(maxHeight: wide ? (size.height - 80).clamp(160, 360) : 300),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final MapEntry(key: group, value: list) in groups.entries) ...[
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 2),
                child: Text(group, style: W98.text.copyWith(fontWeight: FontWeight.bold)),
              ),
              ...list,
            ],
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: controls),
                ),
                const SizedBox(width: 10),
                Expanded(child: list),
              ],
            )
          else ...[
            ...controls,
            const SizedBox(height: 4),
            list,
          ],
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

/// A strip of detents to drag along, played as the film zoom ring and
/// exposure dial are: zoom.ring.mark per step, ev.dial.step every 4th,
/// zoom.ring.end at either end. Spun fast, the steps play lighter (and the
/// cues' gaps keep them apart).
class _TestDial extends StatefulWidget {
  const _TestDial({required this.scale});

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
  var _lastMove = 0;

  void _drag(double dx) {
    final now = _clock.elapsedMilliseconds;
    final dt = (now - _lastMove).clamp(1, 100);
    _lastMove = now;
    final speed = dx.abs() / dt; // px per ms
    const max = _step * _steps;
    final raw = _pos - dx;
    final next = raw.clamp(0.0, max);
    final end = raw <= 0 || raw >= max;
    setState(() => _pos = next);
    if (end && !_atEnd) Haptics.cue('zoom.ring.end', scale: widget.scale);
    _atEnd = end;
    final d = (next / _step).round();
    if (d != _detent && !end) {
      final light = (1.15 - speed * 0.5).clamp(0.45, 1.0) * widget.scale;
      Haptics.cue(d % 4 == 0 ? 'ev.dial.step' : 'zoom.ring.mark', scale: light);
    }
    _detent = d;
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onHorizontalDragUpdate: (d) => _drag(d.delta.dx),
    child: Win98Bevel(
      style: BevelStyle.sunken,
      color: W98.window,
      child: SizedBox(
        height: 40,
        width: double.infinity,
        child: CustomPaint(painter: _DialPainter(_pos, _step, _steps, W98.windowInk)),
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
