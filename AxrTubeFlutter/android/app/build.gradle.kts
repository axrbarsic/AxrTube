import javax.inject.Inject

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "app.axrtube.android"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "app.axrtube.android"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Готовые движки приезжают сразу под все процессоры, а файл собирается под один: чужое только раздувало бы его.
    packaging {
        val target = when (project.findProperty("target-platform")) {
            "android-arm" -> "armeabi-v7a"
            "android-arm64" -> "arm64-v8a"
            else -> null
        }
        // Библиотеки внутри файла сжаты: вдвое меньше качать.
        jniLibs.useLegacyPackaging = true
        if (target != null) {
            jniLibs.excludes += (setOf("armeabi-v7a", "arm64-v8a", "x86", "x86_64") - target).map { "lib/$it/**" }
        }
    }

    buildTypes {
        release {
            // Проба ставится только на свой телефон, поэтому хватает отладочной подписи.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

// Вид «Код»: приложение показывает собственный код, архив собирается заново при каждой его перемене.
abstract class PackCode @Inject constructor(private val runner: ExecOperations) : DefaultTask() {
    @get:InputFile abstract val script: RegularFileProperty
    @get:InputFiles abstract val sources: ConfigurableFileCollection
    @get:OutputDirectory abstract val folder: DirectoryProperty

    @TaskAction fun pack() {
        runner.exec { commandLine("python3", script.get().asFile.path, folder.file("AxrCode.z").get().asFile.path) }
    }
}
val packCode = tasks.register<PackCode>("packCode") {
    val root = rootProject.file("../..")
    script.set(root.resolve("Tools/pack_code.py"))
    sources.from(root.resolve("AxrTube/Sources"), root.resolve("AxrTubeApp/Sources"))
}
androidComponents.onVariants { it.sources.assets?.addGeneratedSourceDirectory(packCode, PackCode::folder) }
tasks.withType<Test>().configureEach {
    dependsOn(packCode)
    doFirst { systemProperty("axr.code", packCode.get().folder.file("AxrCode.z").get().asFile.path) }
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
    val media3 = "1.10.2"
    // Русский голос поверх ролика: файл приносит Tools/voice_engine.sh. Кто говорит — Tools/crowd_engine.sh.
    implementation(files("libs/sherpa-onnx.jar"))
    implementation("androidx.media3:media3-exoplayer:$media3")
    implementation("androidx.media3:media3-exoplayer-hls:$media3")
    // Видео с чужих сайтов бывает и таким.
    implementation("androidx.media3:media3-exoplayer-dash:$media3")
    implementation("androidx.media3:media3-session:$media3")
    // Скрипт, который видит видео внутри вложенных плееров.
    implementation("androidx.webkit:webkit:1.14.0")
    // Звук DTS и TrueHD: сами телефоны и телевизоры его чаще всего не умеют. Лицензия GPL-3.0, как и у нас.
    implementation("org.jellyfin.media3:media3-ffmpeg-decoder:1.9.0+1")
    // Торренты, лицензия MIT. Нужны только телефону, а телефоны все на arm64.
    val torrents = "2.1.0-39"
    implementation("org.libtorrent4j:libtorrent4j:$torrents")
    implementation("org.libtorrent4j:libtorrent4j-android-arm64:$torrents")
    testImplementation("junit:junit:4.13.2")
    // В проверках на компьютере нет разбора JSON, который на телефоне даёт система.
    testImplementation("org.json:json:20240303")
}
