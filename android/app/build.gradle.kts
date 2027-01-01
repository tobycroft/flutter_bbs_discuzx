plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 正式版与 preview 测试版分包名、分签名，可在同一台手机上共存。
// workflow 按渠道注入 BBS_RELEASE_CHANNEL 与对应的 ANDROID_KEYSTORE_* Secrets。
val isStableChannel = (System.getenv("BBS_RELEASE_CHANNEL") ?: "preview") == "stable"

android {
    namespace = "cc.tuuz.bbs.bbs_discuzx"
    // permission_handler_android 14.x 要求 compileSdk >= 37；
    // 仅提升编译 SDK，不影响 minSdk / targetSdk。
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = if (isStableChannel) {
            "cc.tuuz.bbs.bbs_discuzx"
        } else {
            "cc.tuuz.bbs.bbs_discuzx.preview"
        }
        manifestPlaceholders["bbsAppName"] =
            if (isStableChannel) "bbs_discuzx" else "bbs_discuzx Preview"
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
    }

    signingConfigs {
        // CI 按渠道注入对应固定 keystore，保证同渠道 release 签名一致，
        // 从而让应用内自动更新可以覆盖安装旧版本。
        create("release") {
            val storePath = System.getenv("ANDROID_KEYSTORE_PATH")
            if (storePath != null) {
                storeFile = file(storePath)
                storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("ANDROID_KEY_ALIAS")
                keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            // 本地未配置 keystore 时回退到 debug 签名，保证 flutter run --release 可用。
            signingConfig = if (System.getenv("ANDROID_KEYSTORE_PATH") != null) {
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
