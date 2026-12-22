import 'package:flutter/widgets.dart';

/// Opens and shuts a part of the screen: its room grows and shrinks while
/// what's in it fades. (AnimatedSize drops the old child at once and then
/// shuts an empty gap.) Shut, the child isn't built.
class Fold extends StatefulWidget {
  const Fold({super.key, required this.open, required this.builder});

  final bool open;
  final WidgetBuilder builder;

  @override
  State<Fold> createState() => _FoldState();
}

class _FoldState extends State<Fold> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    value: widget.open ? 1 : 0,
  );
  late final _room = CurvedAnimation(
    parent: _c,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  @override
  void didUpdateWidget(Fold old) {
    super.didUpdateWidget(old);
    if (old.open != widget.open) widget.open ? _c.forward() : _c.reverse();
  }

  @override
  void dispose() {
    _room.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, _) => _c.isDismissed
        ? const SizedBox(width: double.infinity)
        : IgnorePointer(
            ignoring: !widget.open,
            child: SizeTransition(
              sizeFactor: _room,
              alignment: Alignment.topCenter,
              child: FadeTransition(opacity: _c, child: widget.builder(context)),
            ),
          ),
  );
}
