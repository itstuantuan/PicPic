import Flutter
import UIKit

#if targetEnvironment(simulator)
final class LDPhoneOneTapLoginPlugin: NSObject {
    var hostChannel: FlutterMethodChannel?

    func start(
        fusionToken: String,
        schemeCode: String,
        termsURL: String,
        privacyURL: String,
        privacyChecked: Bool,
        result: @escaping FlutterResult
    ) {
        _ = fusionToken
        _ = schemeCode
        _ = termsURL
        _ = privacyURL
        _ = privacyChecked
        result([
            "ok": false,
            "fallbackPhone": true,
            "error": "simulator_unsupported",
        ])
    }

    func dismiss() {}
}
#else
import AlicomFusionAuth

final class LDPhoneOneTapLoginPlugin: NSObject, AlicomFusionAuthDelegate, AlicomFusionAuthUIDelegate {
    private static let templateId = AlicomFusionTemplateId_100001

    var hostChannel: FlutterMethodChannel?

    private var pendingResult: FlutterResult?
    private var handler: AlicomFusionAuthHandler?
    private var cachedToken = ""
    private var schemeCode = ""
    private var termsURL = ""
    private var privacyURL = ""
    private var privacyChecked = false
    private var isAliLoginActive = false
    private var iWantShow = false
    private var otherPhoneButton: UIButton?
    private var backButton: UIButton?
    private var brandHeader: BrandHeaderView?
    private var isLoadingAliToken = false
    private var numberAuthUiShown = false
    private var waitingForDismiss = false
    private var sceneWatchdog: DispatchWorkItem?
    private var loadingOverlay: UIView?
    private var loadingGuard: DispatchWorkItem?
    private var generation: Int = 0

    private func log(_ message: String) {
        hostChannel?.invokeMethod("debugLog", arguments: message)
    }

    private func runOnMain(_ block: @escaping () -> Void) {
        if Thread.isMainThread {
            block()
        } else {
            DispatchQueue.main.async(execute: block)
        }
    }

    func start(
        fusionToken: String,
        schemeCode: String,
        termsURL: String,
        privacyURL: String,
        privacyChecked: Bool,
        result: @escaping FlutterResult
    ) {
        generation &+= 1
        if pendingResult != nil {
            log("start replace pending")
            finish(["ok": false, "cancelled": true, "error": "replaced"])
        }
        log("start")
        waitingForDismiss = false
        hideLoadingOverlay()
        pendingResult = result
        cachedToken = fusionToken
        self.schemeCode = schemeCode
        self.termsURL = termsURL
        self.privacyURL = privacyURL
        self.privacyChecked = privacyChecked
        numberAuthUiShown = false
        armSceneWatchdog()
        handleAliLogin(needShow: true)
    }

    private func handleAliLogin(needShow: Bool) {
        if isAliLoginActive {
            startSceneIfNeeded()
            return
        }
        iWantShow = needShow
        guard isLoadingAliToken == false else {
            return
        }
        guard cachedToken.isEmpty == false, schemeCode.isEmpty == false else {
            finish(["ok": false, "fallbackPhone": true, "error": "missing_token"])
            return
        }
        isLoadingAliToken = true
        let oldHandler = handler
        handler = nil
        oldHandler?.stopScene(withTemplateId: Self.templateId)
        oldHandler?.destroy()
        AlicomFusionAuthHandler.useSDKSupplyUMSDK(false)
        let token = AlicomFusionAuthToken(tokenStr: cachedToken)
        let authHandler = AlicomFusionAuthHandler(token: token, schemeCode: schemeCode)
        handler = authHandler
        authHandler.setFusionAuthDelegate(self)
    }

    private func startSceneIfNeeded() {
        guard let handler, let controller = LDMemoAuthPlugin.rootViewController() else {
            finish(["ok": false, "fallbackPhone": true, "error": "no_view_controller"])
            return
        }
        handler.startSceneUI(withTemplateId: Self.templateId, viewController: controller, delegate: self)
    }

