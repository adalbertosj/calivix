# WebRTC nativo (No Ar na box): a biblioteca chama estas classes pelo nome a partir do código C++ (JNI).
# 2.0.35: org.jni_zero também (sem ela o app fechava ao abrir o No Ar na versão publicada).
-keep class org.webrtc.** { *; }
-keep class org.jni_zero.** { *; }
-keepclassmembers class * {
    @org.jni_zero.CalledByNative *;
    @org.jni_zero.CalledByNativeUnchecked *;
    native <methods>;
}
-dontwarn org.webrtc.**
-dontwarn org.jni_zero.**
# o receptor do No Ar: o WebRTC chama de volta os métodos dele (quadros, som, estatísticas) a partir do C++
-keep class com.calivix.play.ReceptorAoVivo { *; }
-keep class com.calivix.play.ReceptorAoVivo$* { *; }
