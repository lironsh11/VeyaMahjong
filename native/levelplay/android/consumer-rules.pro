-keep class com.veyamahjong.ads.** { *; }
-keep class com.ironsource.adapters.** { *; }
-keep class com.ironsource.mediationsdk.** { *; }
-keep class com.ironsource.unity.androidbridge.** { *; }
-keep class com.unity3d.ads.** { *; }
-keep class com.unity3d.services.** { *; }
-dontwarn com.ironsource.mediationsdk.**
-dontwarn com.ironsource.adapters.**
-keep class com.facebook.ads.** { *; }
-keeppackagenames com.facebook.*
-dontwarn com.facebook.ads.internal.**
-keepattributes JavascriptInterface
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
