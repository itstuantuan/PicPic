import Flutter
import UIKit

#if !targetEnvironment(simulator)
import AFServiceSDK
#endif

/// Alipay account auth only (AFServiceSDK). No pay SDK.
final class LDAlipayLoginPlugin: NSObject {
    static let shared = LDAlipayLoginPlugin()

    static var appId: String { Bundle.main.object(forInfoDictionaryKey: "AlipayAppId") as? String ?? "" }
    static var callbackScheme: String { "zfb" + appId }

    private var pendingResult: FlutterResult?

    func start(result: @escaping FlutterResult) {
#if targetEnvironment(simulator)
        result(["ok": false, "error": "alipay_unavailable"])
#else
        if pendingResult != nil {
            result(["ok": false, "error": "busy"])
            return
        }
        guard !Self.appId.isEmpty else { result(["ok": false, "error": "missing_alipay_app_id"]); return }
        let canOpenAuth = AFServiceCenter.canOpenAuth()
        if canOpenAuth {
            pendingResult = result
        }
        let authURL = "https://authweb.alipay.com/auth?auth_type=PURE_OAUTH_SDK&app_id=\(Self.appId)&scope=auth_user&state="
        let params: [String: Any] = [
            kAFServiceOptionBizParams: ["url": authURL],
            kAFServiceOptionCallbackScheme: Self.callbackScheme,
            // Let the SDK open its download landing page when standard auth
            // is unavailable. That fallback does not invoke the completion.
            kAFServiceOptionNotUseLanding: canOpenAuth,
        ]
        AFServiceCenter.call(.auth, withParams: params, andCompletion: { [weak self] response in
            self?.complete(response)
        })
        if !canOpenAuth {
            // No auth code is produced by the download page. Release Flutter
            // immediately so it can stop loading and allow another attempt.
            result(["ok": false, "downloadFallback": true])
        }
#endif
    }

    @discardableResult
    func handleOpenURL(_ url: URL) -> Bool {
#if targetEnvironment(simulator)
        return false
#else
        guard url.scheme == Self.callbackScheme, url.host == "apmqpdispatch" else {
            return false
        }
        AFServiceCenter.handleResponseURL(url, withCompletion: { [weak self] response in
            self?.complete(response)
        })
        return true
#endif
    }

#if !targetEnvironment(simulator)
    private func complete(_ response: AFAuthServiceResponse?) {
        guard let response else {
            finish(["ok": false, "error": "alipay_auth_error"])
            return
        }
        let result = response.result ?? [:]
        let authCode = result["auth_code"] as? String ?? ""
        let authStatus = (result["authStatus"] as? String ?? "").uppercased()
        if response.responseCode == .success, authCode.isEmpty == false {
            finish(["ok": true, "authCode": authCode])
            return
        }
        if authStatus == "USER_BACK" || authStatus == "USER_CANCEL" {
            finish(["ok": false, "cancelled": true, "error": "canceled"])
            return
        }
        if response.responseCode != .success {
            finish([
                "ok": false,
                "error": "alipay_auth_error",
                "status": response.responseCode.rawValue,
            ])
            return
        }
        finish(["ok": false, "error": "missing_auth_code"])
    }

    private func finish(_ payload: [String: Any]) {
        let callback = pendingResult
        pendingResult = nil
        guard let callback else { return }
        if Thread.isMainThread {
            callback(payload)
        } else {
            DispatchQueue.main.async {
                callback(payload)
            }
        }
    }
#endif
}
