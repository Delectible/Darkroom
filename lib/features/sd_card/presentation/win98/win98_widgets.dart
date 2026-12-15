import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

import '../../../../core/audio/sfx.dart';
import '../../../../core/device/haptics.dart';
import '../../../../core/diagnostics/perf_recorder.dart';
import 'win98_display.dart';

/// A 9x appearance scheme: the colours of 3D objects, windows, selection,
/// title bars and the desktop (Tools > Options > Themes).
class Win98Scheme {
  const Win98Scheme({
    required this.name,
    required this.face,
    required this.light,
    required this.hilight,
    required this.shadow,
    required this.dark,
    required this.ink,
    required this.window,
    required this.windowInk,
    required this.select,
    required this.selectInk,
    required this.title,
    required this.titleEnd,
    required this.titleInk,
    required this.inactiveTitle,
    required this.inactiveTitleEnd,
    required this.grayInk,
    required this.desktop,
  });

  final String name;

  /// 3D objects (buttons, bars, dialogs) and their bevel rings.
  final Color face, light, hilight, shadow, dark;

  /// Text on 3D objects.
  final Color ink;

  /// Inside windows: lists, fields; and their text.
  final Color window, windowInk;

  /// Selected items and menu highlights.
  final Color select, selectInk;
  final Color title, titleEnd, titleInk, inactiveTitle, inactiveTitleEnd;

  /// Disabled text.
  final Color grayInk;
  final Color desktop;

  static const standard = Win98Scheme(
    name: 'Standard',
    face: Color(0xFFC0C0C0),
    light: Color(0xFFDFDFDF),
    hilight: Color(0xFFFFFFFF),
    shadow: Color(0xFF808080),
    dark: Color(0xFF0A0A0A),
    ink: Color(0xFF000000),
    window: Color(0xFFFFFFFF),
    windowInk: Color(0xFF000000),
    select: Color(0xFF000080),
    selectInk: Color(0xFFFFFFFF),
    title: Color(0xFF000080),
    titleEnd: Color(0xFF1084D0),
    titleInk: Color(0xFFFFFFFF),
    inactiveTitle: Color(0xFF808080),
    inactiveTitleEnd: Color(0xFFB5B5B5),
    grayInk: Color(0xFF808080),
    desktop: Color(0xFF008080),
  );

  static const all = [
    standard,
    Win98Scheme(
      name: 'Night',
      face: Color(0xFF2E2F36),
      light: Color(0xFF3B3C44),
      hilight: Color(0xFF5A5C66),
      shadow: Color(0xFF1A1B20),
      dark: Color(0xFF050506),
      ink: Color(0xFFE4E4E8),
      window: Color(0xFF1C1D22),
      windowInk: Color(0xFFE4E4E8),
      select: Color(0xFF3F5FA8),
      selectInk: Color(0xFFFFFFFF),
      title: Color(0xFF1B2440),
      titleEnd: Color(0xFF3F5FA8),
      titleInk: Color(0xFFEDEFF6),
      inactiveTitle: Color(0xFF2A2B31),
      inactiveTitleEnd: Color(0xFF43444C),
      grayInk: Color(0xFF7C7E88),
      desktop: Color(0xFF0D1626),
    ),
    Win98Scheme(
      name: 'Rainy Day',
      face: Color(0xFF8BA0B5),
      light: Color(0xFFA9BACB),
      hilight: Color(0xFFD7E1EB),
      shadow: Color(0xFF55687C),
      dark: Color(0xFF1A2430),
      ink: Color(0xFF000000),
      window: Color(0xFFFFFFFF),
      windowInk: Color(0xFF000000),
      select: Color(0xFF4F6D8C),
      selectInk: Color(0xFFFFFFFF),
      title: Color(0xFF4F6D8C),
      titleEnd: Color(0xFF9DB6CE),
      titleInk: Color(0xFFFFFFFF),
      inactiveTitle: Color(0xFF7E8A96),
      inactiveTitleEnd: Color(0xFFB7C0C9),
      grayInk: Color(0xFF55687C),
      desktop: Color(0xFF3A5068),
    ),
    Win98Scheme(
      name: 'Desert',
      face: Color(0xFFD5CCBB),
      light: Color(0xFFE6DFD2),
      hilight: Color(0xFFFAF6EE),
      shadow: Color(0xFFA29475),
      dark: Color(0xFF3B3324),
      ink: Color(0xFF000000),
      window: Color(0xFFFFFBF2),
      windowInk: Color(0xFF000000),
      select: Color(0xFF008080),
      selectInk: Color(0xFFFFFFFF),
      title: Color(0xFF008080),
      titleEnd: Color(0xFF4DB3B3),
      titleInk: Color(0xFFFFFFFF),
      inactiveTitle: Color(0xFFA29475),
      inactiveTitleEnd: Color(0xFFCBBFA6),
      grayInk: Color(0xFFA29475),
      desktop: Color(0xFFA28D68),
    ),
    Win98Scheme(
      name: 'Spruce',
      face: Color(0xFFA2C8A9),
      light: Color(0xFFBDD9C2),
      hilight: Color(0xFFE3F0E5),
      shadow: Color(0xFF5E8566),
      dark: Color(0xFF15281A),
      ink: Color(0xFF000000),
      window: Color(0xFFFFFFFF),
      windowInk: Color(0xFF000000),
      select: Color(0xFF2F5E3A),
      selectInk: Color(0xFFFFFFFF),
      title: Color(0xFF2F5E3A),
      titleEnd: Color(0xFF6FA57A),
      titleInk: Color(0xFFFFFFFF),
      inactiveTitle: Color(0xFF6E8873),
      inactiveTitleEnd: Color(0xFFA9BEAD),
      grayInk: Color(0xFF5E8566),
      desktop: Color(0xFF24452C),
    ),
    Win98Scheme(
      name: 'Lilac',
      face: Color(0xFFC3B4D9),
      light: Color(0xFFD7CCE7),
      hilight: Color(0xFFF1ECF8),
      shadow: Color(0xFF7D6A9C),
      dark: Color(0xFF241A33),
      ink: Color(0xFF000000),
      window: Color(0xFFFFFFFF),
      windowInk: Color(0xFF000000),
      select: Color(0xFF5B4689),
      selectInk: Color(0xFFFFFFFF),
      title: Color(0xFF5B4689),
      titleEnd: Color(0xFFA48BD0),
      titleInk: Color(0xFFFFFFFF),
      inactiveTitle: Color(0xFF8A8098),
      inactiveTitleEnd: Color(0xFFC0B8CC),
      grayInk: Color(0xFF7D6A9C),
      desktop: Color(0xFF574A78),
    ),
    Win98Scheme(
      name: 'Pumpkin',
      face: Color(0xFFDDB87A),
      light: Color(0xFFEACE9E),
      hilight: Color(0xFFFBEFD6),
      shadow: Color(0xFFA2793A),
      dark: Color(0xFF3A260A),
      ink: Color(0xFF000000),
      window: Color(0xFFFFFDF6),
      windowInk: Color(0xFF000000),
      select: Color(0xFF7A2E0E),
      selectInk: Color(0xFFFFFFFF),
      title: Color(0xFF7A2E0E),
      titleEnd: Color(0xFFD0702A),
      titleInk: Color(0xFFFFFFFF),
      inactiveTitle: Color(0xFF9C8460),
      inactiveTitleEnd: Color(0xFFC9B48F),
      grayInk: Color(0xFFA2793A),
      desktop: Color(0xFF3B2A1A),
    ),
  ];

