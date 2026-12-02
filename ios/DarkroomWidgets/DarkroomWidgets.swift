// Darkroom's iPhone widgets (added to the Xcode project by
// tool/ios/add_widgets.rb at build time; docs/NOTES.md "iPhone widgets").
//
//  * Lock screen: round (the mark + the count), wide (count + when the next
//    one is ready), inline (a line above the clock). Tap: opens Darkroom.
//  * Home screen: small (photos developing, or what's on the board) and
//    medium (that + the three cameras used most; tap one to open on it).
//  * iOS 18: a "Darkroom" control for the lock screen's corner buttons and
//    Control Center.
//
// The app writes what they show into a keychain item both share
// (lib/core/device/widgets.dart, AppDelegate "darkroom/widgets"): the ready
// times of the prints in the developer, the board's count, the app icon
// picked (its rabbit or camera on every widget), and the top cameras with a
// picture each. The timeline steps at each ready time, so the count goes
// down on its own while the app is closed.

import AppIntents
import SwiftUI
import WidgetKit


// MARK: - What the app shared

struct Shared {
  struct Camera: Identifiable {
    let id: String
    let name: String
    let image: UIImage?
  }

  /// A photo for the "latest print": film tilted its own way, digital straight.
  struct Print {
    let id: String
    let digital: Bool
    let at: Date
    let tilt: Double
    let image: UIImage
  }

  var look = "classic"
  var ready: [Date] = []
  /// When each print in [ready] went into the developer (same order).
  var started: [Date] = []
  var board = 0
  var cameras: [Camera] = []
  /// The cameras used last (a setting shows these instead).
  var recent: [Camera] = []
  /// The newest finished picture, and the last print still in the developer
  /// (shown once it's out).
  var latest: Print?
  var upcoming: Print?
  /// A couple of the prints before the latest (stacked behind it).
  var stack: [Print] = []
  /// The big widget's stats (value, what it is): only ones that mean
  /// something now (the app picks them).
  var stats: [(String, String)] = []

  /// The Party Roll the camera is in (or stepped out of, or waiting for):
  /// its numbers instead of the latest print, until it ends.
  struct Party {
    let id: String
    let name: String
    let shots: Int
    let label: String
    let opens: String
    let live: String
    let starts: Date
    let ends: Date
    /// This phone's shots in it.
    var mine = 0
    /// In it and shooting (not stepped out): its shots developing stand in
    /// for one's own.
    var inParty = false
    var ready: [Date] = []
    var started: [Date] = []
    var cameras: [Camera] = []
  }
  var party: Party?

  /// What the app last wrote (AppDelegate.writeWidgets): one item in the
  /// keychain group the app and its widgets share.
  /// [images] false: none of the pictures decoded (the lock screen's
  /// widgets show none, and get little memory: decoding every camera and
  /// print there could run the widget out, and the lock screen showed
  /// "nothing developing" for a moment, or caught up late).
  static func load(images: Bool = true) -> Shared {
    guard let prefix = Bundle.main.object(forInfoDictionaryKey: "DarkroomKeychainPrefix") as? String,
      !prefix.isEmpty, !prefix.hasPrefix("$")
    else { return Shared() }
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "com.dingo.darkroom.widget",
      kSecAttrAccount as String: "data",
      kSecAttrAccessGroup as String: prefix + "com.dingo.darkroom.shared",
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var out: AnyObject?
    guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
      let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    else { return Shared() }
    var s = Shared()
    s.look = json["look"] as? String ?? "classic"
    s.ready = (json["ready"] as? [Double] ?? []).map { Date(timeIntervalSince1970: $0 / 1000) }
    s.started = (json["started"] as? [Double] ?? []).map { Date(timeIntervalSince1970: $0 / 1000) }
    s.board = json["board"] as? Int ?? 0
    let pictures = images ? json["pictures"] as? [String: String] ?? [:] : [:]
    func cams(_ list: Any?) -> [Camera] {
      (list as? [[String: Any]] ?? []).prefix(3).compactMap { c in
        guard let id = c["id"] as? String, let name = c["name"] as? String else { return nil }
        let image = pictures[id].flatMap { Data(base64Encoded: $0) }.flatMap { UIImage(data: $0) }
        return Camera(id: id, name: name, image: image)
      }
    }
    s.cameras = cams(json["cameras"])
    s.recent = cams(json["recent"])
    func print(_ key: String, _ name: String) -> Print? {
      guard let p = json[key] as? [String: Any], let at = p["at"] as? Double, let id = p["id"] as? String,
        let image = pictures[name].flatMap({ Data(base64Encoded: $0) }).flatMap({ UIImage(data: $0) })
      else { return nil }
      return Print(
        id: id, digital: p["digital"] as? Bool ?? false, at: Date(timeIntervalSince1970: at / 1000),
        tilt: p["tilt"] as? Double ?? 0, image: image)
    }
    s.stack = (json["stack"] as? [[String: Any]] ?? []).enumerated().compactMap { i, p in
      guard let at = p["at"] as? Double, let id = p["id"] as? String,
        let image = pictures["__stack\(i + 1)"].flatMap({ Data(base64Encoded: $0) }).flatMap({ UIImage(data: $0) })
      else { return nil }
      return Print(
        id: id, digital: p["digital"] as? Bool ?? false, at: Date(timeIntervalSince1970: at / 1000),
        tilt: p["tilt"] as? Double ?? 0, image: image)
    }
    s.stats = (json["stats"] as? [[String: String]] ?? []).compactMap { d in
      guard let v = d["value"], let l = d["label"] else { return nil }
      return (v, l)
    }
    s.latest = print("latest", "__latest")
    s.upcoming = print("upcoming", "__upcoming")
    if let p = json["party"] as? [String: Any], let id = p["id"] as? String,
      let starts = p["starts"] as? Double, let ends = p["ends"] as? Double
    {
      s.party = Party(
        id: id, name: p["name"] as? String ?? "", shots: p["shots"] as? Int ?? 0,
        label: p["label"] as? String ?? "", opens: p["opens"] as? String ?? "", live: p["live"] as? String ?? "",
        starts: Date(timeIntervalSince1970: starts / 1000), ends: Date(timeIntervalSince1970: ends / 1000),
        mine: p["mine"] as? Int ?? 0, inParty: p["inParty"] as? Bool ?? false,
        ready: (p["ready"] as? [Double] ?? []).map { Date(timeIntervalSince1970: $0 / 1000) },
        started: (p["started"] as? [Double] ?? []).map { Date(timeIntervalSince1970: $0 / 1000) },
        cameras: cams(p["cameras"]))
    }
    return s
  }

  /// The widget gallery's preview.
  static let sample: Shared = {
    var s = Shared()
    let now = Date()
    s.ready = [240, 900, 1500].map { now.addingTimeInterval($0) }
    s.board = 12
    s.cameras = [
      Camera(id: "portra400", name: "Portrait 400", image: nil),
      Camera(id: "ccd2003", name: "CCD Compact", image: nil),
      Camera(id: "super8", name: "Super 8", image: nil),
    ]
    return s
  }()
}

