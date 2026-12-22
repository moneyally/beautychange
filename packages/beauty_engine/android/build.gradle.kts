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
    testImplementation("junit:junit:4.13.2")
}
