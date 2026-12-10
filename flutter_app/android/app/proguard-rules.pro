# 영수증 글자 인식 플러그인(google_mlkit_text_recognition)은 중국어·데바나가리·일본어 인식기도 참조하지만,
# 앱은 한국어(+라틴) 모델만 넣는다(build.gradle.kts). 출시 빌드(R8)가 없는 클래스로 멈추지 않게 경고만 끈다.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
