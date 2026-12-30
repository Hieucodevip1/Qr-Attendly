import java.util.Base64
import java.io.File
import groovy.json.JsonSlurper

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing is opt-in, never the debug key. Keep secrets outside Git.
val appId = System.getenv("QR_ANDROID_APPLICATION_ID").orEmpty()
val projectId = System.getenv("QR_PRODUCTION_PROJECT_ID").orEmpty()
val apiBase = System.getenv("QR_API_BASE_URL").orEmpty()
val keyPath = System.getenv("QR_ANDROID_RELEASE_STORE_FILE").orEmpty()
val keyStorePassword = System.getenv("QR_ANDROID_RELEASE_STORE_PASSWORD").orEmpty()
val keyAliasValue = System.getenv("QR_ANDROID_RELEASE_KEY_ALIAS").orEmpty()
val keyPasswordValue = System.getenv("QR_ANDROID_RELEASE_KEY_PASSWORD").orEmpty()
val validAppId = appId.matches(Regex("[a-z][a-z0-9_]*(\\.[a-z][a-z0-9_]*)+")) &&
    !appId.startsWith("com.example.") && !appId.startsWith("org.example.")
val validProject = projectId != "qr-attendly-695d7" && projectId.matches(Regex("[a-z][a-z0-9-]{4,28}[a-z0-9]")) &&
    projectId.split("-").none { it in setOf("demo", "test", "stg", "staging", "dev") }
val signingReady = validAppId && validProject &&
    apiBase == "https://asia-southeast1-$projectId.cloudfunctions.net/qrApi" &&
    file(keyPath.ifEmpty { "." }).isFile && File(keyPath).isAbsolute &&
    listOf(keyStorePassword, keyAliasValue, keyPasswordValue).all { it.isNotBlank() }
val defines = (project.findProperty("dart-defines") as? String).orEmpty()
    .split(",").filter { it.isNotBlank() }.map {
        String(Base64.getDecoder().decode(it), Charsets.UTF_8)
    }
fun hasDefine(key: String, value: String) =
    defines.filter { it.startsWith("$key=") } == listOf("$key=$value")
