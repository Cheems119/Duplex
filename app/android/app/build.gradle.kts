import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Leave the existing local build installable on development devices. Public
// builds opt in with a private file outside the checkout. Never fall back when
// an explicitly configured release key is missing or incomplete.
val signingPath = providers.environmentVariable("IPERF_GUI_SIGNING_FILE").orNull
val projectRoot = rootProject.projectDir.parentFile.parentFile.canonicalFile

fun signingInput(path: String): File {
    val file = File(path)
    require(file.isAbsolute && file.isFile && !file.canonicalFile.startsWith(projectRoot)) {
        "Signing inputs must be existing absolute files outside the project."
    }
    return file.canonicalFile
}

android {
    namespace = "dev.iperfgui.iperf_gui"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "27.0.12077973"
    packaging { jniLibs { useLegacyPackaging = true; keepDebugSymbols += "**/libiperf_worker.so" } }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "dev.iperfgui.iperf_gui"
        if (providers.gradleProperty("platformCheck").orNull == "true") {
            applicationIdSuffix = ".platformcheck"
            manifestPlaceholders["appLabel"] = "iperf3 GUI QA"
        } else {
            manifestPlaceholders["appLabel"] = "iperf3 GUI"
        }
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        ndk { abiFilters += "arm64-v8a" }
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (signingPath != null) {
            val props = Properties()
            signingInput(signingPath).reader(Charsets.UTF_8).use { props.load(it) }
            fun required(name: String) = props.getProperty(name)?.takeIf { it.isNotBlank() }
                ?: error("Missing signing property: $name")
            create("distribution") {
                storeFile = signingInput(required("storeFile"))
                storePassword = required("storePassword")
                keyAlias = required("keyAlias")
                keyPassword = required("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (signingPath != null) {
                signingConfigs.getByName("distribution")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

flutter {
    source = "../.."
}
