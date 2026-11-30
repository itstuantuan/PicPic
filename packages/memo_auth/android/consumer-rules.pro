# Aliyun fusion-auth AAR optionally references Umeng; we do not ship Umeng.
-dontwarn com.umeng.commonsdk.UMConfigure
-dontwarn com.umeng.umzid.Spy
-dontwarn com.umeng.umzid.ZIDManager

-keep class com.alicom.fusion.** { *; }
-keep class com.alicom.** { *; }
-keep class com.mobile.auth.** { *; }
-keep class com.alibaba.sdk.android.** { *; }
-keep class com.taobao.** { *; }
-keep class androidx.appcompat.app.AppCompatActivity
-keep class androidx.core.content.ContextCompat { *; }
-keepattributes *Annotation*,InnerClasses,EnclosingMethod
-keep class com.viitor.memo_auth.** { *; }
