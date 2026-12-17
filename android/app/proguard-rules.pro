# FinLedger ProGuard / R8 Release Shrinking Rules (SRS Section 7.1)

# Flutter Engine & Plugin Wrappers
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**

# BiometricPrompt / AndroidX Biometric (local_auth)
-keep class androidx.biometric.** { *; }
-keepclassmembers class * extends androidx.fragment.app.FragmentActivity {
    public *;
}

# SQLite Native FFI (sqlite3_flutter_libs)
-keep class com.sun.jna.** { *; }
-keepclassmembers class * extends com.sun.jna.** { *; }
-dontwarn com.sun.jna.**

# Google Tink / Encrypted Storage (flutter_secure_storage)
-keepclassmembers class * extends com.google.crypto.tink.shaded.protobuf.GeneratedMessageLite {
    <fields>;
}
-dontwarn com.google.crypto.tink.**
-dontwarn javax.annotation.**

# Local Scheduled Notifications & Gson Deserialization (flutter_local_notifications)
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-keepclassmembers class com.dexterous.flutterlocalnotifications.models.** { *; }