  static Win98Scheme byName(String? name) => all.firstWhere((s) => s.name == name, orElse: () => standard);
}

/// The system palette, from the current [Win98Scheme] ([W98.scheme]).
class W98 {
  const W98._();

  /// The scheme in use; set through [W98.apply] so open screens repaint.
  static Win98Scheme scheme = Win98Scheme.standard;

  /// Switches scheme and restyles everything on screen: every element
  /// rebuilds and repaints once (const widgets and painters included, and
  /// the colours screens hand down from above their [Win98Scale]).
  static void apply(Win98Scheme s) {
    if (identical(s, scheme)) return;
    scheme = s;
    void visit(Element e) {
      e.markNeedsBuild();
      if (e is RenderObjectElement) e.renderObject.markNeedsPaint();
      e.visitChildren(visit);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(visit);
  }

  static Color get face => scheme.face;
  static Color get light => scheme.light;

  /// The bevel's bright ring (white in the standard scheme).
  static Color get white => scheme.hilight;
  static Color get shadow => scheme.shadow;
  static Color get dark => scheme.dark;
  static Color get navy => scheme.select;
  static Color get titleEnd => scheme.titleEnd;
  static Color get desktop => scheme.desktop;
  static Color get inactiveTitle => scheme.inactiveTitle;
  static Color get inactiveTitleEnd => scheme.inactiveTitleEnd;

  /// Text on 3D objects, inside windows, selected.
  static Color get ink => scheme.ink;
  static Color get window => scheme.window;
  static Color get windowInk => scheme.windowInk;
  static Color get selectInk => scheme.selectInk;

  static TextStyle get text => TextStyle(
    fontFamily: 'W98',
    fontSize: 12,
    color: scheme.ink,
    fontWeight: FontWeight.w400,
    height: 1.2,
    letterSpacing: 0,
    decoration: TextDecoration.none,
  );

  static TextStyle get disabledText => TextStyle(
    fontFamily: 'W98',
    fontSize: 12,
    color: scheme.grayInk,
    height: 1.2,
    decoration: TextDecoration.none,
    shadows: [Shadow(color: scheme.hilight, offset: const Offset(1, 1))],
  );
}

enum BevelStyle { raised, pressed, window, sunken, shallow }

/// Two-ring 3D border exactly like the 9x control frames.
/// Draws a Win98 screen, dialog or menu uniformly larger, so the 9x look
/// keeps its exact proportions but is comfortable to touch: the subtree lays
/// out on a smaller virtual screen and is scaled up to fill the real one
/// (text and pixel art stay sharp; hit testing follows the scale).
class Win98Scale extends StatelessWidget {
  const Win98Scale({super.key, required this.child});

  /// Portrait at 800 x 600: 1.3x so the pixel UI is easy to hit.
  static const factor = 1.3;

