import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("com.google.gms.google-services")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// DO NOT REMOVE OR BYPASS: Auth Signing & In-App Update Critical Path
// Release builds must use the single locked persistent keystore matching
// Firebase Console SHA-1/SHA-256 and google-services.json.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val isReleaseBuildRequested = gradle.startParameter.taskNames.any {
    it.contains("Release", ignoreCase = true)
}

var hasReleaseKeystore = false
var resolvedKeyAlias = ""
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
    val storeFilePath = keystoreProperties.getProperty("storeFile")?.trim().orEmpty()
    resolvedKeyAlias = keystoreProperties.getProperty("keyAlias")?.trim().orEmpty()
    val requiredKeys = listOf("keyAlias", "keyPassword", "storeFile", "storePassword")
    val allPresent = requiredKeys.all {
        !keystoreProperties.getProperty(it)?.trim().isNullOrEmpty()
    }
    hasReleaseKeystore = allPresent && storeFilePath.isNotEmpty() && file(storeFilePath).isFile
}

if (isReleaseBuildRequested && resolvedKeyAlias.equals("androiddebugkey", ignoreCase = true)) {
    throw org.gradle.api.GradleException(
        "Locked release signing failed: keyAlias cannot be 'androiddebugkey' for release builds."
    )
}

if (isReleaseBuildRequested && !hasReleaseKeystore) {
    throw org.gradle.api.GradleException(
        "Locked release signing failed: android/key.properties or its keystore file is missing/incomplete. " +
            "Release builds must use the persistent repository-secret keystore " +
            "(KEYSTORE_BASE64, STORE_PASSWORD, KEY_ALIAS, KEY_PASSWORD) and never fall back to a debug key."
    )
}

android {
    namespace = "com.ntps.studyhub.ntps_study_hub"
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.ntps.studyhub.ntps_study_hub"
        // Supports Android 7.0+ (all Android 10–16 devices) with stable targetSdk 35
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = 35
        multiDexEnabled = true
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        getByName("debug") {
            enableV1Signing = true
            enableV2Signing = true
        }
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias").trim()
                keyPassword = keystoreProperties.getProperty("keyPassword").trim()
                storeFile = file(keystoreProperties.getProperty("storeFile").trim())
                storePassword = keystoreProperties.getProperty("storePassword").trim()
                enableV1Signing = true
                enableV2Signing = true
            }
        }
    }

    buildTypes {
        release {
            // Strictly locked to the persistent release keystore (never falls back to debug).
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                null
            }
            // Keep release builds stable across Firebase/Gson reflection on all Android 10+ devices
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
