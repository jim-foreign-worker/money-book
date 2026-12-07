import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 빌드할 때 넣은 MB_ENV(cloud.dev.json)가 dev 면 개발용 앱: 운영 앱과 한 기기에 나란히 깔리게 앱 id·이름을 바꾼다.
val mbEnv: String = (project.findProperty("dart-defines") as String?)
    ?.split(",")
    ?.map { String(Base64.getDecoder().decode(it)) }
    ?.firstOrNull { it.startsWith("MB_ENV=") }
    ?.substringAfter("=") ?: "prod"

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
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
