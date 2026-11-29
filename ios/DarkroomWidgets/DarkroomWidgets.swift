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

  var look = "classic"
  var ready: [Date] = []
  var board = 0
  var cameras: [Camera] = []

  /// What the app last wrote (AppDelegate.writeWidgets): one item in the
  /// keychain group the app and its widgets share.
  static func load() -> Shared {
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
    s.board = json["board"] as? Int ?? 0
    let pictures = json["pictures"] as? [String: String] ?? [:]
    s.cameras = (json["cameras"] as? [[String: Any]] ?? []).prefix(3).compactMap { c in
      guard let id = c["id"] as? String, let name = c["name"] as? String else { return nil }
      let image = pictures[id].flatMap { Data(base64Encoded: $0) }.flatMap { UIImage(data: $0) }
      return Camera(id: id, name: name, image: image)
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

struct Entry: TimelineEntry {
  let date: Date
  let shared: Shared

  var developing: Int { shared.ready.filter { $0 > date }.count }
  var next: Date? { shared.ready.filter { $0 > date }.min() }
  var board: Int { shared.board + shared.ready.filter { $0 <= date }.count }
  /// The mark for the icon picked: the rabbit (no face unless the original)
  /// or the camera.
  var look: String { ["classic", "eyeless", "instant", "lens"].contains(shared.look) ? shared.look : "classic" }
}

struct Provider: TimelineProvider {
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

  func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
    completion(Entry(date: Date(), shared: context.isPreview ? sample() : .load()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
    let shared = Shared.load()
    let now = Date()
    let steps = [now] + shared.ready.filter { $0 > now }.sorted().prefix(40)
    let entries = steps.map { Entry(date: $0, shared: shared) }
    completion(Timeline(entries: entries, policy: .never))
  }
}

// MARK: - Look

private enum Palette {
  static let paper = Color(red: 0.055, green: 0.055, blue: 0.071)  // #0E0E12
  static let tile = Color(red: 0.102, green: 0.102, blue: 0.125)  // #1A1A20
  static let ink = Color(red: 0.953, green: 0.933, blue: 0.902)  // #F3EEE6
  static let muted = Color(red: 0.612, green: 0.592, blue: 0.561)  // #9C978F
  static let accent = Color(red: 1.0, green: 0.353, blue: 0.310)  // #FF5A4F
}

private extension Font {
  static func number(_ size: CGFloat) -> Font { .custom("BarlowCondensed-SemiBold", size: size) }
  static func body(_ size: CGFloat) -> Font { .custom("BarlowSemiCondensed-Medium", size: size) }
}

private func link(_ path: String) -> URL { URL(string: "darkroom://open/\(path)")! }

/// "DARKROOM", small and spaced, in the app's red.
private struct Wordmark: View {
  var body: some View {
    Text("DARKROOM")
      .font(.body(11))
      .tracking(1.6)
      .foregroundStyle(Palette.accent)
  }
}

/// "Next ready in 4 min" (counting down by itself).
private struct NextLine: View {
  let next: Date
  var prefix = "Next ready in "
  var body: some View {
    (Text(prefix) + Text(next, style: .relative))
      .lineLimit(1)
      .minimumScaleFactor(0.8)
  }
}

// MARK: - Home screen

private struct CountBlock: View {
  let entry: Entry
  var big: CGFloat = 56

  var body: some View {
    VStack(alignment: .leading, spacing: 1) {
      if entry.developing > 0 {
        Text("\(entry.developing)")
          .font(.number(big))
          .foregroundStyle(Palette.ink)
          .contentTransition(.numericText(countsDown: true))
        Text(entry.developing == 1 ? "photo developing" : "photos developing")
          .font(.body(14))
          .foregroundStyle(Palette.ink.opacity(0.85))
        if let next = entry.next {
          NextLine(next: next)
            .font(.body(12))
            .foregroundStyle(Palette.muted)
            .padding(.top, 3)
        }
      } else {
        Text("\(entry.board)")
          .font(.number(big))
          .foregroundStyle(Palette.ink)
        Text(entry.board == 1 ? "print on the board" : "prints on the board")
          .font(.body(14))
          .foregroundStyle(Palette.ink.opacity(0.85))
        Text("Nothing developing")
          .font(.body(12))
          .foregroundStyle(Palette.muted)
          .padding(.top, 3)
      }
    }
  }
}

private struct SmallView: View {
  let entry: Entry
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .center) {
        Wordmark()
        Spacer(minLength: 4)
        Image("Mark-\(entry.look)")
          .resizable()
          .scaledToFit()
          .frame(width: 28, height: 28)
      }
      Spacer(minLength: 0)
      CountBlock(entry: entry)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .padding(16)
    .widgetURL(link("corkboard"))
  }
}

private struct CameraTile: View {
  let camera: Shared.Camera
  var body: some View {
    Link(destination: link("camera/\(camera.id)")) {
      VStack(spacing: 4) {
        Group {
          if let image = camera.image {
            Image(uiImage: image).resizable().scaledToFit()
          } else {
            Image(systemName: "camera").font(.system(size: 22, weight: .light)).foregroundStyle(Palette.muted)
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        Text(camera.name)
          .font(.body(11))
          .foregroundStyle(Palette.ink)
          .multilineTextAlignment(.center)
          .lineLimit(2)
          .minimumScaleFactor(0.85)
          .frame(height: 28, alignment: .top)
      }
      .padding(.horizontal, 4)
      .padding(.top, 8)
      .padding(.bottom, 4)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.tile))
    }
  }
}

private struct MediumView: View {
  let entry: Entry
  var body: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 6) {
          Image("Mark-\(entry.look)").resizable().scaledToFit().frame(width: 20, height: 20)
          Wordmark()
        }
        Spacer(minLength: 0)
        CountBlock(entry: entry, big: 50)
      }
      .frame(width: 112, alignment: .leading)
      .frame(maxHeight: .infinity, alignment: .topLeading)
      if entry.shared.cameras.isEmpty {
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
        HStack(spacing: 6) {
          ForEach(entry.shared.cameras) { CameraTile(camera: $0) }
        }
      }
    }
    .padding(14)
    .widgetURL(link("corkboard"))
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
    ZStack {
      AccessoryWidgetBackground()
      if entry.developing > 0 {
        VStack(spacing: 0) {
          Glyph(look: entry.look).frame(width: 26, height: 26)
          Text("\(entry.developing)")
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .contentTransition(.numericText(countsDown: true))
        }
        .padding(.top, 2)
      } else {
        Glyph(look: entry.look).frame(width: 34, height: 34)
      }
    }
    .widgetURL(link(""))
  }
}

