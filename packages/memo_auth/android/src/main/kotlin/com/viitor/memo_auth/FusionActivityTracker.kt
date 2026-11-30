package com.viitor.memo_auth

import android.app.Activity
import android.app.Application
import android.os.Build
import android.os.Bundle
import android.view.KeyEvent
import android.view.Window
import android.window.OnBackInvokedCallback
import android.window.OnBackInvokedDispatcher
import androidx.appcompat.view.WindowCallbackWrapper
import java.lang.ref.WeakReference

/**
 * Tracks Aliyun fusion auth pages launched on top of the host activity,
 * swallows the system back key, and finishes a restored [LoginAuthActivity]
 * when the plugin has no live login session.
 */
object FusionActivityTracker : Application.ActivityLifecycleCallbacks {
    @Volatile
    var sessionActive: Boolean = false

    private var registeredApp: Application? = null
    private val activities = ArrayList<WeakReference<Activity>>()

    fun install(application: Application) {
        if (registeredApp === application) {
            return
        }
        registeredApp?.unregisterActivityLifecycleCallbacks(this)
        application.registerActivityLifecycleCallbacks(this)
        registeredApp = application
    }

    fun loginAuthActivity(): Activity? {
        return snapshot().lastOrNull { activity ->
            activity.javaClass.name.contains("LoginAuthActivity") && !activity.isFinishing
        }
    }

    fun trackedActivities(): List<Activity> = snapshot()

    override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) {
        if (!isSdkActivity(activity)) {
            return
        }
        if (activity.javaClass.name.contains("LoginAuthActivity") && !sessionActive) {
            activity.finish()
            return
        }
        remember(activity)
        installBackGuard(activity)
    }

    override fun onActivityStarted(activity: Activity) {
        if (!isSdkActivity(activity)) {
            return
        }
        remember(activity)
        installBackGuard(activity)
    }

    override fun onActivityResumed(activity: Activity) {
        if (!isSdkActivity(activity)) {
            return
        }
        if (activity.javaClass.name.contains("LoginAuthActivity") && !sessionActive) {
            activity.finish()
            return
        }
        remember(activity)
        installBackGuard(activity)
    }

    override fun onActivityPaused(activity: Activity) = Unit

    override fun onActivityStopped(activity: Activity) = Unit

    override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit

    override fun onActivityDestroyed(activity: Activity) {
        synchronized(activities) {
            activities.removeAll { it.get() == null || it.get() === activity }
        }
    }

    private fun remember(activity: Activity) {
        synchronized(activities) {
            activities.removeAll { it.get() == null || it.get() === activity }
            activities.add(WeakReference(activity))
        }
    }

    private fun snapshot(): List<Activity> {
        synchronized(activities) {
            activities.removeAll { it.get() == null }
            return activities.mapNotNull { it.get() }.filter { !it.isDestroyed }
        }
    }

    private fun isSdkActivity(activity: Activity): Boolean {
        val name = activity.javaClass.name
        return name.contains("LoginAuthActivity") ||
            name.contains("FusionNumberAuthActivity") ||
            name.contains("PrivacyDialogActivity") ||
            name.contains("AlicomFusionUpSmsActivity")
    }

    private fun installBackGuard(activity: Activity) {
        val name = activity.javaClass.name
        if (!name.contains("LoginAuthActivity") && !name.contains("FusionNumberAuthActivity")) {
            return
        }
        val window = activity.window ?: return
        if (window.callback is GuardedCallback) {
            return
        }
        window.callback = GuardedCallback(window.callback)
        if (Build.VERSION.SDK_INT >= 33) {
            activity.onBackInvokedDispatcher.registerOnBackInvokedCallback(
                OnBackInvokedDispatcher.PRIORITY_OVERLAY,
                OnBackInvokedCallback { },
            )
        }
    }

    private class GuardedCallback(wrapped: Window.Callback) : WindowCallbackWrapper(wrapped) {
        override fun dispatchKeyEvent(event: KeyEvent): Boolean {
            if (event.keyCode == KeyEvent.KEYCODE_BACK) {
                return true
            }
            return super.dispatchKeyEvent(event)
        }
    }
}