/// The main widget's settings (long-press > Edit Widget).
struct Options {
  var party = true
  var cameras: CameraPick = .mostUsed
  var idle: IdleShow = .latestPrint
}

struct Entry: TimelineEntry {
  let date: Date
  let shared: Shared
  var options = Options()

  /// In a Party Roll and shooting into it: its shots developing, not one's own.
  var inParty: Bool { party?.inParty ?? false }
  private var readyTimes: [Date] { inParty ? party!.ready : shared.ready }
  private var startTimes: [Date] { inParty ? party!.started : shared.started }

  var developing: Int { readyTimes.filter { $0 > date }.count }
  var next: Date? { readyTimes.filter { $0 > date }.min() }
  /// The next print's time in the developer, start to ready (the ring).
  var nextSpan: ClosedRange<Date>? {
    let ready = readyTimes, started = startTimes
    guard let i = ready.indices.filter({ ready[$0] > date }).min(by: { ready[$0] < ready[$1] })
    else { return nil }
    let end = ready[i]
    let start = i < started.count ? started[i] : end.addingTimeInterval(-300)
    return min(start, end)...end
  }
  /// The camera tiles the settings ask for (a Party Roll's own while in it).
  var cameras: [Shared.Camera] {
    if let p = party, !p.cameras.isEmpty { return p.cameras }
    switch options.cameras {
    case .mostUsed: return shared.cameras
    case .recent: return shared.recent.isEmpty ? shared.cameras : shared.recent
    case .none: return []
    }
  }
  var board: Int { shared.board + shared.ready.filter { $0 <= date }.count }
  /// The latest print to show at this entry's time (the last one in the
  /// developer once it's out, else the newest before it).
  var print: Shared.Print? {
    [shared.latest, shared.upcoming].compactMap { $0 }.filter { $0.at <= date }.max { $0.at < $1.at }
  }
  /// The prints stacked behind it, newest first (as many as there are, up to two).
  var behind: [Shared.Print] {
    let top = print?.id
    return ([shared.latest].compactMap { $0 } + shared.stack).filter { $0.id != top && $0.at <= date }.prefix(2).map { $0 }
  }

  /// Where a tap goes: developing, the Corkboard; the latest print, that
  /// print (film, on the Corkboard) or photo (digital, in Darkroom 98);
  /// nothing at all, just the app.
  /// The Party Roll, while it hasn't ended.
  var party: Shared.Party? {
    guard options.party else { return nil }
    return shared.party.flatMap { date < $0.ends ? $0 : nil }
  }
  /// The party's block takes the count's place: in it, always; stepped out
  /// or not open yet, once nothing of one's own is developing.
  var showsParty: Bool { party != nil && (inParty || developing == 0) }

  var tapURL: URL {
    if showsParty, let p = party { return link("partyinfo/\(p.id)") }
    if developing > 0 { return link("corkboard") }
    if let p = party { return link("partyinfo/\(p.id)") }
    if let p = print { return link(p.digital ? "photo/\(p.id)" : "print/\(p.id)") }
    return link("")
  }

  /// "Developed 2 hours ago" / "Took 3 days ago".
  func caption(_ p: Shared.Print) -> String {
    let minutes = Int(date.timeIntervalSince(p.at) / 60)
    let ago: String
    switch minutes {
    case ..<1: ago = "just now"
    case ..<60: ago = "\(minutes)m ago"
    case ..<(24 * 60): ago = "\(minutes / 60)h ago"
    default: ago = "\(minutes / (24 * 60))d ago"
    }
    return (p.digital ? "Took " : "Developed ") + ago
  }
  /// The mark for the icon picked: the rabbit (no face unless the original)
  /// or the camera.
  var look: String { ["classic", "eyeless", "instant", "lens"].contains(shared.look) ? shared.look : "classic" }
}

enum CameraPick: String, AppEnum {
  case mostUsed, recent, none
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Cameras"
  static let caseDisplayRepresentations: [CameraPick: DisplayRepresentation] = [
    .mostUsed: "Most used", .recent: "Used last", .none: "None",
  ]
}

enum IdleShow: String, AppEnum {
  case latestPrint, board
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "When nothing's developing"
  static let caseDisplayRepresentations: [IdleShow: DisplayRepresentation] = [
    .latestPrint: "Latest print", .board: "Photos on the board",
  ]
}

struct DarkroomIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Darkroom"
  static let description = IntentDescription("What's developing, and your cameras.")
  @Parameter(title: "Party Roll when you're at one", default: true) var party: Bool
  @Parameter(title: "Cameras", default: .mostUsed) var cameras: CameraPick
  @Parameter(title: "When nothing's developing", default: .latestPrint) var idle: IdleShow

  var options: Options { Options(party: party, cameras: cameras, idle: idle) }
}

struct Provider: AppIntentTimelineProvider {
  /// The gallery's sample, wearing the icon picked: someone who left the
  /// original never sees its rabbit, even in a preview (none picked yet,
  /// or none readable: the rabbit with no face).
  private func sample() -> Shared {
    var s = Shared.sample
    let saved = Shared.load()
    s.look = saved.ready.isEmpty && saved.cameras.isEmpty && saved.look == "classic" ? "eyeless" : saved.look
    return s
  }

  func placeholder(in context: Context) -> Entry { Entry(date: Date(), shared: sample()) }

  private func light(_ context: Context) -> Bool {
    let lockScreen: [WidgetFamily] = [.accessoryCircular, .accessoryRectangular, .accessoryInline]
    return lockScreen.contains(context.family)
  }

  func snapshot(for config: DarkroomIntent, in context: Context) async -> Entry {
    Entry(date: Date(), shared: context.isPreview ? sample() : .load(images: !light(context)), options: config.options)
  }

  func timeline(for config: DarkroomIntent, in context: Context) async -> Timeline<Entry> {
    let shared = Shared.load(images: !light(context))
    let now = Date()
    // at each ready time (the count), and every half hour for a day (the
    // print's "2 hours ago")
    var steps = Set([now] + (shared.ready + (shared.party?.ready ?? [])).filter { $0 > now }.sorted().prefix(40))
    // (and when a Party Roll opens or ends)
    if let p = shared.party { for t in [p.starts, p.ends] where t > now { steps.insert(t) } }
    for i in 1...48 { steps.insert(now.addingTimeInterval(Double(i) * 1800)) }
    let entries = steps.sorted().map { Entry(date: $0, shared: shared, options: config.options) }
    return Timeline(entries: entries, policy: .atEnd)
  }
}

// MARK: - Look

private enum Palette {
  static let paper = Color(red: 0.055, green: 0.055, blue: 0.071)  // #0E0E12
  static let tile = Color(red: 0.102, green: 0.102, blue: 0.125)  // #1A1A20
  static let ink = Color(red: 0.953, green: 0.933, blue: 0.902)  // #F3EEE6
  static let muted = Color(red: 0.612, green: 0.592, blue: 0.561)  // #9C978F
  static let accent = Color(red: 1.0, green: 0.353, blue: 0.310)  // #FF5A4F
  static let safelight = Color(red: 0.949, green: 0.757, blue: 0.306)  // #F2C14E, Party Roll
}

