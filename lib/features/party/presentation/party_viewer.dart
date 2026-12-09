import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/diagnostics/perf_recorder.dart';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../cameras/domain/camera_catalog.dart';
import '../../corkboard/presentation/instant_print.dart';
import '../../corkboard/presentation/print_frames.dart';
import '../../viewer/presentation/zoomable.dart';
import '../application/party_api.dart';
import '../application/party_data.dart';
import '../application/party_keep.dart';
import '../application/party_state.dart';
import '../domain/party_event.dart';
import 'party_board_screen.dart';
import 'party_colors.dart';
import 'party_event_screen.dart';
import 'party_text.dart';

/// A Party Roll photo held up like a Corkboard print: in its frame (an
/// instant print in its paper), swipe between them, pinch to look closer,
/// swipe up or down (or tap off it) to put it down. Save to Corkboard,
/// Share, Download; the bin for the host and co-hosts, Report for everyone
/// else; Event Info from the top.
class PartyPhotoViewer extends ConsumerStatefulWidget {
  const PartyPhotoViewer({super.key, required this.event, required this.photos, required this.start});

  final PartyEvent event;
  final List<PartyPhoto> photos;
  final int start;

  static Route<void> route(PartyEvent event, List<PartyPhoto> photos, int start) => partyRoute<void>(
    (_) => PartyPhotoViewer(event: event, photos: photos, start: start.clamp(0, photos.length - 1)),
    opaque: false,
  );

  @override
  ConsumerState<PartyPhotoViewer> createState() => _PartyPhotoViewerState();
}

class _PartyPhotoViewerState extends ConsumerState<PartyPhotoViewer> {
  late final _pages = PageController(initialPage: widget.start);
  late int _i = widget.start;
  final _printKeys = <String, GlobalKey>{};

  /// On the person's Corkboard already (looked up as each one shows).
  final _kept = <String, bool>{};

  @override
  void initState() {
    super.initState();
    PerfRecorder.event('screen: party photo viewer');
    unawaited(_lookUp(_i));
  }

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

  Future<void> _lookUp(int i) async {
    final p = widget.photos[i];
    if (_kept.containsKey(p.id)) return;
    bool on;
    try {
      on = await PartyKeep.has(ref, p);
    } catch (_) {
      return; // (no board to look on: tests)
    }
    if (mounted) setState(() => _kept[p.id] = on);
  }

  /// The neighbours fetched and decoded before they're swiped to: both
  /// sides when they have screen-sized copies (small), else just the next
  /// one in the direction of travel (each a full photo).
  int _last = -1;

  void _warm(int i) {
    final ahead = i + (i < _last ? -1 : 1);
    final behind = i - (ahead - i);
    _last = i;
    for (final j in [ahead, behind]) {
      if (j < 0 || j >= widget.photos.length) continue;
      if (j == behind && widget.photos[j].viewUrl == null) continue;
      unawaited(
        precacheImage(
          PartyPicture.providerOf(widget.photos[j], cap: _cap(context)),
          context,
          onError: (_, _) {},
        ),
      );
    }
  }

  /// The screen's size in pixels: what a photo is decoded at.
  static int _cap(BuildContext context) {
    final mq = MediaQuery.of(context);
    return (mq.size.longestSide * mq.devicePixelRatio).round();
  }

