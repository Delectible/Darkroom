import 'package:material_ui/material_ui.dart';

import 'party_colors.dart';
import 'party_style.dart';

/// "What are Party Rolls?": what it is and how it goes, in a few steps.
class PartyAboutScreen extends StatelessWidget {
  const PartyAboutScreen({super.key});

  static Route<void> route() => partyRoute<void>((_) => const PartyAboutScreen());

  static const _steps = [
    (
      Icons.celebration_outlined,
      'The host starts one',
      'Give it a name, say when it opens and closes, and pick up to three films or cameras. '
          'Only the host needs Darkroom Pro.',
    ),
    (
      Icons.qr_code_2,
      'Guests join',
      'Scan the host\'s QR code, open their link or type the code. Free, with no account or sign-in.',
    ),
    (
      Icons.photo_camera_outlined,
      'Everyone shoots',
      'While you\'re in, every photo you take goes to the party, with the party\'s cameras, '
          'and doesn\'t use up your own roll. Step out any time to shoot for yourself.',
    ),
    (
      Icons.wb_twilight,
      'The photos come out together',
      'They stay face down until the reveal: the morning after, or a few minutes after each one '
          'is taken, as the host chose. Then everyone sees them all, in the app or on the party\'s web page.',
    ),
    (
      Icons.push_pin_outlined,
      'Keep your favourites',
      'Save any of them to your Corkboard. The party\'s photos are kept for 30 days after the reveal.',
    ),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: PartyStyle.bg,
    appBar: AppBar(backgroundColor: PartyStyle.bg, foregroundColor: PartyStyle.ink, elevation: 0),
    body: partySides(
      context,
      ListView(
        padding: partyPad(context, const EdgeInsets.fromLTRB(20, 0, 20, 32)),
        children: [
          const Text('PARTY ROLL', style: PartyStyle.eyebrow),
          const Text('What are Party Rolls?', style: PartyStyle.title),
          const SizedBox(height: 10),
          const Text(
            'A shared camera roll for an event, like a disposable camera on every table. '
            'Everyone shoots with the same cameras, and nobody sees the photos until they all come out together.',
            style: PartyStyle.line16,
          ),
          const SizedBox(height: 24),
          const Text('How it works', style: PartyStyle.label),
          const SizedBox(height: 10),
          for (final (n, (icon, title, body)) in _steps.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: PartyStyle.card,
                      shape: BoxShape.circle,
                      border: Border.all(color: n == 0 ? PartyColors.safelight : PartyStyle.line),
                    ),
                    child: Icon(icon, size: 18, color: PartyColors.safelight),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${n + 1}. $title', style: PartyStyle.label),
                        const SizedBox(height: 3),
                        Text(body, style: PartyStyle.body),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: PartyStyle.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: PartyStyle.line),
            ),
            child: const Text(
              'Something not right? Every photo has Report and Block, and hosts can remove photos and people.',
              style: PartyStyle.body,
            ),
          ),
        ],
      ),
    ),
  );
}
