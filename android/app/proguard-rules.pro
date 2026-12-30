# QuizRadar Android R8 / ProGuard Keep Rules
# Applied on top of proguard-android-optimize.txt for release builds.

# ---------------------------------------------------------------------------
# 1. QuizRadar native Android bridges, Activity & home-screen widget
# ---------------------------------------------------------------------------
-keep class com.quizradar.app.** { *; }

# ---------------------------------------------------------------------------
# 2. Flutter embedding & plugin channels
# ---------------------------------------------------------------------------
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }

# Preserve JNI native method signatures across all plugins/bindings.
-keepclasseswithmembernames class * {
    native <methods>;
}

# ---------------------------------------------------------------------------
# 3. Google ML Kit Latin Text Recognition (offline OCR)
# ---------------------------------------------------------------------------
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.mlkit.**
-dontwarn com.google.android.gms.**

# ---------------------------------------------------------------------------
# 4. On-device Edge AI (flutter_edge_ai / LiteRT-LM)
# ---------------------------------------------------------------------------
-keep class dev.flutterberlin.flutter_gemma.** { *; }
-keep class com.google.ai.edge.** { *; }
-keep class org.tensorflow.lite.** { *; }
-dontwarn dev.flutterberlin.flutter_gemma.**
-dontwarn com.google.ai.edge.**
-dontwarn org.tensorflow.lite.**
-dontwarn kotlinx.coroutines.**
-dontwarn org.bouncycastle.jsse.**
-dontwarn org.conscrypt.**
-dontwarn org.openjsse.**

# ---------------------------------------------------------------------------
# 5. Scheduled exam notifications (flutter_local_notifications)
# ---------------------------------------------------------------------------
-keep class com.dexterous.** { *; }

# ---------------------------------------------------------------------------
# 6. Secure credential storage (flutter_secure_storage / Tink / AndroidX Crypto)
# ---------------------------------------------------------------------------
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class androidx.security.crypto.** { *; }
-keep class com.google.crypto.tink.** { *; }
-dontwarn com.google.crypto.tink.**

# ---------------------------------------------------------------------------
# 7. Local-first SQLite database (sqflite)
# ---------------------------------------------------------------------------
-keep class com.tekartik.sqflite.** { *; }

# ---------------------------------------------------------------------------
# 8. Optional / compile-only annotations & desugaring safety
# ---------------------------------------------------------------------------
-dontwarn javax.annotation.**
-dontwarn org.checkerframework.**
-dontwarn com.google.errorprone.annotations.**
-dontwarn com.google.j2objc.annotations.**
-dontwarn org.codehaus.mojo.animal_sniffer.**
