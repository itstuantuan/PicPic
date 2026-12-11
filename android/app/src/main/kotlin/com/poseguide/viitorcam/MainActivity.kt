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

    private var cameraPermissionReply: MethodChannel.Result? = null
    private val cameraPermissionCode = 31842

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "viitorcam/settings")
            .setMethodCallHandler { call, result ->
                if (call.method == "requestInitialCameraPermission") {
                    val camera = android.Manifest.permission.CAMERA
                    val prefs = getSharedPreferences("media_permissions", MODE_PRIVATE)
                    if (checkSelfPermission(camera) == android.content.pm.PackageManager.PERMISSION_GRANTED ||
                        prefs.getBoolean("camera_requested", false) || cameraPermissionReply != null) {
                        result.success(null)
                    } else {
                        cameraPermissionReply = result
                        prefs.edit().putBoolean("camera_requested", true).apply()
                        requestPermissions(arrayOf(camera), cameraPermissionCode)
                    }
                } else if (call.method == "cameraPermissionStatus") {
                    val camera = android.Manifest.permission.CAMERA
                    val prefs = getSharedPreferences("media_permissions", MODE_PRIVATE)
                    val granted = checkSelfPermission(camera) == android.content.pm.PackageManager.PERMISSION_GRANTED
                    val denied = prefs.getBoolean("camera_requested", false) || shouldShowRequestPermissionRationale(camera)
                    if (!granted && !denied && call.argument<Boolean>("request") == true) {
                        prefs.edit().putBoolean("camera_requested", true).apply()
                    }
                    result.success(if (granted) "granted" else if (denied) "denied" else "undetermined")
                } else if (call.method == "openAppSettings") {
                    val intent = Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        android.net.Uri.fromParts("package", packageName, null))
                    try {
                        startActivity(intent)
                        result.success(true)
                    } catch (_: android.content.ActivityNotFoundException) {
                        result.success(false)
                    }
                } else result.notImplemented()
            }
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

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == cameraPermissionCode) {
            cameraPermissionReply?.success(null)
            cameraPermissionReply = null
        }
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
