package com.viitor.memo_auth

import android.view.View

abstract class NoDoubleClickListener : View.OnClickListener {
    private var lastClickTime = 0L

    override fun onClick(v: View) {
        val currentTime = System.currentTimeMillis()
        if (currentTime - lastClickTime < MIN_CLICK_DELAY_TIME) {
            return
        }
        lastClickTime = currentTime
        onNoDoubleClick(v)
    }

    abstract fun onNoDoubleClick(v: View)

    private companion object {
        const val MIN_CLICK_DELAY_TIME = 800L
    }
}
