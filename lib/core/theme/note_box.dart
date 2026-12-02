import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../navigation.dart';

/// The app's one look for a passing message: a dark box with light text
/// (as the camera's "Loading film…"), and at most one action in it.
class NoteBox extends StatelessWidget {
  const NoteBox({super.key, required this.text, this.action, this.onAction, this.onTap, this.onClose});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  /// A tap on the message itself (Notes: closes it).
  final VoidCallback? onTap;

  /// A small × after the action, to wave it off (a note that waits for an
  /// answer: it needn't be waited out).
  final VoidCallback? onClose;

  static const fill = Color(0xE6121214);
  static const edge = Color(0x38FFFFFF);
  static const ink = Color(0xFFF1ECE2);
  static const accent = Color(0xFFF2C46D);

  static const style = TextStyle(
    color: ink,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.4,
    height: 1.3,
    decoration: TextDecoration.none,
  );

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    return DefaultTextStyle(style: base.merge(style), child: _box());
  }

  /// Which look passing messages wear: label tape on the film side
  /// (camera, Corkboard and theirs), the camera's amber display on the
  /// digital side (camera, Darkroom 98). Follows the mode (app.dart).
  static final look = ValueNotifier<NoteLook>(NoteLook.tape);

  Widget _box() => ValueListenableBuilder<NoteLook>(
    valueListenable: look,
    builder: (context, l, _) => l == NoteLook.tape ? _tape() : _lcd(),
  );

  Widget _tap(Widget child, VoidCallback? onTap, {String? label}) => Semantics(
    button: onTap != null,
    label: label,
    child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: child),
  );

  /// Raised white letters on black embossed tape, stuck on a little crooked;
  /// the action on a strip of yellow tape at its end.
  Widget _tape() {
    const ink = Color(0xFFF4F1EA);
    const t = TextStyle(
      fontFamily: 'Dial',
      fontWeight: FontWeight.w600,
      fontSize: 16,
      letterSpacing: 2.1,
      height: 1.25,
      color: ink,
      decoration: TextDecoration.none,
      shadows: [
        Shadow(color: Color(0x33FFFFFF), offset: Offset(0, 1)),
        Shadow(color: Color(0xAA000000), offset: Offset(0, -1)),
      ],
    );
    final long = text.length > 34;
    final label = _tap(
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 14, 7),
        child: Text(text.toUpperCase(), semanticsLabel: text, textAlign: long ? TextAlign.start : TextAlign.center, style: t),
      ),
      onTap,
    );
    final act = action == null
        ? null
        : _tap(
            Container(
              margin: const EdgeInsets.symmetric(vertical: 5),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              color: const Color(0xFFF2C14E),
              child: Text(
                action!.toUpperCase(),
                style: t.copyWith(color: const Color(0xFF141414), fontSize: 14, shadows: const []),
              ),
            ),
            onAction,
          );
    final close = onClose == null
        ? null
        : _tap(
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 12, 0),
              child: Text('×', style: t.copyWith(fontSize: 20, color: ink.withValues(alpha: 0.6))),
            ),
            onClose,
            label: 'Close',
          );
    final body = long && act != null
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              label,
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 0, 10, 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [act, ?close]),
              ),
            ],
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: label),
              ?act,
              if (act != null && close == null) const SizedBox(width: 12),
              ?close,
            ],
          );
    return Transform.rotate(
      angle: -0.03,
      child: ClipPath(
        clipper: const _TapeEdges(),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            color: Color(0xFF151515),
            boxShadow: [BoxShadow(color: Color(0x88000000), blurRadius: 10, offset: Offset(0, 4))],
          ),
          child: body,
        ),
      ),
    );
  }

  /// The camera's amber dot-matrix display; the action after a divider.
  Widget _lcd() {
    const amber = Color(0xFFFFB23E);
    const t = TextStyle(
      fontFamily: 'W98',
      fontSize: 16,
      letterSpacing: 1.2,
      height: 1.3,
      color: amber,
      decoration: TextDecoration.none,
      shadows: [Shadow(color: Color(0x88FF8A00), blurRadius: 6)],
    );
    final label = _tap(
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 12, 7),
        child: Text(
          text.toUpperCase(),
          semanticsLabel: text,
          textAlign: action == null ? TextAlign.center : TextAlign.start,
          style: t,
        ),
      ),
      onTap,
    );
    final act = action == null
        ? null
        : _tap(
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: const BoxDecoration(
                border: Border(left: BorderSide(color: Color(0xFF3A4235))),
              ),
              alignment: Alignment.center,
              child: Text(action!.toUpperCase(), style: t.copyWith(color: const Color(0xFFFFD27A))),
            ),
            onAction,
          );
    final close = onClose == null
        ? null
        : _tap(
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 12, 0),
              child: Center(
                child: Text('×', style: t.copyWith(fontSize: 18, color: amber.withValues(alpha: 0.55))),
              ),
            ),
            onClose,
            label: 'Close',
          );
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1B211A), Color(0xFF121612)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF3A4235), width: 1.5),
        boxShadow: const [BoxShadow(color: Color(0x77000000), blurRadius: 12, offset: Offset(0, 4))],
      ),
      child: IntrinsicHeight(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: label),
            ?act,
            ?close,
          ],
        ),
      ),
    );
  }
}

