package com.poseguide.viitorcam

import android.content.Intent
import com.facebook.CallbackManager
import com.facebook.FacebookCallback
import com.facebook.FacebookException
import com.facebook.login.LoginManager
import com.facebook.login.LoginResult
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val callbacks by lazy { CallbackManager.Factory.create() }
    private var pending: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "viitorcam/facebook")
            .setMethodCallHandler { call, result ->
                when {
                    call.method != "login" -> result.notImplemented()
                    pending != null -> result.error("busy", "Login already in progress", null)
                    else -> login(result)
                }
            }
    }

    private fun login(result: MethodChannel.Result) {
        pending = result
        try {
            val manager = LoginManager.getInstance()
            manager.registerCallback(callbacks, object : FacebookCallback<LoginResult> {
                override fun onSuccess(value: LoginResult) = finishLogin(value.accessToken.token)
                override fun onCancel() = finishLogin(null)
                override fun onError(error: FacebookException) = finishLogin(null)
            })
            manager.logOut()
            manager.logIn(this, listOf("public_profile", "email"))
        } catch (error: RuntimeException) {
            finishLogin(null)
        }
    }

    private fun finishLogin(token: String?) {
        val result = pending
        pending = null
        result?.success(token)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (pending != null && callbacks.onActivityResult(requestCode, resultCode, data)) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        if (pending != null) finishLogin(null)
        super.onDestroy()
    }
}
