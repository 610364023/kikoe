# Kikoe R8 / ProGuard 规则（Alpha 0.1.0）
#
# Flutter 引擎与插件默认规则已由 Flutter Gradle Plugin 注入，这里只补充
# 通过反射/服务注册访问的类，避免 release 包在后台播放时崩溃。

# audio_service：MediaBrowserService / MediaButtonReceiver 由系统反射实例化。
-keep class com.ryanheise.audioservice.** { *; }
-keep class com.ryanheise.just_audio.** { *; }

# just_audio 平台通道与音频会话。
-keep class com.ryanheise.audio_session.** { *; }

# flutter_secure_storage 使用 Keystore。
-keep class com.it_nomads.fluttersecurestorage.** { *; }

# sqflite 平台实现。
-keep class com.tekartik.sqflite.** { *; }

# 保留 Flutter embedding 的注册入口。
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# 可选：减少 R8 对协程/注解的告警。
-dontwarn org.jetbrains.annotations.**

# Flutter 引擎的 deferred components 引用 Play Core；本应用不使用动态功能模块，
# 缺少这些类不影响运行，只是 R8 的静态检查告警。
-dontwarn com.google.android.play.core.**
-dontwarn com.google.android.play.core.splitcompat.**
-dontwarn com.google.android.play.core.splitinstall.**
-dontwarn com.google.android.play.core.tasks.**
