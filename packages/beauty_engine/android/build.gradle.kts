group = "com.beautychange.engine"
version = "0.1.0"

// AGP 9 는 Kotlin 이 내장이라 kotlin-android 플러그인을 따로 붙이지 않는다 (Flutter 3.50 플러그인 틀과 같게).
plugins {
    id("com.android.library")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

android {
    namespace = "com.beautychange.engine"
    compileSdk = 37

    defaultConfig {
        // 설계서 16.0: Android 10 (API 29) 이상.
        minSdk = 29
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
        }
        // 안드로이드 없이 도는 순수 규칙 시험 (권한 판정 PermissionVerdict). `./gradlew :beauty_engine:testDebugUnitTest`.
        getByName("test") {
            java.srcDirs("src/test/kotlin")
        }
    }
}

dependencies {
    implementation("androidx.core:core:1.19.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
    // 폰 카메라 (ADR 0072). camera 플러그인과 같은 판이라 앱이 안 커진다. Apache-2.0.
    implementation("androidx.camera:camera-core:1.6.2")
    implementation("androidx.camera:camera-camera2:1.6.2")
    implementation("androidx.camera:camera-lifecycle:1.6.2")
    implementation("androidx.camera:camera-video:1.6.2")
    // 동영상에 카메라 느낌을 입혀 다시 굽기 (ADR 0048). Apache-2.0.
    implementation("androidx.media3:media3-common:1.11.1")
    implementation("androidx.media3:media3-container:1.11.1")
    implementation("androidx.media3:media3-effect:1.11.1")
    implementation("androidx.media3:media3-transformer:1.11.1")
    // 내 사진 스티커: 눈에 띄는 것 통째로 찾기 (ADR 0055). 앱은 200KB 만 늘고 모델은 Play 서비스가 받는다.
    implementation("com.google.android.gms:play-services-mlkit-subject-segmentation:16.0.0-beta1")
    testImplementation("junit:junit:4.13.2")
}