private extension Font {
  static func number(_ size: CGFloat) -> Font { .custom("BarlowCondensed-SemiBold", size: size) }
  static func body(_ size: CGFloat) -> Font { .custom("BarlowSemiCondensed-Medium", size: size) }
}

private func link(_ path: String) -> URL { URL(string: "darkroom://open/\(path)")! }

/// "DARKROOM", small and spaced, in the app's red; in a Party Roll,
/// "PARTY ROLL" in its yellow with a small yellow tag.
private struct Wordmark: View {
  var party = false
  var body: some View {
    HStack(spacing: 6) {
      Text(party ? "PARTY ROLL" : "DARKROOM")
        .font(.body(11))
        .tracking(1.6)
        .foregroundStyle(party ? Palette.safelight : Palette.accent)
      if party {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
          .fill(Palette.safelight)
          .frame(width: 16, height: 4)
      }
    }
  }
}

/// "Next ready in 4 min" (counting down by itself).
private struct NextLine: View {
  let next: Date
  var prefix = "Next ready in "
  var body: some View {
    (Text(prefix) + Text(next, style: .relative))
      .lineLimit(2)
      .minimumScaleFactor(0.7)
  }
}

// MARK: - Home screen

private struct CountBlock: View {
  let entry: Entry
  var big: CGFloat = 56

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      if entry.showsParty, let p = entry.party {
        PartyBlock(entry: entry, party: p, big: big)
      } else if entry.developing > 0 {
        Text("\(entry.developing)")
          .font(.number(big))
          .foregroundStyle(Palette.ink)
          .contentTransition(.numericText(countsDown: true))
        Text(entry.developing == 1 ? "photo developing" : "photos developing")
          .font(.body(14))
          .foregroundStyle(Palette.ink.opacity(0.85))
          .lineLimit(1)
          .minimumScaleFactor(0.7)
        if let next = entry.next {
          NextLine(next: next)
            .font(.body(12))
            .foregroundStyle(Palette.muted)
            .padding(.top, 4)
        }
      } else if entry.options.idle == .board, entry.board > 0 {
        Text("\(entry.board)")
          .font(.number(big))
          .foregroundStyle(Palette.ink)
          .contentTransition(.numericText())
        Text(entry.board == 1 ? "print on the board" : "prints on the board")
          .font(.body(14))
          .foregroundStyle(Palette.ink.opacity(0.85))
          .lineLimit(2)
          .minimumScaleFactor(0.7)
      } else {
        Text("Nothing taken yet. Start shooting now!")
          .font(.body(14))
          .foregroundStyle(Palette.ink.opacity(0.85))
          .minimumScaleFactor(0.7)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

/// A Party Roll: PARTY PHOTOS, one big number, how many are yours; the
/// party and how long it's open (or when it opens) under it.
private struct PartyBlock: View {
  let entry: Entry
  let party: Shared.Party
  var big: CGFloat

  var body: some View {
    let open = entry.date >= party.starts
    VStack(alignment: .leading, spacing: 0) {
      if open {
        Text("PARTY PHOTOS")
          .font(.body(10))
          .tracking(1.4)
          .foregroundStyle(Palette.safelight)
        Text("\(party.shots)")
          .font(.number(big))
          .foregroundStyle(Palette.ink)
          .contentTransition(.numericText())
          .padding(.top, -2)
        if party.mine > 0 {
          Text("\(party.mine) yours")
            .font(.body(13))
            .foregroundStyle(Palette.ink.opacity(0.8))
        }
        if entry.inParty, entry.developing > 0, let next = entry.next {
          NextLine(next: next, prefix: "\(entry.developing) developing · ")
            .font(.body(12))
            .foregroundStyle(Palette.muted)
            .padding(.top, 3)
        }
      }
      Text(party.name)
        .font(.body(13))
        .foregroundStyle(Palette.ink.opacity(0.85))
        .lineLimit(2)
        .padding(.top, open ? 6 : 0)
      Text(open ? party.live : party.opens)
        .font(.body(12))
        .foregroundStyle(Palette.muted)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.top, 2)
    }
  }
}

/// The latest print: a little photo with a white border, tilted its own way
/// (film) or straight (digital), and when it came out.
private struct PrintView: View {
  let entry: Entry
  let print: Shared.Print
  var center = true

  // A print card sized by the space it's given (4:5, the photo cropped to
  // it). The photo filling a frame of no set size made the card as big as
  // the photo itself: on the iPhone the prints spilled over the stats and
  // cameras and pushed the DARKROOM mark against the top.
  private func card(_ p: Shared.Print) -> some View {
    Color.clear
      .aspectRatio(0.8, contentMode: .fit)
      .overlay { Image(uiImage: p.image).resizable().scaledToFill() }
      .clipped()
      .padding(4)
      .background(Color(red: 0.957, green: 0.937, blue: 0.902))
      .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
      .shadow(color: .black.opacity(0.5), radius: 3, y: 2)
  }

  var body: some View {
    VStack(alignment: center ? .center : .leading, spacing: 6) {
      ZStack {
        // the prints before it, stacked and staggered behind (as many as
        // there are, up to two)
        ForEach(Array(entry.behind.enumerated().reversed()), id: \.element.id) { i, p in
          card(p)
            .scaleEffect(0.9 - Double(i) * 0.05)
            .rotationEffect(.degrees((i == 0 ? -7 : 8) + p.tilt * 0.5))
            .offset(x: i == 0 ? -7 : 8, y: i == 0 ? -3 : 2)
            .opacity(0.95)
        }
        card(print)
          .rotationEffect(.degrees(print.tilt))
          .id(print.id)
          .transition(.push(from: .bottom).combined(with: .opacity))
      }
      // (room for the tilt and the shadow: the wide widget's print ran
      // over the first camera tile)
      .padding(.horizontal, 12)
      .padding(.top, 8)
      .padding(.bottom, 2)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      Text(entry.caption(print))
        .font(.body(12))
        .foregroundStyle(Palette.muted)
        .lineLimit(2)
        .minimumScaleFactor(0.7)
        .multilineTextAlignment(center ? .center : .leading)
        .fixedSize(horizontal: false, vertical: true)
        .contentTransition(.opacity)
    }
  }
}

private struct SmallView: View {
  let entry: Entry
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .center) {
        Wordmark(party: entry.showsParty)
        Spacer(minLength: 4)
        Image("Mark-\(entry.look)")
          .resizable()
          .scaledToFit()
          .frame(width: 28, height: 28)
      }
      if entry.developing == 0, !entry.showsParty, entry.options.idle == .latestPrint, let print = entry.print {
        PrintView(entry: entry, print: print)
      } else {
        Spacer(minLength: 0)
        CountBlock(entry: entry)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .padding(16)
    .widgetURL(entry.tapURL)
  }
}

