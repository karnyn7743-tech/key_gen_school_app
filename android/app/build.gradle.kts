plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.fawaz.keygenschoolapp"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.fawaz.keygenschoolapp"
        minSdk = 23
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            val keystorePath = System.getenv("KEYSTORE_PATH")
            val keystorePassword = System.getenv("KEYSTORE_PASSWORD")
            val keyAliasValue = System.getenv("KEY_ALIAS")
            val keyPasswordValue = System.getenv("KEY_PASSWORD")

            if (keystorePath.isNullOrBlank() ||
                keystorePassword.isNullOrBlank() ||
                keyAliasValue.isNullOrBlank() ||
                keyPasswordValue.isNullOrBlank()
            ) {
                throw GradleException(
                    "Release signing is not configured. Check KEYSTORE_PATH, KEYSTORE_PASSWORD, KEY_ALIAS and KEY_PASSWORD."
                )
            }

            storeFile = file(keystorePath)
            storePassword = keystorePassword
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

// Flutter's CLI expects the release APK under <project>/build/app/outputs/flutter-apk.
// With the modern Android Gradle Plugin plugin DSL, AGP may leave it only under
// android/app/build/outputs/apk/release, so synchronize it after assembleRelease.
val releaseApkForFlutter = layout.buildDirectory.file("outputs/apk/release/app-release.apk")
val flutterCliApkDirectory = rootProject.projectDir.parentFile.resolve("build/app/outputs/flutter-apk")

val syncReleaseApkForFlutter = tasks.register<Copy>("syncReleaseApkForFlutter") {
    from(releaseApkForFlutter)
    into(flutterCliApkDirectory)

    doFirst {
        val sourceApk = releaseApkForFlutter.get().asFile
        if (!sourceApk.isFile || sourceApk.length() == 0L) {
            throw GradleException("Release APK was not found at ${sourceApk.absolutePath}")
        }
        flutterCliApkDirectory.mkdirs()
    }
}

tasks.matching { it.name == "assembleRelease" }.configureEach {
    finalizedBy(syncReleaseApkForFlutter)
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
