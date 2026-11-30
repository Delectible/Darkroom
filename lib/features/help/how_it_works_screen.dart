import 'package:material_ui/material_ui.dart';

import '../../core/device/upright.dart';
import '../party/presentation/party_colors.dart';
import 'gesture_demo.dart';

/// A refresher for anyone who skipped the tour: the moves, drawn, and the
/// three things worth knowing. From Settings, Darkroom 98 Help and the
/// "New here?" hint.
class HowItWorksScreen extends StatelessWidget {
  const HowItWorksScreen({super.key, this.backTo});

  /// Opened from a Party Roll invite: the event's name, on a band that leads
  /// back to it (Back and Close do the same).
  final String? backTo;

  static const _bg = Color(0xFF0E0E12);
  static const _ink = Color(0xFFF3EEE6);
  static const _muted = Color(0xFF9C978F);
  static const _accent = Color(0xFFFF5A4F);

  /// Turns with the phone, like the corkboard.
  static Route<void> route({String? backTo}) => MaterialPageRoute<void>(
    settings: UprightApp.landscape,
    builder: (_) => UprightPage(child: HowItWorksScreen(backTo: backTo)),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        foregroundColor: _ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: const Text('How it works', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      bottomNavigationBar: backTo == null ? null : _BackTo(name: backTo!),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          children: [
            const GestureGrid(ink: _ink, muted: _muted),
            if (backTo != null)
              const _Fact(
                icon: Icons.celebration_outlined,
                title: 'At a Party Roll, everyone shoots one set of rolls',
                body: 'Your shots go to the event, free, without using your own roll. Nobody sees them until the reveal. Step out any time to shoot for yourself.',
              ),
            const SizedBox(height: 18),
            const _Fact(
              icon: Icons.hourglass_bottom,
              title: 'Prints take about 5 minutes',
              body: 'They develop in the darkroom, then get pinned to the corkboard. Go make a coffee while you wait.',
            ),
            const _Fact(
              icon: Icons.photo_library_outlined,
              title: 'Nothing reaches your gallery until you Save',
              body:
                  'Tap Save on a print, or Save all on the board. Digital shots go when you move them to C:.',
            ),
            const _Fact(
              icon: Icons.wb_twilight_outlined,
              title: 'One roll a day',
              body: 'Plus one battery charge for the digital cameras, fresh every morning. Darkroom Pro lifts the limit.',
            ),
          ],
        ),
      ),
    );
  }
}

/// "Back to [name]": the way back to the Party Roll invite.
class _BackTo extends StatelessWidget {
  const _BackTo({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Material(
        color: PartyColors.safelight,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => Navigator.of(context).maybePop(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Back to $name',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: PartyColors.ink, fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                ),
                const Icon(Icons.arrow_forward, color: PartyColors.ink, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title, body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: const Color(0xFF1C1B20),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: HowItWorksScreen._accent, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: HowItWorksScreen._ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: const TextStyle(color: HowItWorksScreen._muted, fontSize: 13, height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
