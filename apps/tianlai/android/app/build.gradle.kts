import javax.inject.Inject

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

abstract class StageDailySemanticAssets : DefaultTask() {
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.NAME_ONLY)
    abstract val semanticFiles: ConfigurableFileCollection

    @get:OutputDirectory
    abstract val outputDirectory: DirectoryProperty

    @get:Inject
    abstract val fileSystem: FileSystemOperations

    @TaskAction
    fun stage() {
        val inputs = semanticFiles.files
        val ready = inputs.all { it.isFile }
        if (!ready) {
            logger.warn("Offline semantic assets are incomplete. This daily build uses local text search.")
        }
        fileSystem.sync {
            into(outputDirectory.get().asFile)
            if (ready) into("semantic") { from(inputs) }
        }
    }
}

// 真机集成测试只能构建 uitest 包。`flutter drive` 安装前会卸载目标包；若 integration_test
// 入口被构建进日常包（applicationId 为 app.yanzhen.tianlai），那次卸载会清空用户的记录、
// 原音和照片等本地数据。这里在 Gradle 配置阶段直接拒绝，而不是只依赖开发者记得加 --flavor。
val buildTarget = providers.gradleProperty("target").orNull?.replace('\\', '/')
val targetsIntegrationTest =
    buildTarget != null &&
        (buildTarget.startsWith("integration_test/") || buildTarget.contains("/integration_test/"))
if (targetsIntegrationTest) {
    val requestedTasks = gradle.startParameter.taskNames
    val buildsUitestVariant = requestedTasks.any { it.contains("uitest", ignoreCase = true) }
    check(buildsUitestVariant) {
        "Refusing to build integration test target '$buildTarget' into the daily package " +
            "(app.yanzhen.tianlai). Run it with --flavor uitest so the test package " +
            "(app.yanzhen.tianlai.uitest) is used and the daily app data is never uninstalled."
    }
}

android {
    androidResources { noCompress += "onnx" }
    // Ship ONNX only for ABIs the Flutter build can run.
    val flutterAbis = mapOf(
        "android-arm" to "armeabi-v7a", "android-arm64" to "arm64-v8a", "android-x64" to "x86_64",
    )
    val requestedAbis = providers.gradleProperty("target-platform").orNull
        ?.split(',')?.mapNotNull { flutterAbis[it] }?.toSet()
        ?: flutterAbis.values.toSet()
    packaging.jniLibs.excludes += (flutterAbis.values + "x86")
        .filterNot { it in requestedAbis }
        .map { "**/$it/libonnxruntime*.so" }
    namespace = "app.yanzhen.tianlai"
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
        applicationId = "app.yanzhen.tianlai"
        // Health Connect 客户端（androidx.health.connect:connect-client）要求 API 26+。
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    flavorDimensions += "channel"
    productFlavors {
        // 日常包：保持 applicationId 与数据目录不变。无 --flavor 的日常构建经由文件末尾的
        // assembleDebug 兼容任务落到这个 flavor。
        create("daily") {
            dimension = "channel"
        }
        // 集成测试包：独立 applicationId，拥有独立的安装记录和数据目录，
        // 卸载或清空它不会影响日常包的本地资料。
        create("uitest") {
            dimension = "channel"
            applicationId = "app.yanzhen.tianlai.uitest"
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

dependencies {
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.22.0")
    // 官方 Health Connect 客户端：只读步数、体重、血压。
    implementation("androidx.health.connect:connect-client:1.1.0")
}

androidComponents.onVariants(androidComponents.selector().withFlavor("channel" to "daily")) { variant ->
    // Keep one model source at the existing offline export location. The
    // daily variant takes only runtime assets and their distribution notices.
    val semanticSource = layout.projectDirectory.dir("src/uitest/assets/semantic")
    val semanticAssets = listOf(
        "bge.onnx", "vocab.txt", "LICENSE-BGE.txt", "ORT-LICENSE.txt", "ORT-ThirdPartyNotices.txt",
    )
    val stage = tasks.register<StageDailySemanticAssets>(
        "stage" + variant.name.replaceFirstChar { it.uppercaseChar() } + "SemanticAssets"
    ) {
        semanticFiles.from(semanticAssets.map(semanticSource::file))
    }
    variant.sources.assets?.addGeneratedSourceDirectory(stage, StageDailySemanticAssets::outputDirectory)
}

flutter {
    source = "../.."
}

// 定义 product flavor 后，AGP 的 assembleDebug 会聚合所有 flavor 的 debug variant；而 Flutter
// 在未传 --flavor 时固定调用 assembleDebug，并只寻找 app-debug.apk。这里把日常构建限定到
// daily flavor，并复制出该文件名，保证 `flutter build apk --debug` 无需额外参数且包名不变。
val flutterApkDirectory = layout.buildDirectory.dir("outputs/flutter-apk")

tasks.configureEach {
    if (name == "assembleDebug") {
        setDependsOn(listOf("assembleDailyDebug"))
        doLast {
            val source = flutterApkDirectory.get().file("app-daily-debug.apk").asFile
            check(source.isFile) {
                "Expected the daily debug APK at ${source.absolutePath}, but assembleDailyDebug did not produce it."
            }
            source.copyTo(flutterApkDirectory.get().file("app-debug.apk").asFile, overwrite = true)
        }
    }
}
