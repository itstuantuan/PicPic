package com.viitor.memo_auth

import android.app.Activity
import android.app.Application
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MemoAuthPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var activity: Activity? = null
    private var controller: OneClickLoginController? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val hostChannel = MethodChannel(binding.binaryMessenger, "memo/auth/host")
        controller = OneClickLoginController(
            appContext = binding.applicationContext,
            hostChannel = hostChannel,
        ) { activity }
        channel = MethodChannel(binding.binaryMessenger, "memo/auth").also {
            it.setMethodCallHandler(this)
        }
        val application = binding.applicationContext
        if (application is Application) {
            FusionActivityTracker.install(application)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        controller = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivity() {
        activity = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "oneClickLogin" -> {
                val login = controller
                if (login == null) {
                    result.success(
                        mapOf("ok" to false, "fallbackPhone" to true, "error" to "no_activity"),
                    )
                } else {
                    login.oneClickLogin(call.arguments as? Map<*, *>, result)
                }
            }
            "dismissOneClickLogin" -> {
                controller?.dismiss()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

}
