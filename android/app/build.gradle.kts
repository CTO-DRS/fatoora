import java.util.Properties

// الاستيراد الصريح لفئة Properties إلزامي مع AGP 9: الاسم المؤهَّل java.util.Properties
// يفشل لأن رمز java المولّد للإضافات يُظلل الحزمة (Unresolved reference 'util') —
// لذا نستورد الفئة ونستخدمها بالاسم القصير Properties().
plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseKeyPropertiesFile = rootProject.file("key.properties")
val releaseKeyProperties = Properties().apply {
    if (releaseKeyPropertiesFile.isFile) {
        releaseKeyPropertiesFile.inputStream().use { load(it) }
    }
}
val releaseSigningProperties = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
val releaseSigningConfigured = releaseKeyPropertiesFile.isFile &&
    releaseSigningProperties.all { !releaseKeyProperties.getProperty(it).isNullOrBlank() } &&
    releaseKeyProperties.getProperty("storeFile")
        ?.let { rootProject.file(it).isFile } == true

android {
    namespace = "com.fatoora.fatoora"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    signingConfigs {
        if (releaseSigningConfigured) {
            create("release") {
                keyAlias = releaseKeyProperties.getProperty("keyAlias")!!
                keyPassword = releaseKeyProperties.getProperty("keyPassword")!!
                storeFile = rootProject.file(releaseKeyProperties.getProperty("storeFile")!!)
                storePassword = releaseKeyProperties.getProperty("storePassword")!!
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.fatoora.fatoora"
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

    buildTypes {
        release {
            // لا يُستخدم مفتاح debug كتوقيع توزيع. إذا لم يهيئ المالك مفتاحًا،
            // ترفض مهمة إصدار الحزمة لاحقًا بدلاً من إنتاج Release موقّع خطأً.
            if (releaseSigningConfigured) {
                signingConfig = signingConfigs.getByName("release")
            }
            // تعطيل تصغير R8: أصناف ML Kit والقياسات الحيوية تحتاج قواعد
            // keep دقيقة، والتعطيل يضمن بناء APK مستقراً بحجم أكبر قليلاً
            // دون أي أثر على وظائف التطبيق.
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }

    lint {
        // تعطيل فحص lint الإلزامي للإصدار: خلل معروف في lint مع JDK الحديث
        // عند تحليل ملفات حزم Flutter القديمة (ExifDataCopier في image_picker).
        checkReleaseBuilds = false
    }

    compileOptions {
        // مطلوبة لـ flutter_local_notifications (تستخدم Java 8+ time API).
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

val releaseSigningValidation = tasks.register("validateReleaseSigning") {
    doLast {
        if (!releaseSigningConfigured) {
            throw org.gradle.api.GradleException(
                "Android Release signing is not configured. Provide android/key.properties " +
                    "and the owner-managed keystore; debug signing is intentionally disabled."
            )
        }
    }
}
tasks.configureEach {
    if (name in setOf("assembleRelease", "bundleRelease", "packageRelease")) {
        dependsOn(releaseSigningValidation)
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
