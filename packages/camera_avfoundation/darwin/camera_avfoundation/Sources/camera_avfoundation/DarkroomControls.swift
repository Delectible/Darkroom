// DARKROOM PATCH (packages/camera_avfoundation/DARKROOM.md): the iPhone's
// Camera Control (iPhone 16 and later, iOS 18+). Not part of the plugin.
//
// The app (lib/core/device/camera_control.dart, channel
// darkroom/camera_control) says which controls the camera in hand has:
//   configure {zoom: {min, max, value}?, exposure: {min, max, step, value}?,
//              lens: {names: [..], index}?}
// and they go on the plugin's running capture session as the button's light
// press overlay: a Zoom slider, an Exposure slider, a Lens picker. Turning
// one calls back {control, value}; the app applies it in its own way (its
// zoom limits, its exposure steps, its lenses), so nothing here touches the
// camera itself. Every Camera Control event (the overlay opening, closing,
// going full screen) is also sent as "event", for Debug > Camera Log.

import AVFoundation
import Foundation

#if os(iOS)
  import Flutter
  import UIKit

  final class DarkroomControls: NSObject {
    static let shared = DarkroomControls()

    private var channel: FlutterMethodChannel?
    private weak var session: AVCaptureSession?
    private var config: [String: Any] = [:]
    /// The controls' own work (never the plugin's capture queue).
    private let queue = DispatchQueue(label: "darkroom.cameraControl")
    private var delegateSet = false
    private var zoomSlider: AnyObject?
    private var exposureSlider: AnyObject?
    private var lensPicker: AnyObject?

    static func register(_ messenger: FlutterBinaryMessenger) {
      let channel = FlutterMethodChannel(name: "darkroom/camera_control", binaryMessenger: messenger)
      shared.channel = channel
      channel.setMethodCallHandler { call, result in
        switch call.method {
        case "configure":
          shared.configure(call.arguments as? [String: Any] ?? [:])
          result(nil)
        case "value":
          // the app moved one itself (the zoom rocker, a lens tap): the
          // overlay shows the same
          if let a = call.arguments as? [String: Any] { shared.show(a) }
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    /// The plugin's session is closing (DefaultCamera.close): let go of it
    /// first, waiting for any rebuild under way, so its controls are never
    /// touched while its inputs come out (a short-lived second session,
    /// like the welcome tour's permission check, crashed the app).
    func detach(_ session: AVCaptureSession) {
      queue.sync {
        guard self.session === session else { return }
        self.session = nil
        self.delegateSet = false
        self.log("session closed")
      }
      DispatchQueue.main.async { self.unwatch(session) }
    }

    // The overlay never opened (2.5.6: controls added, delegate set, before
    // the session ran; the light press did nothing at all). The plugin draws
    // its viewfinder from a video data output into a Flutter texture: the
    // session has no AVCaptureVideoPreviewLayer, which every camera app the
    // overlay works in has. A 1x1 point one, nearly see-through, in the
    // window's corner, tied to the session, so the system sees the camera
    // shown on screen.
    private var watcher: AVCaptureVideoPreviewLayer?

    private func watch(_ session: AVCaptureSession) {
      guard watcher?.session !== session else { return }
      watcher?.removeFromSuperlayer()
      let window = UIApplication.shared.connectedScenes
        .compactMap { ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } ?? ($0 as? UIWindowScene)?.windows.first }
        .first
      guard let host = window?.layer else {
        log("preview layer: no window")
        return
      }
      let layer = AVCaptureVideoPreviewLayer(session: session)
      layer.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
      layer.opacity = 0.02
      layer.videoGravity = .resizeAspectFill
      host.addSublayer(layer)
      watcher = layer
      log("preview layer attached")
    }

    private func unwatch(_ session: AVCaptureSession) {
      guard let w = watcher, w.session === session || w.session == nil else { return }
      w.removeFromSuperlayer()
      w.session = nil
      watcher = nil
    }

    /// The plugin's session is about to start (DefaultCamera.start): its
    /// controls and their delegate go on before it runs, as Apple's own
    /// camera sample does (added after it started, the light press showed
    /// no overlay at all). Waits for them, on the controls' queue.
    func attach(_ session: AVCaptureSession) {
      lastShape = nil
      if Self.supports(session) {
        // (never waited for: the main thread may be waiting on this queue)
        DispatchQueue.main.async { self.watch(session) }
      }
      queue.sync {
        self.session = session
        self.delegateSet = false
        self.log("session starting; supportsControls=\(Self.supports(session))")
        self.rebuild(starting: true)
      }
    }

    private func configure(_ cfg: [String: Any]) {
      queue.async {
        self.config = cfg
        self.rebuild()
      }
    }

    private static func supports(_ session: AVCaptureSession) -> Bool {
      guard #available(iOS 18.0, *) else { return false }
      // (asking a phone without the button crashed on some iOS 18 builds)
      guard session.responds(to: NSSelectorFromString("supportsControls")) else { return false }
      return session.supportsControls
    }

    private func rebuild(starting: Bool = false) {
      guard #available(iOS 18.0, *), let session = session, starting || session.isRunning, Self.supports(session)
      else {
        return
      }
      session.beginConfiguration()
      defer { session.commitConfiguration() }
      for c in session.controls { session.removeControl(c) }
      zoomSlider = nil
      exposureSlider = nil
      lensPicker = nil
      if !delegateSet {
        session.setControlsDelegate(self, queue: DispatchQueue.main)
        delegateSet = true
      }

      if let z = config["zoom"] as? [String: Any], let lo = Self.num(z["min"]), let hi = Self.num(z["max"]),
        hi > lo
      {
        let s = AVCaptureSlider("Zoom", symbolName: "plus.magnifyingglass", in: Float(lo)...Float(hi))
        s.localizedValueFormat = "%.1f×"
        s.prominentValues = [Float(lo), Float(hi)]
        if let v = Self.num(z["value"]) { s.value = Float(min(max(v, lo), hi)) }
        s.setActionQueue(DispatchQueue.main) { [weak self] v in self?.send("zoom", Double(v)) }
        if session.canAddControl(s) {
          session.addControl(s)
          zoomSlider = s
        }
      }
      if let e = config["exposure"] as? [String: Any], let lo = Self.num(e["min"]), let hi = Self.num(e["max"]),
        hi > lo
      {
        let step = Self.num(e["step"]) ?? 0
        let s =
          step > 0
          ? AVCaptureSlider("Exposure", symbolName: "plusminus.circle", in: Float(lo)...Float(hi), step: Float(step))
          : AVCaptureSlider("Exposure", symbolName: "plusminus.circle", in: Float(lo)...Float(hi))
        s.localizedValueFormat = "%+.1f EV"
        s.prominentValues = [Float(lo), 0, Float(hi)]
        if let v = Self.num(e["value"]) { s.value = Float(min(max(v, lo), hi)) }
        s.setActionQueue(DispatchQueue.main) { [weak self] v in self?.send("exposure", Double(v)) }
        if session.canAddControl(s) {
          session.addControl(s)
          exposureSlider = s
        }
      }
      if let l = config["lens"] as? [String: Any], let names = l["names"] as? [String], names.count > 1 {
        let p = AVCaptureIndexPicker("Lens", symbolName: "camera.aperture", localizedIndexTitles: names)
        if let i = l["index"] as? Int, i >= 0, i < names.count { p.selectedIndex = i }
        p.setActionQueue(DispatchQueue.main) { [weak self] i in self?.send("lens", Double(i)) }
        if session.canAddControl(p) {
          session.addControl(p)
          lensPicker = p
        }
      }
      log("controls: \(session.controls.count) of max \(session.maxControlsCount)")
    }

    /// The app moved [control] to [value]: the overlay follows.
    private func show(_ a: [String: Any]) {
      guard #available(iOS 18.0, *) else { return }
      let control = a["control"] as? String
      guard let v = Self.num(a["value"]) else { return }
      // Which control is read on the controls' queue; its value is set on
      // its action queue (main): AVCaptureSlider asserts it, and setting it
      // from our queue killed the app (TestFlight crash, 2.4.17).
      queue.async {
        let target: AnyObject? =
          switch control {
          case "zoom": self.zoomSlider
          case "exposure": self.exposureSlider
          case "lens": self.lensPicker
          default: nil
          }
        DispatchQueue.main.async {
          if let s = target as? AVCaptureSlider {
            s.value = Float(v)
          } else if let p = target as? AVCaptureIndexPicker {
            p.selectedIndex = Int(v)
          }
        }
      }
    }

    private static func num(_ v: Any?) -> Double? {
      if let n = v as? NSNumber { return n.doubleValue }
      return nil
    }

    private func send(_ control: String, _ value: Double) {
      DispatchQueue.main.async {
        self.channel?.invokeMethod("changed", arguments: ["control": control, "value": value])
      }
    }

    private var lastShape: Bool?

    /// A viewfinder frame arrived (DefaultCamera, the capture queue): tells
    /// the app when the frames' shape changes, portrait or landscape (it
    /// expects portrait: the capture orientation is locked to it).
    func frame(width: Int, height: Int, connection: AVCaptureConnection) {
      let portrait = height >= width
      guard portrait != lastShape else { return }
      lastShape = portrait
      var angle = -1.0
      if #available(iOS 17.0, *) { angle = Double(connection.videoRotationAngle) }
      log("frames \(width)x\(height) (rotation \(Int(angle)), mirrored \(connection.isVideoMirrored))")
      DispatchQueue.main.async {
        self.channel?.invokeMethod("frames", arguments: ["portrait": portrait, "width": width, "height": height])
      }
    }

    func log(_ text: String) {
      DispatchQueue.main.async {
        self.channel?.invokeMethod("event", arguments: text)
      }
    }
  }

  @available(iOS 18.0, *)
  extension DarkroomControls: AVCaptureSessionControlsDelegate {
    func sessionControlsDidBecomeActive(_ session: AVCaptureSession) { log("overlay active (light press)") }
    func sessionControlsWillEnterFullscreenAppearance(_ session: AVCaptureSession) { log("overlay full screen") }
    func sessionControlsWillExitFullscreenAppearance(_ session: AVCaptureSession) { log("overlay back from full screen") }
    func sessionControlsDidBecomeInactive(_ session: AVCaptureSession) { log("overlay closed") }
  }
#endif
