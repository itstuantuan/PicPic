package com.viitor.memo_auth

import android.app.Activity
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.telephony.TelephonyManager
import com.alicom.fusion.auth.AlicomFusionAuthCallBack
import com.alicom.fusion.auth.AlicomFusionAuthUICallBack
import com.alicom.fusion.auth.AlicomFusionBusiness
import com.alicom.fusion.auth.HalfWayVerifyResult
import com.alicom.fusion.auth.error.AlicomFusionEvent
import com.alicom.fusion.auth.numberauth.FusionNumberAuthModel
import com.alicom.fusion.auth.smsauth.AlicomFusionVerifyCodeView
import com.alicom.fusion.auth.token.AlicomFusionAuthToken
import com.alicom.fusion.auth.upsms.AlicomFusionUpSMSView
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Drives Aliyun fusion one-tap login on the host activity. Network stays on
 * the Dart side through `memo/auth/host`.
 */
class OneClickLoginController(
    private val appContext: Context,
    private val hostChannel: MethodChannel,
    private val activityProvider: () -> Activity?,
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var fusionBusiness: AlicomFusionBusiness? = null
    private var pendingResult: MethodChannel.Result? = null
    private var cachedToken = ""
    private var schemeCode = ""
    private var boundToken = ""
    private var boundScheme = ""
    private var termsUrl = ""
    private var privacyUrl = ""
    private var privacyChecked = false
    private var sdkReady = false
    private var wantShow = false
    private var numberAuthUiShown = false
    private var waitingForDismiss = false
    private var tokenAttempts = 0
    private var generation = 0
    private var closing = false
    private var watchdog: Runnable? = null

    private val authCallback = object : AlicomFusionAuthCallBack {
        override fun onSDKTokenUpdate(): AlicomFusionAuthToken = refreshToken()

        override fun onSDKTokenAuthSuccess() {
            runOnMain {
                sdkReady = true
                tokenAttempts = 0
                if (wantShow) {
                    startScene()
                }
            }
        }

        override fun onSDKTokenAuthFailure(authToken: AlicomFusionAuthToken, event: AlicomFusionEvent) {
            runOnMain {
                sdkReady = false
                if (tokenAttempts >= 3) {
                    log("token auth failed ${event.errorCode} ${event.errorMsg}")
                    fail(
                        mapOf(
                            "ok" to false,
                            "fallbackPhone" to true,
                            "error" to "${event.errorCode} ${event.errorMsg}",
                        ),
                    )
                    return@runOnMain
                }
                tokenAttempts += 1
                hostChannel.invokeMethod("fetchFusionToken", null, object : MethodChannel.Result {
                    override fun success(result: Any?) {
                        val next = result as? String
                        if (next.isNullOrEmpty()) {
                            fail(
                                mapOf(
                                    "ok" to false,
                                    "fallbackPhone" to true,
                                    "error" to "${event.errorCode} ${event.errorMsg}",
                                ),
                            )
                            return
                        }
                        cachedToken = next
                        boundToken = next
                        val updated = AlicomFusionAuthToken()
                        updated.authToken = next
                        try {
                            fusionBusiness?.updateToken(updated)
                        } catch (error: Exception) {
                            log("updateToken failed ${error.message}")
                            fail(
                                mapOf(
                                    "ok" to false,
                                    "fallbackPhone" to true,
                                    "error" to (error.message ?: "update_token_failed"),
                                ),
                            )
                        }
                    }

                    override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
                        fail(
                            mapOf(
                                "ok" to false,
                                "fallbackPhone" to true,
                                "error" to (errorMessage ?: errorCode),
                            ),
                        )
                    }

                    override fun notImplemented() {
                        fail(
                            mapOf(
                                "ok" to false,
                                "fallbackPhone" to true,
                                "error" to "not_implemented",
                            ),
                        )
                    }
                })
            }
        }

        override fun onVerifySuccess(verifyToken: String, nodeName: String, event: AlicomFusionEvent) {
            runOnMain {
                if (waitingForDismiss || pendingResult == null) {
                    return@runOnMain
                }
                AuthLoadingOverlay.show {
                    log("loading guard timeout")
                    if (pendingResult != null && !waitingForDismiss) {
                        failOnMain(
                            mapOf(
                                "ok" to false,
                                "fallbackPhone" to true,
                                "error" to "verify_timeout",
                            ),
                        )
                    } else if (waitingForDismiss) {
                        dismiss()
                    }
                }
                val gen = generation
                verifyFusion(verifyToken, gen) { status, data, error ->
                    if (gen != generation || waitingForDismiss || pendingResult == null) {
                        return@verifyFusion
                    }
                    if (error != null) {
                        fail(mapOf("ok" to false, "fallbackPhone" to true, "error" to error))
                        return@verifyFusion
                    }
                    if (passed(status, data)) {
                        val user = jsonString(data)
                        if (user == null) {
                            fail(mapOf("ok" to false, "fallbackPhone" to true, "error" to "empty_user"))
                        } else {
                            succeedKeepOpen(user)
                        }
                        return@verifyFusion
                    }
                    if (status != 0) {
                        fail(
                            mapOf(
                                "ok" to false,
                                "fallbackPhone" to true,
                                "error" to "verify_failed",
                                "status" to status,
                            ),
                        )
                    } else {
                        val verify = data["VerifyResult"] as? String ?: ""
                        fail(
                            mapOf(
                                "ok" to false,
                                "fallbackPhone" to true,
                                "error" to if (verify.isEmpty()) "empty_user" else verify,
                            ),
                        )
                    }
                }
            }
        }

        override fun onHalfWayVerifySuccess(
            nodeName: String,
            maskToken: String,
            event: AlicomFusionEvent,
            result: HalfWayVerifyResult,
        ) {
            runOnMain {
                val gen = generation
                verifyFusion(maskToken, gen) { status, data, error ->
                    if (gen != generation || error != null) {
                        result.verifyResult(false)
                    } else {
                        result.verifyResult(passed(status, data))
                    }
                }
            }
        }

        override fun onVerifyFailed(event: AlicomFusionEvent, nodeName: String) {
            runOnMain {
                log("verifyFailed node=$nodeName code=${event.errorCode} ${event.errorMsg}")
                fail(
                    mapOf(
                        "ok" to false,
                        "fallbackPhone" to true,
                        "error" to "${event.errorCode} ${event.errorMsg}",
                    ),
                )
            }
        }

        override fun onTemplateFinish(event: AlicomFusionEvent) {
            runOnMain {
                if (waitingForDismiss || closing) {
                    return@runOnMain
                }
                log("leave code=${event.errorCode} ${event.errorMsg}")
                fail(
                    mapOf(
                        "ok" to false,
                        "cancelled" to true,
                        "error" to (event.errorCode ?: ""),
                    ),
                )
            }
        }

        override fun onAuthEvent(event: AlicomFusionEvent?) {
            if (event == null) {
                return
            }
            runOnMain {
                if (waitingForDismiss) {
                    return@runOnMain
                }
                val code = event.errorCode
                val inner = event.innerCode
                if (isUserLeave(code)) {
                    log("leave code=$code ${event.errorMsg}")
                    return@runOnMain
                }
                if (isOneClickUnavailable(code) || isOneClickUnavailable(inner)) {
                    val detail = if (inner.isNullOrEmpty()) code ?: "" else inner
                    log("unavailable code=$code inner=$inner ${event.errorMsg}")
                    fail(
                        mapOf(
                            "ok" to false,
                            "fallbackPhone" to true,
                            "error" to "one_click_unavailable $detail",
                        ),
                    )
                }
            }
        }

        override fun onGetPhoneNumberForVerification(nodeName: String, event: AlicomFusionEvent): String = ""

        override fun onVerifyInterrupt(event: AlicomFusionEvent?) {
            if (event == null) {
                return
            }
            runOnMain {
                if (isOneClickUnavailable(event.errorCode) || isOneClickUnavailable(event.innerCode)) {
                    log(
                        "interrupt code=${event.errorCode} inner=${event.innerCode} ${event.errorMsg}",
                    )
                    fail(
                        mapOf(
                            "ok" to false,
                            "fallbackPhone" to true,
                            "error" to "${event.errorCode} ${event.errorMsg}",
                        ),
                    )
                }
            }
        }
    }

    fun prefetch(args: Map<*, *>?) {
        runOnMain {
            if (args?.get("hostConsent") != true) {
                return@runOnMain
            }
            if (FusionActivityTracker.sessionActive || pendingResult != null) {
                return@runOnMain
            }
            val token = args?.get("fusionToken") as? String
            val scheme = args?.get("schemeCode") as? String
            if (token.isNullOrEmpty() || scheme.isNullOrEmpty()) {
                return@runOnMain
            }
            if (fusionBusiness != null && boundToken == token && boundScheme == scheme) {
                return@runOnMain
            }
            cachedToken = token
            schemeCode = scheme
            initSdk()
        }
    }

    fun oneClickLogin(args: Map<*, *>?, result: MethodChannel.Result) {
        runOnMain {
            if (args?.get("hostConsent") != true) {
                result.success(
                    mapOf("ok" to false, "fallbackPhone" to true, "error" to "privacy_required"),
                )
                return@runOnMain
            }
            if (!hasSim(appContext)) {
                log("skip no sim")
                result.success(mapOf("ok" to false, "fallbackPhone" to true, "error" to "no_sim"))
                return@runOnMain
            }
            val fusionToken = args?.get("fusionToken") as? String ?: ""
            val scheme = args?.get("schemeCode") as? String ?: ""
            if (fusionToken.isEmpty() || scheme.isEmpty()) {
                result.success(mapOf("ok" to false, "fallbackPhone" to true, "error" to "missing_token"))
                return@runOnMain
            }
            val host = activityProvider()
            if (host == null || host.isFinishing || host.isDestroyed) {
                result.success(mapOf("ok" to false, "fallbackPhone" to true, "error" to "no_activity"))
                return@runOnMain
            }
            if (pendingResult != null) {
                log("start replace pending")
                val previous = pendingResult
                pendingResult = null
                previous?.success(mapOf("ok" to false, "cancelled" to true, "error" to "replaced"))
                closeSdk()
            }
            pendingResult = result
            cachedToken = fusionToken
            schemeCode = scheme
            termsUrl = args?.get("termsURL") as? String ?: ""
            privacyUrl = args?.get("privacyURL") as? String ?: ""
            privacyChecked = args?.get("privacyChecked") as? Boolean ?: false
            waitingForDismiss = false
            numberAuthUiShown = false
            wantShow = true
            tokenAttempts = 0
            FusionActivityTracker.sessionActive = true
            log("start")
            armWatchdog()
            if (sdkReady && fusionBusiness != null && boundToken == fusionToken && boundScheme == scheme) {
                startScene()
            } else {
                initSdk()
            }
        }
    }

    fun dismiss() {
        runOnMain {
            AuthLoadingOverlay.hide()
            val callback = pendingResult
            pendingResult = null
            if (callback != null) {
                waitingForDismiss = true
            }
            closeSdk()
            cancelWatchdog()
            callback?.success(mapOf("ok" to false, "cancelled" to true, "error" to "dismissed"))
        }
    }

    private fun initSdk() {
        if (cachedToken.isEmpty() || schemeCode.isEmpty()) {
            fail(mapOf("ok" to false, "fallbackPhone" to true, "error" to "missing_token"))
            return
        }
        if (fusionBusiness != null && sdkReady && boundToken == cachedToken && boundScheme == schemeCode) {
            if (wantShow) {
                startScene()
            }
            return
        }
        try {
            fusionBusiness?.destory()
        } catch (error: Exception) {
            log("destory failed ${error.message}")
        }
        fusionBusiness = AlicomFusionBusiness()
        try {
            AlicomFusionBusiness.useSDKSupplyUMSDK(false, "")
        } catch (error: Throwable) {
            log("useSDKSupplyUMSDK failed ${error.message}")
        }
        boundToken = cachedToken
        boundScheme = schemeCode
        sdkReady = false
        val authToken = AlicomFusionAuthToken()
        authToken.authToken = cachedToken
        try {
            val business = fusionBusiness ?: return
            business.initWithToken(appContext, schemeCode, authToken)
            business.setAlicomFusionAuthCallBack(authCallback)
        } catch (error: Exception) {
            log("initWithToken failed ${error.message}")
            fail(
                mapOf(
                    "ok" to false,
                    "fallbackPhone" to true,
                    "error" to (error.message ?: "init_failed"),
                ),
            )
        }
    }

    private fun startScene() {
        if (!wantShow) {
            return
        }
        val host = activityProvider()
        if (host == null || host.isFinishing || host.isDestroyed) {
            fail(mapOf("ok" to false, "fallbackPhone" to true, "error" to "no_activity"))
            return
        }
        val business = fusionBusiness
        if (business == null) {
            fail(mapOf("ok" to false, "fallbackPhone" to true, "error" to "no_activity"))
            return
        }
        wantShow = false
        numberAuthUiShown = false
        try {
            business.startSceneWithTemplateId(host, TEMPLATE_ID, buildUiCallback())
        } catch (error: Exception) {
            log("startScene failed ${error.message}")
            fail(
                mapOf(
                    "ok" to false,
                    "fallbackPhone" to true,
                    "error" to (error.message ?: "start_scene_failed"),
                ),
            )
        }
    }

    private fun buildUiCallback(): AlicomFusionAuthUICallBack {
        val configurer = OneClickUiConfigurer(
            appContext = appContext,
            termsUrl = termsUrl,
            privacyUrl = privacyUrl,
            privacyChecked = privacyChecked,
            onOtherPhone = {
                log("other phone")
                fail(mapOf("ok" to false, "fallbackPhone" to true, "error" to "other_phone"))
            },
        )
        return object : AlicomFusionAuthUICallBack {
            override fun onPhoneNumberVerifyUICustomView(
                templateId: String,
                nodeId: String,
                model: FusionNumberAuthModel,
            ) {
                runOnMain {
                    numberAuthUiShown = true
                    cancelWatchdog()
                    configurer.apply(model)
                }
            }

            override fun onSMSCodeVerifyUICustomView(
                templateId: String,
                nodeId: String,
                auto: Boolean,
                view: AlicomFusionVerifyCodeView,
            ) {
                runOnMain {
                    log("intercept sdk sms ui template=$templateId node=$nodeId")
                    fail(mapOf("ok" to false, "fallbackPhone" to true, "error" to "fallback_sms"))
                }
            }

            override fun onSMSSendVerifyUICustomView(
                templateId: String,
                nodeId: String,
                view: AlicomFusionUpSMSView,
                receivePhoneNumber: String,
                verifyCode: String,
            ) {
                runOnMain {
                    log("intercept sdk upgoing sms ui template=$templateId node=$nodeId")
                    fail(mapOf("ok" to false, "fallbackPhone" to true, "error" to "fallback_sms"))
                }
            }
        }
    }

    private fun refreshToken(): AlicomFusionAuthToken {
        val updated = AlicomFusionAuthToken()
        if (Looper.myLooper() == Looper.getMainLooper()) {
            updated.authToken = cachedToken
            return updated
        }
        val latch = CountDownLatch(1)
        val holder = arrayOfNulls<String>(1)
        mainHandler.post {
            try {
                hostChannel.invokeMethod("fetchFusionToken", null, object : MethodChannel.Result {
                    override fun success(result: Any?) {
                        holder[0] = result as? String
                        latch.countDown()
                    }

                    override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
                        latch.countDown()
                    }

                    override fun notImplemented() {
                        latch.countDown()
                    }
                })
            } catch (error: Exception) {
                log("fetchFusionToken failed ${error.message}")
                latch.countDown()
            }
        }
        try {
            latch.await(15, TimeUnit.SECONDS)
        } catch (error: InterruptedException) {
            Thread.currentThread().interrupt()
        }
        val fetched = holder[0]
        if (!fetched.isNullOrEmpty()) {
            cachedToken = fetched
        }
        updated.authToken = cachedToken
        return updated
    }

    private fun verifyFusion(
        maskToken: String,
        gen: Int,
        completion: (status: Int, data: Map<*, *>, error: String?) -> Unit,
    ) {
        hostChannel.invokeMethod(
            "verifyFusionToken",
            mapOf("maskToken" to maskToken),
            object : MethodChannel.Result {
                override fun success(result: Any?) {
                    if (gen != generation) {
                        return
                    }
                    val parsed = parseVerify(result)
                    completion(parsed.first, parsed.second, null)
                }

                override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
                    if (gen != generation) {
                        return
                    }
                    completion(-1, emptyMap<String, Any>(), errorMessage ?: errorCode)
                }

                override fun notImplemented() {
                    if (gen != generation) {
                        return
                    }
                    completion(-1, emptyMap<String, Any>(), "not_implemented")
                }
            },
        )
    }

    private fun succeedKeepOpen(user: String) {
        if (pendingResult == null || waitingForDismiss) {
            return
        }
        cancelWatchdog()
        waitingForDismiss = true
        log("finish ok=true cancelled=false error=")
        val callback = pendingResult
        pendingResult = null
        callback?.success(
            mapOf(
                "ok" to true,
                "keepOpen" to true,
                "fallbackPhone" to false,
                "loginType" to 0,
                "user" to user,
            ),
        )
    }

    private fun fail(payload: Map<String, Any?>) {
        runOnMain { failOnMain(payload) }
    }

    private fun failOnMain(payload: Map<String, Any?>) {
        if (waitingForDismiss) {
            return
        }
        if (pendingResult == null) {
            if (FusionActivityTracker.sessionActive) {
                log("close leftover auth session")
                AuthLoadingOverlay.hide()
                closeSdk()
            }
            return
        }
        val callback = pendingResult ?: return
        pendingResult = null
        val error = payload["error"] as? String ?: ""
        val cancelled = payload["cancelled"] as? Boolean ?: false
        log("finish ok=false cancelled=$cancelled error=$error")
        cancelWatchdog()
        AuthLoadingOverlay.hide()
        closeSdk()
        callback.success(payload)
    }

    @Suppress("DEPRECATION")
    private fun closeSdk() {
        if (closing) {
            return
        }
        closing = true
        generation += 1
        FusionActivityTracker.sessionActive = false
        numberAuthUiShown = false
        wantShow = false
        sdkReady = false
        tokenAttempts = 0
        val activities = FusionActivityTracker.trackedActivities()
        if (Build.VERSION.SDK_INT >= 34) {
            activities.forEach { activity ->
                try {
                    activity.overrideActivityTransition(Activity.OVERRIDE_TRANSITION_CLOSE, 0, 0)
                } catch (error: Exception) {
                    log("overrideActivityTransition failed ${error.message}")
                }
            }
        }
        val business = fusionBusiness
        fusionBusiness = null
        boundToken = ""
        boundScheme = ""
        try {
            business?.stopSceneWithTemplateId(TEMPLATE_ID)
        } catch (error: Exception) {
            log("stopScene failed ${error.message}")
        }
        activities.forEach { activity ->
            try {
                if (!activity.isFinishing) {
                    activity.finish()
                }
                activity.overridePendingTransition(0, 0)
            } catch (error: Exception) {
                log("overridePendingTransition failed ${error.message}")
            }
        }
        try {
            business?.destory()
        } catch (error: Exception) {
            log("destory failed ${error.message}")
        } finally {
            waitingForDismiss = false
            closing = false
        }
    }

    private fun armWatchdog() {
        cancelWatchdog()
        val task = Runnable {
            if (numberAuthUiShown || pendingResult == null || waitingForDismiss) {
                return@Runnable
            }
            log("scene watchdog no ui")
            fail(mapOf("ok" to false, "fallbackPhone" to true, "error" to "one_click_ui_timeout"))
        }
        watchdog = task
        mainHandler.postDelayed(task, SCENE_UI_TIMEOUT_MS)
    }

    private fun cancelWatchdog() {
        watchdog?.let { mainHandler.removeCallbacks(it) }
        watchdog = null
    }

    private fun log(message: String) {
        if (message.isEmpty()) {
            return
        }
        val send = Runnable {
            try {
                hostChannel.invokeMethod("debugLog", message)
            } catch (_: Exception) {
            }
        }
        if (Looper.myLooper() == Looper.getMainLooper()) {
            send.run()
        } else {
            mainHandler.post(send)
        }
    }

    private fun runOnMain(action: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            action()
        } else {
            mainHandler.post(action)
        }
    }

    private companion object {
        const val TEMPLATE_ID = "100001"
        const val SCENE_UI_TIMEOUT_MS = 8_000L
        const val PREF_NAME = "FlutterSharedPreferences"
        const val PRIVACY_KEY = "flutter.KLDPrivacyPolicyAgreedKey"

        @Suppress("DEPRECATION")
        fun hasSim(context: Context): Boolean {
            val tm = context.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
                ?: return false
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val slots = tm.phoneCount
                if (slots <= 0) {
                    return false
                }
                for (slot in 0 until slots) {
                    val state = try {
                        tm.getSimState(slot)
                    } catch (_: RuntimeException) {
                        return true
                    }
                    if (state != TelephonyManager.SIM_STATE_ABSENT) {
                        return true
                    }
                }
                return false
            }
            @Suppress("DEPRECATION")
            return tm.simState != TelephonyManager.SIM_STATE_ABSENT
        }

        fun isOneClickUnavailable(code: String?): Boolean {
            if (code.isNullOrEmpty()) {
                return false
            }
            return when (code) {
                "400002",
                "400004",
                "400007",
                "600007",
                "600008",
                "600009",
                "600012",
                "600025",
                "1600002",
                "1600004",
                "1600007",
                "1600008",
                "1600009",
                "1600012",
                "1600025",
                "900002",
                "900005",
                -> true
                else -> false
            }
        }

        fun isUserLeave(code: String?): Boolean {
            return code == "400005" ||
                code == "410010" ||
                code == "1700000" ||
                code == "510001" ||
                code == "510004" ||
                code == "610001" ||
                code == "610004" ||
                code == "110009" ||
                code == "110010" ||
                code == "100004" ||
                code == "110005"
        }

        fun passed(status: Int, data: Map<*, *>): Boolean {
            if (status != 0) {
                return false
            }
            val verify = data["VerifyResult"] as? String ?: ""
            return verify == "PASS" || (verify.isEmpty() && data.isNotEmpty())
        }

        fun parseVerify(raw: Any?): Pair<Int, Map<*, *>> {
            val map = raw as? Map<*, *> ?: return -1 to emptyMap<String, Any>()
            val status = when (val value = map["status"]) {
                is Int -> value
                is Long -> value.toInt()
                is Double -> value.toInt()
                is Float -> value.toInt()
                is Number -> value.toInt()
                else -> -1
            }
            val data = map["data"] as? Map<*, *> ?: emptyMap<String, Any>()
            return status to data
        }

        fun jsonString(data: Map<*, *>): String? {
            if (data.isEmpty()) {
                return null
            }
            return try {
                toJson(data)?.toString()
            } catch (_: Exception) {
                null
            }
        }

        fun toJson(value: Any?): Any? {
            return when (value) {
                null -> null
                is Map<*, *> -> JSONObject().apply {
                    value.forEach { (key, item) ->
                        put(key.toString(), toJson(item) ?: JSONObject.NULL)
                    }
                }
                is List<*> -> JSONArray().apply {
                    value.forEach { item -> put(toJson(item) ?: JSONObject.NULL) }
                }
                is Boolean, is Int, is Long, is Double, is String -> value
                is Number -> value.toDouble()
                else -> value.toString()
            }
        }
    }
}
