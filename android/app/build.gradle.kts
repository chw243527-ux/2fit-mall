// ✅ CRITICAL: Required imports for signing configuration
import java.util.Properties
import java.io.FileInputStream
import com.android.build.api.dsl.ApplicationExtension
import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

// ── 서명 키 로드 ────────────────────────────────────────────
val keyPropertiesFile = rootProject.file("../android/key.properties")
val keyProperties = Properties()
if (keyPropertiesFile.exists()) {
    keyProperties.load(FileInputStream(keyPropertiesFile))
}

extensions.configure<ApplicationExtension> {
    namespace = "com.twofit.twofit"
    // Google Play API 36 target requirement
    compileSdk = 36
    // Firebase and Android plugins require this backward-compatible NDK version.
    ndkVersion = "27.0.12077973"

    compileOptions {
        // ✅ core library desugaring 활성화 (flutter_local_notifications 필요)
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    signingConfigs {
        create("release") {
            keyAlias = keyProperties["keyAlias"] as String? ?: "release"
            keyPassword = keyProperties["keyPassword"] as String? ?: ""
            storeFile = file(keyProperties["storeFile"] as String? ?: "../release-key.jks")
            storePassword = keyProperties["storePassword"] as String? ?: ""
        }
    }

    defaultConfig {
        applicationId = "com.twofit.twofit"
        // Google Play automatic protection requires API 24 or higher.
        minSdk = 24
        // Google Play API 36 target requirement
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_11)
    }
}

dependencies {
    // ✅ core library desugaring 라이브러리
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

flutter {
    source = "../.."
}