/// A camera to open on: a square tile that shrinks in both directions to
/// fit (never stretched tall), its picture and name.
private struct CameraTile: View {
  let camera: Shared.Camera
  var body: some View {
    Link(destination: link("camera/\(camera.id)")) {
      VStack(spacing: 2) {
        Group {
          if let image = camera.image {
            Image(uiImage: image).resizable().scaledToFit()
          } else {
            Image(systemName: "camera").font(.system(size: 22, weight: .light)).foregroundStyle(Palette.muted)
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        Text(camera.name)
          .font(.body(10.5))
          .foregroundStyle(Palette.ink)
          .multilineTextAlignment(.center)
          .lineLimit(2)
          .minimumScaleFactor(0.75)
      }
      .padding(6)
      .aspectRatio(1, contentMode: .fit)
      .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.tile))
    }
  }
}

/// The camera tiles: one or two fill the space; three sit staggered, the
/// middle one dropped, like prints pinned unevenly.
// MARK: - Chevron camera band

/// The camera band: slices split by two lines leaning apart (one line for
/// two cameras, the whole band for one), every slice the same area, corners
/// rounded. Each camera sits centred in its slice's wide half, sized to fit
/// it, its name wrapping and shrinking inside.
private enum Chevron {
  static func slices(_ w: CGFloat, _ h: CGFloat, _ n: Int) -> [[CGPoint]] {
    if n <= 1 { return [[.init(x: 0, y: 0), .init(x: w, y: 0), .init(x: w, y: h), .init(x: 0, y: h)]] }
    let s = min(0.09 * w, h * 0.35)
    var lines: [(CGFloat, CGFloat)] = []
    for i in 1..<n {
      let x = CGFloat(i) * w / CGFloat(n)
      let lean = (n == 3 && i == 2) ? -s : s
      lines.append((x - lean, x + lean))
    }
    var out: [[CGPoint]] = []
    var prev: (CGFloat, CGFloat) = (0, 0)
    for i in 0..<n {
      let next = i < n - 1 ? lines[i] : (w, w)
      out.append([.init(x: prev.0, y: 0), .init(x: next.0, y: 0), .init(x: next.1, y: h), .init(x: prev.1, y: h)])
      prev = next
    }
    return out
  }

  /// [p] shrunk by [g] on every side (each edge moved in).
  static func inset(_ p: [CGPoint], _ g: CGFloat) -> [CGPoint] {
    let n = p.count
    let c = CGPoint(x: p.map(\.x).reduce(0, +) / CGFloat(n), y: p.map(\.y).reduce(0, +) / CGFloat(n))
    var lines: [(CGPoint, CGPoint)] = []
    for i in 0..<n {
      let a = p[i], b = p[(i + 1) % n]
      var nx = b.y - a.y, ny = a.x - b.x
      let l = max(0.001, (nx * nx + ny * ny).squareRoot())
      nx /= l; ny /= l
      let m = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
      if (c.x - m.x) * nx + (c.y - m.y) * ny < 0 { nx = -nx; ny = -ny }
      lines.append((CGPoint(x: a.x + nx * g, y: a.y + ny * g), CGPoint(x: b.x + nx * g, y: b.y + ny * g)))
    }
    return (0..<n).map { i in cross(lines[(i - 1 + n) % n], lines[i]) }
  }

  static func cross(_ l1: (CGPoint, CGPoint), _ l2: (CGPoint, CGPoint)) -> CGPoint {
    let (p1, p2) = l1, (p3, p4) = l2
    let d = (p1.x - p2.x) * (p3.y - p4.y) - (p1.y - p2.y) * (p3.x - p4.x)
    if abs(d) < 0.0001 { return p2 }
    let t = ((p1.x - p3.x) * (p3.y - p4.y) - (p1.y - p3.y) * (p3.x - p4.x)) / d
    return CGPoint(x: p1.x + t * (p2.x - p1.x), y: p1.y + t * (p2.y - p1.y))
  }

  static func rounded(_ p: [CGPoint], _ r: CGFloat) -> Path {
    var path = Path()
    let n = p.count
    for i in 0..<n {
      let p0 = p[(i - 1 + n) % n], p1 = p[i], p2 = p[(i + 1) % n]
      let v1 = CGPoint(x: p0.x - p1.x, y: p0.y - p1.y), v2 = CGPoint(x: p2.x - p1.x, y: p2.y - p1.y)
      let l1 = (v1.x * v1.x + v1.y * v1.y).squareRoot(), l2 = (v2.x * v2.x + v2.y * v2.y).squareRoot()
      let rr = min(r, l1 / 2.2, l2 / 2.2)
      let a = CGPoint(x: p1.x + v1.x / l1 * rr, y: p1.y + v1.y / l1 * rr)
      let b = CGPoint(x: p1.x + v2.x / l2 * rr, y: p1.y + v2.y / l2 * rr)
      if i == 0 { path.move(to: a) } else { path.addLine(to: a) }
      path.addQuadCurve(to: b, control: p1)
    }
    path.closeSubpath()
    return path
  }

  /// The slice's left and right edges at height y.
  static func span(_ q: [CGPoint], _ y: CGFloat, _ h: CGFloat) -> (CGFloat, CGFloat) {
    let t = y / max(1, h)
    return (q[0].x + (q[3].x - q[0].x) * t, q[1].x + (q[2].x - q[1].x) * t)
  }
}

private struct CameraTiles: View {
  let cameras: [Shared.Camera]

  var body: some View {
    GeometryReader { g in
      let w = g.size.width, h = g.size.height
      let slices = Chevron.slices(w, h, max(1, cameras.count)).map { Chevron.inset($0, 3) }
      ZStack(alignment: .topLeading) {
        ForEach(Array(cameras.prefix(3).enumerated()), id: \.element.id) { i, cam in
          slice(cam, slices[i], h)
        }
      }
    }
  }

  @ViewBuilder private func slice(_ cam: Shared.Camera, _ q: [CGPoint], _ h: CGFloat) -> some View {
    // the slice's box, and the camera + name in its wide half
    let minX = q.map(\.x).min()!, maxX = q.map(\.x).max()!
    let wideTop = (q[1].x - q[0].x) >= (q[2].x - q[3].x)
    let pad: CGFloat = 8
    let half: (CGFloat, CGFloat) = wideTop ? (pad, h * 0.62) : (h * 0.38, h - pad)
    let s1 = Chevron.span(q, half.0, h), s2 = Chevron.span(q, half.1, h)
    let wideW = max(20, min(s1.1 - s1.0, s2.1 - s2.0) - 12)
    let textH: CGFloat = 30
    let art = max(18, min(wideW * 0.75, (half.1 - half.0) - textH - 4, 84))
    let top = half.0 + ((half.1 - half.0) - (art + 4 + textH)) / 2
    let mid = Chevron.span(q, top + (art + textH) / 2, h)
    let cx = (mid.0 + mid.1) / 2 - minX
    Link(destination: link("camera/\(cam.id)")) {
      ZStack(alignment: .topLeading) {
        Chevron.rounded(q.map { CGPoint(x: $0.x - minX, y: $0.y) }, 11)
          .fill(LinearGradient(colors: [Color(red: 0.17, green: 0.17, blue: 0.21), Color(red: 0.106, green: 0.106, blue: 0.13)],
            startPoint: .top, endPoint: .bottom))
        Chevron.rounded(q.map { CGPoint(x: $0.x - minX, y: $0.y) }, 11)
          .stroke(Color.white.opacity(0.07), lineWidth: 1)
        VStack(spacing: 4) {
          Group {
            if let image = cam.image {
              Image(uiImage: image).resizable().scaledToFit()
            } else {
              Image(systemName: "camera").font(.system(size: art * 0.4, weight: .light)).foregroundStyle(Palette.muted)
            }
          }
          .frame(width: art, height: art)
          .shadow(color: .black.opacity(0.55), radius: 2, y: 2)
          Text(cam.name)
            .font(.body(12.5))
            .foregroundStyle(Palette.ink)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .frame(width: wideW, height: textH, alignment: .top)
        }
        .frame(width: wideW)
        .position(x: cx, y: top + (art + 4 + textH) / 2)
      }
      .frame(width: maxX - minX, height: h)
    }
    .offset(x: minX)
  }
}

