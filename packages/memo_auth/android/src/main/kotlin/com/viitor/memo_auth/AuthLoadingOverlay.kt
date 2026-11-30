package com.viitor.memo_auth

import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ProgressBar
import android.content.res.ColorStateList

/**
 * Full-screen click shield shown on the current LoginAuthActivity while the
 * mask token is being verified. Blue spinner on a translucent white scrim,
 * removed automatically after 20 seconds.
 */
object AuthLoadingOverlay {
    private const val TAG = "memo_auth_loading"
    private const val TIMEOUT_MS = 20_000L
    private const val SCRIM = 0x33FFFFFF
    private const val SPINNER = 0xFF0050FF.toInt()

    private val mainHandler = Handler(Looper.getMainLooper())
    private var timeout: Runnable? = null
    private var onTimeout: (() -> Unit)? = null
    private var epoch = 0

    fun show(onTimeout: (() -> Unit)? = null) {
        if (Looper.myLooper() != Looper.getMainLooper()) {
            mainHandler.post { show(onTimeout) }
            return
        }
        epoch += 1
        val ticket = epoch
        this.onTimeout = onTimeout
        if (attach()) {
            armTimeout()
            return
        }
        mainHandler.post {
            if (ticket != epoch) {
                return@post
            }
            if (attach()) {
                armTimeout()
            } else {
                this.onTimeout = null
            }
        }
    }

    fun hide() {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            hideOnMain()
        } else {
            mainHandler.post { hideOnMain() }
        }
    }

    private fun attach(): Boolean {
        val activity = FusionActivityTracker.loginAuthActivity() ?: return false
        val decor = activity.window?.decorView as? ViewGroup ?: return false
        val existing = decor.findViewWithTag<View>(TAG)
        if (existing != null) {
            return true
        }
        val overlay = FrameLayout(activity).apply {
            tag = TAG
            setBackgroundColor(SCRIM)
            isClickable = true
            isFocusable = true
            setOnTouchListener { _, _ -> true }
            val spinner = ProgressBar(activity).apply {
                indeterminateTintList = ColorStateList.valueOf(SPINNER)
                indeterminateTintMode = android.graphics.PorterDuff.Mode.SRC_IN
            }
            val size = (48 * activity.resources.displayMetrics.density + 0.5f).toInt()
            addView(spinner, FrameLayout.LayoutParams(size, size, Gravity.CENTER))
        }
        decor.addView(
            overlay,
            ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            ),
        )
        overlay.bringToFront()
        return true
    }

    private fun armTimeout() {
        timeout?.let { mainHandler.removeCallbacks(it) }
        val hideTask = Runnable {
            val callback = onTimeout
            hideOnMain()
            callback?.invoke()
        }
        timeout = hideTask
        mainHandler.postDelayed(hideTask, TIMEOUT_MS)
    }

    private fun hideOnMain() {
        epoch += 1
        timeout?.let { mainHandler.removeCallbacks(it) }
        timeout = null
        onTimeout = null
        FusionActivityTracker.trackedActivities().forEach { activity ->
            val decor = activity.window?.decorView as? ViewGroup ?: return@forEach
            val overlay = decor.findViewWithTag<View>(TAG) ?: return@forEach
            decor.removeView(overlay)
        }
    }
}