  /// The factor on a [s] screen at the monitor's resolution: upright 1.3x
  /// at 800 x 600 (bigger at 640, smaller at 1024); sideways 1:1, scaled
  /// down on shorter phones so the layout always has 420 dp of height
  /// (the tallest dialogs need it).
  static double factorFor(Size s) => Win98Display.current.value.scaleFor(s);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return ValueListenableBuilder<Win98Display>(
      valueListenable: Win98Display.current,
      builder: (context, display, _) => LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth.isFinite ? box.maxWidth : mq.size.width;
          final h = box.maxHeight.isFinite ? box.maxHeight : mq.size.height;
          final factor = display.scaleFor(mq.size);
          return SizedBox(
            width: w,
            height: h,
            child: FittedBox(
              fit: BoxFit.fill,
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: w / factor,
                height: h / factor,
                child: MediaQuery(
                  data: mq.copyWith(
                    size: mq.size / factor,
                    padding: mq.padding / factor,
                    viewPadding: mq.viewPadding / factor,
                    viewInsets: mq.viewInsets / factor,
                    systemGestureInsets: mq.systemGestureInsets / factor,
                    // A fixed pixel-font desktop: its own uniform scale
                    // only (and Large fonts).
                    textScaler: display.largeFonts
                        ? const TextScaler.linear(Win98Display.fontScale)
                        : TextScaler.noScaling,
                  ),
                  // Anything without its own style still gets the pixel font.
                  child: DefaultTextStyle.merge(
                    style: const TextStyle(fontFamily: 'W98'),
                    child: child,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _BevelPainter extends CustomPainter {
  const _BevelPainter(this.style);

  final BevelStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    final (outerTL, outerBR, innerTL, innerBR) = switch (style) {
      BevelStyle.raised => (W98.white, W98.dark, W98.light, W98.shadow),
      BevelStyle.pressed => (W98.dark, W98.white, W98.shadow, W98.light),
      BevelStyle.window => (W98.light, W98.dark, W98.white, W98.shadow),
      BevelStyle.sunken => (W98.shadow, W98.white, W98.dark, W98.light),
      BevelStyle.shallow => (W98.shadow, W98.white, null, null),
    };
    void ring(double inset, Color tl, Color br) {
      final r = Rect.fromLTWH(inset, inset, size.width - inset * 2, size.height - inset * 2);
      final p = Paint()..strokeWidth = 1;
      p.color = tl;
      canvas.drawLine(r.topLeft + const Offset(0, 0.5), r.topRight + const Offset(-1, 0.5), p);
      canvas.drawLine(r.topLeft + const Offset(0.5, 0), r.bottomLeft + const Offset(0.5, -1), p);
      p.color = br;
      canvas.drawLine(r.bottomLeft + const Offset(0, -0.5), r.bottomRight + const Offset(0, -0.5), p);
      canvas.drawLine(r.topRight + const Offset(-0.5, 0), r.bottomRight + const Offset(-0.5, 0), p);
    }

    ring(0, outerTL, outerBR);
    if (innerTL != null && innerBR != null) ring(1, innerTL, innerBR);
  }

  @override
  bool shouldRepaint(_BevelPainter old) => old.style != style;
}

class Win98Bevel extends StatelessWidget {
  const Win98Bevel({
    super.key,
    required this.child,
    this.style = BevelStyle.raised,
    this.color,
    this.padding = const EdgeInsets.all(2),
  });

  final Widget child;
  final BevelStyle style;

  /// Fill; the scheme's face colour by default.
  final Color? color;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      foregroundPainter: _BevelPainter(style),
      child: ColoredBox(
        color: color ?? W98.face,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class Win98Button extends StatefulWidget {
  const Win98Button({
    super.key,
    required this.child,
    this.onPressed,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    this.toggled = false,
    this.minWidth = 0,
  });

  final Widget child;
  final VoidCallback? onPressed;
  final EdgeInsets padding;
  final bool toggled;
  final double minWidth;

  @override
  State<Win98Button> createState() => _Win98ButtonState();
}

class _Win98ButtonState extends State<Win98Button> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final pressed = (_down && enabled) || widget.toggled;
    return Semantics(
      button: true,
      enabled: enabled,
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: enabled
            ? (_) {
                setState(() => _down = false);
                Haptics.cue('w98.click', sound: Sfx.w98Click);
                widget.onPressed!();
              }
            : null,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: widget.minWidth),
          child: Win98Bevel(
            style: pressed ? BevelStyle.pressed : BevelStyle.raised,
            // (pressed, the face shifts a pixel; the button keeps its size, so
            // nothing round it moves)
            padding:
                widget.padding +
                (pressed
                    ? const EdgeInsets.only(left: 1, top: 1)
                    : const EdgeInsets.only(right: 1, bottom: 1)),
            child: DefaultTextStyle(
              style: enabled ? W98.text : W98.disabledText,
              textAlign: TextAlign.center,
              child: Opacity(
                opacity: enabled ? 1 : 0.55,
                child: Center(widthFactor: 1, heightFactor: 1, child: widget.child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small square caption button (_ □ X).
class Win98CaptionButton extends StatelessWidget {
  const Win98CaptionButton({super.key, required this.glyph, this.onPressed});

  final String glyph;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    // The button looks 18x16 like the real one, but the touch target is the
    // whole slot around it.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        Haptics.cue('w98.click', sound: Sfx.w98Click);
        (onPressed ?? () {})();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
        child: SizedBox(
          width: 18,
          height: 16,
          child: Win98Button(
            onPressed: onPressed ?? () {},
            padding: EdgeInsets.zero,
            child: switch (glyph) {
              '_' => const Win98GlyphView(Win98Glyph.minimize, dot: 1.2),
              '□' => const Win98GlyphView(Win98Glyph.maximize, dot: 1.1),
              '×' => const Win98GlyphView(Win98Glyph.close, dot: 1.2),
              _ => Text(glyph, style: W98.text.copyWith(fontSize: 11, height: 1)),
            },
          ),
        ),
      ),
    );
  }
}

class Win98TitleBar extends StatelessWidget {
  const Win98TitleBar({super.key, required this.title, this.icon, this.onClose, this.active = true});

  final String title;
  final Widget? icon;
  final VoidCallback? onClose;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: active ? [W98.scheme.title, W98.titleEnd] : [W98.inactiveTitle, W98.inactiveTitleEnd],
        ),
      ),
      child: Row(
        children: [
          if (icon != null) ...[SizedBox(width: 16, height: 16, child: icon), const SizedBox(width: 4)],
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: W98.text.copyWith(color: W98.scheme.titleInk, fontWeight: FontWeight.w700),
            ),
          ),
          const Win98CaptionButton(glyph: '_'),
          const Win98CaptionButton(glyph: '□'),
          const SizedBox(width: 2),
          Win98CaptionButton(glyph: '×', onPressed: onClose),
        ],
      ),
    );
  }
}

class Win98Window extends StatelessWidget {
  const Win98Window({super.key, required this.title, required this.child, this.icon, this.onClose});

  final String title;
  final Widget child;
  final Widget? icon;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return Win98Bevel(
      style: BevelStyle.window,
      padding: const EdgeInsets.all(3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Win98TitleBar(title: title, icon: icon, onClose: onClose),
          const SizedBox(height: 2),
          Expanded(child: child),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Menus
// ---------------------------------------------------------------------------

class Win98MenuItem {
  const Win98MenuItem(this.label, {this.onSelected, this.checked = false, this.radio = false})
    : separator = false,
      children = null;

  /// "Filters >": opens a second menu of [children] in its place.
  const Win98MenuItem.cascade(String label, List<Win98MenuItem> this.children)
    : label = '$label >',
      onSelected = null,
      checked = false,
      radio = false,
      separator = false;

  const Win98MenuItem.separator()
    : label = '',
      onSelected = null,
      checked = false,
      radio = false,
      separator = true,
      children = null;

  final String label;
  final VoidCallback? onSelected;
  final bool checked;

  /// Radio-style bullet instead of a check mark.
  final bool radio;
  final bool separator;

  /// A cascade's own items.
  final List<Win98MenuItem>? children;
}

/// Opens a drop-down menu under [anchor]. [siblings] are the other titles
/// of the same menu bar: touching one while this menu is open switches
/// straight to it ([onSwitch] gets its index), like the real thing, instead
/// of needing one tap to close and another to open.
Future<void> showWin98Menu(
  BuildContext anchor,
  List<Win98MenuItem> items, {
  List<GlobalKey> siblings = const [],
  ValueChanged<int>? onSwitch,
}) async {
  PerfRecorder.mark('win98 menu', hold: const Duration(milliseconds: 600));
  final box = anchor.findRenderObject()! as RenderBox;
  // In the navigator's own frame (the UI may be turned to landscape).
  final frame = Navigator.of(anchor).overlay?.context.findRenderObject() as RenderBox?;
  final topLeft = box.localToGlobal(Offset(0, box.size.height), ancestor: frame);
  final f = Win98Scale.factorFor(MediaQuery.sizeOf(anchor));
  final picked = await showGeneralDialog<Object>(
    context: anchor,
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    transitionDuration: Duration.zero,
    pageBuilder: (context, _, _) => Stack(
      children: [
        // Our own barrier: closes the menu, or hands over to another title.
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) {
              for (var i = 0; i < siblings.length; i++) {
                final r = siblings[i].currentContext?.findRenderObject();
                if (r is RenderBox && r.attached) {
                  if ((Offset.zero & r.size).contains(r.globalToLocal(d.globalPosition))) {
                    Navigator.of(context).pop(i);
                    return;
                  }
                }
              }
              Navigator.of(context).pop();
            },
          ),
        ),
        Win98Scale(
          child: Builder(
            builder: (context) {
              // Anchor is in real screen pixels; the menu lays out scaled,
              // and is moved in from an edge it would run past.
              return CustomSingleChildLayout(
                delegate: _MenuPlace(topLeft / f),
                child: Win98Glass(child: _MenuPanel(items: items)),
              );
            },
          ),
        ),
      ],
    ),
  );
  if (picked is int) {
    onSwitch?.call(picked);
    return;
  }
  if (picked is Win98MenuItem && picked.children != null) {
    Haptics.cue('w98.click', sound: Sfx.w98Click);
    if (anchor.mounted) {
      await showWin98Menu(anchor, picked.children!, siblings: siblings, onSwitch: onSwitch);
    }
    return;
  }
  if (picked is Win98MenuItem) {
    if (picked.onSelected != null) Haptics.cue('w98.click', sound: Sfx.w98Click);
    picked.onSelected?.call();
  }
}

/// A menu at [at], moved left if it would run off the right of the screen.
/// It stays under its title (never up over the bar: a finger still down
/// would pick from it); one too tall for the room below scrolls.
class _MenuPlace extends SingleChildLayoutDelegate {
  const _MenuPlace(this.at);

  final Offset at;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => BoxConstraints(
    maxWidth: constraints.maxWidth,
    maxHeight: math.max(60, constraints.maxHeight - at.dy - 2),
  );

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      Offset(math.max(0, math.min(at.dx, size.width - childSize.width - 2)), at.dy);

  @override
  bool shouldRelayout(_MenuPlace old) => old.at != at;
}

class _MenuPanel extends StatefulWidget {
  const _MenuPanel({required this.items});

  final List<Win98MenuItem> items;

  @override
  State<_MenuPanel> createState() => _MenuPanelState();
}

class _MenuPanelState extends State<_MenuPanel> {
  int? _hot;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: ConstrainedBox(
        // Large fonts widen the menu with its text.
        constraints: BoxConstraints(
          minWidth: MediaQuery.textScalerOf(context).scale(170),
          maxWidth: MediaQuery.textScalerOf(context).scale(240),
        ),
        child: IntrinsicWidth(
          child: Win98Bevel(
            style: BevelStyle.window,
            padding: const EdgeInsets.all(3),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < widget.items.length; i++)
                    if (widget.items[i].separator)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 1),
                        child: Column(
                          children: [
                            Divider(height: 1, thickness: 1, color: W98.shadow),
                            Divider(height: 1, thickness: 1, color: W98.white),
                          ],
                        ),
                      )
                    else
                      GestureDetector(
                        onTapDown: (_) => setState(() => _hot = i),
                        onTapCancel: () => setState(() => _hot = null),
                        onTap: widget.items[i].onSelected == null && widget.items[i].children == null
                            ? null
                            : () => Navigator.of(context).pop(widget.items[i]),
                        child: Container(
                          color: _hot == i ? W98.navy : Colors.transparent,
                          padding: const EdgeInsets.fromLTRB(4, 8, 18, 8),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 18,
                                child: widget.items[i].checked && !widget.items[i].radio
                                    ? Center(
                                        child: Win98GlyphView(
                                          Win98Glyph.check,
                                          color: _hot == i ? W98.selectInk : W98.ink,
                                        ),
                                      )
                                    : widget.items[i].checked
                                    ? Text(
                                        '•',
                                        style: W98.text.copyWith(
                                          color: _hot == i ? W98.selectInk : W98.ink,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      )
                                    : null,
                              ),
                              Text(
                                widget.items[i].label,
                                style: widget.items[i].onSelected == null && widget.items[i].children == null
                                    ? W98.disabledText
                                    : W98.text.copyWith(color: _hot == i ? W98.selectInk : W98.ink),
                              ),
                            ],
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class Win98MenuBar extends StatefulWidget {
  const Win98MenuBar({super.key, required this.menus});

  final Map<String, List<Win98MenuItem> Function()> menus;

  @override
  State<Win98MenuBar> createState() => _Win98MenuBarState();
}

class _Win98MenuBarState extends State<Win98MenuBar> {
  final List<GlobalKey> _keys = [];
  int? _open;

  Future<void> _show(int i) async {
    final entries = widget.menus.entries.toList();
    final ctx = _keys[i].currentContext;
    if (ctx == null) return;
    Haptics.cue('w98.click', sound: Sfx.w98Click);
    setState(() => _open = i);
    int? next;
    await showWin98Menu(ctx, entries[i].value(), siblings: _keys, onSwitch: (j) => next = j == i ? null : j);
    if (!mounted) return;
    setState(() => _open = null);
    if (next != null) await _show(next!);
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.menus.entries.toList();
    while (_keys.length < entries.length) {
      _keys.add(GlobalKey());
    }
    // (all the titles always there: at 640 x 480 with large fonts they
    // shrink a little to fit, not run off the window)
    return SizedBox(
      height: 30,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < entries.length; i++)
              GestureDetector(
                key: _keys[i],
                behavior: HitTestBehavior.opaque,
                // Opens on touch-down: no waiting for the finger to lift.
                onTapDown: (_) => unawaited(_show(i)),
                child: Container(
                  height: 30,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: _MenuTitle(
                    open: _open == i,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: entries[i].key[0],
                            style: const TextStyle(decoration: TextDecoration.underline),
                          ),
                          TextSpan(text: entries[i].key.substring(1)),
                        ],
                      ),
                      style: W98.text,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A menu-bar title: sunk in while its menu is open.
class _MenuTitle extends StatelessWidget {
  const _MenuTitle({required this.open, required this.child});

  final bool open;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const pad = EdgeInsets.symmetric(horizontal: 3, vertical: 2);
    if (!open) return Padding(padding: pad + const EdgeInsets.all(1), child: child);
    return Win98Bevel(style: BevelStyle.shallow, padding: pad, child: child);
  }
}

// ---------------------------------------------------------------------------
// Tabs, progress, scrollbar, dialogs
// ---------------------------------------------------------------------------

class Win98Tab {
  const Win98Tab(this.label, {this.enabled = true, this.icon, this.dot});

  final String label;
  final bool enabled;
  final Widget? icon;

  /// A small dot in the tab's corner (something waiting there).
  final Color? dot;
}

class Win98TabStrip extends StatelessWidget {
  const Win98TabStrip({super.key, required this.tabs, required this.selected, required this.onSelect});

  final List<Win98Tab> tabs;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 26,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // Tabs shrink to share the strip (labels scale down rather than
          // running past the window edge).
          for (var i = 0; i < tabs.length; i++)
            Flexible(
              // Share by natural width: short tabs (A:, C:) don't hold space
              // the long ones need.
              flex: 4 + tabs[i].label.length,
              child: GestureDetector(
                onTap: tabs[i].enabled ? () => onSelect(i) : null,
                child: Transform.translate(
                  offset: Offset(0, i == selected ? 2 : 0),
                  child: Container(
                    height: i == selected ? 26 : 22,
                    margin: EdgeInsets.only(left: i == 0 ? 2 : 0),
                    foregroundDecoration: tabs[i].dot == null ? null : _TabDot(tabs[i].dot!),
                    child: CustomPaint(
                      painter: _TabPainter(selected: i == selected),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(5, 4, 5, 2),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (tabs[i].icon != null) ...[
                                Opacity(opacity: tabs[i].enabled ? 1 : 0.4, child: tabs[i].icon),
                                const SizedBox(width: 4),
                              ],
                              Text(tabs[i].label, style: tabs[i].enabled ? W98.text : W98.disabledText),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// [Win98Tab.dot]: a 6 px dot with a dark rim in the tab's top-right corner.
class _TabDot extends Decoration {
  const _TabDot(this.color);

  final Color color;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _TabDotPainter(color);
}

class _TabDotPainter extends BoxPainter {
  _TabDotPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size ?? Size.zero;
    final c = offset + Offset(size.width - 6, 6);
    canvas.drawCircle(c, 3.5, Paint()..color = const Color(0xFF000000));
    canvas.drawCircle(c, 2.5, Paint()..color = color);
  }
}

class _TabPainter extends CustomPainter {
  _TabPainter({required this.selected});

  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = W98.face);
    final p = Paint()..strokeWidth = 1;
    p.color = W98.white;
    canvas.drawLine(const Offset(0.5, 2), Offset(0.5, size.height), p);
    canvas.drawLine(const Offset(2, 0.5), Offset(size.width - 2, 0.5), p);
    canvas.drawLine(const Offset(0.5, 2), const Offset(2, 0.5), p);
    p.color = W98.dark;
    canvas.drawLine(Offset(size.width - 0.5, 2), Offset(size.width - 0.5, size.height), p);
    p.color = W98.shadow;
    canvas.drawLine(Offset(size.width - 1.5, 1), Offset(size.width - 1.5, size.height), p);
    if (!selected) {
      p.color = W98.white;
      canvas.drawLine(Offset(0, size.height - 0.5), Offset(size.width, size.height - 0.5), p);
    }
  }

  @override
  bool shouldRepaint(_TabPainter old) => old.selected != selected;
}

/// Segmented "blocks" progress bar.
class Win98ProgressBar extends StatelessWidget {
  const Win98ProgressBar({super.key, required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 20,
      child: Win98Bevel(
        style: BevelStyle.sunken,
        color: W98.face,
        padding: const EdgeInsets.all(3),
        child: LayoutBuilder(
          builder: (context, box) {
            const block = 9.0, gap = 2.0;
            final count = ((box.maxWidth + gap) / (block + gap)).floor();
            final lit = (count * value.clamp(0.0, 1.0)).round();
            return Row(
              children: [
                for (var i = 0; i < lit; i++)
                  Container(
                    width: block,
                    margin: const EdgeInsets.only(right: gap),
                    color: W98.navy,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Classic scrollbar: arrow buttons, dithered track, bevelled thumb.
class Win98Scrollbar extends StatefulWidget {
  const Win98Scrollbar({super.key, required this.controller, required this.child});

  final ScrollController controller;
  final Widget child;

  @override
  State<Win98Scrollbar> createState() => _Win98ScrollbarState();
}

class _Win98ScrollbarState extends State<Win98Scrollbar> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(Win98Scrollbar old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onScroll);
      widget.controller.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() => setState(() {});

  void _nudge(double by) {
    final c = widget.controller;
    if (!c.hasClients) return;
    final p = c.position;
    c.animateTo(
      (c.offset + by).clamp(p.minScrollExtent, p.maxScrollExtent),
      duration: const Duration(milliseconds: 80),
      curve: Curves.linear,
    );
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
        return false;
      },
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: widget.child),
          SizedBox(
            width: 16,
            child: Column(
              children: [
                SizedBox(
                  height: 16,
                  child: Win98Button(
                    onPressed: () => _nudge(-40),
                    padding: EdgeInsets.zero,
                    child: const _Arrow(up: true),
                  ),
                ),
                Expanded(child: _track()),
                SizedBox(
                  height: 16,
                  child: Win98Button(
                    onPressed: () => _nudge(40),
                    padding: EdgeInsets.zero,
                    child: const _Arrow(up: false),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _track() {
    return LayoutBuilder(
      builder: (context, box) {
        final c = widget.controller;
        final h = box.maxHeight;
        var thumbH = h, thumbTop = 0.0;
        var scrollable = false;
        // (switching views, the old list and the new one are both attached
        // for a frame: the newest one)
        if (c.hasClients && c.positions.last.hasContentDimensions) {
          final p = c.positions.last;
          final total = p.maxScrollExtent - p.minScrollExtent + p.viewportDimension;
          scrollable = p.maxScrollExtent > 0;
          thumbH = math.max(18, h * p.viewportDimension / total);
          final frac = p.maxScrollExtent == 0 ? 0.0 : (p.pixels / p.maxScrollExtent).clamp(0.0, 1.0);
          thumbTop = (h - thumbH) * frac;
        }
        return GestureDetector(
          onTapUp: (d) => _nudge(d.localPosition.dy < thumbTop ? -h * 0.9 : h * 0.9),
          onVerticalDragUpdate: scrollable
              ? (d) {
                  final p = c.position;
                  final perPx = p.maxScrollExtent / math.max(1, h - thumbH);
                  c.jumpTo((c.offset + d.delta.dy * perPx).clamp(p.minScrollExtent, p.maxScrollExtent));
                }
              : null,
          child: CustomPaint(
            painter: const _DitherPainter(),
            child: Stack(
              children: [
                if (scrollable)
                  Positioned(
                    top: thumbTop,
                    left: 0,
                    right: 0,
                    height: thumbH,
                    child: const Win98Bevel(child: SizedBox.expand()),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({required this.up});

  final bool up;

  @override
  Widget build(BuildContext context) => CustomPaint(size: const Size(8, 5), painter: _ArrowPainter(up));
}

class _ArrowPainter extends CustomPainter {
  _ArrowPainter(this.up);

  final bool up;

  @override
  void paint(Canvas canvas, Size size) {
    final path = up
        ? (Path()
            ..moveTo(size.width / 2, 0)
            ..lineTo(size.width, size.height)
            ..lineTo(0, size.height))
        : (Path()
            ..moveTo(0, 0)
            ..lineTo(size.width, 0)
            ..lineTo(size.width / 2, size.height));
    canvas.drawPath(path..close(), Paint()..color = W98.ink);
  }

  @override
  bool shouldRepaint(_ArrowPainter old) => old.up != up;
}

/// 50% checkerboard of the classic scrollbar track, drawn from a cached 2x2
/// image shader instead of one rect per pixel.
class _DitherPainter extends CustomPainter {
  const _DitherPainter();

  static ui.Image? _tile;
  static Win98Scheme? _tileScheme;

  static ui.Image _pattern() {
    if (_tile != null && identical(_tileScheme, W98.scheme)) return _tile!;
    _tileScheme = W98.scheme;
    final r = ui.PictureRecorder();
    final c = Canvas(r);
    c.drawRect(const Rect.fromLTWH(0, 0, 2, 2), Paint()..color = W98.white);
    final p = Paint()..color = W98.face;
    c.drawRect(const Rect.fromLTWH(0, 0, 1, 1), p);
    c.drawRect(const Rect.fromLTWH(1, 1, 1, 1), p);
    return _tile = r.endRecording().toImageSync(2, 2);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.ImageShader(
          _pattern(),
          TileMode.repeated,
          TileMode.repeated,
          Matrix4.identity().storage,
        )
        ..filterQuality = FilterQuality.none,
    );
  }

  @override
  bool shouldRepaint(_DitherPainter old) => false;
}

enum Win98MessageIcon { info, warning, error, question }

/// Modal message box. Returns the index of the pressed button.
Future<int?> showWin98MessageBox(
  BuildContext context, {
  required String title,
  required String message,
  Win98MessageIcon icon = Win98MessageIcon.info,
  List<String> buttons = const ['OK'],
  Widget Function(Win98MessageIcon)? iconBuilder,
}) {
  // Errors bong, warnings ding; questions and notes stay quiet so the
  // everyday prompts never get tiresome.
  switch (icon) {
    case Win98MessageIcon.error:
      Haptics.cue('w98.error', sound: Sfx.w98Error);
    case Win98MessageIcon.warning:
      Haptics.cue('w98.ding', sound: Sfx.w98Ding);
    case Win98MessageIcon.info || Win98MessageIcon.question:
      break;
  }
  return showGeneralDialog<int>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    transitionDuration: Duration.zero,
    pageBuilder: (context, _, _) => Win98Scale(
      child: Center(
        child: Material(
          type: MaterialType.transparency,
          child: SizedBox(
            // (in the scale's units, inside the monitor's glass)
            width: math.min(
              320,
              MediaQuery.sizeOf(context).width / Win98Scale.factorFor(MediaQuery.sizeOf(context)) - 44,
            ),
            child: Win98Glass(
              child: Win98Bevel(
                style: BevelStyle.window,
                padding: const EdgeInsets.all(3),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Win98TitleBar(title: title, onClose: () => Navigator.of(context).pop()),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (iconBuilder != null) ...[
                            SizedBox(width: 32, height: 32, child: iconBuilder(icon)),
                            const SizedBox(width: 12),
                          ],
                          Expanded(child: Text(message, style: W98.text)),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      // (wraps onto a second row when they don't fit across)
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (var i = 0; i < buttons.length; i++)
                            Win98Button(
                              minWidth: 76,
                              onPressed: () => Navigator.of(context).pop(i),
                              child: Text(buttons[i]),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Form controls & generic dialogs
// ---------------------------------------------------------------------------

/// Sunken white box with a black tick.
class Win98Checkbox extends StatelessWidget {
  const Win98Checkbox({super.key, required this.value, required this.label, this.onChanged});

  final bool value;
  final String label;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? () => onChanged!(!value) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(
              width: 13,
              height: 13,
              child: Win98Bevel(
                style: BevelStyle.sunken,
                color: enabled ? W98.window : W98.face,
                padding: EdgeInsets.zero,
                // (the window's ink: dark schemes get a light tick)
                child: value
                    ? Center(
                        child: Win98GlyphView(
                          Win98Glyph.check,
                          dot: 1.2,
                          color: enabled ? W98.windowInk : W98.shadow,
                        ),
                      )
                    : const SizedBox.expand(),
              ),
            ),
            const SizedBox(width: 6),
            Flexible(child: Text(label, style: enabled ? W98.text : W98.disabledText)),
          ],
        ),
      ),
    );
  }
}

/// Round option button.
class Win98Radio extends StatelessWidget {
  const Win98Radio({super.key, required this.selected, required this.label, this.onTap});

  final bool selected;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CustomPaint(size: const Size(12, 12), painter: _RadioPainter(selected)),
            const SizedBox(width: 6),
            // (wraps in a narrow window rather than running out of it)
            Flexible(child: Text(label, style: onTap == null ? W98.disabledText : W98.text)),
          ],
        ),
      ),
    );
  }
}

class _RadioPainter extends CustomPainter {
  _RadioPainter(this.selected);

  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    canvas.drawCircle(c, r, Paint()..color = W98.window);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final rect = Rect.fromCircle(center: c, radius: r - 0.5);
    canvas.drawArc(rect, math.pi * 0.75, math.pi, false, arc..color = W98.shadow);
    canvas.drawArc(rect, -math.pi * 0.25, math.pi, false, arc..color = W98.white);
    final inner = Rect.fromCircle(center: c, radius: r - 1.5);
    canvas.drawArc(inner, math.pi * 0.75, math.pi, false, arc..color = W98.dark);
    canvas.drawArc(inner, -math.pi * 0.25, math.pi, false, arc..color = W98.light);
    if (selected) canvas.drawCircle(c, 2, Paint()..color = W98.windowInk);
  }

  @override
  bool shouldRepaint(_RadioPainter old) => old.selected != selected;
}

/// An etched horizontal line (a grey one over a white one), as between
/// groups of controls in a Win98 dialog or menu.
class Win98Divider extends StatelessWidget {
  const Win98Divider({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(height: 1, color: W98.shadow),
      Container(height: 1, color: W98.white),
    ],
  );
}

/// Labelled etched group box ("frame" in VB terms).
class Win98GroupBox extends StatelessWidget {
  const Win98GroupBox({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
            decoration: BoxDecoration(
              border: Border.all(color: W98.shadow),
              boxShadow: [BoxShadow(color: W98.white, offset: const Offset(1, 1))],
              color: W98.face,
            ),
            child: child,
          ),
          Positioned(
            left: 8,
            top: 0,
            child: ColoredBox(
              color: W98.face,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Text(label, style: W98.text),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A modal 9x window with arbitrary content. The window "zooms" out of the
/// centre like the animated windows setting (120 ms, an outline first).
Future<T?> showWin98Window<T>(
  BuildContext context, {
  required String title,
  required Widget Function(BuildContext context) builder,
  Widget? icon,
  double width = 320,
  bool avoidKeyboard = true,
}) {
  PerfRecorder.mark('win98 window: $title', hold: const Duration(milliseconds: 800));
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 140),
    transitionBuilder: (context, a, _, child) => Win98ZoomTransition(animation: a, child: child),
    // Centred in the space above the keyboard (Run, User Profile...).
    pageBuilder: (context, _, _) => AnimatedPadding(
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      // (a big window, like a wizard, stays put: only its own small
      // dialogs move up out of the keyboard's way)
      padding: EdgeInsets.only(bottom: avoidKeyboard ? MediaQuery.viewInsetsOf(context).bottom : 0),
      child: Win98Scale(
        child: _CentredFit(
          child: Material(
            type: MaterialType.transparency,
            child: Win98Glass(
              // (measured inside the scale, and kept inside the monitor's
              // glass: sized from the phone's own width, a window ran out
              // over the bezel once scaled up)
              child: Builder(
                builder: (context) => SizedBox(
                  width: math.min(width, MediaQuery.sizeOf(context).width - 44),
                  child: Win98Bevel(
                    style: BevelStyle.window,
                    padding: const EdgeInsets.all(3),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Win98TitleBar(title: title, icon: icon, onClose: () => Navigator.of(context).pop()),
                        DefaultTextStyle(style: W98.text, child: builder(context)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Centred, and scaled down if the space left (above the keyboard, phone
/// sideways) is too short for the window.
class _CentredFit extends StatelessWidget {
  const _CentredFit({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: FittedBox(fit: BoxFit.scaleDown, child: child),
  );
}

/// The 9x "animate windows" effect. Opening: an outline grows from where it
/// was opened (the file; null = the middle), then the window appears.
/// Closing: the window itself shrinks back there and fades, the outline
/// with it (only an outline closing read as the window just vanishing).
/// The window stays built throughout (its state isn't lost mid-way).
class Win98ZoomTransition extends StatefulWidget {
  const Win98ZoomTransition({super.key, required this.animation, required this.child, this.origin});

  final Animation<double> animation;
  final Widget child;

  /// Where the window opens from (local), e.g. the file that was opened;
  /// null = the middle.
  final Offset? origin;

  @override
  State<Win98ZoomTransition> createState() => _Win98ZoomTransitionState();
}

class _Win98ZoomTransitionState extends State<Win98ZoomTransition> {
  /// Keeps the window's state as it moves between the animation's layers.
  final _key = GlobalKey();
  final _shotKey = GlobalKey();

  /// Closing: a picture of the window as it was, shrunk instead of the live
  /// window. Moving the live viewer (a full photo, the CRT over it) into a
  /// scaled, faded layer cost the first frames of the close, and on a phone
  /// the whole 220 ms went by in them: the window just vanished.
  ui.Image? _shot;

  @override
  void initState() {
    super.initState();
    widget.animation.addStatusListener(_status);
  }

  @override
  void didUpdateWidget(Win98ZoomTransition old) {
    super.didUpdateWidget(old);
    if (old.animation != widget.animation) {
      old.animation.removeStatusListener(_status);
      widget.animation.addStatusListener(_status);
    }
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_status);
    _shot?.dispose();
    super.dispose();
  }

  void _status(AnimationStatus s) {
    if (s == AnimationStatus.reverse && _shot == null) {
      try {
        final ro = _shotKey.currentContext?.findRenderObject();
        if (ro is RenderRepaintBoundary && ro.hasSize && !ro.debugNeedsPaint) {
          setState(() => _shot = ro.toImageSync(pixelRatio: MediaQuery.devicePixelRatioOf(context)));
        }
      } catch (_) {}
    } else if (s != AnimationStatus.reverse && _shot != null) {
      final old = _shot;
      setState(() => _shot = null);
      WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
    }
  }

  @override
  Widget build(BuildContext context) {
    final window = RepaintBoundary(
      key: _shotKey,
      child: KeyedSubtree(key: _key, child: widget.child),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final full = (Offset.zero & box.biggest).deflate(6);
        final o = widget.origin;
        final from = Rect.fromCenter(center: o ?? full.center, width: 36, height: 28);
        // (from the middle: the outline grows to a window's usual size)
        final outlineTo = o != null
            ? full
            : Rect.fromCenter(center: full.center, width: box.maxWidth * 0.85, height: box.maxHeight * 0.58);
        return AnimatedBuilder(
          animation: widget.animation,
          builder: (context, _) {
            final t = widget.animation.value;
            if (t >= 0.999) return window;
            final closing = widget.animation.status == AnimationStatus.reverse;
            final e = (closing ? Curves.easeIn : Curves.easeOut).transform(t);
            final outline = Positioned.fromRect(
              rect: Rect.lerp(from, outlineTo, e)!,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: W98.dark.withValues(alpha: 0.7), width: 2),
                  ),
                ),
              ),
            );
            return Stack(
              children: [
                if (closing && _shot != null) ...[
                  // (the live window kept, unseen, so its state survives a
                  // close that turns back)
                  Positioned.fill(child: Offstage(child: window)),
                  Positioned.fromRect(
                    rect: Rect.lerp(from, Offset.zero & box.biggest, e)!,
                    child: IgnorePointer(
                      child: RawImage(
                        image: _shot,
                        fit: BoxFit.fill,
                        opacity: AlwaysStoppedAnimation((t * 1.6).clamp(0.0, 1.0)),
                      ),
                    ),
                  ),
                ] else if (closing)
                  Positioned.fromRect(
                    rect: Rect.lerp(from, Offset.zero & box.biggest, e)!,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: (t * 1.6).clamp(0.0, 1.0),
                        child: FittedBox(
                          fit: BoxFit.fill,
                          child: SizedBox(width: box.maxWidth, height: box.maxHeight, child: window),
                        ),
                      ),
                    ),
                  )
                else
                  // (built but not shown until it has opened)
                  Positioned.fill(child: Offstage(child: window)),
                outline,
              ],
            );
          },
        );
      },
    );
  }
}

/// 9x trackbar: sunken groove, raised pointer thumb, tick marks underneath.
class Win98Slider extends StatelessWidget {
  const Win98Slider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    this.ticks = 10,
    this.enabled = true,
  });

  /// 0..1
  final double value;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;
  final int ticks;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    const thumbW = 11.0, thumbH = 20.0;
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final track = w - thumbW;
        double at(Offset p) => ((p.dx - thumbW / 2) / track).clamp(0.0, 1.0);
        final x = track * value.clamp(0.0, 1.0);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (d) => onChanged(at(d.localPosition)) : null,
          onTapUp: enabled ? (d) => onChangeEnd?.call(at(d.localPosition)) : null,
          onHorizontalDragUpdate: enabled ? (d) => onChanged(at(d.localPosition)) : null,
          onHorizontalDragEnd: enabled ? (_) => onChangeEnd?.call(value) : null,
          child: SizedBox(
            height: 30,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // Groove.
                Positioned(
                  left: thumbW / 2,
                  right: thumbW / 2,
                  top: 8,
                  child: SizedBox(
                    height: 4,
                    child: Win98Bevel(
                      style: BevelStyle.sunken,
                      color: W98.light,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
                // Ticks (none when 0).
                if (ticks > 0)
                  for (var i = 0; i <= ticks; i++)
                    Positioned(
                      left: thumbW / 2 + track * i / ticks,
                      top: 24,
                      child: Container(width: 1, height: 4, color: W98.dark),
                    ),
                // Pointer thumb.
                Positioned(
                  left: x,
                  top: 0,
                  child: Opacity(
                    opacity: enabled ? 1 : 0.5,
                    child: const CustomPaint(size: Size(thumbW, thumbH), painter: _TrackThumbPainter()),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The pointed trackbar thumb with its 3D edges.
class _TrackThumbPainter extends CustomPainter {
  const _TrackThumbPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, tip = h - w / 2;
    final body = Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..lineTo(w, tip)
      ..lineTo(w / 2, h)
      ..lineTo(0, tip)
      ..close();
    canvas.drawPath(body, Paint()..color = W98.face);
    final hi = Paint()
      ..color = W98.white
      ..strokeWidth = 1;
    final lo = Paint()
      ..color = W98.dark
      ..strokeWidth = 1;
    final mid = Paint()
      ..color = W98.shadow
      ..strokeWidth = 1;
    canvas.drawLine(const Offset(0.5, 0.5), Offset(w - 0.5, 0.5), hi);
    canvas.drawLine(const Offset(0.5, 0.5), Offset(0.5, tip), hi);
    canvas.drawLine(Offset(0.5, tip), Offset(w / 2, h - 0.5), hi);
    canvas.drawLine(Offset(w - 0.5, 0.5), Offset(w - 0.5, tip), lo);
    canvas.drawLine(Offset(w - 0.5, tip), Offset(w / 2, h - 0.5), lo);
    canvas.drawLine(Offset(w - 1.5, 1.5), Offset(w - 1.5, tip - 0.5), mid);
  }

  @override
  bool shouldRepaint(_TrackThumbPainter old) => false;
}

/// The little bitmap symbols 9x drew on caption buttons, menus, check boxes
/// and sort headers (the UI font has no such glyphs, and neither did the
/// real one: they were bitmaps).
enum Win98Glyph {
  minimize(['', '', '', '', '', 'XXXXXX', 'XXXXXX']),
  maximize([
    'XXXXXXXXX',
    'XXXXXXXXX',
    'X.......X',
    'X.......X',
    'X.......X',
    'X.......X',
    'X.......X',
    'XXXXXXXXX',
  ]),
  close(['XX....XX', '.XX..XX.', '..XXXX..', '...XX...', '..XXXX..', '.XX..XX.', 'XX....XX']),
  check(['......X', '.....XX', 'X...XXX', 'XX.XXX.', 'XXXXX..', '.XXX...', '..X....']),
  left(['...X', '..XX', '.XXX', 'XXXX', '.XXX', '..XX', '...X']),
  right(['X...', 'XX..', 'XXX.', 'XXXX', 'XXX.', 'XX..', 'X...']),
  up(['...X...', '..XXX..', '.XXXXX.', 'XXXXXXX']),
  down(['XXXXXXX', '.XXXXX.', '..XXX..', '...X...']);

  const Win98Glyph(this.rows);
  final List<String> rows;
}

/// Draws a [Win98Glyph] as crisp pixels, [dot] logical px per bitmap pixel.
class Win98GlyphView extends StatelessWidget {
  const Win98GlyphView(this.glyph, {super.key, this.dot = 1.4, this.color});

  final Win98Glyph glyph;
  final double dot;

  /// The scheme's text colour on 3D objects by default (light on the dark
  /// schemes, so caption buttons and arrows stay readable).
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final w = glyph.rows.fold<int>(0, (m, r) => math.max(m, r.length));
    return CustomPaint(
      size: Size(w * dot, glyph.rows.length * dot),
      painter: _GlyphPainter(glyph, dot, color ?? W98.ink),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.glyph, this.dot, this.color);

  final Win98Glyph glyph;
  final double dot;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    for (var y = 0; y < glyph.rows.length; y++) {
      final row = glyph.rows[y];
      for (var x = 0; x < row.length; x++) {
        if (row[x] == 'X') canvas.drawRect(Rect.fromLTWH(x * dot, y * dot, dot + 0.05, dot + 0.05), p);
      }
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) => old.glyph != glyph || old.dot != dot || old.color != color;
}

/// A monitor's moulded plastic (Tools > Options > Monitor).
class MonitorFinish {
  const MonitorFinish({
    required this.name,
    required this.light,
    required this.mid,
    required this.dark,
    required this.edgeLit,
    required this.edgeShade,
    required this.lipShade,
    required this.lipLit,
    required this.badge,
    this.darkIcons = true,
  });

  final String name;

  /// The plastic from top to bottom (lit from above).
  final Color light, mid, dark;

  /// The rounded outer edge, catching the light / in shade.
  final Color edgeLit, edgeShade;

  /// The lip round the recessed screen.
  final Color lipShade, lipLit;

  /// The maker's badge on the chin.
  final Color badge;

  /// Dark status-bar icons on this plastic (light ones on dark plastic).
  final bool darkIcons;

  static const beige = MonitorFinish(
    name: 'Beige',
    light: Color(0xFFEEE9DC),
    mid: Color(0xFFDCD5C4),
    dark: Color(0xFFC9C1AE),
    edgeLit: Color(0xFFFBF8EF),
    edgeShade: Color(0xFFA79F8B),
    lipShade: Color(0xFF8E8674),
    lipLit: Color(0xFFF4F0E4),
    badge: Color(0xFF9C9480),
  );

  static const all = [
    beige,
    MonitorFinish(
      name: 'Platinum',
      light: Color(0xFFF1F2F3),
      mid: Color(0xFFDADCDF),
      dark: Color(0xFFC2C5CA),
      edgeLit: Color(0xFFFFFFFF),
      edgeShade: Color(0xFF999EA6),
      lipShade: Color(0xFF7D828A),
      lipLit: Color(0xFFF7F8F9),
      badge: Color(0xFF8B9099),
    ),
    MonitorFinish(
      name: 'Graphite',
      light: Color(0xFF4C4E52),
      mid: Color(0xFF393A3D),
      dark: Color(0xFF2A2B2E),
      edgeLit: Color(0xFF6E7075),
      edgeShade: Color(0xFF19191B),
      lipShade: Color(0xFF121314),
      lipLit: Color(0xFF5C5E62),
      badge: Color(0xFF85888E),
      darkIcons: false,
    ),
    MonitorFinish(
      name: 'Ocean',
      light: Color(0xFF86CBD3),
      mid: Color(0xFF55ADB8),
      dark: Color(0xFF358C98),
      edgeLit: Color(0xFFC4EEF2),
      edgeShade: Color(0xFF226A74),
      lipShade: Color(0xFF1D5C64),
      lipLit: Color(0xFFAEE3E9),
      badge: Color(0xFF1F6069),
    ),
    MonitorFinish(
      name: 'Tangerine',
      light: Color(0xFFF5B06C),
      mid: Color(0xFFE88F41),
      dark: Color(0xFFCB7128),
      edgeLit: Color(0xFFFDD7AE),
      edgeShade: Color(0xFF9B5016),
      lipShade: Color(0xFF8A4613),
      lipLit: Color(0xFFFBD3A6),
      badge: Color(0xFF8A4613),
    ),
  ];

  static MonitorFinish byName(String? name) => all.firstWhere((f) => f.name == name, orElse: () => beige);
}
