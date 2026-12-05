# libmpv JNI bindings
-keep class dev.jdtech.mpv.** { *; }
-keepclassmembers class dev.jdtech.mpv.** { *; }

# Direct libmpv host + JNI callbacks (names are resolved from C).
-keep class app.bplay.player.MpvNative { *; }
-keep class app.bplay.player.NativeSmbStream { *; }
-keep class app.bplay.player.TlsBridge { *; }
-keepclassmembers class app.bplay.player.MpvNative { *; }
-keepclassmembers class app.bplay.player.TlsBridge { *; }

# Data models are JSON-serialized by name (ProfileStore, AppPrefs), so keep
# their field names. Other app classes are free to be obfuscated/shrunk.
-keep class app.bplay.data.** { *; }
-keep class org.json.** { *; }

-dontwarn dev.jdtech.mpv.**
