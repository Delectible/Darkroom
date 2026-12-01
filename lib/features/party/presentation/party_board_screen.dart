import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../cameras/domain/camera_catalog.dart';
import '../application/party_api.dart';
import '../application/party_data.dart';
import '../application/party_keep.dart';
import '../application/party_state.dart';
import '../domain/party_event.dart';
import 'party_colors.dart';
import 'party_style.dart';
import 'party_text.dart';

/// The photos' own album in the phone's library.
const partyAlbum = 'Darkroom Party Roll';

/// The event's photos, laid out like the Corkboard (prints, each with its
/// own slight tilt) without the pins and cork: a dark room lit warm. Filter
/// by camera and by person (a list with search); a tap zooms the print up
/// into the viewer.
class PartyBoardScreen extends ConsumerStatefulWidget {
  const PartyBoardScreen({super.key});

  static Route<void> route() => PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 380),
    reverseTransitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (_, _, _) => const PartyBoardScreen(),
    transitionsBuilder: (_, a, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, .04),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
  );

  @override
  ConsumerState<PartyBoardScreen> createState() => _PartyBoardScreenState();
}

class _PartyBoardScreenState extends ConsumerState<PartyBoardScreen> {
  String? _stock;
  String? _person;

  @override
  Widget build(BuildContext context) {
    final e = ref.watch(partyProvider).active;
    if (e == null) return const Scaffold(backgroundColor: PartyStyle.bg);
    final photos = ref.watch(partyPhotosProvider(e.id));
    final all = photos.value ?? const <PartyPhoto>[];
    final people = {for (final p in all) p.guestName}.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final shown = [
      for (final p in all)
        if ((_stock == null || p.cameraId == _stock) && (_person == null || p.guestName == _person)) p,
    ];
    return Scaffold(
      backgroundColor: const Color(0xFF0D0B0A),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -1.1),
            radius: 1.4,
            colors: [Color(0xFF2B1D14), Color(0xFF14100D), Color(0xFF0B0908)],
            stops: [0, .55, 1],
          ),
        ),
        child: CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              backgroundColor: const Color(0xEE120E0B),
              surfaceTintColor: Colors.transparent,
              foregroundColor: PartyStyle.ink,
              expandedHeight: 118,
              flexibleSpace: FlexibleSpaceBar(
                titlePadding: const EdgeInsetsDirectional.only(start: 56, bottom: 14, end: 16),
                title: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: PartyStyle.ink,
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                      ),
                    ),
                    Text(
                      '${all.length} photos · ${people.length} ${people.length == 1 ? 'person' : 'people'}',
                      style: const TextStyle(
                        color: PartyStyle.muted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                IconButton(
                  tooltip: 'Save all to my Corkboard',
                  icon: const Icon(Icons.push_pin_outlined),
                  onPressed: shown.isEmpty ? null : () => _saveAllToCorkboard(e, shown),
                ),
              ],
            ),
            SliverToBoxAdapter(
              child: _Filters(
                event: e,
                count: all.length,
                stock: _stock,
                person: _person,
                people: people,
                onStock: (s) => setState(() => _stock = s),
                onPerson: (p) => setState(() => _person = p),
              ),
            ),
            if (photos.isLoading && all.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator(color: PartyColors.safelight)),
              )
            else if (photos.hasError && all.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _Message(
                  text: photos.error is PartyApiException
                      ? (photos.error! as PartyApiException).message
                      : "Couldn't load the photos.",
                  onRetry: () => ref.invalidate(partyPhotosProvider(e.id)),
                ),
              )
            else if (shown.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _Message(
                  text: all.isEmpty
                      ? (e.reveal == PartyReveal.morningAfter && !e.revealedAt(DateTime.now())
                            ? 'The photos are face down until ${PartyText.when(e.revealAt)}.'
                            : 'No photos yet.')
                      : 'No photos match.',
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 40),
                sliver: SliverAnimatedSwitch(
                  key: ValueKey('$_stock|$_person'),
                  sliver: SliverGrid(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 170,
                      mainAxisSpacing: 22,
                      crossAxisSpacing: 16,
                      childAspectRatio: .8,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      childCount: shown.length,
                      (context, i) => _PrintTile(
                        photo: shown[i],
                        index: i,
                        onTap: () => Navigator.of(context).push(_viewer(e, shown, i)),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Route<void> _viewer(PartyEvent e, List<PartyPhoto> list, int i) => PageRouteBuilder<void>(
    opaque: false,
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (_, _, _) => PartyPhotoViewer(event: e, photos: list, start: i),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  );

  Future<void> _saveAllToCorkboard(PartyEvent e, List<PartyPhoto> photos) async {
    final m = ScaffoldMessenger.of(context);
    m.showSnackBar(SnackBar(content: Text('Pinning ${photos.length} to your Corkboard…')));
    final n = await PartyKeep.save(ref, e, photos);
    m.hideCurrentSnackBar();
    m.showSnackBar(
      SnackBar(content: Text(n == 0 ? "They're on your Corkboard already." : '$n pinned to your Corkboard.')),
    );
  }
}

/// A sliver that fades in when its key changes (a new filter).
class SliverAnimatedSwitch extends StatefulWidget {
  const SliverAnimatedSwitch({super.key, required this.sliver});

  final Widget sliver;

  @override
  State<SliverAnimatedSwitch> createState() => _SliverAnimatedSwitchState();
}

class _SliverAnimatedSwitchState extends State<SliverAnimatedSwitch> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 260))..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SliverFadeTransition(
    opacity: CurvedAnimation(parent: _c, curve: Curves.easeOut),
    sliver: widget.sliver,
  );
}

