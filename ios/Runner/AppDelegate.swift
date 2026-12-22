import AppIntents
import AVFoundation
import AVKit
import CoreHaptics
import Flutter
import ImageIO
import MetricKit
import Network
import Photos
import Security
import UIKit
import UserNotifications
import WidgetKit
import os

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// Held while shots are still being processed (BackgroundTime in Dart), so
  /// leaving the app right after a shot doesn't pause it until next launch.
  private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

  /// darkroom/volume: while the camera is on screen the volume buttons (and
  /// the iPhone 16's Camera Control press) are the shutter, as on Android.
  private var volumeChannel: FlutterMethodChannel?
  private var captureInteraction: AnyObject?
  /// Debug > Camera Log lines about the buttons (the same channel as the
  /// camera plugin's Camera Control patch; only ever sent on, never handled
  /// here, so the plugin keeps its handler).
  private var buttonLog: FlutterMethodChannel?

  /// The screen's brightness before the front flash turned it up.
  private var brightnessBefore: CGFloat?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // flutter_local_notifications: route notification taps / foreground
    // presentation through the plugin.
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    // iOS's own reports of the app's native crashes (MetricKit), kept for
    // Debug > Crash Reports: crashes in the camera or other native code
    // never reach the Dart crash log.
    NativeCrashes.shared.start()
    // The connection, kept up to date for Party Roll's diagnostics.
    NetworkWatch.shared.start()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DarkroomBackgroundTime") else {
      return
    }
    // The phone's charge, for the digital bodies' battery gauges.
    let battery = FlutterMethodChannel(name: "darkroom/battery", binaryMessenger: registrar.messenger())
    battery.setMethodCallHandler { call, result in
      guard call.method == "level" else {
        result(FlutterMethodNotImplemented)
        return
      }
      UIDevice.current.isBatteryMonitoringEnabled = true
      let level = UIDevice.current.batteryLevel
      result(level < 0 ? nil : Int((level * 100).rounded()))
    }
    // darkroom/decode: captures decoded by iOS's own decoder (Debug).
    CaptureDecode.register(registrar.messenger())
    // darkroom/crash: the native crashes iOS reported (MetricKit), as
    // Android's ApplicationExitInfo (lib/core/diagnostics/crash_log.dart).
    let crash = FlutterMethodChannel(name: "darkroom/crash", binaryMessenger: registrar.messenger())
    crash.setMethodCallHandler { call, result in
      guard call.method == "exits" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(NativeCrashes.shared.list())
    }
    // The phone's total RAM, so the app can size its work to it.
    let device = FlutterMethodChannel(name: "darkroom/device", binaryMessenger: registrar.messenger())
    device.setMethodCallHandler { call, result in
      switch call.method {
      case "memory":
        result(["total": Int64(ProcessInfo.processInfo.physicalMemory), "lowRam": false])
      case "state":
        // Debug > Performance Report: model, heat, Low Power Mode, memory
        // the app may still use, the screen's top rate.
        var sys = utsname()
        uname(&sys)
        let model = withUnsafePointer(to: &sys.machine) {
          $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        let free = Int(os_proc_available_memory() / (1024 * 1024))
        result([
          "model": model,
          "thermal": ProcessInfo.processInfo.thermalState.rawValue,
          "lowPower": ProcessInfo.processInfo.isLowPowerModeEnabled,
          "freeMb": free,
          "maxHz": UIScreen.main.maximumFramesPerSecond,
        ])
      case "network":
        // Debug > Network Report and Party Roll's "Waiting on server…"
        result(NetworkWatch.shared.state())
      case "brightness":
        // the front flash: the screen at full brightness (0..1), or back to
        // what it was (below 0)
        let v = (call.arguments as? NSNumber)?.doubleValue ?? -1
        if v < 0 {
          if let was = self.brightnessBefore {
            UIScreen.main.brightness = was
            self.brightnessBefore = nil
          }
        } else {
          if self.brightnessBefore == nil { self.brightnessBefore = UIScreen.main.brightness }
          UIScreen.main.brightness = CGFloat(min(1, v))
        }
        result(nil)
      case "keepAwake":
        // the screen kept on (true) or left to lock (false): a speed test
        UIApplication.shared.isIdleTimerDisabled = (call.arguments as? Bool) == true
        result(nil)
      case "cameraControl":
        // An iPhone with the Camera Control button (iOS 18+: only those let a
        // capture session take on-device controls).
        if #available(iOS 18.0, *) {
          result(AVCaptureSession().supportsControls)
        } else {
          result(false)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    // Camera / microphone: granted?, ask (only while iOS still will), and
    // the app's page in Settings for when it won't.
    let permissions = FlutterMethodChannel(name: "darkroom/permissions", binaryMessenger: registrar.messenger())
    permissions.setMethodCallHandler { call, result in
      let kind = (call.arguments as? [String: Any])?["kind"] as? String
      let media: AVMediaType? = kind == "camera" ? .video : (kind == "microphone" ? .audio : nil)
      switch call.method {
      case "granted":
        result(media.map { AVCaptureDevice.authorizationStatus(for: $0) == .authorized } ?? false)
      case "request":
        guard let media = media else {
          result(false)
          return
        }
        switch AVCaptureDevice.authorizationStatus(for: media) {
        case .authorized: result(true)
        case .notDetermined:
          AVCaptureDevice.requestAccess(for: media) { ok in DispatchQueue.main.async { result(ok) } }
        default: result(false)
        }
      case "openSettings":
        if let url = URL(string: UIApplication.openSettingsURLString) {
          UIApplication.shared.open(url)
          result(true)
        } else {
          result(false)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    // What's still in one of our photo albums (deleted copies are offered
    // again). Needs full (or limited) library access, asked for from Dart
    // with an explanation first.
    let gallery = FlutterMethodChannel(name: "darkroom/gallery", binaryMessenger: registrar.messenger())
    gallery.setMethodCallHandler { call, result in
      switch call.method {
      case "access":
        result(Self.accessName(PHPhotoLibrary.authorizationStatus(for: .readWrite)))
      case "request":
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
          DispatchQueue.main.async { result(status == .authorized || status == .limited) }
        }
      case "names":
        let album = (call.arguments as? [String: Any])?["album"] as? String ?? ""
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else {
          result(nil)
          return
        }
        DispatchQueue.global(qos: .userInitiated).async {
          let names = Self.albumNames(album)
          DispatchQueue.main.async { result(names) }
        }
      case "entries":
        let album = (call.arguments as? [String: Any])?["album"] as? String ?? ""
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else {
          result(nil)
          return
        }
        DispatchQueue.global(qos: .userInitiated).async {
          let entries = Self.albumEntries(album)
          DispatchQueue.main.async { result(entries) }
        }
      case "rename":
        // Photos keeps an asset's original file name: nothing to rename.
        result(false)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    // Volume buttons / Camera Control as the shutter (iOS 17.2+: Apple's
    // capture-event API; it only takes them while the app's camera runs, and
    // the volume changes as usual otherwise).
    let volume = FlutterMethodChannel(name: "darkroom/volume", binaryMessenger: registrar.messenger())
    volumeChannel = volume
    buttonLog = FlutterMethodChannel(name: "darkroom/camera_control", binaryMessenger: registrar.messenger())
    volume.setMethodCallHandler { [weak self] call, result in
      guard call.method == "capture" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.captureButtons(call.arguments as? Bool == true)
      result(nil)
    }
    // darkroom/party: Party Roll's keepsakes (lib/features/party/application/
    // party_vault.dart): the phone's secret key, an invite waiting, the
    // events joined. In the keychain, synced with iCloud Keychain, so they
    // outlive deleting the app and move to a new iPhone.
    let party = FlutterMethodChannel(name: "darkroom/party", binaryMessenger: registrar.messenger())
    party.setMethodCallHandler { call, result in
      switch call.method {
      case "get":
        guard let name = call.arguments as? String, PartyVault.names.contains(name) else {
          result(nil)
          return
        }
        result(PartyVault.read(name))
      case "set":
        guard let a = call.arguments as? [String: Any], let name = a["name"] as? String,
          PartyVault.names.contains(name)
        else {
          result(false)
          return
        }
        result(PartyVault.write(name, a["value"] as? String))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    // darkroom/look: the app icon people picked (lib/core/brand/app_look.dart).
    // Kept in the keychain, which iOS leaves in place when the app is
    // deleted, so a reinstall keeps the pick (and "ensure" puts the icon
    // right on its first launch).
    let look = FlutterMethodChannel(name: "darkroom/look", binaryMessenger: registrar.messenger())
    look.setMethodCallHandler { call, result in
      switch call.method {
      case "get":
        result(Looks.saved() ?? Looks.fromIcon(UIApplication.shared.alternateIconName))
      case "set":
        guard let name = call.arguments as? String, Looks.icons.keys.contains(name) else {
          result(false)
          return
        }
        Looks.save(name)
        Looks.showIcon(name) { ok in result(ok) }
      case "ensure":
        // the saved pick, on the home screen too (after a reinstall)
        let name = Looks.saved() ?? "classic"
        if Looks.fromIcon(UIApplication.shared.alternateIconName) == name {
          result(true)
        } else {
          Looks.showIcon(name) { ok in result(ok) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    // darkroom/widgets: what the home / lock screen widgets show
    // (ios/DarkroomWidgets; lib/core/device/widgets.dart), into the App
    // Group both share, then the widgets redraw.
    let widgets = FlutterMethodChannel(name: "darkroom/widgets", binaryMessenger: registrar.messenger())
    widgets.setMethodCallHandler { call, result in
      guard call.method == "update", let args = call.arguments as? [String: Any],
        let json = args["json"] as? String
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      let images = args["images"] as? [String: FlutterStandardTypedData] ?? [:]
      DispatchQueue.global(qos: .utility).async {
        let ok = Self.writeWidgets(json: json, images: images)
        DispatchQueue.main.async { result(ok) }
      }
    }
    // darkroom/haptics: Darkroom's own haptic moments (DarkroomHaptics).
    let haptics = FlutterMethodChannel(name: "darkroom/haptics", binaryMessenger: registrar.messenger())
    haptics.setMethodCallHandler { call, result in DarkroomHaptics.shared.handle(call, result) }
    let channel = FlutterMethodChannel(name: "darkroom/background", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "begin":
        self?.beginBackgroundTime()
        result(nil)
      case "end":
        self?.endBackgroundTime()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// The widgets' data (ios/DarkroomWidgets reads it back): one item in a
  /// keychain group the app and its widgets share. (No App Group: that
  /// needs setting up by hand in Apple's developer site; every app's
  /// signing already allows a keychain group of its own team.)
  private static func writeWidgets(json: String, images: [String: FlutterStandardTypedData]) -> Bool {
    guard var obj = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any],
      let prefix = Bundle.main.object(forInfoDictionaryKey: "DarkroomKeychainPrefix") as? String,
      !prefix.isEmpty, !prefix.hasPrefix("$")
    else { return false }
    // each camera's picture, small, as JPEG inside the item (kept from the
    // last write when not sent again)
    var pics = (readWidgets(prefix: prefix)?["pictures"] as? [String: String]) ?? [:]
    // the photo widget's pool: its own item (already small JPEGs), kept
    // only for the photos still in the pool
    let poolIds = Set(((obj["pool"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String })
    var poolPics = (readWidgets(prefix: prefix, account: "photos") as? [String: String]) ?? [:]
    for (key, data) in images where key.hasPrefix("pool_") {
      poolPics[String(key.dropFirst(5))] = data.data.base64EncodedString()
    }
    poolPics = poolPics.filter { poolIds.contains($0.key) }
    if let blob = try? JSONSerialization.data(withJSONObject: poolPics) {
      _ = saveWidgets(prefix: prefix, account: "photos", blob: blob)
    }
    for (id, data) in images where !id.hasPrefix("pool_") {
      if let image = UIImage(data: data.data) {
        // (the latest print bigger, as JPEG: it's a photo; cameras small PNGs)
        let print = id.hasPrefix("__")
        let side: CGFloat = print ? 360 : 200
        let scale = min(1, side / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
          image.draw(in: CGRect(origin: .zero, size: size))
        }
        if let out = print ? small.jpegData(compressionQuality: 0.82) : small.pngData() {
          pics[id] = out.base64EncodedString()
        }
      }
    }
    let lists = [obj["cameras"], obj["recent"], (obj["party"] as? [String: Any])?["cameras"]]
    var ids = Set(lists.flatMap { (($0 as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String } })
    if obj["latest"] is [String: Any] { ids.insert("__latest") }
    if obj["upcoming"] is [String: Any] { ids.insert("__upcoming") }
    for i in 0..<((obj["stack"] as? [Any])?.count ?? 0) { ids.insert("__stack\(i + 1)") }
    pics = pics.filter { ids.contains($0.key) }
    obj["pictures"] = pics
    guard let blob = try? JSONSerialization.data(withJSONObject: obj) else { return false }
    let status = saveWidgets(prefix: prefix, account: "data", blob: blob)
    WidgetCenter.shared.reloadAllTimelines()
    // (the lock screen / Control Center button's rabbit follows the icon)
    if #available(iOS 18.0, *) { ControlCenter.shared.reloadAllControls() }
    return status == errSecSuccess
  }

  private static func saveWidgets(prefix: String, account: String, blob: Data) -> OSStatus {
    let base: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "com.dingo.darkroom.widget",
      kSecAttrAccount as String: account,
      kSecAttrAccessGroup as String: prefix + "com.dingo.darkroom.shared",
    ]
    let update: [String: Any] = [
      kSecValueData as String: blob,
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
    ]
    var status = SecItemUpdate(base as CFDictionary, update as CFDictionary)
    if status == errSecItemNotFound {
      status = SecItemAdd(base.merging(update) { $1 } as CFDictionary, nil)
    }
    return status
  }

  private static func readWidgets(prefix: String, account: String = "data") -> [String: Any]? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "com.dingo.darkroom.widget",
      kSecAttrAccount as String: account,
      kSecAttrAccessGroup as String: prefix + "com.dingo.darkroom.shared",
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var out: AnyObject?
    guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
  }

  private static func accessName(_ status: PHAuthorizationStatus) -> String {
    switch status {
    case .authorized: return "full"
    case .limited: return "limited"
    case .notDetermined: return "undetermined"
    default: return "denied"
    }
  }

  /// The original file names of the assets in the album(s) titled [album].
  private static func albumNames(_ album: String) -> [String] {
    var names: [String] = []
    let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
    collections.enumerateObjects { collection, _, _ in
      guard collection.localizedTitle == album else { return }
      PHAsset.fetchAssets(in: collection, options: nil).enumerateObjects { asset, _, _ in
        for resource in PHAssetResource.assetResources(for: asset) {
          names.append(resource.originalFilename)
        }
      }
    }
    return names
  }

  /// The assets in the album(s) titled [album]: local identifier (stable)
  /// and original file name.
  private static func albumEntries(_ album: String) -> [[String: String]] {
    var out: [[String: String]] = []
    let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
    collections.enumerateObjects { collection, _, _ in
      guard collection.localizedTitle == album else { return }
      PHAsset.fetchAssets(in: collection, options: nil).enumerateObjects { asset, _, _ in
        let name = PHAssetResource.assetResources(for: asset).first?.originalFilename ?? ""
        out.append(["id": asset.localIdentifier, "name": name])
      }
    }
    return out
  }

  /// Volume down and the Camera Control press come in as the primary
  /// capture event, volume up as the secondary: Dart's VolumeKeys gets
  /// (up?, pressed / released) like Android's keys.
  private func logButton(_ text: String) {
    buttonLog?.invokeMethod("event", arguments: text)
  }

  private func captureButtons(_ on: Bool) {
    guard #available(iOS 17.2, *) else { return }
    if let interaction = captureInteraction as? AVCaptureEventInteraction {
      interaction.isEnabled = on
      logButton("buttons \(on ? "on" : "off") (in a window: \(interaction.view?.window != nil))")
      return
    }
    guard on, let view = Self.rootView() else {
      if on { logButton("buttons: no view to listen on yet") }
      return
    }
    let send: (Bool, AVCaptureEvent) -> Void = { [weak self] up, event in
      let down: Bool
      switch event.phase {
      case .began: down = true
      case .ended, .cancelled: down = false
      @unknown default: return
      }
      // (Camera Control and volume down both arrive as the primary button)
      self?.logButton("\(up ? "secondary (volume up)" : "primary (volume down / Camera Control)") \(event.phase == .began ? "pressed" : event.phase == .ended ? "released" : "cancelled")")
      self?.volumeChannel?.invokeMethod("key", arguments: ["up": up, "down": down])
    }
    let interaction = AVCaptureEventInteraction(
      primary: { event in send(false, event) },
      secondary: { event in send(true, event) }
    )
    view.addInteraction(interaction)
    captureInteraction = interaction
    logButton("buttons on (listening on \(type(of: view)))")
  }

  private static func rootView() -> UIView? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? scenes.first?.windows.first
    return window?.rootViewController?.view
  }

  private func beginBackgroundTime() {
    guard backgroundTask == .invalid else { return }
    backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Darkroom processing") { [weak self] in
      // Out of time: the rest resumes on the next launch (CaptureProcessor.recover).
      self?.endBackgroundTime()
    }
  }

  private func endBackgroundTime() {
    guard backgroundTask != .invalid else { return }
    UIApplication.shared.endBackgroundTask(backgroundTask)
    backgroundTask = .invalid
  }
}

/// The app icons people can pick: the original rabbit (the primary icon),
/// or one of the alternate icon sets in Assets.xcassets (the build lists
/// them: ASSETCATALOG_COMPILER_ALTERNATE_APP_ICON_NAMES, build-apk.yml).
/// Party Roll's keepsakes in the keychain (darkroom/party). Synchronizable
/// (iCloud Keychain) and readable after the first unlock, so they're kept
/// when the app is deleted, come back with an encrypted backup, and move to
/// a new iPhone.
enum PartyVault {
  static let names: Set<String> = ["key", "invite", "events"]
  private static let service = "com.dingo.darkroom.party"

  private static func base(_ name: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: name,
    ]
  }

  static func read(_ name: String) -> String? {
    var q = base(name)
    q[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var out: AnyObject?
    guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  /// Saves [value] (nil removes it).
  static func write(_ name: String, _ value: String?) -> Bool {
    var any = base(name)
    any[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
    guard let value = value else {
      let s = SecItemDelete(any as CFDictionary)
      return s == errSecSuccess || s == errSecItemNotFound
    }
    let update: [String: Any] = [
      kSecValueData as String: Data(value.utf8),
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
    ]
    let s = SecItemUpdate(any as CFDictionary, update as CFDictionary)
    if s == errSecSuccess { return true }
    guard s == errSecItemNotFound else { return false }
    var add = base(name).merging(update) { $1 }
    add[kSecAttrSynchronizable as String] = kCFBooleanTrue
    return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
  }
}

/// darkroom/decode: a capture's JPEG decoded by iOS's own decoder (ImageIO;
/// lib/core/processing/capture_decode.dart, Debug > Film Engine 2). Asked
/// from a Dart isolate and answered on a background queue, so neither the
/// screen's thread nor Dart's waits on it.
///
/// The request: the sample (4 bytes, little-endian: 1, 2, 4 or 8, a
/// fraction of the size each way), then the file's path (UTF-8). The
/// answer: width, height and a third number (4 bytes each, little-endian),
/// then the pixels (RGBA, as stored: not turned by EXIF, colours as the
/// file has them). A failure is width 0, the third number the length of
/// the reason that follows; Dart then decodes the capture itself.
enum CaptureDecode {
  static func register(_ messenger: FlutterBinaryMessenger) {
    let queue = messenger.makeBackgroundTaskQueue?()
    let channel = FlutterBasicMessageChannel(
      name: "darkroom/decode",
      binaryMessenger: messenger,
      codec: FlutterBinaryCodec.sharedInstance(),
      taskQueue: queue)
    channel.setMessageHandler { message, reply in
      reply(CaptureDecode.answer(message as? Data))
    }
  }

  private static func header(_ a: Int, _ b: Int, _ c: Int) -> [UInt8] {
    var out = [UInt8]()
    for v in [a, b, c] {
      let u = UInt32(truncatingIfNeeded: v)
      out.append(UInt8(u & 0xff))
      out.append(UInt8((u >> 8) & 0xff))
      out.append(UInt8((u >> 16) & 0xff))
      out.append(UInt8((u >> 24) & 0xff))
    }
    return out
  }

  private static func failure(_ why: String) -> Data {
    let text = Array(why.utf8)
    return Data(header(0, 0, text.count) + text)
  }

  private static func answer(_ message: Data?) -> Data {
    guard let message = message, message.count > 4 else { return failure("no request") }
    let bytes = [UInt8](message)
    let sample = Int(bytes[0])
    guard [1, 2, 4, 8].contains(sample), bytes[1] == 0, bytes[2] == 0, bytes[3] == 0 else {
      return failure("sample")
    }
    guard let path = String(bytes: bytes[4...], encoding: .utf8) else { return failure("path") }
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
      let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let fullW = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
      let fullH = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
      fullW > 0, fullH > 0
    else { return failure("could not open") }
    // (a "thumbnail" as long as the picture, or a fraction of it: decoded
    // at that size, and not turned upright)
    let longest = (max(fullW, fullH) + sample - 1) / sample
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: false,
      kCGImageSourceThumbnailMaxPixelSize: longest,
      kCGImageSourceShouldCacheImmediately: true,
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
      return failure("could not decode")
    }
    let w = image.width
    let h = image.height
    guard w > 0, h > 0 else { return failure("empty picture") }
    var out = Data(count: 12 + w * h * 4)
    guard out.count == 12 + w * h * 4 else { return failure("out of memory") }
    out.replaceSubrange(0..<12, with: header(w, h, 0))
    // Drawn in the picture's own colours (no conversion: the values the
    // file has, as Dart's decoder reads them).
    var own: CGColorSpace? = nil
    if let space = image.colorSpace, space.model == .rgb, space.supportsOutput { own = space }
    let drawn: Bool = out.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) -> Bool in
      guard let base = raw.baseAddress else { return false }
      let info = CGImageAlphaInfo.noneSkipLast.rawValue
      var context: CGContext? = nil
      if let own = own {
        context = CGContext(
          data: base + 12, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
          space: own, bitmapInfo: info)
      }
      if context == nil {
        context = CGContext(
          data: base + 12, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info)
      }
      guard let ctx = context else { return false }
      ctx.interpolationQuality = .none
      ctx.setBlendMode(.copy)
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
      return true
    }
    return drawn ? out : failure("could not draw")
  }
}

enum Looks {
  static let icons: [String: String?] = [
    "classic": nil,
    "eyeless": "AppIconEyeless",
    "instant": "AppIconInstant",
    "lens": "AppIconLens",
  ]

  private static let service = "com.dingo.darkroom.look"
  private static let account = "look"

  static func fromIcon(_ icon: String?) -> String {
    icons.first { $0.value == icon }?.key ?? "classic"
  }

  /// The pick in the keychain, if one was ever made.
  static func saved() -> String? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var out: AnyObject?
    guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
      let data = out as? Data, let name = String(data: data, encoding: .utf8), icons.keys.contains(name)
    else { return nil }
    return name
  }

  static func save(_ name: String) {
    let base: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    let data = Data(name.utf8)
    let update: [String: Any] = [
      kSecValueData as String: data,
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
    ]
    if SecItemUpdate(base as CFDictionary, update as CFDictionary) == errSecItemNotFound {
      SecItemAdd(base.merging(update) { $1 } as CFDictionary, nil)
    }
  }

  /// Puts [name]'s icon on the home screen (iOS says so in a small alert of
  /// its own, every app's the same).
  static func showIcon(_ name: String, done: @escaping (Bool) -> Void) {
    let app = UIApplication.shared
    guard app.supportsAlternateIcons, let icon = icons[name] else {
      done(false)
      return
    }
    if app.alternateIconName == icon {
      done(true)
      return
    }
    app.setAlternateIconName(icon) { error in
      DispatchQueue.main.async { done(error == nil) }
    }
  }
}


/// MetricKit's crash diagnostics: each is delivered on a later launch, saved
/// as a small JSON file (when, why, the crashed thread's frames), and handed
/// to the Dart crash log through darkroom/crash "exits".
final class NativeCrashes: NSObject, MXMetricManagerSubscriber {
  static let shared = NativeCrashes()

  private var dir: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("native_crashes", isDirectory: true)
  }

  func start() {
    MXMetricManager.shared.add(self)
    for p in MXMetricManager.shared.pastDiagnosticPayloads { save(p) }
  }

  func didReceive(_ payloads: [MXDiagnosticPayload]) {
    for p in payloads { save(p) }
  }

  private func save(_ p: MXDiagnosticPayload) {
    guard let crashes = p.crashDiagnostics, !crashes.isEmpty else { return }
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let at = Int(p.timeStampEnd.timeIntervalSince1970 * 1000)
    for (i, c) in crashes.enumerated() {
      var why = [String]()
      if let t = c.exceptionType { why.append("exception type \(t)") }
      if let code = c.exceptionCode { why.append("code \(code)") }
      if let sig = c.signal { why.append("signal \(sig)") }
      if let r = c.terminationReason { why.append(r) }
      if #available(iOS 17.0, *), let reason = c.exceptionReason {
        why.append("\(reason.exceptionName): \(reason.composedMessage)")
      }
      let meta = c.metaData
      why.append("build \(meta.applicationBuildVersion), \(meta.osVersion), \(meta.deviceType)")
      let item: [String: Any] = [
        "time": at, "pid": i, "reason": "Native crash (iOS)",
        "begin": Int(p.timeStampBegin.timeIntervalSince1970 * 1000),
        "description": why.joined(separator: " · "),
        "trace": Self.frames(c.callStackTree.jsonRepresentation()),
      ]
      if let data = try? JSONSerialization.data(withJSONObject: item) {
        try? data.write(to: dir.appendingPathComponent("\(at)_\(i).json"))
      }
    }
  }

  /// The crashed thread's frames, one a line: binary + offset (enough to
  /// see whose code it was; symbolicate against the build's dSYM for names).
  private static func frames(_ json: Data) -> String {
    guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
      let stacks = root["callStacks"] as? [[String: Any]]
    else { return String(data: json, encoding: .utf8) ?? "" }
    let stack = stacks.first { ($0["threadAttributed"] as? Bool) == true } ?? stacks.first
    var lines = [String]()
    func walk(_ frames: [[String: Any]]?) {
      for f in frames ?? [] {
        let name = f["binaryName"] as? String ?? "?"
        let off = f["offsetIntoBinaryTextSegment"] as? Int ?? 0
        lines.append("\(name) +\(off)")
        walk(f["subFrames"] as? [[String: Any]])
      }
    }
    walk(stack?["callStackRootFrames"] as? [[String: Any]])
    return lines.prefix(60).joined(separator: "\n")
  }

  func list() -> [[String: Any]] {
    let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
    return files.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap {
      guard let d = try? Data(contentsOf: $0) else { return nil }
      return try? JSONSerialization.jsonObject(with: d) as? [String: Any]
    }
  }
}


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

/// Debug > Network Report and Party Roll's "Waiting on server…": how the
/// phone is connected (Wi-Fi or mobile, Low Data Mode, a proxy), kept up
/// to date by NWPathMonitor. Nothing leaves the phone.
final class NetworkWatch: @unchecked Sendable {
  static let shared = NetworkWatch()
  private let monitor = NWPathMonitor()
  private let lock = NSLock()
  private var path: NWPath?

  func start() {
    monitor.pathUpdateHandler = { [weak self] p in
      guard let self = self else { return }
      self.lock.lock()
      self.path = p
      self.lock.unlock()
    }
    monitor.start(queue: DispatchQueue(label: "darkroom.network"))
  }

  func state() -> [String: Any] {
    lock.lock()
    let current = path
    lock.unlock()
    guard let p = current else { return ["transport": "not known yet"] }
    let transport: String
    if p.usesInterfaceType(.wifi) {
      transport = "Wi-Fi"
    } else if p.usesInterfaceType(.cellular) {
      transport = "mobile data"
    } else if p.usesInterfaceType(.wiredEthernet) {
      transport = "ethernet"
    } else {
      transport = p.status == .satisfied ? "other" : "none"
    }
    var proxy = false
    if let s = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] {
      proxy = (s["HTTPEnable"] as? Int) == 1 || (s["ProxyAutoConfigEnable"] as? Int) == 1
    }
    return [
      "online": p.status == .satisfied,
      "transport": transport,
      "expensive": p.isExpensive,
      "constrained": p.isConstrained,
      "ipv4": p.supportsIPv4,
      "ipv6": p.supportsIPv6,
      "proxy": proxy,
    ]
  }
}

/// darkroom/haptics: Darkroom's own haptic moments (lib/core/device/haptics.dart)
/// on Core Haptics. Each play builds its pattern afresh (cheap), so its
/// strength can be scaled. Phones without Core Haptics answer "none" and the
/// Dart side plays the old presets.
final class DarkroomHaptics {
  static let shared = DarkroomHaptics()

  private let supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
  private var engine: CHHapticEngine?
  private var running = false
  /// name -> beats [at ms, intensity, sharpness, ms, to (-1: none), sharpTo (-1: none)]
  private var beats: [String: [[Double]]] = [:]

  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "caps":
      result(["kind": supported ? "core haptics" : "none"])
    case "define":
      beats = [:]
      for (name, value) in (call.arguments as? [String: Any]) ?? [:] {
        guard let m = value as? [String: Any], let events = m["events"] as? [[NSNumber]] else { continue }
        beats[name] = events.map { $0.map { $0.doubleValue } }
      }
      result(beats.count)
    case "warm":
      start()
      result(nil)
    case "play":
      let args = call.arguments as? [String: Any]
      guard let name = args?["n"] as? String else {
        result(false)
        return
      }
      result(play(name, scale: (args?["s"] as? NSNumber)?.doubleValue ?? 1))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func start() {
    guard supported else { return }
    if engine == nil {
      guard let e = try? CHHapticEngine() else { return }
      e.playsHapticsOnly = true
      e.isAutoShutdownEnabled = true
      e.stoppedHandler = { [weak self] _ in DispatchQueue.main.async { self?.running = false } }
      e.resetHandler = { [weak self] in DispatchQueue.main.async { self?.running = false } }
      engine = e
    }
    if !running {
      do {
        try engine?.start()
        running = true
      } catch {}
    }
  }

  private func play(_ name: String, scale: Double) -> Bool {
    guard supported, let events = beats[name], let p = try? pattern(events, scale: scale) else { return false }
    start()
    guard let engine else { return false }
    do {
      try engine.makePlayer(with: p).start(atTime: CHHapticTimeImmediate)
      return true
    } catch {
      // (stopped behind our back: start again, once)
      running = false
      start()
      return (try? engine.makePlayer(with: p).start(atTime: CHHapticTimeImmediate)) != nil
    }
  }

  /// Taps are transients; hums continuous events, a hum that changes
  /// strength ramped by an intensity curve (which also scales anything
  /// else playing at that moment).
  private func pattern(_ events: [[Double]], scale: Double) throws -> CHHapticPattern {
    var out: [CHHapticEvent] = []
    var curves: [CHHapticParameterCurve] = []
    func f(_ x: Double) -> Float { Float(min(1, max(0, x))) }
    for e in events where e.count >= 5 {
      let at = e[0] / 1000, dur = e[3] / 1000, sharp = f(e[2])
      let from = e[1] * scale, to = e[4] < 0 ? from : e[4] * scale
      let peak = max(from, to)
      let params = [
        CHHapticEventParameter(parameterID: .hapticIntensity, value: f(peak)),
        CHHapticEventParameter(parameterID: .hapticSharpness, value: sharp),
      ]
      if dur <= 0 {
        out.append(CHHapticEvent(eventType: .hapticTransient, parameters: params, relativeTime: at))
        continue
      }
      out.append(CHHapticEvent(eventType: .hapticContinuous, parameters: params, relativeTime: at, duration: dur))
      // a hum whose sharpness changes: the sharpness control (added to it)
      if e.count >= 6 && e[5] >= 0 && abs(e[5] - e[2]) > 0.01 {
        curves.append(
          CHHapticParameterCurve(
            parameterID: .hapticSharpnessControl,
            controlPoints: [
              .init(relativeTime: 0, value: 0),
              .init(relativeTime: dur, value: Float(e[5] - e[2])),
              .init(relativeTime: dur + 0.005, value: 0),
            ],
            relativeTime: at))
      }
      if abs(to - from) > 0.01 && peak > 0 {
        curves.append(
          CHHapticParameterCurve(
            parameterID: .hapticIntensityControl,
            controlPoints: [
              .init(relativeTime: 0, value: f(from / peak)),
              .init(relativeTime: dur, value: f(to / peak)),
              .init(relativeTime: dur + 0.005, value: 1),
            ],
            relativeTime: at))
      }
    }
    return try CHHapticPattern(events: out, parameterCurves: curves)
  }
}