    private func armSceneWatchdog() {
        sceneWatchdog?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.pendingResult != nil, self.numberAuthUiShown == false else {
                return
            }
            self.log("scene watchdog no ui")
            self.finish(["ok": false, "fallbackPhone": true, "error": "one_click_ui_timeout"])
        }
        sceneWatchdog = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: work)
    }

    func onSDKTokenUpdate(_ handler: AlicomFusionAuthHandler) -> AlicomFusionAuthToken {
        if Thread.isMainThread {
            guard handler === self.handler else {
                return AlicomFusionAuthToken(tokenStr: "")
            }
            return AlicomFusionAuthToken(tokenStr: cachedToken)
        }
        let box = LockedTokenBox()
        let semaphore = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { [weak self] in
            guard let self, handler === self.handler else {
                semaphore.signal()
                return
            }
            box.set(self.cachedToken)
            self.fetchFusionToken { [weak self] value in
                if value.isEmpty == false {
                    box.set(value)
                    self?.runOnMain {
                        if handler === self?.handler {
                            self?.cachedToken = value
                        }
                    }
                }
                semaphore.signal()
            }
        }
        _ = semaphore.wait(timeout: .now() + 15)
        return AlicomFusionAuthToken(tokenStr: box.get())
    }

    func onSDKTokenAuthSuccess(_ handler: AlicomFusionAuthHandler) {
        runOnMain { [weak self] in
            guard let self, handler === self.handler else { return }
            self.isLoadingAliToken = false
            self.isAliLoginActive = true
            if self.iWantShow {
                self.startSceneIfNeeded()
                self.iWantShow = false
            }
        }
    }

    func onSDKTokenAuthFailure(_ handler: AlicomFusionAuthHandler, fail failToken: AlicomFusionAuthToken, error: AlicomFusionEvent) {
        runOnMain { [weak self] in
            guard let self, handler === self.handler else { return }
            self.finish(["ok": false, "fallbackPhone": true, "error": error.resultMsg])
        }
    }

    func onVerifySuccess(_ handler: AlicomFusionAuthHandler, nodeName: String, maskToken: String, event: AlicomFusionEvent) {
        runOnMain { [weak self] in
            guard let self, handler === self.handler else { return }
            self.showLoadingOverlay()
            let gen = self.generation
            self.verifyFusionToken(maskToken) { [weak self] status, data in
                self?.runOnMain {
                    guard let self, gen == self.generation, handler === self.handler else { return }
                    self.handleVerifyResult(status, data: data, nodeName: nodeName)
                }
            }
        }
    }

    func onHalfwayVerifySuccess(
        _ handler: AlicomFusionAuthHandler,
        nodeName: String,
        maskToken: String,
        event: AlicomFusionEvent,
        resultBlock: @escaping (Bool) -> Void
    ) {
        runOnMain { [weak self] in
            guard let self, handler === self.handler else {
                resultBlock(false)
                return
            }
            let gen = self.generation
            self.verifyFusionToken(maskToken) { [weak self] status, data in
                guard let self else {
                    resultBlock(false)
                    return
                }
                self.runOnMain {
                    guard gen == self.generation, handler === self.handler else {
                        resultBlock(false)
                        return
                    }
                    let verifyResult = data["VerifyResult"] as? String ?? ""
                    let passed = status == 0 && (verifyResult == "PASS" || (verifyResult.isEmpty && data.isEmpty == false))
                    resultBlock(passed)
                }
            }
        }
    }

    func onVerifyFailed(_ handler: AlicomFusionAuthHandler, nodeName: String, error: AlicomFusionEvent) {
        // 对齐 Android：一键登录失败不 continue 到 SDK 短信页，直接回退自有验证码登录。
        runOnMain { [weak self] in
            guard let self, handler === self.handler else { return }
            self.log("verifyFailed node=\(nodeName) code=\(error.resultCode) \(error.resultMsg)")
            if nodeName == AlicomFusionNodeNameVerifyCodeAuth
                || nodeName == AlicomFusionNodeNameUpGoingAuth {
                // SDK 短信节点失败也统一走自有页，避免停留在 SDK UI。
                self.finish(["ok": false, "fallbackPhone": true, "error": error.resultMsg])
                return
            }
            self.finish([
                "ok": false,
                "fallbackPhone": true,
                "error": "\(error.resultCode) \(error.resultMsg)",
            ])
        }
    }

    func onVerifyInterrupt(_ handler: AlicomFusionAuthHandler, event: AlicomFusionEvent) {
        runOnMain { [weak self] in
            guard let self, handler === self.handler else { return }
            if event.resultCode == AlicomFusionErrorSchemeCodeEmpty {
                self.finish(["ok": false, "fallbackPhone": true, "error": event.resultMsg])
            }
        }
    }

    func onTemplateFinish(_ handler: AlicomFusionAuthHandler, event: AlicomFusionEvent) {
        // 始终异步到下一拍，避免 stopScene 同步重入把授权页拆掉时递归调用。
        DispatchQueue.main.async { [weak self] in
            guard let self, handler === self.handler else { return }
            if self.waitingForDismiss {
                return
            }
            if self.pendingResult != nil {
                self.finish(["ok": false, "cancelled": true, "error": event.resultCode])
                return
            }
            let oldHandler = self.handler
            self.handler = nil
            self.isAliLoginActive = false
            self.numberAuthUiShown = false
            self.hideLoadingOverlayLocked()
            self.sceneWatchdog?.cancel()
            self.sceneWatchdog = nil
            self.waitingForDismiss = true
            oldHandler?.stopScene(withTemplateId: Self.templateId)
            oldHandler?.destroy()
            self.waitingForDismiss = false
        }
    }

    func onGetPhoneNumber(forVerification handler: AlicomFusionAuthHandler, event: AlicomFusionEvent) -> String {
        _ = handler
        _ = event
        return ""
    }

    func onProtocolClick(
        _ handler: AlicomFusionAuthHandler,
        protocolName: String,
        protocolUrl: String,
        event: AlicomFusionEvent
    ) {
        _ = event
        runOnMain { [weak self] in
            guard let self, handler === self.handler else { return }
            var urlString = protocolUrl
            if urlString.isEmpty {
                urlString = protocolName.contains("服务") ? self.termsURL : self.privacyURL
            }
            guard let url = URL(string: urlString) else {
                return
            }
            UIApplication.shared.open(url)
        }
    }

    func onAuthEvent(_ handler: AlicomFusionAuthHandler, eventData event: AlicomFusionEvent) {
        runOnMain { [weak self] in
            guard let self, handler === self.handler else { return }
            if self.waitingForDismiss {
                return
            }
            // 未单独声明的错误（例如未检测到 SIM 1600007）只走 onAuthEvent。
            if isOneClickUnavailable(event.resultCode) || isOneClickUnavailable(event.innerCode) {
                self.log("unavailable code=\(event.resultCode) inner=\(event.innerCode) \(event.resultMsg)")
                let detail = event.innerCode.isEmpty ? event.resultCode : event.innerCode
                self.finish(["ok": false, "fallbackPhone": true, "error": detail])
                return
            }
            if self.isUserLeave(event.resultCode) {
                self.log("leave code=\(event.resultCode) \(event.resultMsg)")
                self.finish(["ok": false, "cancelled": true, "error": event.resultCode])
            }
        }
    }

    func onPhoneNumberVerifyUICustomDefined(
        _ handler: AlicomFusionAuthHandler,
        templateId: String,
        nodeId: String,
        uiModel model: AlicomFusionNumberAuthModel
    ) {
        guard handler === self.handler else { return }
        numberAuthUiShown = true
        sceneWatchdog?.cancel()
        sceneWatchdog = nil
        applyAndroidNumberAuthStyle(model)
    }

    private func applyAndroidNumberAuthStyle(_ model: AlicomFusionNumberAuthModel) {
        let zh = Self.isChinese
        let ink = UIColor(red: 6 / 255, green: 27 / 255, blue: 77 / 255, alpha: 1)
        let accent = UIColor(red: 0, green: 80 / 255, blue: 1, alpha: 1)
        model.logoIsHidden = true
        model.navIsHidden = true
        model.hideNavBackItem = false
        model.changeBtnIsHidden = true
        model.backgroundColor = UIColor(red: 245 / 255, green: 250 / 255, blue: 255 / 255, alpha: 1)
        if let background = Self.flutterImage("assets/images/login_home_background.png")
            ?? Self.flutterImage("assets/images/icon_login_bg.png") {
            model.backgroundImage = background
            model.backgroundImageContentMode = .scaleAspectFill
        }
        model.numberColor = ink
        model.numberFont = UIFont.systemFont(ofSize: 24, weight: .regular)
        model.loginBtnText = NSAttributedString(
            string: zh ? "本机号码一键登录" : "Log in with this phone number",
            attributes: [
                .font: UIFont.systemFont(ofSize: 14, weight: .medium),
                .foregroundColor: UIColor.white,
            ]
        )
        let primary = Self.pillImage(fill: accent)
        let primaryDisabled = Self.pillImage(fill: accent.withAlphaComponent(0.4))
        let primaryPressed = Self.pillImage(fill: accent.withAlphaComponent(0.85))
        model.loginBtnBgImgs = [primary, primaryDisabled, primaryPressed]
        model.checkBoxWH = 16
        model.checkBoxIsChecked = privacyChecked
        model.checkBoxImages = [Self.checkboxImage(checked: false), Self.checkboxImage(checked: true)]
        if termsURL.isEmpty == false {
            model.privacyOne = [zh ? "《服务协议》" : "Terms", termsURL]
        }
        if privacyURL.isEmpty == false {
            model.privacyTwo = [zh ? "《隐私协议》" : "Privacy", privacyURL]
        }
        model.privacyConectTexts = zh ? ["和", "和"] : [" and ", ", "]
        model.privacyPreText = zh ? "我已阅读并同意" : "I have read and agree to "
        model.privacyColors = [
            UIColor(red: 41 / 255, green: 41 / 255, blue: 41 / 255, alpha: 1),
            accent,
        ]
        model.privacyOperatorColor = accent
        model.privacyOneColor = accent
        model.privacyTwoColor = accent
        model.privacyAlignment = .left
        model.privacyFont = UIFont.systemFont(ofSize: 12)
        model.privacyOperatorPreText = zh ? "《" : ""
        model.privacyOperatorSufText = zh ? "》" : ""
        model.privacyOperatorIndex = 2
        model.privacyAlertIsNeedShow = true
        model.privacyAlertTitleContent = zh ? "温馨提示" : "Notice"
        model.privacyAlertBtnContent = zh ? "同意" : "Agree"
        model.privacyAlertCornerRadiusArray = [12, 12, 12, 12].map { NSNumber(value: $0) }
        model.privacyAlertContentColors = model.privacyColors
        model.privacyAlertOneColor = accent
        model.privacyAlertTwoColor = accent
        model.privacyAlertOperatorColor = accent

        let otherPhone = Self.capsuleButton(
            title: zh ? "其他手机号登录" : "Log in with another phone number",
            filled: false
        )
        otherPhone.addTarget(self, action: #selector(onOtherPhoneTap), for: .touchUpInside)
        otherPhoneButton = otherPhone
        model.otherLoginButton = otherPhone
        let back = Self.backButton()
        back.addTarget(self, action: #selector(onBackTap), for: .touchUpInside)
        backButton = back
        let brand = BrandHeaderView(chinese: zh)
        brandHeader = brand
        model.customViewBlock = { superView in
            superView.addSubview(back)
            superView.addSubview(brand)
        }
        model.numberFrameBlock = { screenSize, _, frame in
            let layout = Self.oneClickLayout(screenSize: screenSize, numberSize: frame.size, sloganSize: frame.size)
            return CGRect(x: (screenSize.width - frame.width) / 2, y: layout.numberY, width: frame.width, height: frame.height)
        }
        model.sloganFrameBlock = { screenSize, _, frame in
            let layout = Self.oneClickLayout(screenSize: screenSize, numberSize: frame.size, sloganSize: frame.size)
            return CGRect(x: (screenSize.width - frame.width) / 2, y: layout.sloganY, width: frame.width, height: frame.height)
        }
        model.loginBtnFrameBlock = { screenSize, _, frame in
            let layout = Self.oneClickLayout(screenSize: screenSize, numberSize: frame.size, sloganSize: frame.size)
            return layout.login
        }
        model.privacyFrameBlock = { screenSize, _, frame in
            let layout = Self.oneClickLayout(screenSize: screenSize, numberSize: frame.size, sloganSize: frame.size)
            let height = max(frame.height, 36)
            return CGRect(x: 24, y: layout.privacyY, width: screenSize.width - 48, height: height)
        }
        model.changeBtnFrameBlock = { screenSize, _, _ in
            CGRect(x: 0, y: screenSize.height + 200, width: 1, height: 1)
        }
        model.otherLoginButtonFrameBlock = { screenSize, _, _ in
            let layout = Self.oneClickLayout(screenSize: screenSize, numberSize: .zero, sloganSize: .zero)
            return CGRect(
                x: layout.horizontalInset,
                y: layout.login.maxY + 16,
                width: screenSize.width - layout.horizontalInset * 2,
                height: 52
            )
        }
        model.customViewLayoutBlock = { screenSize, _, _, _, _, _, _, _, _, _, _, _ in
            let top = LDMemoAuthPlugin.keyWindow()?.safeAreaInsets.top ?? 44
            back.frame = CGRect(x: 16, y: top, width: 40, height: 40)
            brand.frame = CGRect(x: 22, y: 230, width: screenSize.width - 54, height: 160)
        }
    }

    @objc private func onBackTap() {
        guard waitingForDismiss == false else { return }
        if pendingResult == nil {
            if handler != nil || isAliLoginActive {
                dismiss()
            }
            return
        }
        finish(["ok": false, "cancelled": true, "error": "back"])
    }

    private struct OneClickFrames {
        let horizontalInset: CGFloat
        let privacyY: CGFloat
        let login: CGRect
        let sloganY: CGFloat
        let numberY: CGFloat
    }

    private static func oneClickLayout(screenSize: CGSize, numberSize: CGSize, sloganSize: CGSize) -> OneClickFrames {
        let bottom = LDMemoAuthPlugin.keyWindow()?.safeAreaInsets.bottom ?? 0
        let inset: CGFloat = 33
        let buttonHeight: CGFloat = 52
        let privacyY = screenSize.height - bottom - 20 - 56
        let otherY = privacyY - 20 - buttonHeight
        let loginY = otherY - 16 - buttonHeight
        let login = CGRect(x: inset, y: loginY, width: screenSize.width - inset * 2, height: buttonHeight)
        let sloganY = loginY - 28
        let numberY = sloganY - max(numberSize.height, 48)
        _ = sloganSize
        return OneClickFrames(
            horizontalInset: inset,
            privacyY: privacyY,
            login: login,
            sloganY: sloganY,
            numberY: numberY
        )
    }

    @objc private func onOtherPhoneTap() {
        guard waitingForDismiss == false else { return }
        if pendingResult == nil {
            if handler != nil || isAliLoginActive {
                dismiss()
            }
            return
        }
        finish(["ok": false, "fallbackPhone": true, "error": "other_phone"])
    }

    private static var isChinese: Bool {
        Locale.preferredLanguages.first?.hasPrefix("zh") == true
    }

    fileprivate static func flutterImage(_ asset: String) -> UIImage? {
        let key = FlutterDartProject.lookupKey(forAsset: asset)
        guard let path = Bundle.main.path(forResource: key, ofType: nil) else {
            return nil
        }
        return UIImage(contentsOfFile: path)
    }

    fileprivate static func backButton() -> UIButton {
        let button = UIButton(type: .custom)
        button.setImage(closeImage(), for: .normal)
        return button
    }

    private static func closeImage() -> UIImage {
        let side: CGFloat = 24
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        return renderer.image { _ in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 6, y: 6))
            path.addLine(to: CGPoint(x: 18, y: 18))
            path.move(to: CGPoint(x: 18, y: 6))
            path.addLine(to: CGPoint(x: 6, y: 18))
            UIColor(red: 6 / 255, green: 27 / 255, blue: 77 / 255, alpha: 1).setStroke()
            path.lineWidth = 1.8
            path.lineCapStyle = .round
            path.stroke()
        }.withRenderingMode(.alwaysOriginal)
    }

    fileprivate static func brandArrowImage() -> UIImage? {
        flutterImage("assets/images/icon_login_deco_line.png")
    }

    private static func pillImage(fill: UIColor) -> UIImage {
        let side: CGFloat = 52
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        let image = renderer.image { _ in
            let path = UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: side, height: side), cornerRadius: side / 2)
            fill.setFill()
            path.fill()
        }
        let cap = side / 2
        return image.resizableImage(withCapInsets: UIEdgeInsets(top: cap, left: cap, bottom: cap, right: cap))
    }

    private static func checkboxImage(checked: Bool) -> UIImage {
        let side: CGFloat = 16
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        return renderer.image { _ in
            let rect = CGRect(x: 0.5, y: 0.5, width: side - 1, height: side - 1)
            let path = UIBezierPath(ovalIn: rect)
            if checked {
                UIColor(red: 0, green: 80 / 255, blue: 1, alpha: 1).setFill()
                path.fill()
                let check = UIBezierPath()
                check.move(to: CGPoint(x: 4, y: 8))
                check.addLine(to: CGPoint(x: 7, y: 11))
                check.addLine(to: CGPoint(x: 12, y: 5))
                UIColor.white.setStroke()
                check.lineWidth = 1.4
                check.lineCapStyle = .round
                check.lineJoinStyle = .round
                check.stroke()
            } else {
                UIColor(white: 0.4, alpha: 1).setStroke()
                path.lineWidth = 1
                path.stroke()
            }
        }
    }

    private static func capsuleButton(title: String, filled: Bool) -> UIButton {
        let button = UIButton(type: .custom)
        button.backgroundColor = filled
            ? UIColor(red: 0, green: 80 / 255, blue: 1, alpha: 1)
            : UIColor(white: 1, alpha: 0.64)
        button.layer.cornerRadius = 26
        button.layer.borderWidth = filled ? 0 : 1
        button.layer.borderColor = UIColor(red: 205 / 255, green: 213 / 255, blue: 231 / 255, alpha: 1).cgColor
        button.setTitle(title, for: .normal)
        button.setTitleColor(filled ? .white : UIColor(white: 0, alpha: 0.65), for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        return button
    }

    func onSMSCodeVerifyUICustomDefined(
        _ handler: AlicomFusionAuthHandler,
        templateId: String,
        nodeId: String,
        isAutoInput: Bool,
        view: AlicomFusionVerifyCodeView
    ) {
        guard handler === self.handler else { return }
        // 对齐 Android onSMSCodeVerifyUICustomView：拦截 SDK 短信验证码页，改起自有验证码登录。
        _ = isAutoInput
        _ = view
        log("intercept sdk sms ui template=\(templateId) node=\(nodeId)")
        finish(["ok": false, "fallbackPhone": true, "error": "fallback_sms"])
    }

    func onSMSSendVerifyUICustomDefined(
        _ handler: AlicomFusionAuthHandler,
        templateId: String,
        nodeId: String,
        smsContent: String,
        receiveNum: String,
        view: AlicomFusionUpGoingView
    ) {
        guard handler === self.handler else { return }
        // 对齐 Android onSMSSendVerifyUICustomView：拦截上行短信页。
        _ = smsContent
        _ = receiveNum
        _ = view
        log("intercept sdk upgoing sms ui template=\(templateId) node=\(nodeId)")
        finish(["ok": false, "fallbackPhone": true, "error": "fallback_sms"])
    }

    private func fetchFusionToken(completion: @escaping (String) -> Void) {
        hostChannel?.invokeMethod("fetchFusionToken", arguments: nil) { result in
            completion((result as? String) ?? "")
        }
    }

    private func verifyFusionToken(_ maskToken: String, completion: @escaping (Int, [String: Any]) -> Void) {
        hostChannel?.invokeMethod("verifyFusionToken", arguments: ["maskToken": maskToken]) { result in
            let map = result as? [String: Any] ?? [:]
            let status: Int
            if let value = map["status"] as? Int {
                status = value
            } else if let value = map["status"] as? NSNumber {
                status = value.intValue
            } else {
                status = -1
            }
            let data = map["data"] as? [String: Any] ?? [:]
            completion(status, data)
        }
    }

    private func handleVerifyResult(_ status: Int, data: [String: Any], nodeName: String) {
        // 业务校验失败一律回退自有手机号页，不再 continueScene 进 SDK 短信页。
        _ = nodeName
        if status != 0 {
            finish(["ok": false, "fallbackPhone": true, "error": "verify_failed", "status": status])
            return
        }
        let verifyResult = data["VerifyResult"] as? String ?? ""
        if verifyResult.isEmpty {
            if data.isEmpty == false, let user = jsonString(data) {
                finishKeepingUI(["ok": true, "keepOpen": true, "loginType": 0, "user": user])
            } else {
                finish(["ok": false, "fallbackPhone": true, "error": "empty_user"])
            }
            return
        }
        if verifyResult == "PASS", let user = jsonString(data) {
            finishKeepingUI(["ok": true, "keepOpen": true, "loginType": 0, "user": user])
            return
        }
        finish(["ok": false, "fallbackPhone": true, "error": verifyResult])
    }

    private func isOneClickUnavailable(_ code: String) -> Bool {
        switch code {
        case AlicomFusionNumberAuthInitFail,
             AlicomFusionNumberAuthPresentFail,
             AlicomFusionNumberAuthGetTokenFail,
             AlicomFusionNumberAuthInnerCodeNoSIMCard,
             AlicomFusionNumberAuthInnerCodeNoCellularNetwork,
             AlicomFusionNumberAuthInnerCodeUnknownOperator,
             AlicomFusionNumberAuthInnerCodeGetOperatorInfoFailed,
             AlicomFusionNumberAuthInnerCodeGetMaskPhoneFailed,
             AlicomFusionNumberAuthInnerCodeEnvCheckFail,
             AlicomFusionNumberAuthCodeLoginControllerPresentFailed,
             AlicomFusionErrorSchemeCodeEmpty,
             AlicomFusionErrorMaskTokenLoading,
             "600007",
             "600008",
             "600009",
             "600012",
             "600025":
            return true
        default:
            return false
        }
    }

    private func isUserLeave(_ code: String) -> Bool {
        code == AlicomFusionNumberAuthDisMiss
            || code == AlicomFusionNumberAuthBackBtnClickEvent
            || code == AlicomFusionNumberAuthCodeLoginControllerClickCancel
            || code == AlicomFusionVerifyCodeDisMiss
            || code == AlicomFusionVerifyCodeBackClickEvent
            || code == AlicomFusionUpGoingDisMiss
            || code == AlicomFusionUpGoingBackClickEvent
            || code == AlicomFusionGraphAuthDisMiss
            || code == AlicomFusionGraphAuthBackClickEvent
            || code == AlicomFusionTemplateEnd
            || code == AlicomFusionTemplateEndSuccess
    }

    private func showLoadingOverlay() {
        runOnMain { [weak self] in
            guard let self else { return }
            self.hideLoadingOverlayLocked()
            guard let hostView = LDMemoAuthPlugin.rootViewController()?.view ?? LDMemoAuthPlugin.keyWindow() else {
                return
            }
            let overlay = UIView(frame: hostView.bounds)
            overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            overlay.backgroundColor = UIColor.white.withAlphaComponent(0.2)
            overlay.isUserInteractionEnabled = true

            let indicator = UIActivityIndicatorView(style: .large)
            indicator.color = UIColor(red: 0, green: 80 / 255, blue: 1, alpha: 1)
            indicator.translatesAutoresizingMaskIntoConstraints = false
            indicator.startAnimating()
            overlay.addSubview(indicator)
            NSLayoutConstraint.activate([
                indicator.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
                indicator.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
            ])

            hostView.addSubview(overlay)
            self.loadingOverlay = overlay

            let guardWork = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.log("loading guard timeout")
                if self.pendingResult != nil && self.waitingForDismiss == false {
                    self.finish(["ok": false, "fallbackPhone": true, "error": "verify_timeout"])
                } else {
                    self.dismiss()
                }
            }
            self.loadingGuard = guardWork
            DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: guardWork)
        }
    }

    private func hideLoadingOverlay() {
        runOnMain { [weak self] in
            self?.hideLoadingOverlayLocked()
        }
    }

    private func hideLoadingOverlayLocked() {
        loadingGuard?.cancel()
        loadingGuard = nil
        loadingOverlay?.removeFromSuperview()
        loadingOverlay = nil
    }

    func dismiss() {
        runOnMain { [weak self] in
            guard let self else { return }
            self.log("dismiss")
            self.generation &+= 1
            self.hideLoadingOverlayLocked()
            self.sceneWatchdog?.cancel()
            self.sceneWatchdog = nil
            let callback = self.pendingResult
            self.pendingResult = nil
            let oldHandler = self.handler
            self.handler = nil
            self.numberAuthUiShown = false
            self.isAliLoginActive = false
            self.iWantShow = false
            self.isLoadingAliToken = false
            self.otherPhoneButton = nil
            self.backButton = nil
            self.brandHeader = nil
            self.waitingForDismiss = true
            oldHandler?.stopScene(withTemplateId: Self.templateId)
            oldHandler?.destroy()
            self.waitingForDismiss = false
            if callback != nil {
                callback?(["ok": false, "cancelled": true, "error": "dismissed"])
            }
        }
    }

    private func finishKeepingUI(_ payload: [String: Any]) {
        runOnMain { [weak self] in
            guard let self, self.pendingResult != nil else {
                return
            }
            self.log("finish ok=true keepOpen=true")
            self.waitingForDismiss = true
            self.sceneWatchdog?.cancel()
            self.sceneWatchdog = nil
            self.otherPhoneButton?.isUserInteractionEnabled = false
            self.backButton?.isUserInteractionEnabled = false
            let callback = self.pendingResult
            self.pendingResult = nil
            callback?(payload)
        }
    }

    private func finish(_ payload: [String: Any]) {
        runOnMain { [weak self] in
            guard let self else { return }
            guard self.pendingResult != nil else {
                self.hideLoadingOverlayLocked()
                return
            }
            self.generation &+= 1
            let ok = payload["ok"] as? Bool ?? false
            let cancelled = payload["cancelled"] as? Bool ?? false
            let error = payload["error"] as? String ?? ""
            self.log("finish ok=\(ok) cancelled=\(cancelled) error=\(error)")
            self.hideLoadingOverlayLocked()
            self.sceneWatchdog?.cancel()
            self.sceneWatchdog = nil
            self.numberAuthUiShown = false
            let callback = self.pendingResult
            self.pendingResult = nil
            let oldHandler = self.handler
            self.handler = nil
            self.isAliLoginActive = false
            self.iWantShow = false
            self.isLoadingAliToken = false
            self.otherPhoneButton = nil
            self.backButton = nil
            self.brandHeader = nil
            self.waitingForDismiss = true
            oldHandler?.stopScene(withTemplateId: Self.templateId)
            oldHandler?.destroy()
            self.waitingForDismiss = false
            callback?(payload)
        }
    }

    private func jsonString(_ object: [String: Any]) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: []) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}

