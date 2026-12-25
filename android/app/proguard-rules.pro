# ML Kit bileşenlerini adlarıyla, yansıma üzerinden kurar; küçültücü kurucularını silerse metin tanıma ilk kullanımda çöker.
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_text_** { *; }
