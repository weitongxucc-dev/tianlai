# TL-013 UI 收口验证

更新时间：2026-12-02（Asia/Shanghai）

## 已验证

从 `C:\tlbuild\apps\tianlai` 执行以下 Flutter 定向测试，结果为 `All tests passed!`，共 38 项。

```text
flutter test --no-pub --reporter compact \
  test/app_theme_test.dart \
  test/editorial_viewport_test.dart \
  test/life_layout_test.dart \
  test/life_health_ui_test.dart \
  test/companion_screen_test.dart \
  test/album_screen_test.dart
```

覆盖主题亮暗色、Reduce Motion、48dp 控件、390dp 视口、20 页编辑版式、陪伴页、生活页布局和相册状态。

## 小米 8 收据

## Android 15 隔离模拟器收据

在 Android 15 `emulator-5554` 运行标准 Flutter 集成入口：

```text
flutter test --no-pub --no-version-check -d emulator-5554 --flavor uitest integration_test/ui_device_test.dart
```

结果为 `All tests passed!`，用时约 32 秒，APK SHA-256 为 `69528ad566c701ed2409676ea1df6fc57ad62a0b85d8c9b6678f41d76aeb4e4a`。截图已写入 `output/development/foundation/screens/`，包括浅色、深色、歌词、播放器、队列、130% 字号、空曲库和导入错误状态。该收据验证标准 Flutter 集成入口和截图管道，不能替代小米 8 真机截图。

设备 `MI 8 / 54fa7441 / Android 10` 当前在线。TL-013 真机 UI 测试尚未形成截图收据。

本轮首次尝试运行：

```text
flutter test --no-pub --no-version-check -d 54fa7441 --flavor uitest integration_test/ui_device_test.dart
```

首次运行在 Android 构建阶段被当前工作树的 `MainActivity.kt:89` `BuildConfig` 未解析阻断。设备线程随后修复该编译问题并成功构建、安装 uitest APK。重跑 `ui_device_test.dart` 时，VM driver 连接成功但 `request_data` 长时间未完成，未生成截图。标准 `flutter test -d 54fa7441` 入口运行 28 分钟后返回 `No tests were found`，也未生成截图。

随后使用既有 driver 入口尝试：

```text
flutter drive --no-pub --no-version-check --flavor uitest -d 54fa7441 \
  --device-timeout 30 \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/ui_device_test.dart

flutter drive --no-pub --no-version-check --flavor uitest -d 54fa7441 \
  --device-timeout 30 \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/record_music_navigation_test.dart
```

两个入口均完成构建和安装，但在 VM `request_data` 阶段长时间无回执，已终止无界进程，不能计为通过。

## 待验证

- 小米 8 默认、130% 和 200% 页面截图
- 全站返回路径
- TalkBack、IME 和安全区
- 小米 15 同版本截图收据
