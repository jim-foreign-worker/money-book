# 영수증 글자 인식 플러그인(google_mlkit_text_recognition)은 중국어·데바나가리·일본어 인식기도 참조하지만,
# 앱은 한국어(+라틴) 모델만 넣는다(build.gradle.kts). 출시 빌드(R8)가 없는 클래스로 멈추지 않게 경고만 끈다.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**

# WorkManager(광고 SDK 가 쓴다)는 Room DB 구현 클래스(WorkDatabase_Impl)를 이름으로 찾아 기본 생성자로 만든다.
# R8 이 그 생성자를 지우면 출시 빌드가 켜지자마자 멈춘다(2026-12-24 확인, 디버그 빌드에서는 안 보인다).
-keep class * extends androidx.room.RoomDatabase { <init>(); }