/// The tape's cut ends: a shallow notch at each.
class _TapeEdges extends CustomClipper<Path> {
  const _TapeEdges();

  @override
  Path getClip(Size s) => Path()
    ..moveTo(0, 0)
    ..lineTo(s.width, 0)
    ..lineTo(s.width - 4, s.height / 2)
    ..lineTo(s.width, s.height)
    ..lineTo(0, s.height)
    ..lineTo(4, s.height / 2)
    ..close();

  @override
  bool shouldReclip(_TapeEdges oldClipper) => false;
}

enum NoteLook { tape, lcd }

/// Passing messages anywhere in the app (saved, couldn't, undo): a
/// [NoteBox] at the foot of the screen over whatever is there, fading in
/// and away. One at a time; a new one replaces it.
class Notes {
  Notes._();

  static final _now = ValueNotifier<_Note?>(null);
  static OverlayEntry? _entry;
  static int _serial = 0;

  /// Shows [text] (with [action], it stays longer and the action closes
  /// it). A tap on it closes it; [onClosed] hears how it went (true: the
  /// user closed it; false: timed out, its action, or another came).
  ///
  /// [context]: the screen it's about. It goes when that screen does (slid
  /// away back to the camera, say), not left over whatever comes next.
  static int show(
    String text, {
    String? action,
    VoidCallback? onAction,
    Duration? duration,
    void Function(bool byUser)? onClosed,
    BuildContext? context,
  }) {
    final overlay = appNavigatorKey.currentState?.overlay;
    if (overlay == null) return -1;
    if (_entry == null || !_entry!.mounted) {
      _entry = OverlayEntry(builder: (_) => const _NotesView());
      overlay.insert(_entry!);
    }
    final me = ++_serial;
    final was = _now.value;
    was?.onClosed?.call(false);
    was?.release?.call();
    VoidCallback? release;
    final route = context == null ? null : ModalRoute.of(context);
    final leaving = route?.animation;
    if (leaving != null) {
      void watch(AnimationStatus s) {
        if (s == AnimationStatus.reverse || s == AnimationStatus.dismissed) hide(me);
      }

      leaving.addStatusListener(watch);
      release = () => leaving.removeStatusListener(watch);
    }
    _now.value = _Note(text, action, onAction, me, onClosed, release);
    final shown =
        duration ??
        (action != null
            ? const Duration(seconds: 6)
            : Duration(milliseconds: (1800 + text.length * 45).clamp(1800, 5000)));
    Timer(shown, () => hide(me));
    return me;
  }

  /// A message is up (not fading out).
  static bool get showing => _now.value != null;

  /// Hides the message showing (only if it's still [serial], when given).
  static void hide([int? serial, bool byUser = false]) {
    final n = _now.value;
    if (n == null || (serial != null && n.serial != serial)) return;
    _now.value = null;
    n.release?.call();
    n.onClosed?.call(byUser);
  }
}

class _Note {
  const _Note(this.text, this.action, this.onAction, this.serial, this.onClosed, this.release);

  /// Stops watching the screen it belongs to.
  final VoidCallback? release;

  final String text;
  final String? action;
  final VoidCallback? onAction;
  final int serial;
  final void Function(bool byUser)? onClosed;
}

class _NotesView extends StatefulWidget {
  const _NotesView();

  @override
  State<_NotesView> createState() => _NotesViewState();
}

class _NotesViewState extends State<_NotesView> {
  /// Kept while it fades out.
  _Note? _last;

  /// The one swiped away (gone at once: no fade to keep it for).
  int? _swiped;

  @override
  Widget build(BuildContext context) {
    // (low on the screen, clear of the buttons most screens keep at the foot)
    final mq = MediaQuery.of(context);
    final bottom = mq.padding.bottom + mq.size.height * 0.15;
    return ValueListenableBuilder<_Note?>(
      valueListenable: Notes._now,
      builder: (context, note, _) {
        if (note != null) _last = note;
        final last = _last;
        if (last == null || last.serial == _swiped) return const SizedBox.shrink();
        final on = note != null;
        return Positioned(
          // (well inside the viewfinder's width, clear of the tabs at the
          // screen's sides)
          left: 64,
          right: 64,
          bottom: bottom,
          child: IgnorePointer(
            ignoring: !on,
            child: AnimatedSlide(
              offset: on ? Offset.zero : const Offset(0, 0.25),
              duration: Duration(milliseconds: on ? 220 : 420),
              curve: Curves.easeOutCubic,
              child: AnimatedOpacity(
                opacity: on ? 1 : 0,
                duration: Duration(milliseconds: on ? 180 : 420),
                curve: Curves.easeOut,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    // (over any screen: the app's own text style under it)
                    // (swiped away, sideways or down: closed by the user)
                    child: Dismissible(
                      key: ValueKey(last.serial),
                      direction: DismissDirection.horizontal,
                      onDismissed: (_) {
                        setState(() => _swiped = last.serial);
                        Notes.hide(last.serial, true);
                      },
                      child: NoteBox(
                        text: last.text,
                        action: last.action,
                        onAction: () {
                          Notes.hide(last.serial);
                          last.onAction?.call();
                        },
                        onTap: () => Notes.hide(last.serial, true),
                        onClose: last.action == null ? null : () => Notes.hide(last.serial, true),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