/// The camera chips, and one for the person (a list with search).
class _Filters extends StatelessWidget {
  const _Filters({
    required this.event,
    required this.count,
    required this.stock,
    required this.person,
    required this.people,
    required this.onStock,
    required this.onPerson,
  });

  final PartyEvent event;
  final int count;
  final String? stock;
  final String? person;
  final List<String> people;
  final ValueChanged<String?> onStock;
  final ValueChanged<String?> onPerson;

  @override
  Widget build(BuildContext context) {
    Widget chip(String label, bool on, VoidCallback tap, {bool list = false}) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: tap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: on ? PartyColors.safelight : const Color(0x33000000),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: on ? PartyColors.safelight : const Color(0x33FFFFFF)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: on ? PartyColors.ink : PartyStyle.ink,
                  fontWeight: FontWeight.w600,
                  fontSize: 13.5,
                ),
              ),
              if (list) ...[
                const SizedBox(width: 6),
                Icon(Icons.sort, size: 16, color: on ? PartyColors.ink : PartyStyle.muted),
              ],
            ],
          ),
        ),
      ),
    );
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        children: [
          chip('All $count', stock == null && person == null, () {
            onStock(null);
            onPerson(null);
          }),
          if (event.knownRolls.length > 1)
            for (final r in event.knownRolls)
              chip(CameraCatalog.byId(r).name, stock == r, () => onStock(stock == r ? null : r)),
          if (people.length > 1)
            chip(person ?? 'Person', person != null, () async {
              final picked = await showPersonPicker(context, people, current: person);
              if (picked != null) onPerson(picked.isEmpty ? null : picked);
            }, list: true),
        ],
      ),
    );
  }
}

/// Everyone, A to Z, with a search; "Clear filter" on top when one is set.
/// Returns the name, '' to clear, or null when closed.
Future<String?> showPersonPicker(BuildContext context, List<String> people, {String? current}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF1B1611),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (c) => _PersonSheet(people: people, current: current),
  );
}

class _PersonSheet extends StatefulWidget {
  const _PersonSheet({required this.people, required this.current});

  final List<String> people;
  final String? current;

  @override
  State<_PersonSheet> createState() => _PersonSheetState();
}