/// The big widget's stats: two by two (one or three fill the row's width).
private struct StatsGrid: View {
  let stats: [(String, String)]
  var body: some View {
    let rows = stride(from: 0, to: stats.count, by: 2).map { Array(stats[$0..<min($0 + 2, stats.count)]) }
    VStack(spacing: 6) {
      ForEach(0..<rows.count, id: \.self) { r in
        HStack(spacing: 6) {
          ForEach(0..<rows[r].count, id: \.self) { i in
            let st = rows[r][i]
            VStack(alignment: .leading, spacing: 1) {
              Text(st.0)
                .font(.number(22))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .contentTransition(.numericText())
              Text(st.1)
                .font(.body(11))
                .foregroundStyle(Palette.muted)
                // (two lines kept for every label: all the boxes one height)
                .lineLimit(2, reservesSpace: true)
                .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 9).padding(.vertical, 7)
            // (the boxes share the column's height: no gap above them on
            // a tall widget)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.tile))
          }
        }
      }
    }
  }
}

/// The big square: the photo or count top left, stats top right, the
/// cameras across the bottom in their chevron band.
private struct LargeView: View {
  let entry: Entry
  var body: some View {
    VStack(spacing: 10) {
      HStack(alignment: .bottom, spacing: 12) {
        VStack(alignment: .leading, spacing: 0) {
          Link(destination: link("")) {
            HStack(spacing: 6) {
              Image("Mark-\(entry.look)").resizable().scaledToFit().frame(width: 20, height: 20)
              Wordmark(party: entry.showsParty)
            }
          }
          // (the photo, or the count / party, goes there; the rest of the
          // widget just opens the app)
          Link(destination: entry.tapURL) {
            VStack(alignment: .leading, spacing: 0) {
              if entry.developing == 0, !entry.showsParty, entry.options.idle == .latestPrint, let print = entry.print {
                PrintView(entry: entry, print: print, center: false)
              } else {
                Spacer(minLength: 0)
                CountBlock(entry: entry, big: 50)
              }
            }
          }
        }
        .frame(width: 130, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        StatsGrid(stats: entry.shared.stats)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
      }
      .frame(maxHeight: .infinity)
      Group {
        if entry.cameras.isEmpty {
          Link(destination: link("camera")) {
            Text(entry.options.cameras == .none ? "" : "Your most-used cameras show here")
              .font(.body(12)).foregroundStyle(Palette.muted)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
              .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.tile))
          }
        } else {
          CameraTiles(cameras: entry.cameras)
        }
      }
      .frame(height: 132)
      .opacity(entry.cameras.isEmpty && entry.options.cameras == .none ? 0 : 1)
    }
    .padding(14)
    .widgetURL(link(""))
  }
}

private struct MediumView: View {
  let entry: Entry
  var body: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 0) {
        // the DARKROOM mark: just the app, as its icon opens it (the small
        // widget has one tap for all of it: iOS allows no more there)
        Link(destination: link("")) {
          HStack(spacing: 6) {
            Image("Mark-\(entry.look)").resizable().scaledToFit().frame(width: 20, height: 20)
            Wordmark(party: entry.showsParty)
          }
        }
        Link(destination: entry.tapURL) {
          VStack(alignment: .leading, spacing: 0) {
            if entry.developing == 0, !entry.showsParty, entry.options.idle == .latestPrint, let print = entry.print {
              PrintView(entry: entry, print: print, center: false)
            } else {
              Spacer(minLength: 0)
              CountBlock(entry: entry, big: 50)
            }
          }
        }
      }
      .frame(width: 120, alignment: .leading)
      .frame(maxHeight: .infinity, alignment: .topLeading)
      if entry.cameras.isEmpty && entry.options.cameras == .none && entry.party == nil {
        EmptyView()
      } else if entry.cameras.isEmpty {
        Link(destination: link("camera")) {
          VStack(spacing: 6) {
            Image(systemName: "camera.aperture").font(.system(size: 26, weight: .light))
            Text("Your most-used cameras show here").font(.body(12)).multilineTextAlignment(.center)
          }
          .foregroundStyle(Palette.muted)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.tile))
        }
      } else {
        CameraTiles(cameras: entry.cameras)
      }
    }
    .padding(14)
    .widgetURL(link(""))
  }
}

// MARK: - Lock screen (iOS tints these: one colour, as the system draws)

private struct Glyph: View {
  let look: String
  var body: some View {
    Image("Glyph-\(look)")
      .resizable()
      .renderingMode(.template)
      .scaledToFit()
      .widgetAccentable()
  }
}

