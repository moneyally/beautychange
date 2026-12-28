import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 플랫폼 기준(설계서 16.0)의 원본은 이 파일이다. 숫자를 바꾸면 설계서 16.0도 같이 고친다.
// minSdk 29: 저장소 분리·Vulkan 1.1 기준선. target/compile 37: Android 17.
// NDK r28 이상: 16KB 페이지 정렬(2027-02-01부터 Play 필수).

val releaseSigning = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

android {
    namespace = "com.beautychange.app"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.beautychange.app"
        minSdk = 29
        targetSdk = 37
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        // 릴리스 키는 저장소에 넣지 않는다. CI 비밀값으로 key.properties를 만든다.
        if (releaseSigning.isNotEmpty()) {
            create("release") {
                storeFile = file(releaseSigning.getProperty("storeFile"))
                storePassword = releaseSigning.getProperty("storePassword")
                keyAlias = releaseSigning.getProperty("keyAlias")
                keyPassword = releaseSigning.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (releaseSigning.isNotEmpty()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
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

// 얼굴 찾기(ML Kit)는 앱에 묶은 모델(약 6.9MB) 대신 구글 플레이 서비스 모델(약 0.8MB)을 쓴다.
// 플러그인이 끌어오는 묶음 모델은 빼고, 같은 API 의 플레이 서비스 판을 넣는다. 모델은 설치 때 받는다(AndroidManifest).
// 받기 전에는 얼굴을 못 찾을 뿐 오류는 없다 (앱은 '얼굴 없음'으로 처리한다).
// https://developers.google.com/ml-kit/vision/face-detection/android
configurations.all {
    exclude(group = "com.google.mlkit", module = "face-detection")
}

dependencies {
    implementation("com.google.android.gms:play-services-mlkit-face-detection:17.1.0")
}