class _PersonSheetState extends State<_PersonSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final list = [
      for (final n in widget.people)
        if (_q.isEmpty || n.toLowerCase().contains(_q.toLowerCase())) n,
    ];
    final rows = <Widget>[];
    var letter = '';
    for (final n in list) {
      final first = n.isEmpty ? '' : n.characters.first.toUpperCase();
      if (_q.isEmpty && first != letter) {
        letter = first;
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 2),
            child: Text(letter, style: PartyStyle.eyebrow.copyWith(color: PartyStyle.muted)),
          ),
        );
      }
      final on = n == widget.current;
      rows.add(
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: Text(
            n,
            style: TextStyle(
              color: on ? PartyColors.safelight : PartyStyle.ink,
              fontWeight: on ? FontWeight.w800 : null,
            ),
          ),
          trailing: on ? const Icon(Icons.check, color: PartyColors.safelight) : null,
          onTap: () => Navigator.of(context).pop(n),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .72,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: TextField(
                onChanged: (v) => setState(() => _q = v.trim()),
                style: const TextStyle(color: PartyStyle.ink, fontSize: 16),
                decoration: InputDecoration(
                  hintText: 'Search ${widget.people.length} people',
                  hintStyle: const TextStyle(color: PartyStyle.muted),
                  prefixIcon: const Icon(Icons.search, color: PartyStyle.muted),
                  filled: true,
                  fillColor: const Color(0x33000000),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 16),
                children: [
                  if (widget.current != null)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                      leading: const Icon(Icons.close, color: PartyColors.safelight),
                      title: const Text(
                        'Clear filter',
                        style: TextStyle(color: PartyColors.safelight, fontWeight: FontWeight.w700),
                      ),
                      onTap: () => Navigator.of(context).pop(''),
                    ),
                  ...rows,
                  if (list.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Nobody by that name.', style: PartyStyle.body),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A print on the board: a white border, its own slight tilt, and a soft
/// shadow; it fades up into place as it's built.
class _PrintTile extends StatelessWidget {
  const _PrintTile({required this.photo, required this.index, required this.onTap});

  final PartyPhoto photo;
  final int index;
  final VoidCallback onTap;

  /// From the photo's id: the same tilt every time, -3..3 degrees.
  static double tiltOf(String id) {
    var h = 0;
    for (final c in id.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return ((h % 600) / 100 - 3) * math.pi / 180;
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 320 + (index % 9) * 30),
      curve: Curves.easeOutCubic,
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child),
      ),
      child: GestureDetector(
        onTap: onTap,
        child: Transform.rotate(
          angle: tiltOf(photo.id),
          child: Container(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 22),
            decoration: const BoxDecoration(
              color: Color(0xFFF4F1EA),
              boxShadow: [
                BoxShadow(color: Color(0x99000000), blurRadius: 14, offset: Offset(0, 8)),
                BoxShadow(color: Color(0x33F2C14E), blurRadius: 26, spreadRadius: -12),
              ],
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: Hero(
                    tag: 'party-${photo.id}',
                    child: PartyPicture(photo: photo, thumb: true),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: -18,
                  child: Text(
                    photo.mine ? 'You' : photo.guestName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF5A5148),
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, style: PartyStyle.label, textAlign: TextAlign.center),
          if (onRetry != null) ...[
            const SizedBox(height: 14),
            OutlinedButton(style: PartyStyle.outline, onPressed: onRetry, child: const Text('Try again')),
          ],
        ],
      ),
    ),
  );
}

/// A board photo: your own shot's file, or the server's picture (the test
/// server's guests use the bundled samples, black and white on a black and
/// white roll). Small versions are decoded for the board and kept by
/// Flutter's image cache, so scrolling back is instant.
class PartyPicture extends StatelessWidget {
  const PartyPicture({super.key, required this.photo, this.thumb = false});

  final PartyPhoto photo;
  final bool thumb;

  static ImageProvider providerOf(PartyPhoto photo, {required bool thumb}) {
    final ImageProvider base = photo.path != null
        ? FileImage(File(photo.path!))
        : photo.asset != null
        ? AssetImage(photo.asset!)
        : NetworkImage((thumb ? photo.thumbUrl : null) ?? photo.url ?? '', headers: photo.headers)
              as ImageProvider;
    return thumb ? ResizeImage(base, width: 360, policy: ResizeImagePolicy.fit) : base;
  }

  @override
  Widget build(BuildContext context) {
    Widget img = Image(
      image: providerOf(photo, thumb: thumb),
      fit: thumb ? BoxFit.cover : BoxFit.contain,
      gaplessPlayback: true,
      frameBuilder: (_, child, frame, sync) => sync
          ? child
          : AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: const Duration(milliseconds: 220),
              child: child,
            ),
      errorBuilder: (_, _, _) => const ColoredBox(
        color: PartyStyle.card,
        child: Center(child: Icon(Icons.broken_image_outlined, color: PartyStyle.muted)),
      ),
    );
    if (photo.asset != null && CameraCatalog.byId(photo.cameraId).isMono) {
      img = ColorFiltered(colorFilter: const ColorFilter.matrix(_mono), child: img);
    }
    return thumb ? SizedBox.expand(child: img) : img;
  }

  static const _mono = <double>[
    .3, .59, .11, 0, 0, //
    .3, .59, .11, 0, 0,
    .3, .59, .11, 0, 0,
    0, 0, 0, 1, 0,
  ];
}