fun disabled(key: String) = defines.none { it.startsWith("$key=") } || hasDefine(key, "false")
val deviceDemo = hasDefine("QR_ANDROID_LOCAL_DEMO", "true")
val androidStaging = hasDefine("QR_STAGING", "true")
check(disabled("QR_STAGING") || androidStaging) { "Invalid staging flag." }
if (deviceDemo) {
    check(hasDefine("QR_LOCAL_API_DEMO", "true") && hasDefine("QR_STRICT_ACCOUNT_V2", "true") &&
        disabled("QR_STAGING") && disabled("QR_PRODUCTION_RELEASE") &&
        defines.none { it.startsWith("QR_API_BASE_URL=") } &&
        appId.isEmpty() && projectId.isEmpty() && apiBase.isEmpty() &&
        gradle.startParameter.taskNames.any { it.contains("debug", ignoreCase = true) } &&
        gradle.startParameter.taskNames.none { it.contains("release", ignoreCase = true) || it.contains("profile", ignoreCase = true) }
    ) { "Android USB demo is debug-only and cannot use production configuration." }
}
if (androidStaging) {
    fun stageValue(key: String) = defines.filter { it.startsWith("$key=") }
        .singleOrNull()?.substringAfter("=") ?: error("Missing or duplicate staging define.")
    val stageProject = stageValue("QR_STAGING_PROJECT_ID")
    val stageSender = stageValue("QR_STAGING_MESSAGING_SENDER_ID")
    val stageApp = stageValue("QR_STAGING_APP_ID")
    val stageKey = stageValue("QR_STAGING_API_KEY")
    check((stageProject == "qr-attendly-695d7" || stageProject.matches(Regex("qr-attendly-stg-[a-z0-9]{4,14}"))) &&
        stageSender.matches(Regex("[0-9]{6,20}")) &&
        stageApp.matches(Regex("1:$stageSender:android:[a-f0-9]+")) &&
        stageKey.matches(Regex("AIza[A-Za-z0-9_-]{30,50}")) &&
        hasDefine("QR_STRICT_ACCOUNT_V2", "true") &&
        disabled("QR_LOCAL_API_DEMO") && disabled("QR_ANDROID_LOCAL_DEMO") &&
        disabled("QR_PRODUCTION_RELEASE") &&
        defines.none { it.startsWith("QR_API_BASE_URL=") || it.startsWith("QR_PRODUCTION_PROJECT_ID=") } &&
        listOf(appId, projectId, apiBase, keyPath, keyStorePassword, keyAliasValue, keyPasswordValue).all { it.isEmpty() } &&
        gradle.startParameter.taskNames.any { it.contains("debug", ignoreCase = true) } &&
        gradle.startParameter.taskNames.none { it.contains("release", ignoreCase = true) || it.contains("profile", ignoreCase = true) }
    ) { "Android staging is isolated, explicit and debug-only." }
    check(listOf("google-services.json", "src/main/google-services.json", "src/release/google-services.json", "src/profile/google-services.json")
        .none { file(it).exists() }) { "Remove other Firebase configurations using a fresh staging checkout." }
    val cfg = JsonSlurper().parse(file("src/debug/google-services.json")) as Map<*, *>
    val info = cfg["project_info"] as Map<*, *>
    val client = (cfg["client"] as List<*>).single() as Map<*, *>
    val clientInfo = client["client_info"] as Map<*, *>
    val androidInfo = clientInfo["android_client_info"] as Map<*, *>
    val clientKey = (client["api_key"] as List<*>).single() as Map<*, *>
    check(info["project_id"] == stageProject && info["project_number"] == stageSender &&
        clientInfo["mobilesdk_app_id"] == stageApp && clientKey["current_key"] == stageKey &&
        androidInfo["package_name"] == "com.example.qrattend.staging"
    ) { "Android Firebase config does not match the selected staging app." }
}
fun verifyProductionRelease() {
    check(signingReady) { "Production release signing/configuration is missing or invalid. Run tools/release-check.cjs." }
    check(hasDefine("QR_PRODUCTION_RELEASE", "true") &&
        hasDefine("QR_STRICT_ACCOUNT_V2", "true") &&
        hasDefine("QR_PRODUCTION_PROJECT_ID", projectId) &&
        hasDefine("QR_API_BASE_URL", apiBase) &&
        disabled("QR_LOCAL_API_DEMO") && disabled("QR_STAGING") && disabled("QR_ANDROID_LOCAL_DEMO")) {
        "Production release requires strict Account V2, matching project/API, and no demo/staging flags."
    }
}
if (gradle.startParameter.taskNames.any { it.contains("release", ignoreCase = true) }) {
    verifyProductionRelease()
}

android {
    namespace = "com.example.qrattend"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "29.0.14206865"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = if (androidStaging) "com.example.qrattend.staging" else if (deviceDemo) "com.example.qrattend.devtest" else if (validAppId) appId else "com.example.qrattend"
        manifestPlaceholders["qrAppLabel"] = if (androidStaging) "QR Attendly • Staging" else if (deviceDemo) "QR Attendly • Test" else "QR Attendly"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 23
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true;
    }

    signingConfigs {
        if (signingReady) {
            create("production") {
                storeFile = file(keyPath)
                storePassword = keyStorePassword
                keyAlias = keyAliasValue
                keyPassword = keyPasswordValue
            }
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("production")
        }
    }
}
tasks.matching {
    it.name in setOf("assembleRelease", "bundleRelease", "packageRelease", "signReleaseBundle")
}.configureEach {
    doFirst { verifyProductionRelease() }
}
dependencies {
    // Bundled on-device Latin OCR; no model download or external timetable upload.
    implementation("com.google.mlkit:text-recognition:16.0.1")

    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}


flutter {
    source = "../.."
}
