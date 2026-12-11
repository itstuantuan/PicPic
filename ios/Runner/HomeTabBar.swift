import Flutter
import SwiftUI
import UIKit

final class HomeTabBarFactory: NSObject, FlutterPlatformViewFactory {
  private let registrar: FlutterPluginRegistrar
  private static let name = "picpic/home_tab_bar"

  init(_ registrar: FlutterPluginRegistrar) { self.registrar = registrar }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: name, binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, reply in
      guard call.method == "supported" else { reply(FlutterMethodNotImplemented); return }
      if #available(iOS 26, *) { reply(true) } else { reply(false) }
    }
    if #available(iOS 26, *) { registrar.register(HomeTabBarFactory(registrar), withId: name) }
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol { FlutterStandardMessageCodec.sharedInstance() }

  func create(withFrame frame: CGRect, viewIdentifier id: Int64, arguments: Any?) -> FlutterPlatformView {
    guard #available(iOS 26, *) else { preconditionFailure("Requires iOS 26") }
    let channel = FlutterMethodChannel(name: "\(Self.name)/\(id)", binaryMessenger: registrar.messenger())
    let key = registrar.lookupKey(forAsset: "assets/home_pose.png")
    let pose = Bundle.main.path(forResource: key, ofType: nil).flatMap(UIImage.init(contentsOfFile:))
    let labels = arguments as? [String: Any] ?? [:]
    return NativeHomeBar(frame: frame, content: HomeGlassControls(pose: pose, profileSelected: labels["profileSelected"] as? Bool ?? false, posesLabel: labels["poses"] as? String ?? "姿势", profileLabel: labels["profile"] as? String ?? "我的", cameraLabel: labels["camera"] as? String ?? "打开相机") {
      channel.invokeMethod($0, arguments: nil)
    })
  }
}

@available(iOS 26, *)
private final class NativeHomeBar: NSObject, FlutterPlatformView {
  private let host: UIHostingController<HomeGlassControls>

  init(frame: CGRect, content: HomeGlassControls) {
    host = UIHostingController(rootView: content)
    super.init()
    host.view.isOpaque = false
    host.view.backgroundColor = .clear
    host.safeAreaRegions = []
    host.view.frame = frame
  }

  func view() -> UIView { host.view }
}

@available(iOS 26, *)
private struct HomeGlassControls: View {
  let pose: UIImage?
  let profileSelected: Bool
  let posesLabel: String
  let profileLabel: String
  let cameraLabel: String
  let action: (String) -> Void

  private let ink = Color(red: 90/255, green: 20/255, blue: 35/255)

  var body: some View {
    GlassEffectContainer(spacing: 4) {
      HStack(spacing: 12) {
        Button { action("camera") } label: {
          Image(systemName: "camera.fill").font(.system(size: 24)).frame(width: 56, height: 56)
        }
        .accessibilityLabel(Text(verbatim: cameraLabel))
        .glassEffect(.clear.interactive(), in: Circle())

        HStack(spacing: 6) {
          tab(posesLabel, method: "poses", selected: !profileSelected)
          tab(profileLabel, method: "profile", selected: profileSelected)
        }
        .padding(6)
        .glassEffect(.clear.interactive(), in: Capsule())
      }
      .foregroundStyle(ink)
      .buttonStyle(.plain)
    }
  }

  private func tab(_ title: String, method: String, selected: Bool) -> some View {
    Button { action(method) } label: {
      VStack(spacing: 0) {
        Group {
          if method == "poses", let pose {
            Image(uiImage: pose).renderingMode(.template).resizable().scaledToFit().frame(width: 22)
          } else {
            Image(systemName: method == "poses" ? "figure.dance" : "person.fill")
          }
        }.frame(height: 24)
        Text(title).font(.system(size: 9, weight: .semibold))
      }
      .frame(width: 84, height: 44)
      .background { if selected { Capsule().fill(.quaternary) } }
      .contentShape(Capsule())
    }
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