/// The bytes of [p] in a file (for Share and the photo library).
Future<String?> _fileOf(PartyPhoto p) async {
  if (p.path != null) return p.path;
  final tmp = await getTemporaryDirectory();
  final f = File('${tmp.path}/party_${p.id}.jpg');
  if (f.existsSync()) return f.path;
  if (p.asset != null) {
    await f.writeAsBytes((await rootBundle.load(p.asset!)).buffer.asUint8List());
    return f.path;
  }
  if (p.url != null) {
    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse(p.url!));
      p.headers?.forEach(req.headers.set);
      final res = await req.close();
      await res.pipe(f.openWrite());
      return f.path;
    } finally {
      client.close();
    }
  }
  return null;
}

/// Saves [p] to the phone's photos; an error message, or null.
Future<String?> savePartyPhoto(PartyPhoto p) async {
  try {
    final ok = await Gal.hasPermission(toAlbum: true) || await Gal.requestPermission(toAlbum: true);
    if (!ok) return 'Photo library access was denied';
    final path = await _fileOf(p);
    if (path == null) return 'Not on this phone yet';
    await Gal.putImage(path, album: partyAlbum);
    return null;
  } on GalException catch (e) {
    return e.type.message;
  } catch (e) {
    return '$e';
  }
}

/// Full screen: the print zooms up from the board, swipe between them,
/// pinch to zoom in. Save to my Corkboard, Share, Download; the bin for the
/// host and co-hosts, Report for everyone else.
class PartyPhotoViewer extends ConsumerStatefulWidget {
  const PartyPhotoViewer({super.key, required this.event, required this.photos, required this.start});

  final PartyEvent event;
  final List<PartyPhoto> photos;
  final int start;

  @override
  ConsumerState<PartyPhotoViewer> createState() => _PartyPhotoViewerState();
}

class _PartyPhotoViewerState extends ConsumerState<PartyPhotoViewer> {
  late final _pages = PageController(initialPage: widget.start);
  late int _i = widget.start;
  bool _chrome = true;
  bool _zoomed = false;
  final _pinned = <String>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _warm(_i);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// The neighbours, decoded before they're swiped to.
  void _warm(int i) {
    for (final j in [i - 1, i + 1]) {
      if (j < 0 || j >= widget.photos.length) continue;
      unawaited(precacheImage(PartyPicture.providerOf(widget.photos[j], thumb: false), context));
    }
  }

