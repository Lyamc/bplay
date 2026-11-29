# libmpv JNI bindings
-keep class dev.jdtech.mpv.** { *; }
-keepclassmembers class dev.jdtech.mpv.** { *; }

# Data models are JSON-serialized by name (ProfileStore, AppPrefs), so keep
# their field names. Other app classes are free to be obfuscated/shrunk.
-keep class app.bplay.data.** { *; }
-keep class org.json.** { *; }

-dontwarn dev.jdtech.mpv.**
