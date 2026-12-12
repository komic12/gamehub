plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

import java.util.Properties
import java.io.FileInputStream

val keyPropertiesFile = rootProject.file("key.properties")
val keyProperties = Properties()
if (keyPropertiesFile.exists()) {
    keyProperties.load(FileInputStream(keyPropertiesFile))
}

android {
    namespace = "com.komic.gamehub_by_komic"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.komic.gamehub_by_komic"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    val storeFilePath = keyProperties.getProperty("storeFile")
        ?: System.getenv("GAMEHUB_STORE_FILE")
    val storePasswordValue = keyProperties.getProperty("storePassword")
        ?: System.getenv("GAMEHUB_STORE_PASSWORD")
    val keyAliasValue = keyProperties.getProperty("keyAlias")
        ?: System.getenv("GAMEHUB_KEY_ALIAS")
    val keyPasswordValue = keyProperties.getProperty("keyPassword")
        ?: System.getenv("GAMEHUB_KEY_PASSWORD")

    signingConfigs {
        create("release") {
            val missingProperties = mutableListOf<String>()
            if (storeFilePath.isNullOrBlank()) missingProperties.add("storeFile")
            if (storePasswordValue.isNullOrBlank()) missingProperties.add("storePassword")
            if (keyAliasValue.isNullOrBlank()) missingProperties.add("keyAlias")
            if (keyPasswordValue.isNullOrBlank()) missingProperties.add("keyPassword")
            if (missingProperties.isNotEmpty()) {
                throw GradleException(
                    "Release signing is incomplete. Missing properties: " +
                        missingProperties.joinToString(", ") +
                        ". Configure android/key.properties or GAMEHUB_* environment variables. Debug signing is not used."
                )
            }

            val keystore = rootProject.file(storeFilePath!!)
            if (!keystore.exists()) {
                throw GradleException(
                    "Release keystore was not found at the configured storeFile path."
                )
            }
            storeFile = keystore
            storePassword = storePasswordValue
            keyAlias = keyAliasValue
            keyPassword = keyPasswordValue
        }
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
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
