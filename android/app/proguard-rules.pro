# QuizRadar — R8 / ProGuard keep rules for native MethodChannel bridges and
# bundled Google ML Kit Latin Text Recognition on Android release builds.

-keep class com.quizradar.app.** { *; }

# ML Kit bundled text recognition dynamic creators & reflection entrypoints
-keep class com.google.mlkit.vision.text.** { *; }
-keep class com.google.mlkit.common.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_text_bundled_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_text_common.** { *; }
-dontwarn com.google.mlkit.**
