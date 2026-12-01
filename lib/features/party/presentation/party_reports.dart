import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/party_api.dart';
import '../application/party_data.dart';
import '../domain/party_event.dart';
import 'party_style.dart';
import 'party_viewer.dart';

/// For a host or co-host: when a guest reports a photo during the party,
/// asks what to do (remove the person, delete the photo, or keep it).
/// Wraps the party's screens; asks once per new report.
class PartyAlertListener extends ConsumerStatefulWidget {
  const PartyAlertListener({super.key, required this.event, required this.child});

  final PartyEvent event;
  final Widget child;

  @override
  ConsumerState<PartyAlertListener> createState() => _PartyAlertListenerState();
}

class _PartyAlertListenerState extends ConsumerState<PartyAlertListener> {
  /// Reports already asked about on this screen (not asked again).
  static final _asked = <String>{};
  bool _open = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  Future<void> _check() async {
    final e = widget.event;
    if (_open || !mounted || !e.role.moderates || (ref.read(partyAlertCountProvider)[e.id] ?? 0) == 0) return;
    _open = true;
    try {
      final api = ref.read(partyApiProvider);
      final list = await api.alerts(e);
      for (final a in list) {
        if (!mounted) break;
        if (_asked.contains('${e.id}/${a.photo.id}')) continue;
        _asked.add('${e.id}/${a.photo.id}');
        await showPartyAlert(context, ref, e, a);
      }
    } catch (_) {
      // (asked again with the next refresh)
    } finally {
      _open = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(partyAlertCountProvider.select((m) => m[widget.event.id] ?? 0), (_, n) {
      if (n > 0) unawaited(_check());
    });
    return widget.child;
  }
}

/// One report, for a host: who took it, the photo, and three answers.
Future<void> showPartyAlert(BuildContext context, WidgetRef ref, PartyEvent e, PartyAlert a) async {
  final name = a.photo.guestName;
  // (a co-host can't take out another co-host)
  final canRemove = !(a.guestRole == PartyRole.cohost && e.role != PartyRole.host);
  final choice = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(a.reports > 1 ? '${a.reports} guests reported a photo' : 'A guest reported a photo'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Taken by $name.${a.reports > 1 ? " It's hidden for everyone now." : ''} '
            '${canRemove ? 'Remove $name from the party?' : 'Delete it?'}',
          ),
          const SizedBox(height: 12),
          Center(
            child: SizedBox(height: 180, child: PartyPrint(photo: a.photo, cap: 600)),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, 'keep'), child: const Text('Keep it')),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: PartyStyle.danger),
          onPressed: () => Navigator.pop(c, 'delete'),
          child: const Text('Delete photo'),
        ),
        if (canRemove)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: PartyStyle.danger),
            onPressed: () => Navigator.pop(c, 'remove'),
            child: Text('Remove $name'),
          ),
      ],
    ),
  );
  if (choice == null) return; // (asked again later)
  final api = ref.read(partyApiProvider);
  String done;
  try {
    switch (choice) {
      case 'remove':
        await api.answerAlert(e, a, hide: true);
        await api.remove(e, a.guest);
        done = '$name is out of the party. The photo is hidden.';
      case 'delete':
        await api.answerAlert(e, a, hide: true);
        await api.removePhoto(e, a.photo);
        done = 'Deleted for everyone.';
      default:
        await api.answerAlert(e, a, hide: false);
        done = 'Kept. We still look at every report.';
    }
  } catch (_) {
    done = "That didn't go through. Try again.";
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    refreshPartyPhotos(ref, e.id);
  }
}