  void _note(String text) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 3)));

  Future<void> _keep(PartyPhoto p) async {
    if (_kept[p.id] == true) return;
    setState(() => _kept[p.id] = true);
    final all = ref.read(partyPhotosProvider(widget.event.id)).value ?? widget.photos;
    final n = await PartyKeep.save(ref, widget.event, [p], all: all);
    if (mounted && n == 0 && !await PartyKeep.has(ref, p)) {
      setState(() => _kept[p.id] = false);
      _note("Couldn't save it. Try again.");
    }
  }

  void _info() {
    final s = ref.read(partyProvider);
    if (s.activeId != widget.event.id) ref.read(partyProvider.notifier).select(widget.event);
    PartyEventScreen.open(Navigator.of(context));
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.photos[_i];
    final mq = MediaQuery.of(context);
    final landscape = mq.size.width > mq.size.height;
    final moderator = widget.event.role.moderates;
    final api = ref.read(partyApiProvider);
    final kept = _kept[p.id] ?? false;
    final actions = Container(
      margin: landscape ? const EdgeInsets.fromLTRB(4, 12, 12, 12) : const EdgeInsets.fromLTRB(12, 8, 12, 12),
      padding: landscape ? const EdgeInsets.symmetric(vertical: 10) : const EdgeInsets.fromLTRB(4, 12, 4, 10),
      decoration: BoxDecoration(color: const Color(0x14FFFFFF), borderRadius: BorderRadius.circular(22)),
      child: _Buttons(
        landscape: landscape,
        children: [
          _Round(
            icon: kept ? Icons.check : Icons.push_pin_outlined,
            label: kept ? 'On Corkboard' : 'Save to\nCorkboard',
            primary: !kept,
            onTap: () => _keep(p),
          ),
          _Round(
            icon: Icons.ios_share,
            label: 'Share',
            onTap: () async {
              final path = await partyFileOf(widget.event, p);
              if (path != null) await SharePlus.instance.share(ShareParams(files: [XFile(path)]));
            },
          ),
          _Round(
            icon: Icons.download,
            label: 'Download',
            onTap: () async {
              final err = await savePartyPhoto(widget.event, p);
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
            ),
          if (!p.mine) _Round(icon: Icons.flag_outlined, label: 'Report', onTap: () => _report(p)),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          // The board behind, nearly dark (it's busy: prints and its own bar).
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(radius: .9, colors: [Color(0xE6120E09), Color(0xFA0C0906)]),
              ),
            ),
          ),
          SafeArea(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      // The party on top, with its info; who took this one and
                      // where it is in the roll underneath.
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 4, 12, 0),
                        child: Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.arrow_back, color: Colors.white70),
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.event.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                    ),
                                  ),
                                  Text(
                                    '${p.mine ? 'You' : p.guestName} · ${CameraCatalog.byId(p.cameraId).name} · '
                                    '${PartyText.clock(p.takenAt)}'
                                    // (held sideways there's no roll underneath to say it)
                                    '${landscape ? ' · ${_i + 1} of ${widget.photos.length}' : ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.white60, fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Semantics(
                              button: true,
                              label: 'Party Info',
                              child: GestureDetector(
                                onTap: _info,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: const Color(0x26F2C14E),
                                    borderRadius: BorderRadius.circular(99),
                                    border: Border.all(color: const Color(0x80F2C14E)),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.celebration_outlined,
                                        color: PartyColors.safelight,
                                        size: 15,
                                      ),
                                      SizedBox(width: 5),
                                      Text(
                                        'Info',
                                        style: TextStyle(
                                          color: PartyColors.safelight,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12.5,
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
                      Expanded(
                        child: PhotoPager(
                          controller: _pages,
                          itemCount: widget.photos.length,
                          onPageChanged: (i) {
                            setState(() => _i = i);
                            _warm(i);
                            unawaited(_lookUp(i));
                          },
                          // A tap off the print puts it down; so does a swipe
                          // up or down.
                          onTap: (at) {
                            if (ModalRoute.of(context)?.isCurrent != true) return;
                            final box =
                                _printKeys[widget.photos[_i].id]?.currentContext?.findRenderObject()
                                    as RenderBox?;
                            final on =
                                box != null && (Offset.zero & box.size).contains(box.globalToLocal(at));
                            if (!on) unawaited(Navigator.of(context).maybePop());
                          },
                          onDismiss: () => Navigator.of(context).maybePop(),
                          itemBuilder: (context, i) => Center(
                            child: Padding(
                              padding: const EdgeInsets.all(22),
                              child: KeyedSubtree(
                                key: _printKeys.putIfAbsent(widget.photos[i].id, GlobalKey.new),
                                child: PartyPrint(photo: widget.photos[i], cap: _cap(context)),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (!landscape) ...[
                        _Roll(
                          photos: widget.photos,
                          current: _i,
                          onPick: (i) => unawaited(
                            _pages.animateToPage(
                              i,
                              duration: const Duration(milliseconds: 260),
                              curve: Curves.easeOutCubic,
                            ),
                          ),
                        ),
                        actions,
                      ],
                    ],
                  ),
                ),
                if (landscape) actions,
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Report: hidden for this phone (for everyone, from a host), sent to
  /// be looked at; a guest can block the person too, a host can take them
  /// out of the party.
  Future<void> _report(PartyPhoto p) async {
    final moderator = widget.event.role.moderates;
    final name = p.guestName;
    var blockToo = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Report this photo?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                moderator
                    ? "It's hidden for everyone straight away and sent to us to look at."
                    : "It's hidden for you straight away and sent to us to look at. "
                          'The hosts are told while the party is on.',
              ),
              if (!moderator)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: blockToo,
                  onChanged: (v) => set(() => blockToo = v ?? false),
                  title: Text('Block $name too'),
                  subtitle: const Text("You won't see their photos at any Party Roll."),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: PartyStyle.danger),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Report'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    // (a host's report: offer to take them out too)
    var removeToo = false;
    if (moderator && widget.event.liveAt(DateTime.now())) {
      removeToo =
          await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: Text('Remove $name from the party?'),
              content: const Text("They can't take or see any more photos at this Party Roll."),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: PartyStyle.danger),
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Remove'),
                ),
              ],
            ),
          ) ??
          false;
      if (!mounted) return;
    }
    final api = ref.read(partyApiProvider);
    Navigator.of(context).pop();
    _note(
      removeToo
          ? '$name is out, and the photo hidden.'
          : blockToo
          ? '$name is blocked. Reported.'
          : moderator
          ? 'Reported. Hidden for everyone.'
          : "Reported. It's hidden for you.",
    );
    try {
      await api.reportPhoto(widget.event, p).timeout(const Duration(seconds: 15));
      if (blockToo) await api.block(p.guestId).timeout(const Duration(seconds: 15));
      if (removeToo) {
        await api
            .remove(widget.event, PartyGuest(id: p.guestId, name: name, role: PartyRole.guest))
            .timeout(const Duration(seconds: 15));
      }
    } catch (_) {
      _note("That didn't go through. Try again.");
    }
    refreshPartyPhotos(ref, widget.event.id);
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
    Navigator.of(context).pop();
    _note(done);
    try {
      await action().timeout(const Duration(seconds: 15));
    } catch (_) {
      _note("That didn't go through. Try again.");
    }
    refreshPartyPhotos(ref, widget.event.id);
  }
}