private final class BrandHeaderView: UIView {
    private let arrow = UIImageView()
    private let headline1 = UILabel()
    private let headline2 = UILabel()
    private let tagline = UILabel()
    private let chinese: Bool

    init(chinese: Bool) {
        self.chinese = chinese
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        arrow.contentMode = .scaleAspectFit
        arrow.image = LDPhoneOneTapLoginPlugin.brandArrowImage()
        let ink = UIColor(red: 6 / 255, green: 27 / 255, blue: 77 / 255, alpha: 1)
        headline1.text = "ViiTorCam"
        headline2.text = chinese ? "登录" : "Sign in"
        tagline.text = ""
        headline1.textColor = ink
        headline2.textColor = ink
        tagline.textColor = ink
        headline1.numberOfLines = 2
        headline2.numberOfLines = 2
        tagline.numberOfLines = 2
        if chinese {
            headline1.font = UIFont.systemFont(ofSize: 26, weight: .bold)
            headline2.font = UIFont.systemFont(ofSize: 24, weight: .bold)
            tagline.font = UIFont(name: "Georgia", size: 14) ?? UIFont.systemFont(ofSize: 14)
        } else {
            let serif = UIFont(name: "Georgia-Bold", size: 32) ?? UIFont.systemFont(ofSize: 32, weight: .bold)
            headline1.font = serif
            headline2.font = serif
            tagline.font = UIFont(name: "Georgia", size: 17) ?? UIFont.systemFont(ofSize: 17)
        }
        addSubview(arrow)
        addSubview(headline1)
        addSubview(headline2)
        addSubview(tagline)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        arrow.frame = CGRect(x: 0, y: 0, width: 91, height: 7)
        let first = headline1.sizeThatFits(CGSize(width: width, height: 80))
        headline1.frame = CGRect(x: 0, y: 17, width: width, height: first.height)
        let second = headline2.sizeThatFits(CGSize(width: width, height: 80))
        headline2.frame = CGRect(x: 0, y: headline1.frame.maxY + 8, width: width, height: second.height)
        let third = tagline.sizeThatFits(CGSize(width: width, height: 40))
        tagline.frame = CGRect(x: 0, y: headline2.frame.maxY + 7, width: width, height: third.height)
    }
}

private final class LockedTokenBox {
    private let lock = NSLock()
    private var value = ""

    func set(_ next: String) {
        lock.lock()
        value = next
        lock.unlock()
    }

    func get() -> String {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}
#endif
