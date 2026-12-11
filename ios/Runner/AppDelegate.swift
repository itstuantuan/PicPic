import AVFoundation
import Flutter
import UIKit
import Vision
import ImageIO
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PicPicScene") else { return }
    HomeTabBarFactory.register(with: registrar)
    let settings = FlutterMethodChannel(name: "viitorcam/settings", binaryMessenger: registrar.messenger())
    settings.setMethodCallHandler { call, reply in
      if call.method == "requestInitialCameraPermission" {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined else {
          reply(nil)
          return
        }
        AVCaptureDevice.requestAccess(for: .video) { _ in
          DispatchQueue.main.async { reply(nil) }
        }
        return
      }
      if call.method == "cameraPermissionStatus" {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: reply("granted")
        case .notDetermined: reply("undetermined")
        default: reply("denied")
        }
        return
      }
      if call.method == "showPermissionAlert" {
        guard let args = call.arguments as? [String: String],
              let title = args["title"], let message = args["message"],
              var presenter = registrar.viewController,
              presenter.viewIfLoaded?.window != nil else {
          reply(FlutterError(code: "permission_alert_unavailable", message: nil, details: nil))
          return
        }
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed {
          presenter = presented
        }
        guard !(presenter is UIAlertController) else { reply(false); return }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in reply(false) })
        alert.addAction(UIAlertAction(title: "去设置", style: .default) { _ in reply(true) })
        presenter.present(alert, animated: true)
        return
      }
      guard call.method == "openAppSettings" else { reply(FlutterMethodNotImplemented); return }
      UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!, options: [:]) { opened in
        reply(opened)
      }
    }
    let cameraChannel = FlutterMethodChannel(name: "viitorcam/camera", binaryMessenger: registrar.messenger())
    cameraChannel.setMethodCallHandler { call, reply in
      if call.method == "exportPhoto", let args = call.arguments as? [String: Any],
         let path = args["source"] as? String, let base = args["base"] as? String {
        let ratio = args["ratio"] as? Double
        DispatchQueue.global(qos: .userInitiated).async {
          let output = exportCameraPhoto(path: path, base: base, ratio: ratio)
          DispatchQueue.main.async {
            if let output { reply(output) }
            else { reply(FlutterError(code: "photo_export", message: "照片编码失败", details: nil)) }
          }
        }
        return
      }
      guard call.method == "rearZoomDevice" else {
        reply(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        // The camera plugin opens the returned AVCaptureDevice by uniqueID.
        for type: AVCaptureDevice.DeviceType in [.builtInTripleCamera, .builtInDualWideCamera] {
          guard let device = AVCaptureDevice.default(type, for: .video, position: .back),
                device.constituentDevices.first?.deviceType == .builtInUltraWideCamera,
                let wide = device.constituentDevices.firstIndex(where: { $0.deviceType == .builtInWideAngleCamera }),
                wide > 0, wide <= device.virtualDeviceSwitchOverVideoZoomFactors.count else { continue }
          let wideFactor = device.virtualDeviceSwitchOverVideoZoomFactors[wide - 1].doubleValue
          let id = device.uniqueID
          DispatchQueue.main.async { reply(["id": id, "wideFactor": wideFactor]) }
          return
        }
        DispatchQueue.main.async { reply(nil) }
      }
    }
    let channel = FlutterMethodChannel(name: "picpic/scene", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, reply in
      guard call.method == "classify", let path = call.arguments as? String else {
        reply(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          let request = VNClassifyImageRequest()
          let url = URL(fileURLWithPath: path)
          let source = CGImageSourceCreateWithURL(url as CFURL, nil)
          let properties = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }
          let orientation = CGImagePropertyOrientation(rawValue: properties?[kCGImagePropertyOrientation] as? UInt32 ?? 1) ?? .up
          try VNImageRequestHandler(url: url, orientation: orientation).perform([request])
          let labels = (request.results ?? []).filter { $0.confidence >= 0.15 }.prefix(30).map { $0.identifier.lowercased() }
          DispatchQueue.main.async { reply(labels) }
        } catch {
          DispatchQueue.main.async { reply(FlutterError(code: "vision", message: "无法识别这张照片", details: nil)) }
        }
      }
    }
  }
}

// Crop in the source's pixel coordinates and keep its display orientation.
private func exportCameraPhoto(path: String, base: String, ratio: Double?) -> String? {
  guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
  let index = CGImageSourceGetPrimaryImageIndex(source)
  guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
        let width = properties[kCGImagePropertyPixelWidth] as? Int,
        let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
  var w = width, h = height
  if let ratio, ratio.isFinite, ratio >= 1 {
    let aspect = height > width ? 1 / ratio : ratio
    w = min(width, max(1, Int((Double(height) * aspect).rounded())))
    h = min(height, max(1, Int((Double(width) / aspect).rounded())))
  }
  let type = CGImageSourceGetType(source) as String?
  if w == width && h == height && (type == UTType.heic.identifier || type == UTType.heif.identifier) {
    return path
  }
  guard let image = CGImageSourceCreateImageAtIndex(source, index, nil),
        let cropped = image.cropping(to: CGRect(x: (width-w)/2, y: (height-h)/2, width: w, height: h)) else { return nil }
  let options: [CFString: Any] = [
    kCGImagePropertyOrientation: properties[kCGImagePropertyOrientation] ?? 1,
    kCGImageDestinationLossyCompressionQuality: 0.95
  ]
  let supported = CGImageDestinationCopyTypeIdentifiers() as! [String]
  for (format, ext) in [(UTType.heic, "heic"), (UTType.jpeg, "jpg")] where supported.contains(format.identifier) {
    let url = URL(fileURLWithPath: base + "." + ext)
    if let dest = CGImageDestinationCreateWithURL(url as CFURL, format.identifier as CFString, 1, nil) {
      CGImageDestinationAddImage(dest, cropped, options as CFDictionary)
      if CGImageDestinationFinalize(dest) { return url.path }
      try? FileManager.default.removeItem(at: url)
    }
  }
  return nil
}
