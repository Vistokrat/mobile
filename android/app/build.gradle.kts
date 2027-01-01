import java.security.KeyStore
import java.security.MessageDigest
import java.security.cert.X509Certificate
import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val localTest = providers.environmentVariable("PREF_ANDROID_TEST_APK").orNull == "1"
val localOnline = providers.environmentVariable("PREF_LOCAL_ONLINE").orNull == "1"
require(!localOnline || localTest) { "A test CA requires a local test APK." }
val hasOnlineRoot = providers.gradleProperty("dart-defines").orNull.orEmpty()
    .split(',').filter { it.isNotBlank() }.any {
        String(Base64.getDecoder().decode(it), Charsets.UTF_8)
            .substringBefore('=') == "PREF_ONLINE_ROOT"
    }
require(!hasOnlineRoot || (localTest && localOnline)) {
    "PREF_ONLINE_ROOT is allowed only in local online test builds."
}
require(!providers.gradleProperty("android.injected.signing.store.file").isPresent) {
    "Injected signing would bypass the configured signing certificate."
}

// Keep secrets out of the sources, command line, and local test configuration.
fun signingInput(name: String) = if (localTest) null else
    providers.environmentVariable("VISTOKRAT_RELEASE_$name").orNull?.takeIf { it.isNotBlank() }

val releaseStore = signingInput("STORE_FILE")?.let { File(it) }
val releaseStorePassword = signingInput("STORE_PASSWORD")
val releaseAlias = signingInput("KEY_ALIAS")
val releaseKeyPassword = signingInput("KEY_PASSWORD")
val releasePin = signingInput("CERT_SHA256")?.replace(":", "")
val checkout = rootProject.projectDir.parentFile.canonicalFile

val verifyReleaseSigning = tasks.register("verifyReleaseSigning") {
    doLast {
        val store = releaseStore
        val alias = releaseAlias
        val password = releaseStorePassword
        check(store != null && alias != null && password != null && releaseKeyPassword != null &&
            releasePin?.matches(Regex("[a-fA-F0-9]{64}")) == true) {
            "Release signing requires all VISTOKRAT_RELEASE_* settings. See HOWTOINSTALL.md."
        }
        check(store.isAbsolute && store.isFile && !store.canonicalFile.startsWith(checkout) &&
            !store.name.equals("debug.keystore", true) && !alias.equals("androiddebugkey", true)) {
            "Release requires an external, non-debug signing key."
        }
        val certificate = try {
            val keys = KeyStore.getInstance(store, password.toCharArray())
            check(keys.isKeyEntry(alias))
            keys.getCertificate(alias) as X509Certificate
        } catch (_: Exception) {
            throw GradleException("Cannot verify the release signing identity.")
        }
        val digest = MessageDigest.getInstance("SHA-256").digest(certificate.encoded)
            .joinToString("") { "%02x".format(it) }
        check(digest.equals(releasePin, true) &&
            !certificate.subjectX500Principal.name.contains("CN=Android Debug", ignoreCase = true)) {
            "Untrusted release signing certificate."
        }
        certificate.checkValidity()
    }
}

if (!localTest) {
    // Cover direct Gradle, Flutter, aggregate and bundle entry points.
    tasks.matching { it.name in setOf("preReleaseBuild", "validateSigningRelease",
        "packageRelease", "packageReleaseBundle", "signReleaseBundle") }
        .configureEach { dependsOn(verifyReleaseSigning) }
}

// Check every packaged variant, including direct Gradle entry points. Lint
// and IDE configuration should not require an Android Rust build.
val platforms = providers.gradleProperty("target-platform").orNull.orEmpty()
val splitByAbi = providers.gradleProperty("split-per-abi").orNull == "true"
val python = if (System.getProperty("os.name").startsWith("Windows")) "python" else "python3"
for (type in listOf("Debug", "Profile", "Release")) {
    val variant = if (localTest) "Local$type" else type
    val verifyEngine = tasks.register<Exec>("verify${variant}Engine") {
        if (type == "Release" && !localTest) dependsOn(verifyReleaseSigning)
        if (type == "Release") doFirst {
            check(splitByAbi) { "Release requires --split-per-abi and both supported Android targets." }
        }
        workingDir(checkout)
        commandLine(python, "-B", "tool/check_native.py", "--jni",
            if (type == "Release") "release" else "debug", "--platforms=$platforms")
        environment.keys.removeAll { it.startsWith("VISTOKRAT_RELEASE_") }
    }
    tasks.matching { it.name in setOf("package$variant", "package${variant}Bundle",
        "bundle$variant", "assemble$variant") }.configureEach { dependsOn(verifyEngine) }
}

android {
    namespace = "com.preferans.preferans"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion
    buildFeatures {
        resValues = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.preferans.preferans"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        resValue("string", "vistokrat_build_number", flutter.versionCode.toString())
        resValue("string", "vistokrat_update_channel", if (localOnline) "lab" else "public")
        val inviteHost = providers.environmentVariable("VISTOKRAT_INVITE_HOST").orNull.orEmpty()
        require(inviteHost.isEmpty() || (inviteHost.length <= 253 &&
            Regex("""(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}""").matches(inviteHost)))
        manifestPlaceholders["inviteHost"] = inviteHost.ifEmpty { "vistokrat.invalid" }
        manifestPlaceholders["verifyInvites"] = inviteHost.isNotEmpty().toString()
        resValue("string", "invite_host", inviteHost.ifEmpty { "vistokrat.invalid" })
    }

    // Keep the optimized Rust libraries separate from the debug build.
    sourceSets {
        if (localOnline) {
            getByName("release").manifest.srcFile("src/localOnline/AndroidManifest.xml")
        }
        getByName("main").jniLibs.directories.clear()
        getByName("debug").jniLibs.directories.add("src/main/jniLibs")
        matching { it.name == "profile" }.configureEach { jniLibs.directories.add("src/main/jniLibs") }
    }

    if (localTest) {
        flavorDimensions += "distribution"
        productFlavors.create("local") {
            dimension = "distribution"
            signingConfig = signingConfigs.getByName("debug")
        }
    } else {
        val production = signingConfigs.create("production") {
            storeFile = releaseStore
            storePassword = releaseStorePassword
            keyAlias = releaseAlias
            keyPassword = releaseKeyPassword
        }
        buildTypes.getByName("release").signingConfig = production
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
