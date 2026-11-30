package com.viitor.memo_auth

import android.content.Context
import android.graphics.Point
import android.graphics.Rect
import android.util.AttributeSet
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import androidx.constraintlayout.widget.ConstraintLayout

/**
 * Fusion 自定义 XML 盖在授权页最上层。全屏根布局若参与命中 / 可见区域计算，
 * SDK 会判定登录按钮被遮挡（页面非法修改），点击一键登录会静默失败。
 * 只把事件交给真正可点的子 View，其余穿透给底层 SDK。
 */
class PassThroughConstraintLayout @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
    defStyleAttr: Int = 0,
) : ConstraintLayout(context, attrs, defStyleAttr) {

    init {
        isClickable = false
        isFocusable = false
        isMotionEventSplittingEnabled = false
    }

    override fun getGlobalVisibleRect(r: Rect, globalOffset: Point?): Boolean {
        r.setEmpty()
        return false
    }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (hitInteractiveChild(this, ev.rawX, ev.rawY)) {
            return super.dispatchTouchEvent(ev)
        }
        return false
    }

    private companion object {
        fun hitInteractiveChild(group: ViewGroup, rawX: Float, rawY: Float): Boolean {
            for (i in group.childCount - 1 downTo 0) {
                val child = group.getChildAt(i)
                if (child.visibility != VISIBLE) {
                    continue
                }
                if (!containsRaw(child, rawX, rawY)) {
                    continue
                }
                if (child.isClickable || child.isLongClickable) {
                    return true
                }
                if (child is ViewGroup && hitInteractiveChild(child, rawX, rawY)) {
                    return true
                }
            }
            return false
        }

        fun containsRaw(view: View, rawX: Float, rawY: Float): Boolean {
            val loc = IntArray(2)
            view.getLocationOnScreen(loc)
            return rawX >= loc[0] &&
                rawX < loc[0] + view.width &&
                rawY >= loc[1] &&
                rawY < loc[1] + view.height
        }
    }
}