private struct CircularView: View {
  let entry: Entry
  var body: some View {
    if let p = entry.party {
      // A Party Roll: the popper and the party's photos; the ring is how
      // much of the party has gone (live), so you can tell it's on.
      ZStack {
        if entry.date >= p.starts {
          ProgressView(timerInterval: p.starts...p.ends, countsDown: false) { EmptyView() } currentValueLabel: {
            EmptyView()
          }
          .progressViewStyle(.circular)
          .widgetAccentable()
        } else {
          AccessoryWidgetBackground()
        }
        VStack(spacing: 0) {
          Image(systemName: "party.popper.fill").font(.system(size: 15, weight: .semibold)).widgetAccentable()
          Text(entry.date >= p.starts ? "\(p.shots)" : "soon")
            .font(.system(size: 12, weight: .semibold, design: .rounded))
        }
      }
      .widgetURL(link("partyinfo/\(p.id)"))
    } else if entry.developing > 0, let span = entry.nextSpan {
      // Developing: the ring fills until the next print is out (live).
      ZStack {
        ProgressView(timerInterval: span, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
          .progressViewStyle(.circular)
          .widgetAccentable()
        VStack(spacing: 0) {
          Glyph(look: entry.look).frame(width: 20, height: 20)
          Text("\(entry.developing)")
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .contentTransition(.numericText(countsDown: true))
        }
      }
      .widgetURL(link("corkboard"))
    } else {
      ZStack {
        AccessoryWidgetBackground()
        Glyph(look: entry.look).frame(width: 34, height: 34)
      }
      .widgetURL(link(""))
    }
  }
}

private struct RectangularView: View {
  let entry: Entry
  var body: some View {
    HStack(spacing: 8) {
      if entry.party != nil {
        Image(systemName: "party.popper.fill").font(.system(size: 24, weight: .semibold)).widgetAccentable()
          .frame(width: 30)
      } else {
        Glyph(look: entry.look).frame(width: 30, height: 30)
      }
      VStack(alignment: .leading, spacing: 0) {
        if let p = entry.party {
          // the party on top, the developer underneath when there's one
          Text("PARTY ROLL · \(p.name)")
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
            .widgetAccentable()
          Text(entry.date >= p.starts ? "\(p.shots) photos · \(p.live)" : p.opens)
            .font(.system(size: 14, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
          if entry.developing > 0, let next = entry.next {
            (Text("\(entry.developing) developing · next in ") + Text(next, style: .relative))
              .font(.system(size: 12))
              .lineLimit(1)
              .opacity(0.8)
          }
        } else {
          Text("DARKROOM")
            .font(.system(size: 11, weight: .semibold))
            .tracking(1)
            .opacity(0.75)
          if entry.developing > 0 {
            Text("\(entry.developing) developing")
              .font(.system(size: 16, weight: .semibold))
            if let next = entry.next {
              NextLine(next: next, prefix: "Next in ")
                .font(.system(size: 13))
                .opacity(0.8)
            }
          } else {
            Text("Nothing developing")
              .font(.system(size: 16, weight: .semibold))
              .lineLimit(1)
              .minimumScaleFactor(0.6)
              .allowsTightening(true)
            Text("Tap to shoot")
              .font(.system(size: 13))
              .opacity(0.8)
          }
        }
      }
      Spacer(minLength: 0)
    }
    .widgetURL(entry.party.map { link("partyinfo/\($0.id)") } ?? link(entry.developing > 0 ? "corkboard" : ""))
  }
}

private struct InlineView: View {
  let entry: Entry
  var body: some View {
    if let p = entry.party {
      Text("Party Roll · \(p.name)").widgetURL(link("partyinfo/\(p.id)"))
    } else {
      Text(entry.developing > 0 ? "Darkroom · \(entry.developing) developing" : "Darkroom")
        .widgetURL(link(""))
    }
  }
}

// MARK: - The widget

struct DevelopingWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: Entry

  var body: some View {
    switch family {
    case .accessoryCircular: CircularView(entry: entry)
    case .accessoryRectangular: RectangularView(entry: entry)
    case .accessoryInline: InlineView(entry: entry)
    case .systemMedium: MediumView(entry: entry)
    case .systemLarge: LargeView(entry: entry)
    default: SmallView(entry: entry)
    }
  }
}

struct DevelopingWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "DarkroomDeveloping", intent: DarkroomIntent.self, provider: Provider()) { entry in
      DevelopingWidgetView(entry: entry)
        .containerBackground(for: .widget) { Palette.paper }
    }
    .configurationDisplayName("Darkroom")
    .description("What's in the developer, and your favourite cameras.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    .contentMarginsDisabled()
  }
}

// MARK: - Lock screen corner / Control Center button (iOS 18)

/// Opens Darkroom: the lock screen / Control Center button's action. The
/// same type is in the app (AppDelegate.swift) and its widgets, as iOS
/// needs for an intent that opens the app (a plain URL did nothing from the
/// lock screen).
@available(iOS 16.0, *)
struct OpenDarkroomIntent: AppIntent {
  static let title: LocalizedStringResource = "Open Darkroom"
  static let description = IntentDescription("Opens Darkroom on the camera.")
  static let openAppWhenRun: Bool = true

  func perform() async throws -> some IntentResult { .result() }
}


@available(iOS 18.0, *)
struct OpenDarkroomControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    // The rabbit (custom symbols: controls draw only symbols), with its X
    // eyes only for the original app icon, as everywhere else.
    StaticControlConfiguration(kind: "com.dingo.darkroom.open", provider: LookProvider()) { look in
      ControlWidgetButton(action: OpenDarkroomIntent()) {
        // (the symbol given as the icon view itself: Label(_:image:) drew
        // nothing on the lock screen)
        Label {
          Text("Darkroom")
        } icon: {
          Image(look == "classic" ? "Rabbit-classic" : "Rabbit-eyeless")
        }
      }
    }
    .displayName("Open Darkroom")
    .description("Opens Darkroom.")
  }
}

/// The app icon picked (what the app last shared): which rabbit the button shows.
@available(iOS 18.0, *)
struct LookProvider: ControlValueProvider {
  var previewValue: String { "eyeless" }
  func currentValue() async throws -> String { Shared.load(images: false).look }
}

// MARK: - Photo widget (a photo of yours, now and then)

enum PhotoEvery: String, AppEnum {
  case hour, day, random
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "New photo"
  static let caseDisplayRepresentations: [PhotoEvery: DisplayRepresentation] = [
    .hour: "Every hour", .day: "Every day", .random: "Random",
  ]
}

enum PhotoSource: String, AppEnum {
  case everything, film, digital, favourites, party
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Photos from"
  static let caseDisplayRepresentations: [PhotoSource: DisplayRepresentation] = [
    .everything: "Everything", .film: "Film prints", .digital: "Digital photos",
    .favourites: "Favourites", .party: "Party Rolls",
  ]
}

enum PhotoStyle: String, AppEnum {
  case stamp, print, clean
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Style"
  static let caseDisplayRepresentations: [PhotoStyle: DisplayRepresentation] = [
    .stamp: "Date stamp", .print: "Print", .clean: "Clean",
  ]
}

struct PhotoIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Darkroom photo"
  static let description = IntentDescription("A photo of yours, now and then.")
  @Parameter(title: "New photo", default: .day) var every: PhotoEvery
  @Parameter(title: "Photos from", default: .everything) var source: PhotoSource
  @Parameter(title: "Style", default: .stamp) var style: PhotoStyle
  @Parameter(title: "Show the date", default: true) var showDate: Bool
  @Parameter(title: "Collage when there's room", default: true) var collage: Bool
  /// Edit Widget can't hold a button: flipping this, either way, picks
  /// another photo now.
  @Parameter(title: "Show another photo", description: "Flip it to pick a new photo now", default: false)
  var another: Bool
}

struct PoolPhoto {
  let id: String
  let at: Date
  let digital: Bool
  let cats: [String]
  let camera: String
  /// It carries its own date stamp (always bottom right).
  var stamped = false

