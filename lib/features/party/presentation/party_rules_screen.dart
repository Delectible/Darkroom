import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/providers.dart';
import '../../camera/application/camera_ui_state.dart' show PrefKeys;
import 'party_colors.dart';
import 'party_style.dart';

/// Before the first party this phone starts or joins: the Party Roll rules,
/// agreed to once (Apple and Google ask for terms like these before people
/// share photos with each other). True once they're agreed to.
Future<bool> agreePartyRules(BuildContext context, WidgetRef ref) async {
  final prefs = ref.read(sharedPrefsProvider);
  if (prefs.getBool(PrefKeys.partyRules) ?? false) return true;
  final ok = await Navigator.of(context).push<bool>(partyRoute<bool>((_) => const PartyRulesScreen()));
  if (ok != true) return false;
  await prefs.setBool(PrefKeys.partyRules, true);
  return true;
}

class PartyRulesScreen extends StatefulWidget {
  const PartyRulesScreen({super.key});

  @override
  State<PartyRulesScreen> createState() => _PartyRulesScreenState();
}

class _PartyRulesScreenState extends State<PartyRulesScreen> {
  bool _agreed = false;

  static const _rules = [
    (
      Icons.photo_camera_outlined,
      'Shoot people who are up for it',
      "Ask first, and don't post anyone who'd mind.",
    ),
    (Icons.block, 'Nothing nasty', 'No nudity, hate, violence, bullying or anything illegal.'),
    (
      Icons.flag_outlined,
      'See something wrong? Report it',
      'The hosts can delete photos and remove guests. We look at every report within a day and remove '
          'what breaks the rules.',
    ),
    (
      Icons.hourglass_bottom,
      'Shared for 30 days',
      "Guests and anyone with the party's link can see its photos, until 30 days after they're revealed.",
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PartyStyle.bg,
      appBar: AppBar(
        backgroundColor: PartyStyle.bg,
        foregroundColor: PartyStyle.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 28),
          children: [
            const Text('PARTY ROLL', style: PartyStyle.eyebrow),
            const SizedBox(height: 6),
            const Text('Before you join', style: PartyStyle.title),
            const SizedBox(height: 6),
            const Text(
              'Everyone at the party sees what you shoot. Keep it fun for all of them.',
              style: PartyStyle.body,
            ),
            const SizedBox(height: 14),
            for (final (i, r) in _rules.indexed)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  border: i == _rules.length - 1
                      ? null
                      : const Border(bottom: BorderSide(color: PartyStyle.line)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: PartyStyle.card,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(r.$1, size: 18, color: PartyColors.safelight),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.$2, style: PartyStyle.label),
                          const SizedBox(height: 2),
                          Text(r.$3, style: PartyStyle.body),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            Semantics(
              checked: _agreed,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _agreed = !_agreed),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: _agreed ? PartyColors.safelight : Colors.transparent,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: _agreed ? PartyColors.safelight : PartyStyle.muted,
                            width: 1.6,
                          ),
                        ),
                        child: _agreed ? const Icon(Icons.check, size: 16, color: PartyColors.ink) : null,
                      ),
                      const SizedBox(width: 12),
                      const Text(
                        'I agree to these rules',
                        style: TextStyle(color: PartyStyle.ink, fontSize: 15),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            AnimatedOpacity(
              opacity: _agreed ? 1 : 0.35,
              duration: const Duration(milliseconds: 150),
              child: SizedBox(
                height: 54,
                child: FilledButton(
                  style: PartyStyle.yellow,
                  onPressed: _agreed ? () => Navigator.of(context).pop(true) : null,
                  child: const Text(
                    "Let's party",
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: () => unawaited(
                  launchUrl(
                    Uri.parse('https://darkroomcamera.app/privacy/#party-roll'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
                child: const Text(
                  'Terms and privacy',
                  style: TextStyle(color: PartyStyle.muted, decoration: TextDecoration.underline),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
