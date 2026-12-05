plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "app.pixelbridge.mobile"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "app.pixelbridge.mobile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 26
        targetSdk = 36
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            val keystorePath = providers.gradleProperty("pixelbridgeKeystore").orElse(System.getenv("PIXELBRIDGE_KEYSTORE") ?: "").orNull
            val keystorePassword = providers.gradleProperty("pixelbridgeKeystorePassword").orElse(System.getenv("PIXELBRIDGE_KEYSTORE_PASSWORD") ?: "").orNull
            val keyAlias = providers.gradleProperty("pixelbridgeKeyAlias").orElse(System.getenv("PIXELBRIDGE_KEY_ALIAS") ?: "").orNull
            val keyPassword = providers.gradleProperty("pixelbridgeKeyPassword").orElse(System.getenv("PIXELBRIDGE_KEY_PASSWORD") ?: "").orNull
            val releaseRequested = gradle.startParameter.taskNames.any { it.contains("Release", ignoreCase = true) }
            if (releaseRequested && (keystorePath.isNullOrBlank() || keystorePassword.isNullOrBlank() || keyAlias.isNullOrBlank() || keyPassword.isNullOrBlank())) {
                throw GradleException("Release signing is not configured. Set PIXELBRIDGE_KEYSTORE, PIXELBRIDGE_KEYSTORE_PASSWORD, PIXELBRIDGE_KEY_ALIAS, and PIXELBRIDGE_KEY_PASSWORD.")
            }
            if (!keystorePath.isNullOrBlank() && !keystorePassword.isNullOrBlank() && !keyAlias.isNullOrBlank() && !keyPassword.isNullOrBlank()) {
                signingConfig = signingConfigs.create("pixelbridgeRelease") {
                    storeFile = file(keystorePath)
                    storePassword = keystorePassword
                    this.keyAlias = keyAlias
                    this.keyPassword = keyPassword
                }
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:1.2.2")
}
