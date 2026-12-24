# Keep all Tooler native Kotlin classes, MethodChannels, Receivers, Services & Widgets
-keep class com.tooler.tooler.** { *; }
-keepclassmembers class com.tooler.tooler.** { *; }

# Keep Flutter & plugin reflection classes
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.embedding.** { *; }

# Keep WebView & ZXing & Kotlin reflection safely
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-keep class com.google.zxing.** { *; }
-dontwarn com.google.zxing.**
-keep class com.google.mlkit.** { *; }
-dontwarn com.google.mlkit.**
-dontwarn java.lang.invoke.StringConcatFactory
-dontwarn okhttp3.**
-dontwarn javax.annotation.**
-dontwarn org.bouncycastle.**
-dontwarn org.conscrypt.**
-dontwarn org.openjsse.**
-dontwarn kotlin.jvm.internal.**
-dontwarn com.google.android.play.core.**
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod
