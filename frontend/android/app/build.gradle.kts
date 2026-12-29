plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.frontend"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.frontend"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(flutter.minSdkVersion, 23)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["medaiLabel"] = "MedAI"
    }

    buildTypes {
        debug {
            manifestPlaceholders["medaiLabel"] = when (System.getenv("MEDAI_VERIFY_APP")) {
                "6b5" -> "MedAI Quý"
                "6b5test" -> "MedAI QA65"
                "chat54" -> "MedAI Chat 54"
                "chat55" -> "MedAI Chat 55"
                "chat56" -> "MedAI Chat 56"
                "r4" -> "MedAI Minh R4"
                "chat64" -> "MedAI Demo 64"
                else -> "MedAI"
            }
            applicationIdSuffix = when (System.getenv("MEDAI_VERIFY_APP")) {
                "6b5" -> ".team13quy65"
                "6b5test" -> ".team13qa65"
                "chat54" -> ".team13chat54"
                "chat55" -> ".team13chat55"
                "chat56" -> ".team13chat56"
                "r4" -> ".team13minhr4"
                "chat64" -> ".team13chat64"
                "6b41" -> ".team13qa641"
                "6b" -> ".team13docker6b"
                "1" -> ".verification"
                "2" -> ".verification2"
                "6a" -> ".team13demo6ar2"
                "4c" -> ".result4c"
                "4b2" -> ".care4b2"
                "4b1" -> ".leave4b1"
                "4a" -> ".workflow4a"
                "4a-final" -> ".workflow4afinal"
                else -> ".profiledemo"
            }
        }
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}
