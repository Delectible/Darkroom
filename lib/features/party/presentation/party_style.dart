import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/device/upright.dart';

import '../../cameras/domain/camera_catalog.dart';
import 'party_colors.dart';

/// Shared look for the Party Roll screens: a room lit by an amber
/// safelight. Warm near-black ground, dividers with a little amber in them,
/// and amber itself on one thing per screen (what you'd most want to do).
abstract final class PartyStyle {
  static const bg = Color(0xFF120E09);
  static const card = Color(0xFF1D170F);
  static const line = Color(0xFF30271B);
  static const ink = Color(0xFFF2EDE4);
  static const muted = Color(0xFFA89E8F);
  static const coral = Color(0xFFFF5A55);
  static const danger = Color(0xFFFF6B66);

  static const eyebrow = TextStyle(
    color: PartyColors.safelight,
    fontWeight: FontWeight.w800,
    fontSize: 11,
    letterSpacing: 1.2,
  );
  static const title = TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 28, height: 1.1);
  static const body = TextStyle(color: muted, fontSize: 14, height: 1.35);
  static const line16 = TextStyle(color: ink, fontSize: 16, height: 1.45);
  static const label = TextStyle(color: ink, fontWeight: FontWeight.w700, fontSize: 15);

  static ButtonStyle yellow = FilledButton.styleFrom(
    backgroundColor: PartyColors.safelight,
    foregroundColor: PartyColors.ink,
    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  );
  static ButtonStyle outline = OutlinedButton.styleFrom(
    foregroundColor: ink,
    side: const BorderSide(color: line),
    padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  );
  static ButtonStyle red = OutlinedButton.styleFrom(
    foregroundColor: danger,
    side: const BorderSide(color: Color(0x66FF6B66)),
    padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  );
}

/// "OPEN" / "ENDED" / "DEVELOPED": the event's state at a glance.
class PartyChip extends StatelessWidget {
  const PartyChip(this.text, {super.key, this.lit = true});

  final String text;
  final bool lit;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
    decoration: BoxDecoration(
      color: lit ? PartyColors.safelight : const Color(0x1AFFFFFF),
      borderRadius: BorderRadius.circular(999),
      border: lit ? null : Border.all(color: const Color(0x40FFFFFF)),
      boxShadow: lit ? const [BoxShadow(color: Color(0x55F2C14E), blurRadius: 14)] : null,
    ),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        color: lit ? PartyColors.ink : PartyStyle.ink,
        fontWeight: FontWeight.w800,
        fontSize: 12,
        letterSpacing: 1.6,
      ),
    ),
  );
}

/// A camera or film stock: its picture, its name centred underneath.
class PartyRollTile extends StatelessWidget {
  const PartyRollTile({super.key, required this.id, this.selected = false, this.onTap, this.boxed = true});

  final String id;
  final bool selected;
  final VoidCallback? onTap;

  /// A card round it (the pickers); bare in a row of them.
  final bool boxed;

  @override
  Widget build(BuildContext context) {
    final spec = CameraCatalog.byId(id);
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          height: 52,
          width: double.infinity,
          child: Image.asset(spec.artwork, fit: BoxFit.contain, cacheHeight: 160),
        ),
        const SizedBox(height: 6),
        Text(
          spec.name,
          maxLines: 2,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: PartyStyle.ink,
            fontWeight: FontWeight.w600,
            fontSize: 12,
            height: 1.2,
          ),
        ),
      ],
    );
    if (!boxed) return body;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        // (the selected border is a pixel wider: the padding a pixel less,
        // so the name keeps the same room and wraps the same way)
        padding: selected ? const EdgeInsets.fromLTRB(6, 10, 6, 8) : const EdgeInsets.fromLTRB(7, 11, 7, 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? PartyColors.night : PartyStyle.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? PartyColors.safelight : PartyStyle.line,
            width: selected ? 2 : 1,
          ),
        ),
        child: body,
      ),
    );
  }
}

/// Party Roll's screens come and go with a plain crossfade. They turn to
/// landscape with the phone ([UprightApp.landscape]); [name] tells one
/// apart in the stack (`settings.arguments`).
PageRoute<T> partyRoute<T>(Widget Function(BuildContext) builder, {bool opaque = true, String? name}) =>
    PageRouteBuilder<T>(
      settings: RouteSettings(name: UprightApp.landscape.name, arguments: name),
      opaque: opaque,
      transitionDuration: const Duration(milliseconds: 260),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (context, _, _) => UprightPage(child: Builder(builder: builder)),
      transitionsBuilder: (_, a, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
        child: child,
      ),
    );

/// Held sideways with room for two panes side by side.
bool partyWide(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  return s.width > s.height && s.width >= 600;
}

/// A screen's scroll padding: [base], plus whatever keeps the content in a
/// readable column on a wide screen and clear of a camera cutout at the
/// side (landscape). Upright on a phone it's [base] as it is.
EdgeInsets partyPad(BuildContext context, EdgeInsets base, {double maxWidth = 640}) {
  final mq = MediaQuery.of(context);
  final side = math.max(0.0, (mq.size.width - mq.padding.horizontal - base.horizontal - maxWidth) / 2);
  return base.copyWith(left: base.left + mq.padding.left + side, right: base.right + mq.padding.right + side);
}

/// [child] told the sides are taken care of (by [partyPad]): a ListTile in
/// it doesn't step in from the cutout a second time.
Widget partySides(BuildContext context, Widget child) =>
    MediaQuery.removePadding(context: context, removeLeft: true, removeRight: true, child: child);
