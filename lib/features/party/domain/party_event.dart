import '../../cameras/domain/camera_catalog.dart';
import 'party_invite.dart';

/// Who someone is in an event. Co-hosts moderate as the host does; only the
/// host deletes the event or removes a co-host.
enum PartyRole {
  host,
  cohost,
  guest;

  bool get moderates => this != guest;
}

/// When the photos appear: all together the morning after (9am, the host's
/// time), or each once it has developed.
enum PartyReveal { morningAfter, instant }

/// A Darkroom Party Roll event: a host's event that guests shoot into, on up
/// to three film stocks the host picked. (docs: the Group Rolls outline's
/// guiding principles.)
class PartyEvent {
  const PartyEvent({
    required this.id,
    required this.code,
    required this.name,
    required this.hostName,
    required this.rolls,
    required this.startsAt,
    required this.endsAt,
    required this.revealAt,
    required this.keptUntil,
    this.reveal = PartyReveal.morningAfter,
    this.role = PartyRole.guest,
    this.guests = 0,
    this.shots = 0,
    this.joiningOpen = true,
    this.removed = false,
  });

  /// Most rolls an event can have.
  static const maxRolls = 3;

  final String id;

  /// The invite code (PartyInvite: in the QR, the link and typed by hand).
  final String code;
  final String name;
  final String hostName;

  /// The cameras and film stocks guests shoot (catalog ids, film or
  /// digital), 1 to 3.
  final List<String> rolls;
  final DateTime startsAt;
  final DateTime endsAt;
  final DateTime revealAt;

  /// The photos stay on the server (the app and the web gallery) until then.
  final DateTime keptUntil;
  final PartyReveal reveal;

  /// This phone's part in it.
  final PartyRole role;
  final int guests;
  final int shots;
  final bool joiningOpen;

  /// A host took this phone out of the event: it can't rejoin.
  final bool removed;

  /// Shown at once while the server is still making it (PartyNotifier.create).
  bool get pending => id.startsWith('pending:');

  /// The rolls the catalog still has (an id from a newer app is skipped).
  List<String> get knownRolls => [
    for (final id in rolls)
      if (CameraCatalog.all.any((s) => s.id == id)) id,
  ];

  String get link => PartyInvite.linkFor(code);

  /// Shots go in from the start time until the end time.
  bool liveAt(DateTime now) => !now.isBefore(startsAt) && now.isBefore(endsAt);

  /// Not started yet (people can join already).
  bool upcomingAt(DateTime now) => now.isBefore(startsAt);

  /// Over: no more shots.
  bool endedAt(DateTime now) => !now.isBefore(endsAt);

  /// The photos can be seen.
  bool revealedAt(DateTime now) => !now.isBefore(revealAt);

  /// The photos are still kept (the event shows in the app until then).
  bool keptAt(DateTime now) => now.isBefore(keptUntil);

  /// This phone may (re)join now: the event runs and no host removed it.
  bool canShootAt(DateTime now) => liveAt(now) && !removed && knownRolls.isNotEmpty;

  PartyEvent copyWith({
    String? name,
    DateTime? endsAt,
    DateTime? revealAt,
    DateTime? keptUntil,
    PartyRole? role,
    int? guests,
    int? shots,
    bool? joiningOpen,
    bool? removed,
  }) => PartyEvent(
    id: id,
    code: code,
    name: name ?? this.name,
    hostName: hostName,
    rolls: rolls,
    startsAt: startsAt,
    endsAt: endsAt ?? this.endsAt,
    revealAt: revealAt ?? this.revealAt,
    keptUntil: keptUntil ?? this.keptUntil,
    reveal: reveal,
    role: role ?? this.role,
    guests: guests ?? this.guests,
    shots: shots ?? this.shots,
    joiningOpen: joiningOpen ?? this.joiningOpen,
    removed: removed ?? this.removed,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'code': code,
    'name': name,
    'host': hostName,
    'rolls': rolls,
    'starts': startsAt.millisecondsSinceEpoch,
    'ends': endsAt.millisecondsSinceEpoch,
    'reveal_at': revealAt.millisecondsSinceEpoch,
    'kept': keptUntil.millisecondsSinceEpoch,
    'reveal': reveal.name,
    'role': role.name,
    'guests': guests,
    'shots': shots,
    'open': joiningOpen,
    'removed': removed,
  };