  /// The pool the app shared ("pool" in the data item, pictures in "photos").
  static func load() -> (list: [PoolPhoto], pictures: [String: String]) {
    guard let prefix = Bundle.main.object(forInfoDictionaryKey: "DarkroomKeychainPrefix") as? String,
      !prefix.isEmpty, !prefix.hasPrefix("$")
    else { return ([], [:]) }
    func item(_ account: String) -> [String: Any]? {
      let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.dingo.darkroom.widget",
        kSecAttrAccount as String: account,
        kSecAttrAccessGroup as String: prefix + "com.dingo.darkroom.shared",
        kSecReturnData as String: true,
        kSecMatchLimit as String: kSecMatchLimitOne,
      ]
      var out: AnyObject?
      guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else {
        return nil
      }
      return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
    let list = (item("data")?["pool"] as? [[String: Any]] ?? []).compactMap { p -> PoolPhoto? in
      guard let id = p["id"] as? String, let at = p["at"] as? Double else { return nil }
      return PoolPhoto(
        id: id, at: Date(timeIntervalSince1970: at / 1000), digital: p["digital"] as? Bool ?? false,
        cats: p["cats"] as? [String] ?? [], camera: p["camera"] as? String ?? "",
        stamped: p["stamped"] as? Bool ?? false)
    }
    return (list, (item("photos") as? [String: String]) ?? [:])
  }
}

struct PhotoEntry: TimelineEntry {
  let date: Date
  /// The photo shown, then (collage) a few more.
  var photos: [(PoolPhoto, UIImage?)] = []
  let style: PhotoStyle
  let showDate: Bool
  var collage = true
  var sample = false
  /// Nothing to show: why (nothing taken at all, or nothing of that kind).
  var empty: String? = nil

  var photo: PoolPhoto? { photos.first?.0 }
  var image: UIImage? { photos.first?.1 }
}

