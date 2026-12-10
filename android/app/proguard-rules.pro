# Preserve Firebase / ML Kit ComponentRegistrar constructors & methods for reflection discovery
-keep class * implements com.google.firebase.components.ComponentRegistrar {
    <init>();
    <methods>;
}
-keep class com.google.firebase.components.** { *; }

# Preserve Google ML Kit Core, Common, Face Detection, and Bundled Face Models
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_face.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_face_bundled.** { *; }
-keep class com.google_mlkit_commons.** { *; }
-keep class com.google_mlkit_face_detection.** { *; }

# Preserve TensorFlow Lite / LiteRT classes and native bindings
-keep class org.tensorflow.lite.** { *; }
-keep class com.google.android.gms.tflite.** { *; }
