import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 빌드할 때 넣은 MB_ENV(cloud.dev.json)가 dev 면 개발용 앱: 운영 앱과 한 기기에 나란히 깔리게 앱 id·이름을 바꾼다.
val dartDefines: List<String> = (project.findProperty("dart-defines") as String?)
    ?.split(",")
    ?.map { String(Base64.getDecoder().decode(it)) } ?: emptyList()
fun dartDefine(name: String): String? = dartDefines.firstOrNull { it.startsWith("$name=") }?.substringAfter("=")
val mbEnv: String = dartDefine("MB_ENV") ?: "prod"
// AdMob 앱 ID(공개 값, cloud.<env>.json 의 MB_ADMOB_ANDROID_APP_ID). 없거나 개발용이면 Google 공개 시험 앱 ID.
// 광고 SDK 는 이 값이 없으면 앱이 시작하자마자 멈춘다.
val admobAppId: String = dartDefine("MB_ADMOB_ANDROID_APP_ID")?.takeIf { it.isNotBlank() && mbEnv != "dev" }
    ?: "ca-app-pub-3940256099942544~3347511713"

// 출시 서명(업로드 키): android/key.properties 가 있으면 그 키로 서명한다. 저장소에 올리지 않는다(.gitignore).
// 만들기: tool/android_upload_key.sh (키 파일은 저장소 밖 ~/.money-book/ 에, 비밀번호는 직접 입력). 없으면 디버그 키로 서명한다(스토어에 못 올림).
val keyProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}
val hasUploadKey = keyProperties.getProperty("storeFile") != null

android {
    namespace = "com.moneybookplus.app"
    // flutter_local_notifications(잔액 부족 알림)가 37 이상을 요구한다. 대상 버전(targetSdk)은 그대로.
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications(잔액 부족 알림)가 새 Java 시간 API 를 쓴다.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.moneybookplus.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        if (mbEnv == "dev") applicationIdSuffix = ".dev"
        manifestPlaceholders["appLabel"] = if (mbEnv == "dev") "@string/app_name_dev" else "@string/app_name"
        manifestPlaceholders["admobAppId"] = admobAppId
    }

    signingConfigs {
        if (hasUploadKey) {
            create("upload") {
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (hasUploadKey) "upload" else "debug")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // 영수증 한국어 글자 인식. 플러그인은 이 모델을 compileOnly로만 걸어 두므로 앱이 직접 넣어야 한다.
    implementation("com.google.mlkit:text-recognition-korean:16.0.1")
    // 설치한 경로(Play Install Referrer). MainActivity 가 읽는다.
    implementation("com.android.installreferrer:installreferrer:2.2")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