/// A small seeded random (the same picks for the same slot, every redraw).
private struct Seeded: RandomNumberGenerator {
  var state: UInt64
  init(_ seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
  mutating func next() -> UInt64 {
    state = state &+ 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

/// What to say when a source has nothing yet.
private func emptyText(_ source: PhotoSource, anything: Bool) -> String {
  guard anything else { return "Nothing taken yet.\nStart shooting now!" }
  switch source {
  case .everything: return "Nothing taken yet.\nStart shooting now!"
  case .film: return "No film prints yet.\nLoad a roll and shoot!"
  case .digital: return "No digital photos yet.\nGrab a digital camera!"
  case .favourites: return "No favourites yet.\nTap the star on a print you love."
  case .party: return "No Party Roll photos yet.\nSave some from a party."
  }
}

struct PhotoProvider: AppIntentTimelineProvider {
  func placeholder(in context: Context) -> PhotoEntry {
    PhotoEntry(date: Date(), style: .stamp, showDate: true, sample: true)
  }

  private func image(_ p: PoolPhoto, _ pics: [String: String]) -> UIImage? {
    pics[p.id].flatMap { Data(base64Encoded: $0) }.flatMap { UIImage(data: $0) }
  }

  func snapshot(for config: PhotoIntent, in context: Context) async -> PhotoEntry {
    let (list, pics) = PoolPhoto.load()
    let have = list.filter { pics[$0.id] != nil }
    if have.isEmpty {
      return PhotoEntry(date: Date(), style: config.style, showDate: config.showDate, collage: config.collage,
        sample: context.isPreview, empty: context.isPreview ? nil : emptyText(.everything, anything: false))
    }
    return PhotoEntry(date: Date(), photos: have.prefix(4).map { ($0, image($0, pics)) }, style: config.style,
      showDate: config.showDate, collage: config.collage)
  }

  func timeline(for config: PhotoIntent, in context: Context) async -> Timeline<PhotoEntry> {
    let (all, pics) = PoolPhoto.load()
    let have = all.filter { pics[$0.id] != nil }
    let list = have.filter { config.source == .everything || $0.cats.contains(config.source.rawValue) }
    let now = Date()
    guard !list.isEmpty else {
      let e = PhotoEntry(date: now, style: config.style, showDate: config.showDate, collage: config.collage,
        empty: emptyText(config.source, anything: !have.isEmpty))
      return Timeline(entries: [e], policy: .after(now.addingTimeInterval(6 * 3600)))
    }
    // Change times: each hour / day from a fixed start, or random gaps of
    // 1 to 24 hours (seeded by the day, so a redraw keeps the same plan).
    let cal = Calendar.current
    var times: [Date] = []
    switch config.every {
    case .hour:
      let start = cal.dateInterval(of: .hour, for: now)!.start
      times = (0..<12).map { start.addingTimeInterval(Double($0) * 3600) }
    case .day:
      let start = cal.startOfDay(for: now)
      times = (0..<3).map { cal.date(byAdding: .day, value: $0, to: start)! }
    case .random:
      let day = cal.startOfDay(for: now)
      var rng = Seeded(UInt64(day.timeIntervalSince1970))
      var t = day.addingTimeInterval(-24 * 3600)
      while t < now.addingTimeInterval(3 * 24 * 3600) {
        times.append(t)
        t = t.addingTimeInterval(Double(Int.random(in: 3600...(24 * 3600), using: &rng)))
      }
      if let i = times.lastIndex(where: { $0 <= now }) { times = Array(times[i...]) }
    }
    // ("Show another photo" flipped: a new pick, now)
    let shuffle = Another.shuffle(config.another)
    let salt = UInt64(config.source.rawValue.utf8.reduce(0) { $0 &* 31 &+ Int($1) } & 0xffff) ^ (shuffle &* 0x9E37_79B9)
    var entries: [PhotoEntry] = []
    for t in times {
      var rng = Seeded(UInt64(t.timeIntervalSince1970) ^ salt)
      // (the photo, then up to three more for a collage, none twice)
      let picks = list.shuffled(using: &rng).prefix(4)
      entries.append(PhotoEntry(date: max(t, now), photos: picks.map { ($0, image($0, pics)) },
        style: config.style, showDate: config.showDate, collage: config.collage))
    }
    return Timeline(entries: entries, policy: .atEnd)
  }
}

/// "Show another photo" in Edit Widget: each flip moves the pick on.
private enum Another {
  static func shuffle(_ flipped: Bool) -> UInt64 {
    let d = UserDefaults.standard
    var n = d.integer(forKey: "photoShuffle")
    if d.object(forKey: "photoShuffleSeen") != nil, d.bool(forKey: "photoShuffleSeen") != flipped { n &+= 1 }
    d.set(flipped, forKey: "photoShuffleSeen")
    d.set(n, forKey: "photoShuffle")
    return UInt64(max(0, n))
  }
}

private func photoLink(_ p: PoolPhoto) -> URL { link(p.digital ? "photo/\(p.id)" : "print/\(p.id)") }

/// The orange date a film camera burns into the corner.
private struct DateStamp: View {
  let at: Date
  var size: CGFloat = 17
  var body: some View {
    let f = DateFormatter()
    f.dateFormat = "''yy MM dd"
    return Text(f.string(from: at))
      .font(.system(size: size, weight: .medium, design: .monospaced))
      .foregroundStyle(Color(red: 1, green: 0.6, blue: 0.18))
      .shadow(color: Color(red: 1, green: 0.48, blue: 0).opacity(0.7), radius: 4)
      .lineLimit(1)
      .minimumScaleFactor(0.6)
  }
}

/// A photo filling its space. One with its own date stamp is cropped from
/// its bottom right corner, where every stamp sits, so the stamp stays in
/// view (and the widget adds none of its own).
private struct PhotoFill: View {
  let image: UIImage?
  var corner = false
  var body: some View {
    if let image {
      Color.clear
        .overlay(alignment: corner ? .bottomTrailing : .center) {
          Image(uiImage: image).resizable().scaledToFill()
        }
        .clipped()
    } else {
      LinearGradient(
        colors: [Color(red: 0.96, green: 0.81, blue: 0.54), Color(red: 0.89, green: 0.54, blue: 0.31),
          Color(red: 0.43, green: 0.23, blue: 0.3), Color(red: 0.12, green: 0.1, blue: 0.16)],
        startPoint: .top, endPoint: .bottom)
    }
  }
}

struct PhotoWidgetView: View {
  let entry: PhotoEntry
  @Environment(\.widgetFamily) var family

  private var url: URL { entry.photo.map(photoLink) ?? link("camera") }

  /// A collage when it's turned on, the widget is big enough and there are
  /// enough photos: three across (wide), four in a grid (large).
  private var collage: [(PoolPhoto, UIImage?)]? {
    guard entry.collage else { return nil }
    switch family {
    case .systemMedium where entry.photos.count >= 3: return Array(entry.photos.prefix(3))
    case .systemLarge where entry.photos.count >= 4: return Array(entry.photos.prefix(4))
    case .systemLarge where entry.photos.count >= 2: return Array(entry.photos.prefix(2))
    default: return nil
    }
  }

  var body: some View {
    if let why = entry.empty {
      VStack(spacing: 8) {
        Image(systemName: "photo.on.rectangle.angled")
          .font(.system(size: 26, weight: .light))
          .foregroundStyle(Palette.muted)
        Text(why)
          .font(.body(14))
          .foregroundStyle(Palette.ink)
          .multilineTextAlignment(.center)
          .minimumScaleFactor(0.7)
      }
      .padding(14)
      .widgetURL(link("camera"))
      .containerBackground(for: .widget) { Palette.paper }
    } else if let tiles = collage {
      Collage(tiles: tiles, style: entry.style, showDate: entry.showDate, grid: family == .systemLarge && tiles.count == 4)
        .widgetURL(url)
        .containerBackground(for: .widget) { entry.style == .print ? Color(red: 0.953, green: 0.933, blue: 0.902) : Palette.paper }
    } else {
      content
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetURL(url)
    }
  }

  @ViewBuilder private var content: some View {
    let id = entry.photo?.id ?? "sample"
    switch entry.style {
    case .print:
      VStack(spacing: 0) {
        PhotoFill(image: entry.image, corner: entry.photo?.stamped == true)
          .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
          .clipShape(RoundedRectangle(cornerRadius: 3))
          .id(id)
          .transition(.opacity)
        HStack {
          if entry.showDate, let at = entry.photo?.at {
            Text(at.formatted(.dateTime.month(.abbreviated).day().year(.twoDigits)))
              .font(.system(size: 14, weight: .medium, design: .serif).italic())
              .foregroundStyle(Color(red: 0.29, green: 0.25, blue: 0.21))
              .lineLimit(1)
              .minimumScaleFactor(0.7)
          }
          Spacer(minLength: 0)
        }
        .frame(height: 24)
      }
      .padding(EdgeInsets(top: 9, leading: 9, bottom: 2, trailing: 9))
      .containerBackground(for: .widget) { Color(red: 0.953, green: 0.933, blue: 0.902) }
    case .clean:
      ZStack(alignment: .bottomLeading) {
        Color.clear
        if entry.showDate, let p = entry.photo {
          LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
            .frame(height: 58)
          VStack(alignment: .leading, spacing: 1) {
            Text(p.at.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
              .font(.system(size: 13, weight: .semibold))
              .lineLimit(1)
              .minimumScaleFactor(0.7)
            if !p.camera.isEmpty {
              Text(p.camera).font(.system(size: 11)).opacity(0.8).lineLimit(1).minimumScaleFactor(0.7)
            }
          }
          .foregroundStyle(.white)
          .padding(.horizontal, 13).padding(.bottom, 10)
          .id(id)
          .transition(.opacity)
        }
      }
      .containerBackground(for: .widget) {
        PhotoFill(image: entry.image, corner: entry.photo?.stamped == true).id(id).transition(.opacity)
      }
    case .stamp:
      ZStack(alignment: .bottomTrailing) {
        Color.clear
        if entry.showDate, let p = entry.photo, !p.stamped {
          DateStamp(at: p.at)
            .padding(.trailing, 12).padding(.bottom, 9)
            .id(id)
            .transition(.opacity)
        }
      }
      .containerBackground(for: .widget) {
        PhotoFill(image: entry.image, corner: entry.photo?.stamped == true).id(id).transition(.opacity)
      }
    }
  }
}

/// A few photos together, each a tap to itself; the widget's style on each.
private struct Collage: View {
  let tiles: [(PoolPhoto, UIImage?)]
  let style: PhotoStyle
  let showDate: Bool
  let grid: Bool

  private func tile(_ t: (PoolPhoto, UIImage?)) -> some View {
    Link(destination: photoLink(t.0)) {
      ZStack(alignment: .bottomTrailing) {
        PhotoFill(image: t.1, corner: t.0.stamped)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .clipped()
        if showDate && style == .stamp && !t.0.stamped {
          DateStamp(at: t.0.at, size: 11).padding(6)
        }
      }
      .padding(style == .print ? 4 : 0)
      .background(style == .print ? Color.white : Color.clear)
      .clipShape(RoundedRectangle(cornerRadius: style == .print ? 3 : 10, style: .continuous))
      .shadow(color: .black.opacity(style == .print ? 0.25 : 0), radius: 2, y: 1)
      .id(t.0.id)
      .transition(.opacity)
    }
  }

  var body: some View {
    let gap: CGFloat = style == .print ? 8 : 3
    Group {
      if grid {
        VStack(spacing: gap) {
          HStack(spacing: gap) { tile(tiles[0]); tile(tiles[1]) }
          HStack(spacing: gap) { tile(tiles[2]); tile(tiles[3]) }
        }
      } else if tiles.count == 2 {
        VStack(spacing: gap) { tile(tiles[0]); tile(tiles[1]) }
      } else {
        HStack(spacing: gap) { ForEach(0..<tiles.count, id: \.self) { tile(tiles[$0]) } }
      }
    }
    .padding(style == .print ? 10 : 3)
  }
}

struct PhotoWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "DarkroomPhoto", intent: PhotoIntent.self, provider: PhotoProvider()) { entry in
      PhotoWidgetView(entry: entry)
    }
    .configurationDisplayName("Darkroom photo")
    .description("One of your photos, changing now and then.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    .contentMarginsDisabled()
  }
}

@main
struct DarkroomWidgets: WidgetBundle {
  var body: some Widget {
    DevelopingWidget()
    PhotoWidget()
    if #available(iOS 18.0, *) {
      OpenDarkroomControl()
    }
  }
}