  void _note(String text) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 3)));

  @override
  Widget build(BuildContext context) {
    final p = widget.photos[_i];
    final moderator = widget.event.role.moderates;
    final api = ref.read(partyApiProvider);
    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: .96),
      body: Stack(
        children: [
          PageView.builder(
            controller: _pages,
            physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
            itemCount: widget.photos.length,
            onPageChanged: (i) {
              setState(() => _i = i);
              _warm(i);
            },
            itemBuilder: (_, i) => GestureDetector(
              onTap: () => setState(() => _chrome = !_chrome),
              child: InteractiveViewer(
                maxScale: 5,
                onInteractionUpdate: (d) {
                  final z = d.scale > 1.02;
                  if (z != _zoomed) setState(() => _zoomed = z);
                },
                onInteractionEnd: (_) {},
                child: Center(
                  child: Hero(
                    tag: 'party-${widget.photos[i].id}',
                    child: PartyPicture(photo: widget.photos[i]),
                  ),
                ),
              ),
            ),
          ),
          AnimatedOpacity(
            opacity: _chrome ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: IgnorePointer(
              ignoring: !_chrome,
              child: Column(
                children: [
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xCC000000), Color(0x00000000)],
                      ),
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: Row(
                        children: [
                          const BackButton(color: Colors.white),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.mine ? 'You' : p.guestName,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 16,
                                  ),
                                ),
                                Text(
                                  '${CameraCatalog.byId(p.cameraId).name} · ${PartyText.clock(p.takenAt)}',
                                  style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 16),
                            child: Text(
                              '${_i + 1} / ${widget.photos.length}',
                              style: const TextStyle(color: Colors.white60, fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(),
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [Color(0xCC000000), Color(0x00000000)],
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 18, 12, 12),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            _Round(
                              icon: _pinned.contains(p.id) ? Icons.check : Icons.push_pin_outlined,
                              label: _pinned.contains(p.id) ? 'On Corkboard' : 'Save to\nmy Corkboard',
                              primary: !_pinned.contains(p.id),
                              onTap: () async {
                                if (_pinned.contains(p.id)) return;
                                setState(() => _pinned.add(p.id));
                                final n = await PartyKeep.save(ref, widget.event, [p]);
                                if (mounted && n == 0 && !await PartyKeep.has(ref, p)) {
                                  setState(() => _pinned.remove(p.id));
                                  _note("Couldn't pin it. Try again.");
                                }
                              },
                            ),
                            _Round(
                              icon: Icons.ios_share,
                              label: 'Share',
                              onTap: () async {
                                final path = await _fileOf(p);
                                if (path != null) {
                                  await SharePlus.instance.share(ShareParams(files: [XFile(path)]));
                                }
                              },
                            ),
                            _Round(
                              icon: Icons.download,
                              label: 'Download',
                              onTap: () async {
                                final err = await savePartyPhoto(p);
                                if (mounted) _note(err ?? 'Saved to your photos');
                              },
                            ),
                            if (moderator)
                              _Round(
                                icon: Icons.delete_outline,
                                label: 'Delete',
                                onTap: () => _confirmThen(
                                  'Delete this photo?',
                                  "It's taken off the Party Roll for everyone.",
                                  'Delete',
                                  () => api.removePhoto(widget.event, p),
                                  'Deleted for everyone.',
                                ),
                              )
                            else
                              _Round(
                                icon: Icons.flag_outlined,
                                label: 'Report',
                                onTap: () => _confirmThen(
                                  'Report this photo?',
                                  "It's hidden for you straight away and sent to us to look at.",
                                  'Report',
                                  () => api.reportPhoto(widget.event, p),
                                  "Reported. It's hidden for you.",
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmThen(
    String title,
    String body,
    String yes,
    Future<void> Function() action,
    String done,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: PartyStyle.danger),
            onPressed: () => Navigator.pop(c, true),
            child: Text(yes),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    // (gone from the screen at once; back with a note if it fails)
    final nav = Navigator.of(context);
    nav.pop();
    _note(done);
    try {
      await action().timeout(const Duration(seconds: 15));
    } catch (_) {
      _note('That didn\'t go through. Try again.');
    }
    ref.invalidate(partyPhotosProvider(widget.event.id));
  }
}

class _Round extends StatelessWidget {
  const _Round({required this.icon, required this.label, this.onTap, this.primary = false});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    child: SizedBox(
      width: 78,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: primary ? PartyColors.safelight : const Color(0x26FFFFFF),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: primary ? PartyColors.ink : Colors.white, size: 23),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 11.5, height: 1.2),
          ),
        ],
      ),
    ),
  );
}
