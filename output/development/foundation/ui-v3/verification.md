# 天籁之声 UI 状态基线 `0.2.5+12`

日期：2026-11-15。范围为 TL-002 的可复现主题、状态和可访问性检查，以及 TL-003 音乐页面改造后的 Android 构建证据。

## 已验证

- 浅色/深色主题均能构建，`ThemeMode.system` 接入应用入口。
- `MediaQuery.disableAnimationsOf` 为 true 时，主题动效令牌返回零时长。
- FilledButton 和 IconButton 的最小触控目标为 48×48dp。
- App 测试：52 项通过；静态分析通过。
- 音乐包测试：74 项通过；静态分析通过。
- Android debug APK 构建成功：`apps/tianlai/build/app/outputs/flutter-apk/app-debug.apk`。
- APK SHA-256：`ce387b89f6dcafdd9301bdb0af3300b2f09978121a8c7c5ed621d42a4b1244a8`。

## 设备基线

目标设备为小米 15。执行以下检查时 ADB 设备列表为空：

```text
adb devices -l
List of devices attached
```

因此浅色、深色、系统字体 1.3x、Reduce Motion、系统栏和真实触控截图均标记为 `pending-device`，没有用模拟器或 widget 截图冒充小米 15 验收。设备重新上线后，安装同一 APK，依次采集：默认浅色、系统深色、字体 1.3x、关闭动画、音乐空曲库、播放器、歌词、队列和错误状态。

## 相关 fixture

- `ui/theme-foundation/v1`：主题令牌、Reduce Motion 和 48dp 测试，已覆盖。
- `device/xiaomi15/ui/v1`：真实设备截图，等待设备上线。
- `device/xiaomi15/music-queue/v1`：真实设备队列操作，等待设备上线。