private struct RectangularView: View {
  let entry: Entry
  var body: some View {
    HStack(spacing: 8) {
      Glyph(look: entry.look).frame(width: 30, height: 30)
      VStack(alignment: .leading, spacing: 0) {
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
            .minimumScaleFactor(0.8)
          Text("Tap to shoot")
            .font(.system(size: 13))
            .opacity(0.8)
        }
      }
      Spacer(minLength: 0)
    }
    .widgetURL(link(""))
  }
}

private struct InlineView: View {
  let entry: Entry
  var body: some View {
    Text(entry.developing > 0 ? "Darkroom · \(entry.developing) developing" : "Darkroom")
      .widgetURL(link(""))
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
    default: SmallView(entry: entry)
    }
  }
}

struct DevelopingWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "DarkroomDeveloping", provider: Provider()) { entry in
      DevelopingWidgetView(entry: entry)
        .containerBackground(for: .widget) { Palette.paper }
    }
    .configurationDisplayName("Darkroom")
    .description("What's in the developer, and your favourite cameras.")
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    .contentMarginsDisabled()
  }
}

// MARK: - Lock screen corner / Control Center button (iOS 18)

@available(iOS 18.0, *)
struct OpenDarkroomControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "com.dingo.darkroom.open") {
      ControlWidgetButton(action: OpenURLIntent(URL(string: "darkroom://open/")!)) {
        Label("Darkroom", systemImage: "camera.aperture")
      }
    }
    .displayName("Open Darkroom")
    .description("Opens Darkroom.")
  }
}

@main
struct DarkroomWidgets: WidgetBundle {
  var body: some Widget {
    DevelopingWidget()
    if #available(iOS 18.0, *) {
      OpenDarkroomControl()
    }
  }
}
