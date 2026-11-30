package com.viitor.memo_auth

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Typeface
import android.os.Build
import android.text.method.LinkMovementMethod
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.ImageView
import android.widget.RelativeLayout
import android.widget.TextView
import androidx.core.content.ContextCompat
import com.alicom.fusion.auth.numberauth.FusionNumberAuthModel
import com.mobile.auth.gatewayauth.AuthRegisterXmlConfig
import com.mobile.auth.gatewayauth.ui.AbstractPnsViewDelegate
import java.util.Locale

/**
 * Applies the host one-click login layout on top of the Aliyun number-auth page.
 */
class OneClickUiConfigurer(
    private val appContext: Context,
    private val termsUrl: String,
    private val privacyUrl: String,
    private val privacyChecked: Boolean,
    private val onOtherPhone: () -> Unit,
) {
    private val density = appContext.resources.displayMetrics.density

    @Suppress("DEPRECATION")
    fun apply(model: FusionNumberAuthModel) {
        val metrics = appContext.resources.displayMetrics
        val screenHeightDp = px2dp(metrics.heightPixels)
        val screenWidthDp = px2dp(metrics.widthPixels)
        val sdkScreenHeightDp = screenHeightDp - 50
        val baseTextSizeDp = maxOf(screenHeightDp / 50, 10)
        val privacyColor = 0xFF0050FF.toInt()
        val zh = Locale.getDefault().language.startsWith("zh")
        val unchecked = ContextCompat.getDrawable(appContext, R.drawable.memo_auth_checkbox_unchecked)
        val checked = ContextCompat.getDrawable(appContext, R.drawable.memo_auth_checkbox_checked)
        val pageBackground = ContextCompat.getDrawable(appContext, R.drawable.memo_auth_bg_login)?.mutate()
        val logButton = ContextCompat.getDrawable(appContext, R.drawable.memo_auth_primary_btn)?.mutate()
        val agreeButton = ContextCompat.getDrawable(appContext, R.drawable.memo_auth_privacy_agree_btn)?.mutate()
        val btnHeightDp = 52
        val btnGapDp = 16
        val privacyOffsetBottomDp = 20
        val wechatBlockDp = 0
        val otherTopFromBottomDp = 56 + wechatBlockDp + btnGapDp + btnHeightDp
        val logBtnOffsetY = sdkScreenHeightDp - otherTopFromBottomDp - btnGapDp - btnHeightDp - 56
        val sloganOffsetY = maxOf(logBtnOffsetY - 28, 0)
        val numFieldOffsetY = maxOf(sloganOffsetY - 48, 0)
        val builder = model.builder
            .setLogoHidden(true)
            .setNavHidden(true)
            .setNavReturnHidden(true)
            .setStatusBarColor(Color.TRANSPARENT)
            .setStatusBarUIFlag(View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN)
            .setUncheckedImgDrawable(unchecked)
            .setCheckedImgDrawable(checked)
            .setPrivacyState(privacyChecked)
            .setPrivacyAlertIsNeedShow(true)
            .setCheckBoxWidth(16)
            .setCheckBoxHeight(16)
            .setLogBtnHeight(btnHeightDp)
            .setLogBtnMarginLeftAndRight(33)
            .setLogBtnLayoutGravity(RelativeLayout.CENTER_HORIZONTAL)
            .setSloganTextSizeDp((baseTextSizeDp * 0.8).toInt())
            .setLogBtnTextSizeDp(14)
            .setNumberColor(0xFF061B4D.toInt())
            .setNumberSizeDp(24)
            .setNumFieldOffsetY(numFieldOffsetY)
            .setSloganOffsetY(sloganOffsetY)
            .setLogBtnOffsetY(logBtnOffsetY)
            .setNumberFieldOffsetX(0)
            .setNumberLayoutGravity(RelativeLayout.CENTER_HORIZONTAL)
            .setSwitchAccHidden(true)
            .setSwitchAccText("")
            .setSwitchOffsetY(sdkScreenHeightDp + 200)
            .hiddenSwtichLogin(false)
            .setLogBtnText(appContext.getString(R.string.memo_auth_one_click_login))
            .setLogBtnTextColor(Color.WHITE)
            .setPrivacyAlertEnd(if (zh) "等协议" else " and other terms")
            .setPrivacyTextSizeDp(11)
            .setPrivacyMargin(24)
            .setProtocolGravity(Gravity.START)
            .setProtocolLayoutGravity(RelativeLayout.ALIGN_PARENT_LEFT)
            .setPrivacyOffsetX(0)
            .setPrivacyAlertBefore(if (zh) "登录或注册代表您已阅读并同意" else "By logging in you agree to ")
            .setPrivacyBefore(if (zh) "我已阅读并同意" else "I have read and agree to ")
            .setAppPrivacyOne(appContext.getString(R.string.memo_auth_user_agreement), termsUrl)
            .setAppPrivacyTwo(appContext.getString(R.string.memo_auth_privacy_policy), privacyUrl)
            .setVendorPrivacyPrefix(if (zh) "《" else "")
            .setVendorPrivacySuffix(if (zh) "》" else "")
            .setPrivacyOneColor(privacyColor)
            .setPrivacyTwoColor(privacyColor)
            .setPrivacyOperatorColor(privacyColor)
            .setCheckBoxMarginTop(4)
            .setPrivacyAlertContentTextSize((baseTextSizeDp * 0.9).toInt())
            .setPrivacyAlertOneColor(privacyColor)
            .setPrivacyAlertTwoColor(privacyColor)
            .setPrivacyAlertOperatorColor(privacyColor)
            .hiddenLoginText(true)
            .hiddenNumberCountry(true)
            .setPrivacyAlertTitleContent("温馨提示")
            .setPrivacyAlertTitleTextSize((baseTextSizeDp * 1.2).toInt())
            .setPrivacyOffsetY_B(privacyOffsetBottomDp)
            .setPrivacyAlertHeight(maxOf(180, screenHeightDp / 3))
            .setPrivacyAlertWidth(screenWidthDp * 4 / 5)
            .setPrivacyAlertBtnTextSize((baseTextSizeDp * 1.1).toInt())
            .setPrivacyAlertBtnWidth(screenWidthDp * 4 / 5 - 80)
            .setPrivacyAlertBtnHeigth(40)
            .setPrivacyAlertBtnHorizontalMargin(40)
            .setPrivacyAlertBtnVerticalMargin(40)
            .setPrivacyAlertContentAlignment(Gravity.LEFT)
            .setPrivacyAlertContentVerticalMargin(12)
            .setPrivacyAlertCornerRadiusArray(intArrayOf(12, 12, 12, 12))
            .setPrivacyAlertContentHorizontalMargin((baseTextSizeDp * 1.2).toInt())
            .setPrivacyAlertBtnGrivaty(
                intArrayOf(RelativeLayout.ALIGN_PARENT_BOTTOM, RelativeLayout.CENTER_HORIZONTAL),
            )
            .setPrivacyAlertBtnContent("同意")
            .setAuthPageActIn("memo_auth_slide_in_bottom", "memo_auth_hold")
            .setAuthPageActOut("memo_auth_anim_none", "memo_auth_anim_none")
        if (pageBackground != null) {
            builder.setPageBackgroundDrawable(pageBackground)
        } else {
            builder.setPageBackgroundPath("memo_auth_bg_login")
        }
        if (logButton != null) {
            builder.setLogBtnBackgroundDrawable(logButton)
        } else {
            builder.setLogBtnBackgroundPath("memo_auth_primary_btn")
        }
        if (agreeButton != null) {
            builder.setPrivacyAlertBtnBackgroundImgDrawable(agreeButton)
        } else {
            builder.setPrivacyAlertBtnBackgroundImgPath("memo_auth_privacy_agree_btn")
        }
        if (canHandlePrivacy()) {
            builder.setProtocolAction("com.fusion.auth.privacy")
            builder.setPackageName(appContext.packageName)
        }
        model.addAuthRegisterXmlConfig(
            AuthRegisterXmlConfig.Builder()
                .setLayout(
                    R.layout.memo_auth_one_click_login,
                    object : AbstractPnsViewDelegate() {
                        override fun onViewCreated(view: View) {
                            view.isClickable = false
                            view.isFocusable = false
                            view.background = null
                            val brand = findViewById(R.id.layout_brand)
                            if (brand != null) {
                                brand.isClickable = false
                                brand.isFocusable = false
                            }
                            val polishAuthPage = Runnable { polishNumberAuthPage(view) }
                            view.post(polishAuthPage)
                            view.postDelayed(polishAuthPage, 80)
                            view.postDelayed(polishAuthPage, 240)
                            view.postDelayed(polishAuthPage, 480)
                            view.postDelayed(polishAuthPage, 800)
                            val headlinesZh = Locale.getDefault().language.startsWith("zh")
                            val headline1 = findViewById(R.id.tv_headline_1) as? TextView
                            val headline2 = findViewById(R.id.tv_headline_2) as? TextView
                            val tagline = findViewById(R.id.tv_tagline) as? TextView
                            headline1?.setText(R.string.memo_auth_headline_1)
                            headline1?.textSize = if (headlinesZh) 26f else 32f
                            headline2?.setText(R.string.memo_auth_headline_2)
                            headline2?.textSize = if (headlinesZh) 24f else 32f
                            tagline?.setText(R.string.memo_auth_tagline)
                            tagline?.textSize = if (headlinesZh) 14f else 17f
                            if (!headlinesZh) {
                                headline1?.setTypeface(Typeface.SERIF, Typeface.BOLD)
                                headline2?.setTypeface(Typeface.SERIF, Typeface.BOLD)
                            }
                        }
                    },
                )
                .build(),
        )
    }

    private fun canHandlePrivacy(): Boolean {
        val intent = Intent("com.fusion.auth.privacy").setPackage(appContext.packageName)
        val resolved = if (Build.VERSION.SDK_INT >= 33) {
            appContext.packageManager.resolveActivity(
                intent,
                PackageManager.ResolveInfoFlags.of(0),
            )
        } else {
            @Suppress("DEPRECATION")
            appContext.packageManager.resolveActivity(intent, 0)
        }
        return resolved != null
    }

    private fun px2dp(px: Int): Int = (px / density + 0.5f).toInt()

    private fun dp2px(dp: Int): Int = (dp * density + 0.5f).toInt()

    private fun polishNumberAuthPage(customView: View) {
        val root = customView.rootView ?: return
        hideFusionDefaultOther(root, customView)
        hideSdkSwitchViews(root, customView)
        hideCloseAndNavViews(root)
        unwrapPrivacyText(root, customView)
        styleSdkOtherPhone(root, customView)
    }

    private fun styleSdkOtherPhone(root: View, customView: View) {
        val sdkOther = findSdkOtherNumber(root, customView) ?: return
        sdkOther.text = sdkOther.context.getString(R.string.memo_auth_other_phone_login)
        sdkOther.setTextColor(0xA6000000.toInt())
        applyLoginButtonText(sdkOther)
        sdkOther.gravity = Gravity.CENTER
        sdkOther.setBackgroundResource(R.drawable.memo_auth_secondary_btn)
        sdkOther.visibility = View.VISIBLE
        sdkOther.alpha = 1f
        sdkOther.isClickable = true
        sdkOther.isEnabled = true
        sdkOther.setOnClickListener(object : NoDoubleClickListener() {
            override fun onNoDoubleClick(v: View) {
                onOtherPhone()
            }
        })
        val place = Runnable { placeSdkOtherPhone(sdkOther, root, customView) }
        val loginBtn = findViewByEntryName(root, customView, "authsdk_login_view")
        if (loginBtn != null && loginBtn.width > 0 && loginBtn.height > 0) {
            place.run()
        } else {
            sdkOther.post(place)
        }
    }

    private fun placeSdkOtherPhone(sdkOther: TextView, root: View, customView: View) {
        val loginBtn = findViewByEntryName(root, customView, "authsdk_login_view") ?: return
        if (loginBtn.width <= 0 || loginBtn.height <= 0) {
            return
        }
        if (sdkOther.parent !is RelativeLayout) {
            return
        }
        val parent = sdkOther.parent as View
        val loginLoc = IntArray(2)
        val parentLoc = IntArray(2)
        loginBtn.getLocationOnScreen(loginLoc)
        parent.getLocationOnScreen(parentLoc)
        val lp = RelativeLayout.LayoutParams(loginBtn.width, dp2px(52))
        lp.leftMargin = loginLoc[0] - parentLoc[0]
        lp.topMargin = loginLoc[1] + loginBtn.height - parentLoc[1] + dp2px(16)
        sdkOther.layoutParams = lp
    }

    private fun findViewByEntryName(view: View?, customView: View, entryName: String): View? {
        if (view == null || isCustomOverlay(view, customView)) {
            return null
        }
        val id = view.id
        if (id != View.NO_ID) {
            try {
                if (entryName == view.resources.getResourceEntryName(id)) {
                    return view
                }
            } catch (_: Exception) {
            }
        }
        if (view is ViewGroup) {
            for (i in 0 until view.childCount) {
                val found = findViewByEntryName(view.getChildAt(i), customView, entryName)
                if (found != null) {
                    return found
                }
            }
        }
        return null
    }

    private fun findSdkOtherNumber(view: View?, customView: View): TextView? {
        if (view == null || isCustomOverlay(view, customView)) {
            return null
        }
        if (view is TextView && isSdkOtherNumber(view)) {
            return view
        }
        if (view is ViewGroup) {
            for (i in 0 until view.childCount) {
                val found = findSdkOtherNumber(view.getChildAt(i), customView)
                if (found != null) {
                    return found
                }
            }
        }
        return null
    }

    private fun isSdkOtherNumber(view: View): Boolean {
        val id = view.id
        if (id == View.NO_ID) {
            return false
        }
        return try {
            "tv_otherNumber" == view.resources.getResourceEntryName(id)
        } catch (_: Exception) {
            false
        }
    }

    private fun isCustomOverlay(view: View?, customView: View?): Boolean {
        if (view == null || customView == null) {
            return false
        }
        var current: View? = view
        while (current != null) {
            if (current === customView) {
                return true
            }
            val parent = current.parent
            current = if (parent is View) parent else null
        }
        return false
    }

    private fun hideFusionDefaultOther(root: View, customView: View) {
        goneAllByName(root, root.context, "tv_logintext", customView)
    }

    private fun goneAllByName(view: View, context: Context, idName: String, customView: View) {
        if (isCustomOverlay(view, customView)) {
            return
        }
        val packages = arrayOf(
            context.packageName,
            "com.alicom.fusion.auth",
            "com.mobile.auth.gatewayauth",
        )
        var id = 0
        for (pkg in packages) {
            id = context.resources.getIdentifier(idName, "id", pkg)
            if (id != 0) {
                break
            }
        }
        if (id != 0) {
            goneAllById(view, id, customView)
        }
        goneByEntryName(view, idName, customView)
    }

    private fun goneByEntryName(view: View?, idName: String, customView: View) {
        if (view == null || isCustomOverlay(view, customView)) {
            return
        }
        val id = view.id
        if (id != View.NO_ID) {
            try {
                val name = view.resources.getResourceEntryName(id)
                if (idName == name) {
                    goneSwitch(view)
                    return
                }
            } catch (_: Exception) {
            }
        }
        if (view is ViewGroup) {
            for (i in 0 until view.childCount) {
                goneByEntryName(view.getChildAt(i), idName, customView)
            }
        }
    }

    private fun goneAllById(view: View?, id: Int, customView: View) {
        if (view == null || isCustomOverlay(view, customView)) {
            return
        }
        if (view.id == id) {
            goneSwitch(view)
        }
        if (view is ViewGroup) {
            for (i in 0 until view.childCount) {
                goneAllById(view.getChildAt(i), id, customView)
            }
        }
    }

    private fun applyLoginButtonText(textView: TextView) {
        textView.setTextSize(TypedValue.COMPLEX_UNIT_DIP, 14f)
        textView.typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        textView.includeFontPadding = false
        textView.letterSpacing = 0f
    }

    private fun hideCloseAndNavViews(view: View) {
        if (view is ImageView) {
            val id = view.id
            var name = ""
            try {
                if (id != View.NO_ID) {
                    name = view.resources.getResourceEntryName(id)
                }
            } catch (_: Exception) {
                name = ""
            }
            val lower = name.lowercase(Locale.US)
            if (lower.contains("return") || lower.contains("back") || lower.contains("close")) {
                view.visibility = View.GONE
                return
            }
        }
        if (view is ViewGroup) {
            for (i in 0 until view.childCount) {
                hideCloseAndNavViews(view.getChildAt(i))
            }
        }
    }

    private fun hideSdkSwitchViews(view: View, customView: View) {
        val context = view.context
        val ids = arrayOf("authsdk_switch_view", "switch_acc_tv", "tv_switch")
        for (idName in ids) {
            var id = context.resources.getIdentifier(idName, "id", context.packageName)
            if (id == 0) {
                id = context.resources.getIdentifier(idName, "id", "com.mobile.auth.gatewayauth")
            }
            val found = if (id != 0) view.findViewById<View>(id) else null
            if (found != null && !isCustomOverlay(found, customView)) {
                goneSwitch(found)
            }
        }
        hideSwitchByText(view, customView)
    }

    private fun hideSwitchByText(view: View?, customView: View) {
        if (view == null || isCustomOverlay(view, customView) || isSdkOtherNumber(view)) {
            return
        }
        if (view is TextView) {
            val value = view.text?.toString()
            if (value != null) {
                if (value.contains("更多登录方式") || value.contains("More login methods")) {
                    goneSwitch(view)
                    return
                }
                if (value.contains("其他手机号登录") || value.contains("Log in with another phone number")) {
                    goneSwitch(view)
                    val parent = view.parent
                    if (parent is View &&
                        !isCustomOverlay(parent, customView) &&
                        parent.height <= dp2px(80)
                    ) {
                        goneSwitch(parent)
                    }
                    return
                }
            }
        }
        if (view is ViewGroup) {
            for (i in 0 until view.childCount) {
                hideSwitchByText(view.getChildAt(i), customView)
            }
        }
    }

    private fun goneSwitch(view: View) {
        view.visibility = View.GONE
        view.alpha = 0f
        view.isClickable = false
        view.isEnabled = false
        val lp = view.layoutParams
        if (lp != null) {
            lp.width = 0
            lp.height = 0
            view.layoutParams = lp
        }
    }

    private fun unwrapPrivacyText(view: View, customView: View) {
        if (view is TextView) {
            val text = view.text
            if (text != null && isPrivacyProtocolText(text.toString())) {
                view.isSingleLine = false
                view.maxLines = 3
                view.ellipsize = null
                view.setHorizontallyScrolling(false)
                view.linksClickable = true
                view.movementMethod = LinkMovementMethod.getInstance()
                liftProtocolAboveOverlay(view, customView)
            }
        } else if (view is ViewGroup) {
            for (i in 0 until view.childCount) {
                unwrapPrivacyText(view.getChildAt(i), customView)
            }
        }
    }

    private fun liftProtocolAboveOverlay(protocolView: View, customView: View) {
        var node = protocolView
        while (node.parent is ViewGroup) {
            val parent = node.parent as ViewGroup
            if (parent === customView || isCustomOverlay(parent, customView)) {
                return
            }
            if (isDescendant(parent, customView) && !isDescendant(node, customView)) {
                node.bringToFront()
                return
            }
            node = parent
        }
    }

    private fun isDescendant(ancestor: View, child: View?): Boolean {
        var current = child
        while (current != null) {
            if (current === ancestor) {
                return true
            }
            val parent = current.parent
            if (parent !is View) {
                return false
            }
            current = parent
        }
        return false
    }

    private fun isPrivacyProtocolText(value: String): Boolean {
        return value.contains("我已阅读并同意") || value.contains("I have read and agree")
    }
}
