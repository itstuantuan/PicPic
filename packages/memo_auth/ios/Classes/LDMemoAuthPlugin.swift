import Flutter
import UIKit

public final class LDMemoAuthPlugin: NSObject, FlutterPlugin, FlutterApplicationLifeCycleDelegate, FlutterSceneLifeCycleDelegate {
    private let oneTapLogin = LDPhoneOneTapLoginPlugin()
    private let hostChannel: FlutterMethodChannel

    init(hostChannel: FlutterMethodChannel) {
        self.hostChannel = hostChannel
        super.init()
        oneTapLogin.hostChannel = hostChannel
    }

    public static func register(with registrar: FlutterPluginRegistrar) {
        let messenger = registrar.messenger()
        let channel = FlutterMethodChannel(name: "memo/auth", binaryMessenger: messenger)
        let host = FlutterMethodChannel(name: "memo/auth/host", binaryMessenger: messenger)
        let instance = LDMemoAuthPlugin(hostChannel: host)
        registrar.addMethodCallDelegate(instance, channel: channel)
        registrar.addApplicationDelegate(instance)
        registrar.addSceneDelegate(instance)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "getChannel":
            result("Home")
        case "prefetchFusion":
            result(nil)
        case "alipayLogin":
            LDAlipayLoginPlugin.shared.start(result: result)
        case "oneClickLogin":
            let args = call.arguments as? [String: Any] ?? [:]
            oneTapLogin.start(
                fusionToken: args["fusionToken"] as? String ?? "",
                schemeCode: args["schemeCode"] as? String ?? "",
                termsURL: args["termsURL"] as? String ?? "",
                privacyURL: args["privacyURL"] as? String ?? "",
                privacyChecked: args["privacyChecked"] as? Bool ?? false,
                result: result
            )
        case "dismissOneClickLogin":
            oneTapLogin.dismiss()
            result(nil)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    public func application(
        _ application: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        if LDAlipayLoginPlugin.shared.handleOpenURL(url) {
            return true
        }
        return false
    }

    @available(iOS 13.0, *)
    public func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
        URLContexts.contains { LDAlipayLoginPlugin.shared.handleOpenURL($0.url) }
    }

    static func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
    }

    static func rootViewController() -> UIViewController? {
        var controller = keyWindow()?.rootViewController
        while let presented = controller?.presentedViewController {
            controller = presented
        }
        return controller
    }
}