/// A Party Roll photo as a print: an instant camera's in its paper, the
/// rest in the Corkboard's classic border, its shape from the picture. The
/// small copy shows at once; the full one (at [cap] pixels) replaces it.
class PartyPrint extends StatefulWidget {
  const PartyPrint({super.key, required this.photo, this.cap});

  final PartyPhoto photo;
  final int? cap;

  @override
  State<PartyPrint> createState() => _PartyPrintState();
}

class _PartyPrintState extends State<PartyPrint> {
  /// Width over height, once the small copy has told us.
  double? _aspect;
  ImageStream? _stream;
  late final _listener = ImageStreamListener((info, _) {
    final a = info.image.width / info.image.height;
    info.dispose();
    if (mounted && a != _aspect) setState(() => _aspect = a);
  }, onError: (_, _) {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(PartyPrint old) {
    super.didUpdateWidget(old);
    if (old.photo.id != widget.photo.id) _resolve();
  }

  void _resolve() {
    final s = PartyPicture.providerOf(
      widget.photo,
      thumb: true,
    ).resolve(createLocalImageConfiguration(context));
    if (s.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = s..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.photo;
    final id = PartyKeep.idOf(p);
    final picture = PartyPicture(photo: p, cap: widget.cap);
    if (CameraCatalog.byId(p.cameraId).isInstant) {
      return InstantPrint(style: PrintFrames.styleOf(const {}, id), picture: picture);
    }
    return AspectRatio(
      aspectRatio: _aspect ?? 3 / 2,
      child: FramedPrint(frame: PrintFrames.frameOf(const {}, id), seed: id.hashCode, photo: picture),
    );
  }
}

/// The viewer's buttons: a row under the print upright; held sideways a
/// column down the right, wrapping into a second one when the screen is
/// too short for them all (a small phone, a host's five).
class _Buttons extends StatelessWidget {
  const _Buttons({required this.landscape, required this.children});

  final bool landscape;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => landscape
      ? Wrap(
          direction: Axis.vertical,
          alignment: WrapAlignment.spaceEvenly,
          spacing: 6,
          runSpacing: 2,
          children: children,
        )
      : Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          // (every button the same height, room for two lines under each:
          // the circles in one line however many lines a label has)
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        );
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
              color: primary ? PartyColors.safelight : const Color(0x22FFFFFF),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: primary ? PartyColors.ink : Colors.white, size: 23),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 28,
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: const TextStyle(color: Colors.white70, fontSize: 11.5, height: 1.2),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The roll under the print: the photos either side, small, the one in view
/// outlined in amber and its number beside; a tap goes to one.
class _Roll extends StatefulWidget {
  const _Roll({required this.photos, required this.current, required this.onPick});

  final List<PartyPhoto> photos;
  final int current;
  final ValueChanged<int> onPick;

  @override
  State<_Roll> createState() => _RollState();
}

class _RollState extends State<_Roll> {
  static const _w = 46.0, _gap = 5.0;
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(_Roll old) {
    super.didUpdateWidget(old);
    if (old.current != widget.current) _follow();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(jump: true));
  }

  /// Keeps the one in view in the middle of the strip.
  void _follow({bool jump = false}) {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    final to = (widget.current * (_w + _gap) - (pos.viewportDimension - _w) / 2).clamp(
      0.0,
      pos.maxScrollExtent,
    );
    if (jump) {
      _scroll.jumpTo(to);
    } else {
      unawaited(
        _scroll.animateTo(to, duration: const Duration(milliseconds: 240), curve: Curves.easeOutCubic),
      );
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.photos.length < 2) return const SizedBox(height: 8);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        children: [
          Text(
            '${widget.current + 1} of ${widget.photos.length}',
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 11.5,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 38,
            child: ListView.separated(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: widget.photos.length,
              separatorBuilder: (_, _) => const SizedBox(width: _gap),
              itemBuilder: (_, i) {
                final on = i == widget.current;
                return GestureDetector(
                  onTap: () => widget.onPick(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: _w,
                    decoration: BoxDecoration(
                      border: Border.all(color: on ? PartyColors.safelight : Colors.transparent, width: 2),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Opacity(
                      opacity: on ? 1 : .55,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(1.5),
                        child: PartyPicture(photo: widget.photos[i], thumb: true),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
