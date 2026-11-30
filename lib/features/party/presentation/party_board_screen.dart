import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../cameras/domain/camera_catalog.dart';
import '../application/party_api.dart';
import '../application/party_state.dart';
import '../domain/party_event.dart';
import 'party_colors.dart';
import 'party_event_screen.dart' show PartyStyle;

/// The photos' own album in the phone's library.
const partyAlbum = 'Darkroom Party Roll';

/// An event's shared board: everyone's photos once the reveal lets them
/// show, who shot each, by roll or just yours. Save one or all; report one
/// (hidden for you at once); hosts and co-hosts can take one off for all.
class PartyBoardScreen extends ConsumerStatefulWidget {
  const PartyBoardScreen({super.key});

  static Route<void> route() => MaterialPageRoute<void>(builder: (_) => const PartyBoardScreen());

  @override
  ConsumerState<PartyBoardScreen> createState() => _PartyBoardScreenState();
}

class _PartyBoardScreenState extends ConsumerState<PartyBoardScreen> {
  late Future<List<PartyPhoto>> _photos = _load();

  /// null = all; 'mine'; or a roll's camera id.
  String? _filter;
  bool _saving = false;

  Future<List<PartyPhoto>> _load() {
    final e = ref.read(partyProvider).active;
    return e == null ? Future.value(const []) : ref.read(partyApiProvider).photos(e);
  }

  void _reload() => setState(() => _photos = _load());

  List<PartyPhoto> _shown(List<PartyPhoto> all) => switch (_filter) {
    null => all,
    'mine' => [
      for (final p in all)
        if (p.mine) p,
    ],
    final roll => [
      for (final p in all)
        if (p.cameraId == roll) p,
    ],
  };

  Future<void> _saveAll(List<PartyPhoto> photos) async {
    setState(() => _saving = true);
    var saved = 0;
    for (final p in photos) {
      if (await savePartyPhoto(p) == null) saved++;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$saved of ${photos.length} saved to your photos ($partyAlbum)')));
  }

  @override
  Widget build(BuildContext context) {
    final e = ref.watch(partyProvider).active;
    final now = DateTime.now();
    return Scaffold(
      backgroundColor: PartyStyle.bg,
      appBar: AppBar(
        backgroundColor: PartyStyle.bg,
        foregroundColor: PartyStyle.ink,
        elevation: 0,
        title: Text(e?.name ?? 'Party Roll', style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [IconButton(tooltip: 'Refresh', onPressed: _reload, icon: const Icon(Icons.refresh))],
      ),
      body: e == null
          ? const SizedBox.shrink()
          : FutureBuilder<List<PartyPhoto>>(
              future: _photos,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator(color: PartyColors.safelight));
                }
                if (snap.hasError) {
                  return _Message(
                    text: snap.error is PartyApiException
                        ? (snap.error! as PartyApiException).message
                        : "Couldn't load the photos.",
                    action: 'Try again',
                    onAction: _reload,
                  );
                }
                final all = snap.data ?? const [];
                if (all.isEmpty) {
                  return _Message(
                    text: e.reveal == PartyReveal.morningAfter && !e.revealedAt(now)
                        ? 'The photos are face down until the reveal.'
                        : 'No photos yet.',
                    action: 'Refresh',
                    onAction: _reload,
                  );
                }
                final shown = _shown(all);
                return Column(
                  children: [
                    SizedBox(
                      height: 48,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        children: [
                          _Chip(
                            label: 'All ${all.length}',
                            on: _filter == null,
                            onTap: () => setState(() => _filter = null),
                          ),
                          for (final r in e.knownRolls)
                            _Chip(
                              label: CameraCatalog.byId(r).name,
                              on: _filter == r,
                              onTap: () => setState(() => _filter = r),
                            ),
                          _Chip(
                            label: 'Mine',
                            on: _filter == 'mine',
                            onTap: () => setState(() => _filter = 'mine'),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: shown.isEmpty
                          ? const Center(child: Text('None here.', style: PartyStyle.body))
                          : GridView.builder(
                              padding: const EdgeInsets.fromLTRB(10, 4, 10, 90),
                              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 3,
                                mainAxisSpacing: 6,
                                crossAxisSpacing: 6,
                              ),
                              itemCount: shown.length,
                              itemBuilder: (context, i) => GestureDetector(
                                onTap: () async {
                                  final changed = await Navigator.of(context).push<bool>(
                                    MaterialPageRoute(
                                      builder: (_) => _PhotoPager(photos: shown, start: i, event: e),
                                    ),
                                  );
                                  if (changed == true) _reload();
                                },
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: PartyPicture(photo: shown[i], thumb: true),
                                ),
                              ),
                            ),
                    ),
                  ],
                );
              },
            ),
      floatingActionButton: FutureBuilder<List<PartyPhoto>>(
        future: _photos,
        builder: (context, snap) {
          final list = snap.data == null ? const <PartyPhoto>[] : _shown(snap.data!);
          if (list.isEmpty) return const SizedBox.shrink();
          return FloatingActionButton.extended(
            backgroundColor: PartyColors.safelight,
            foregroundColor: PartyColors.ink,
            onPressed: _saving ? null : () => _saveAll(list),
            icon: const Icon(Icons.download),
            label: Text(_saving ? 'Saving…' : 'Save ${list.length}'),
          );
        },
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.on, required this.onTap});

  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: on,
        onSelected: (_) => onTap(),
        showCheckmark: false,
        selectedColor: PartyColors.safelight,
        backgroundColor: PartyStyle.card,
        labelStyle: TextStyle(color: on ? PartyColors.ink : PartyStyle.ink, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, required this.action, required this.onAction});

  final String text, action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, style: PartyStyle.label, textAlign: TextAlign.center),
            const SizedBox(height: 14),
            OutlinedButton(style: PartyStyle.outline, onPressed: onAction, child: Text(action)),
          ],
        ),
      ),
    );
  }
}

