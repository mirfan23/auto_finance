import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.kapt")
}

val localEnv = Properties()
val localEnvFile = rootProject.file("../.env")
if (localEnvFile.isFile) {
    localEnvFile.inputStream().use(localEnv::load)
}

val releaseSigningPropertiesFile = providers.environmentVariable("AUTO_FINANCE_SIGNING_PROPERTIES")
    .orNull
    ?.takeIf { it.isNotBlank() }
    ?.let(::file)
    ?: localEnv.getProperty("AUTO_FINANCE_SIGNING_PROPERTIES")
        ?.takeIf { it.isNotBlank() }
        ?.let { rootProject.file("../").resolve(it) }
    ?: file("${System.getProperty("user.home")}/.android/auto-finance-release/signing.properties")

val releaseSigningProperties = Properties()
if (releaseSigningPropertiesFile.isFile) {
    releaseSigningPropertiesFile.inputStream().use(releaseSigningProperties::load)
}

fun releaseSigningValue(key: String): String =
    requireNotNull(releaseSigningProperties.getProperty(key)?.takeIf { it.isNotBlank() }) {
        "Missing Auto Finance release signing property: $key"
    }

android {
    namespace = "com.example.auto_finance"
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
        applicationId = "com.example.auto_finance"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseSigningPropertiesFile.isFile) {
            create("autoFinanceRelease") {
                storeFile = releaseSigningPropertiesFile.parentFile.resolve(releaseSigningValue("storeFile"))
                storePassword = releaseSigningValue("storePassword")
                keyAlias = releaseSigningValue("keyAlias")
                keyPassword = releaseSigningValue("keyPassword")
                storeType = "PKCS12"
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("autoFinanceRelease")
        }
    }
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    doFirst {
        check(releaseSigningPropertiesFile.isFile) {
            "Auto Finance release signing is required. Set AUTO_FINANCE_SIGNING_PROPERTIES to the local signing file."
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.room:room-runtime:2.7.2")
    implementation("androidx.room:room-ktx:2.7.2")
    implementation("androidx.work:work-runtime-ktx:2.9.1")
    testImplementation("junit:junit:4.13.2")
    implementation("com.google.ai.edge.litertlm:litertlm-android:0.16.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")

    kapt("androidx.room:room-compiler:2.7.2")
}

kapt {
    correctErrorTypes = true
}
