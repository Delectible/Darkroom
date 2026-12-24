import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/diagnostics/perf_recorder.dart';

import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/db/media_repository.dart';
import '../../cameras/domain/camera_catalog.dart';
import '../application/party_api.dart';
import '../application/party_data.dart';
import '../application/party_http.dart';
import '../application/party_keep.dart';
import '../application/party_state.dart';
import '../domain/party_event.dart';
import 'party_colors.dart';
import 'party_reports.dart';
import 'party_style.dart';
import 'party_wait.dart';
import 'party_text.dart';
import 'party_viewer.dart';
import '../../../core/device/haptics.dart';

/// The photos' own album in the phone's library.
const partyAlbum = 'Darkroom Party Roll';

/// The event's photos, laid out like the Corkboard (prints, each with its
/// own slight tilt) without the pins and cork: a dark room lit warm. Filter
/// by camera and by person (a list with search); a tap zooms the print up
/// into the viewer.
class PartyBoardScreen extends ConsumerStatefulWidget {
  const PartyBoardScreen({super.key});

  static Route<void> route() => partyRoute<void>((_) => const PartyBoardScreen());

  @override
  ConsumerState<PartyBoardScreen> createState() => _PartyBoardScreenState();
}

class _PartyBoardScreenState extends ConsumerState<PartyBoardScreen> {
  String? _stock;
  String? _person;