/// A board photo: your own shot's file, or the server's picture. (The test
/// server's guests use the bundled samples, in black and white on a black
/// and white roll.)
class PartyPicture extends StatelessWidget {
  const PartyPicture({super.key, required this.photo, this.thumb = false});

  final PartyPhoto photo;
  final bool thumb;

  @override
  Widget build(BuildContext context) {
    final fit = thumb ? BoxFit.cover : BoxFit.contain;
    final width = thumb ? 300 : null;
    Widget img;
    if (photo.path != null) {
      img = Image.file(File(photo.path!), fit: fit, cacheWidth: width, errorBuilder: (_, _, _) => _missing);
    } else if (photo.asset != null) {
      img = Image.asset(photo.asset!, fit: fit, cacheWidth: width);
      if (CameraCatalog.byId(photo.cameraId).isMono) {
        img = ColorFiltered(colorFilter: const ColorFilter.matrix(_mono), child: img);
      }
    } else if (photo.url != null) {
      img = Image.network(photo.url!, fit: fit, cacheWidth: width, errorBuilder: (_, _, _) => _missing);
    } else {
      img = _missing;
    }
    return thumb ? SizedBox.expand(child: img) : img;
  }

  static const _missing = ColoredBox(
    color: PartyStyle.card,
    child: Center(child: Icon(Icons.broken_image_outlined, color: PartyStyle.muted)),
  );

  static const _mono = <double>[
    .3, .59, .11, 0, 0, //
    .3, .59, .11, 0, 0,
    .3, .59, .11, 0, 0,
    0, 0, 0, 1, 0,
  ];
}

/// Saves [p] to the phone's photos; an error message, or null.
Future<String?> savePartyPhoto(PartyPhoto p) async {
  try {
    final ok = await Gal.hasPermission(toAlbum: true) || await Gal.requestPermission(toAlbum: true);
    if (!ok) return 'Photo library access was denied';
    var path = p.path;
    if (path == null && p.asset != null) {
      final data = await rootBundle.load(p.asset!);
      final f = File('${(await getTemporaryDirectory()).path}/party_${p.id}.jpg');
      await f.writeAsBytes(data.buffer.asUint8List());
      path = f.path;
    }
    if (path == null) return 'Not on this phone yet';
    await Gal.putImage(path, album: partyAlbum);
    return null;
  } on GalException catch (e) {
    return e.type.message;
  } catch (e) {
    return '$e';
  }
}

/// Full screen, swipe between them: who and which roll, Save, Report, and
/// Remove for hosts and co-hosts. Pops true when the board changed.
class _PhotoPager extends ConsumerStatefulWidget {
  const _PhotoPager({required this.photos, required this.start, required this.event});

  final List<PartyPhoto> photos;
  final int start;
  final PartyEvent event;

  @override
  ConsumerState<_PhotoPager> createState() => _PhotoPagerState();
}

class _PhotoPagerState extends ConsumerState<_PhotoPager> {
  late final _pages = PageController(initialPage: widget.start);
  late int _i = widget.start;
  bool _changed = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _note(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _api(Future<void> Function() f, String done) async {
    try {
      await f();
      _changed = true;
      if (mounted) {
        _note(done);
        Navigator.of(context).pop(true);
      }
    } on PartyApiException catch (e) {
      _note(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.photos[_i];
    final api = ref.read(partyApiProvider);
    final moderator = widget.event.role.moderates;
    final t = p.takenAt;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: PartyStyle.ink,
          title: Text(
            '${p.mine ? 'You' : p.guestName} · ${CameraCatalog.byId(p.cameraId).name}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: PageView.builder(
                controller: _pages,
                itemCount: widget.photos.length,
                onPageChanged: (i) => setState(() => _i = i),
                itemBuilder: (_, i) => InteractiveViewer(
                  child: Center(child: PartyPicture(photo: widget.photos[i])),
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Column(
                  children: [
                    Text(
                      '${t.hour}:${t.minute.toString().padLeft(2, '0')} · ${_i + 1} of ${widget.photos.length}',
                      style: PartyStyle.body,
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: PartyStyle.yellow,
                            icon: const Icon(Icons.download, size: 18),
                            label: const Text('Save'),
                            onPressed: () async {
                              final err = await savePartyPhoto(p);
                              if (mounted) _note(err ?? 'Saved to your photos');
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (!p.mine)
                          OutlinedButton(
                            style: PartyStyle.outline,
                            onPressed: () => _api(
                              () => api.reportPhoto(widget.event, p),
                              'Reported. It\'s hidden for you.',
                            ),
                            child: const Text('Report'),
                          ),
                        if (moderator) ...[
                          const SizedBox(width: 8),
                          OutlinedButton(
                            style: PartyStyle.outline.copyWith(
                              foregroundColor: const WidgetStatePropertyAll(Color(0xFFFF8A85)),
                            ),
                            onPressed: () =>
                                _api(() => api.removePhoto(widget.event, p), 'Removed for everyone.'),
                            child: const Text('Remove'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