  static PartyEvent fromJson(Map<String, Object?> j) {
    DateTime at(String k) => DateTime.fromMillisecondsSinceEpoch((j[k]! as num).toInt());
    return PartyEvent(
      id: j['id']! as String,
      code: j['code']! as String,
      name: j['name']! as String,
      hostName: j['host'] as String? ?? '',
      rolls: [for (final r in j['rolls']! as List) r as String],
      startsAt: at('starts'),
      endsAt: at('ends'),
      revealAt: at('reveal_at'),
      keptUntil: at('kept'),
      reveal: PartyReveal.values.asNameMap()[j['reveal']] ?? PartyReveal.morningAfter,
      role: PartyRole.values.asNameMap()[j['role']] ?? PartyRole.guest,
      guests: (j['guests'] as num?)?.toInt() ?? 0,
      shots: (j['shots'] as num?)?.toInt() ?? 0,
      joiningOpen: j['open'] as bool? ?? true,
      removed: j['removed'] as bool? ?? false,
    );
  }

  /// The morning-after reveal for an event ending at [end]: 9am the next
  /// morning, or the same morning when it ends between midnight and 9am.
  static DateTime morningAfter(DateTime end) {
    final nine = DateTime(end.year, end.month, end.day, 9);
    return end.isBefore(nine) ? nine : DateTime(end.year, end.month, end.day + 1, 9);
  }

  /// How long photos are kept after the reveal.
  static const keep = Duration(days: 30);
}

/// Someone in an event, as the host and co-hosts see them.
/// A guest's report of a photo, waiting for a host's answer.
class PartyAlert {
  const PartyAlert({required this.photo, required this.reports, this.guestRole = PartyRole.guest});

  final PartyPhoto photo;
  final int reports;

  /// The role of whoever took it (a co-host can't remove another co-host).
  final PartyRole guestRole;

  PartyGuest get guest => PartyGuest(id: photo.guestId, name: photo.guestName, role: guestRole);
}

class PartyGuest {
  const PartyGuest({
    required this.id,
    required this.name,
    required this.role,
    this.shots = 0,
    this.me = false,
  });

  final String id;
  final String name;
  final PartyRole role;
  final int shots;

  /// This phone.
  final bool me;
}

/// One photo on an event's shared board.
/// Signed headers for fetching a picture, made at the moment it's fetched.
typedef PartySigner = Future<Map<String, String>> Function();

class PartyPhoto {
  const PartyPhoto({
    required this.id,
    required this.guestId,
    required this.guestName,
    required this.cameraId,
    required this.takenAt,
    this.path,
    this.asset,
    this.url,
    this.thumbUrl,
    this.viewUrl,
    this.sign,
    this.mine = false,
  });

  /// The server's small copy, if the phone that shot it sent one.
  final String? thumbUrl;

  /// The screen-sized copy the viewer shows ([url]: the full photo, for
  /// saving); the server answers with the full one when there's none.
  final String? viewUrl;

  /// The same photo, shown from this phone's own file.
  PartyPhoto withPath(String file) => PartyPhoto(
    id: id,
    guestId: guestId,
    guestName: guestName,
    cameraId: cameraId,
    takenAt: takenAt,
    path: file,
    url: url,
    thumbUrl: thumbUrl,
    viewUrl: viewUrl,
    sign: sign,
    mine: true,
  );

  /// The phone's signature for [url] / [thumbUrl], made when a picture is
  /// actually fetched (not for every photo on every refresh).
  final PartySigner? sign;

  final String id;
  final String guestId;
  final String guestName;
  final String cameraId;
  final DateTime takenAt;

  /// Where the picture is: a file on this phone (your own shots), a bundled
  /// asset (the test server's guests), or the server's address.
  final String? path;
  final String? asset;
  final String? url;

  /// Shot on this phone.
  final bool mine;
}