  @override
  void initState() {
    super.initState();
    PerfRecorder.event('screen: party board');
    // (opened after a while: what's new, at once)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final e = ref.read(partyProvider).active;
      if (mounted && e != null) freshenPartyPhotos(ref, e.id);
    });
  }

  Future<void> _refresh(PartyEvent e) async {
    refreshPartyPhotos(ref, e.id);
    try {
      await ref.read(partyPhotosProvider(e.id).future);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final e = ref.watch(partyProvider).active;
    // (no party selected: never a blank screen without a way back)
    if (e == null) {
      return Scaffold(
        backgroundColor: PartyStyle.bg,
        appBar: AppBar(backgroundColor: PartyStyle.bg, foregroundColor: PartyStyle.ink, elevation: 0),
      );
    }
    final photos = ref.watch(partyPhotosProvider(e.id));
    final all = photos.value ?? const <PartyPhoto>[];
    final people = {for (final p in all) p.guestName}.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final counts = <String, int>{};
    for (final p in all) {
      counts[p.cameraId] = (counts[p.cameraId] ?? 0) + 1;
    }
    // Taken but not out yet (instant: still developing): face-down prints
    // at the end of the board, this phone's own with the time they're due.
    final mineDeveloping = e.reveal == PartyReveal.instant
        ? (ref.watch(partyDevelopingProvider(e.id)).value ?? const <MediaItem>[])
        : const <MediaItem>[];
    final unseen = e.reveal == PartyReveal.instant && _stock == null && _person == null
        ? math.max(e.shots - all.length, mineDeveloping.length)
        : 0;
    final waiting = <DateTime?>[
      for (var i = 0; i < unseen; i++) i < mineDeveloping.length ? mineDeveloping[i].readyAt : null,
    ];
    final shown = [
      for (final p in all)
        if ((_stock == null || p.cameraId == _stock) && (_person == null || p.guestName == _person)) p,
    ];
    return PartyAlertListener(
      event: e,
      child: Scaffold(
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
          child: RefreshIndicator(
            color: PartyColors.safelight,
            onRefresh: () => _refresh(e),
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                // The name beside the back arrow, its line underneath; Pin all on
                // the right.
                SliverAppBar(
                  pinned: true,
                  backgroundColor: const Color(0xEE120E0B),
                  surfaceTintColor: Colors.transparent,
                  foregroundColor: PartyStyle.ink,
                  titleSpacing: 0,
                  toolbarHeight: 64,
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
                        '${all.length} photos${waiting.isEmpty ? '' : ' · ${waiting.length} developing'} · '
                        '${people.length} ${people.length == 1 ? 'person' : 'people'}',
                        style: const TextStyle(
                          color: PartyStyle.muted,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  actions: [
                    IconButton(
                      tooltip: 'Refresh',
                      icon: photos.isLoading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: PartyStyle.ink),
                            )
                          : const Icon(Icons.refresh),
                      onPressed: photos.isLoading ? null : () => unawaited(_refresh(e)),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: PartyColors.safelight),
                        icon: const Icon(Icons.push_pin_outlined, size: 18),
                        label: Text(_stock == null && _person == null ? 'Save all' : 'Save these'),
                        onPressed: shown.isEmpty ? null : () => _saveAllToCorkboard(e, shown),
                      ),
                    ),
                  ],
                ),
                SliverSafeArea(
                  top: false,
                  bottom: false,
                  sliver: SliverToBoxAdapter(
                    child: _Filters(
                      rolls: e.knownRolls,
                      counts: counts,
                      stock: _stock,
                      person: _person,
                      people: people,
                      onStock: (s) => setState(() => _stock = s),
                      onPerson: (p) => setState(() => _person = p),
                    ),
                  ),
                ),
                // (a spinner only before the first answer: a refresh keeps what's
                // showing, so nothing blinks)
                if (!photos.hasValue && !photos.hasError)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: PartyWait(
                      screen: 'party board',
                      kinds: ['photo list'],
                      local: 'Getting the photos ready on this phone…',
                    ),
                  )
                else if (photos.hasError && all.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _Message(
                      text: photos.error is PartyApiException
                          ? (photos.error! as PartyApiException).message
                          : "Couldn't load the photos.",
                      onRetry: () => unawaited(_refresh(e)),
                    ),
                  )
                else if (shown.isEmpty && waiting.isEmpty)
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
                    // (clear of the camera cutout held sideways)
                    padding: partyPad(
                      context,
                      const EdgeInsets.fromLTRB(18, 10, 18, 40),
                      maxWidth: double.infinity,
                    ),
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
                          childCount: shown.length + waiting.length,
                          (context, i) => i >= shown.length
                              ? _DevelopingTile(readyAt: waiting[i - shown.length], index: i)
                              : _PrintTile(
                                  photo: shown[i],
                                  index: i,
                                  onTap: () =>
                                      Navigator.of(context).push(PartyPhotoViewer.route(e, shown, i)),
                                ),
                        ),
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

  Future<void> _saveAllToCorkboard(PartyEvent e, List<PartyPhoto> photos) async {
    final m = ScaffoldMessenger.of(context);
    m.showSnackBar(SnackBar(content: Text('Saving ${photos.length} to your Corkboard…')));
    final n = await PartyKeep.save(ref, e, photos, all: ref.read(partyPhotosProvider(e.id)).value);
    m.hideCurrentSnackBar();
    m.showSnackBar(
      SnackBar(content: Text(n == 0 ? "They're on your Corkboard already." : '$n saved to your Corkboard.')),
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
    required this.rolls,
    required this.counts,
    required this.stock,
    required this.person,
    required this.people,
    required this.onStock,
    required this.onPerson,
  });

  /// The event's films, and how many photos each has.
  final List<String> rolls;
  final Map<String, int> counts;
  final String? stock;
  final String? person;
  final List<String> people;
  final ValueChanged<String?> onStock;
  final ValueChanged<String?> onPerson;

  @override
  Widget build(BuildContext context) {
    // As the Corkboard's: All, then one button per kind of filter that opens
    // a list to pick from.
    Widget chip(String label, bool on, VoidCallback tap, {bool menu = false}) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: () {
          Haptics.cue('party.tap');
          tap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: on ? PartyColors.safelight : const Color(0x33000000),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: on ? PartyColors.safelight : const Color(0x55F2C14E)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: on ? PartyColors.ink : PartyStyle.ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (menu) ...[
                const SizedBox(width: 4),
                Icon(Icons.expand_more, size: 15, color: on ? PartyColors.ink : PartyStyle.ink),
              ],
            ],
          ),
        ),
      ),
    );

    Future<void> films() async {
      final picked = await showModalBottomSheet<String>(
        context: context,
        backgroundColor: PartyStyle.card,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        // (scrolls: held sideways there's room for about three rows)
        builder: (c) => SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
                  child: Text(
                    'Film',
                    style: TextStyle(color: PartyStyle.ink, fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
                for (final (value, label) in [
                  if (stock != null) ('', 'All films'),
                  for (final r in rolls) (r, '${CameraCatalog.byId(r).name} (${counts[r] ?? 0})'),
                ])
                  ListTile(
                    title: Text(
                      label,
                      style: TextStyle(
                        color: value.isEmpty ? PartyColors.safelight : PartyStyle.ink,
                        fontWeight: value == stock ? FontWeight.w800 : FontWeight.w500,
                      ),
                    ),
                    trailing: value == stock ? const Icon(Icons.check, color: PartyColors.safelight) : null,
                    onTap: () => Navigator.of(c).pop(value),
                  ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      );
      if (picked != null) onStock(picked.isEmpty ? null : picked);
    }

    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
        children: [
          chip('All', stock == null && person == null, () {
            onStock(null);
            onPerson(null);
          }),
          if (stock != null || counts.length > 1)
            chip(stock == null ? 'Film' : CameraCatalog.byId(stock!).name, stock != null, films, menu: true),
          if (person != null || people.length > 1)
            chip(person ?? 'Taken by', person != null, () async {
              final picked = await showPersonPicker(context, people, current: person);
              if (picked != null) onPerson(picked.isEmpty ? null : picked);
            }, menu: true),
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
    backgroundColor: PartyStyle.card,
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
    final h = MediaQuery.sizeOf(context).height;
    final keys = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keys),
      // (held sideways with the keyboard up, what's left above it)
      child: SizedBox(
        height: math.max(140.0, math.min(h * .72, h - keys - 24)),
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
                Positioned.fill(child: PartyPicture(photo: photo, thumb: true)),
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

/// A photo taken but not out yet: a face-down print, "Developing", and
/// for this phone's own shots the time it comes out.
class _DevelopingTile extends StatelessWidget {
  const _DevelopingTile({required this.readyAt, required this.index});

  final DateTime? readyAt;
  final int index;

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: _PrintTile.tiltOf('developing-$index'),
    child: Container(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 22),
      decoration: const BoxDecoration(
        color: Color(0xFF3A3024),
        boxShadow: [BoxShadow(color: Color(0x99000000), blurRadius: 14, offset: Offset(0, 8))],
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(color: Color(0xFF2A2219)),
              child: Center(child: Icon(Icons.hourglass_bottom, color: Color(0x80F2C14E), size: 26)),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: -18,
            child: Text(
              readyAt == null ? 'Developing' : 'Ready ${PartyText.clock(readyAt!)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFBFA77A), fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    ),
  );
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
  const PartyPicture({super.key, required this.photo, this.thumb = false, this.cap});

  final PartyPhoto photo;
  final bool thumb;

  /// The full picture decoded at most this many pixels across (the
  /// screen's size); the small copy shows until it's ready.
  final int? cap;

  static ImageProvider providerOf(PartyPhoto photo, {bool thumb = false, int? cap}) {
    final ImageProvider base = photo.path != null
        ? FileImage(File(photo.path!))
        : photo.asset != null
        ? AssetImage(photo.asset!)
        // (the board's small copy; else the screen-sized one to look at, the
        // full photo only where there's none: saving fetches the full one)
        : PartyNetworkImage((thumb ? photo.thumbUrl : photo.viewUrl) ?? photo.url ?? '', sign: photo.sign)
              as ImageProvider;
    if (thumb) return ResizeImage(base, width: 360, policy: ResizeImagePolicy.fit);
    if (cap != null) {
      return ResizeImage(base, width: cap, height: cap, policy: ResizeImagePolicy.fit, allowUpscaling: false);
    }
    return base;
  }

  @override
  Widget build(BuildContext context) {
    final full = !thumb && cap != null;
    // (a fat-pixel camera's photo comes at its true size: drawn up crisp)
    final crisp = CameraCatalog.byId(photo.cameraId).output.upscale > 1
        ? FilterQuality.none
        : FilterQuality.medium;
    Widget img = Image(
      image: providerOf(photo, thumb: thumb, cap: cap),
      fit: thumb || full ? BoxFit.cover : BoxFit.contain,
      filterQuality: crisp,
      gaplessPlayback: true,
      frameBuilder: (_, child, frame, sync) => sync || !full
          ? (sync || frame != null ? child : const SizedBox.expand())
          // (the board's small copy, already in memory, until it's ready)
          : Stack(
              fit: StackFit.expand,
              children: [
                if (frame != null)
                  child
                else
                  Image(
                    image: providerOf(photo, thumb: true),
                    fit: BoxFit.cover,
                    filterQuality: crisp,
                    gaplessPlayback: true,
                  ),
                // (still not here after 2 s: what it's waiting on)
                if (photo.path == null && photo.asset == null)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: PartyWait.note(
                      screen: 'photo viewer',
                      kinds: const ['picture'],
                      boxed: true,
                      waiting: frame == null,
                    ),
                  ),
              ],
            ),
      errorBuilder: (_, _, _) => const ColoredBox(
        color: PartyStyle.card,
        child: Center(child: Icon(Icons.broken_image_outlined, color: PartyStyle.muted)),
      ),
    );
    if (photo.asset != null && CameraCatalog.byId(photo.cameraId).isMono) {
      img = ColorFiltered(colorFilter: const ColorFilter.matrix(_mono), child: img);
    }
    return thumb || full ? SizedBox.expand(child: img) : img;
  }

  static const _mono = <double>[
    .3, .59, .11, 0, 0, //
    .3, .59, .11, 0, 0,
    .3, .59, .11, 0, 0,
    0, 0, 0, 1, 0,
  ];
}

/// [p] in a file named for the event (for Share and the photo library).
Future<String?> partyFileOf(PartyEvent e, PartyPhoto p) async {
  final tmp = await getTemporaryDirectory();
  final f = File('${tmp.path}/${PartyKeep.fileNameOf(e, p)}');
  if (p.path != null) {
    await File(p.path!).copy(f.path);
    return f.path;
  }
  if (f.existsSync()) return f.path;
  if (p.asset != null) {
    await f.writeAsBytes((await rootBundle.load(p.asset!)).buffer.asUint8List());
    return f.path;
  }
  if (p.url != null) {
    await f.writeAsBytes(await PartyHttp.bytes(p.url!, p.sign));
    return f.path;
  }
  return null;
}

/// Saves [p] to the phone's photos; an error message, or null.
Future<String?> savePartyPhoto(PartyEvent e, PartyPhoto p) async {
  try {
    final ok = await Gal.hasPermission(toAlbum: true) || await Gal.requestPermission(toAlbum: true);
    if (!ok) return 'Photo library access was denied';
    final path = await partyFileOf(e, p);
    if (path == null) return 'Not on this phone yet';
    await Gal.putImage(path, album: partyAlbum);
    return null;
  } on GalException catch (e) {
    return e.type.message;
  } catch (e) {
    return '$e';
  }
}
