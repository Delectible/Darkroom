import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/diagnostics/net_log.dart';
import '../../../core/theme/fold.dart';
import 'party_colors.dart';
import 'party_style.dart';

/// A Party Roll screen still loading: after 2 s it says, in plain words,
/// what it's waiting on (NetLog.waitText): "Waiting on server connection…
/// Asked darkroomcamera.app 3 s ago for the party's photos, no answer
/// yet.", "darkroomcamera.app couldn't be reached (address lookup failed).
/// Trying the backup server…", "Connected… Downloading (84 KB so far)…".
/// Specific on purpose: a few people quoting it point at the same cause.
/// Each change of what it says goes into the Network Report, with the
/// screen and how long it had waited, and how the wait ended.
class PartyWait extends StatefulWidget {
  /// A spinner with the note under it, once it's been 2 s.
  const PartyWait({super.key, required this.screen, required this.kinds, this.local, this.spinner})
    : note = false,
      boxed = false,
      waiting = true;

  /// The note alone (under a "Loading…" or a button's own spinner; [boxed]:
  /// on a dark card, over a picture). Where what's around it stays when the
  /// wait ends, keep it there and set [waiting] false: it fades while its
  /// room closes, instead of going at once.
  const PartyWait.note({
    super.key,
    required this.screen,
    required this.kinds,
    this.local,
    this.boxed = false,
    this.waiting = true,
  }) : note = true,
       spinner = null;

  /// The screen, for the report ("party info").
  final String screen;

  /// The requests it waits on (NetLog kinds, by prefix: 'photo list').
  final List<String> kinds;

  /// What it says while nothing has been sent yet.
  final String? local;
  final Widget? spinner;
  final bool note;
  final bool boxed;

  /// False: nothing to wait for (yet, or any more).
  final bool waiting;

  @override
  State<PartyWait> createState() => _PartyWaitState();
}

class _PartyWaitState extends State<PartyWait> {
  final _clock = Stopwatch();
  Timer? _timer;
  String? _text;
  String? _stage;
  var _left = false;

  @override
  void initState() {
    super.initState();
    if (widget.waiting) _start();
  }

  @override
  void didUpdateWidget(PartyWait old) {
    super.didUpdateWidget(old);
    if (old.waiting != widget.waiting) widget.waiting ? _start() : _end();
  }

  void _start() {
    _text = null;
    _clock
      ..reset()
      ..start();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  /// The wait is over (its last words stay until the note has closed).
  void _end() {
    _timer?.cancel();
    _clock.stop();
    if (_stage != null) NetLog.waitEnded(widget.screen, _clock.elapsed, left: _left);
    _stage = null;
  }

  void _tick() {
    if (_clock.elapsed < const Duration(seconds: 2)) return;
    if (_stage == null || _clock.elapsed.inSeconds % 5 == 0) {
      // (the phone's connection: offline, or Wi-Fi with no internet)
      unawaited(NetLog.connection().then((_) => mounted && widget.waiting ? _update() : null));
    }
    _update();
  }

  void _update() {
    final w = NetLog.waitText(widget.kinds, _clock.elapsed, local: widget.local);
    if (w.stage != _stage) {
      _stage = w.stage;
      NetLog.waitShown(widget.screen, w.stage, w.text, _clock.elapsed);
    }
    if (w.text != _text) setState(() => _text = w.text);
  }

  @override
  void deactivate() {
    // (the screen closing, not the wait ending: its route is going)
    try {
      _left = !(ModalRoute.of(context)?.isActive ?? true);
    } catch (_) {}
    super.deactivate();
  }

  @override
  void dispose() {
    _end();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final note = Fold(
      open: widget.waiting && _text != null,
      builder: (_) {
        // (its room follows as the words change)
        final words = AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: Padding(
            padding: EdgeInsets.only(top: widget.note ? 6 : 16, left: 8, right: 8),
            child: Text(
              _text ?? '',
              textAlign: widget.note ? TextAlign.start : TextAlign.center,
              style: PartyStyle.body.copyWith(fontSize: 13),
            ),
          ),
        );
        if (!widget.boxed) return words;
        return Container(
          margin: const EdgeInsets.all(10),
          padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
          decoration: BoxDecoration(color: const Color(0xD9120E09), borderRadius: BorderRadius.circular(10)),
          child: words,
        );
      },
    );
    if (widget.note) return note;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            widget.spinner ?? const CircularProgressIndicator(color: PartyColors.safelight),
            note,
          ],
        ),
      ),
    );
  }
}
