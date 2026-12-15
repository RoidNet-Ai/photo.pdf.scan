-keep class io.flutter.** { *; }
-dontwarn io.flutter.**
-keepattributes *Annotation*, Signature, InnerClasses, EnclosingMethod
-dontwarn com.google.android.play.core.**
-keepclassmembers enum * { *; }

# WorkManager/Room are initialised by androidx.startup before Flutter
# starts; AdMob pulls in androidx.work. R8 full mode strips the Room
# generated WorkDatabase_Impl (looked up reflectively), so the release
# app died on open with "Failed to create an instance of
# androidx.work.impl.WorkDatabase" (owner crash report, 1.0.0+2).
# Same keep block the working fleet apps carry.
-keep class androidx.work.** { *; }
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keepclasseswithmembernames class * { @androidx.room.* <methods>; }
-dontwarn androidx.work.**
-dontwarn androidx.room.**
