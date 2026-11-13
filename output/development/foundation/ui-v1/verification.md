# 天籁之声 UI 候选 `0.2.5+7`

日期：2026-11-13。此候选把统一视觉契约落实到实际 Flutter 页面，并合入当前音乐、记录、录音、附件、导出恢复和小桐相册代码。

## 视觉交付

- 根目录 [DESIGN.md](../../../../DESIGN.md) 现在是实现中的视觉权威：冷白纸面、深墨播放器、信号蓝动作层、Material 3 类型层级、14/18/24dp 圆角层级、48dp 触控目标和明确的加载/空/错误状态。
- 音乐首页改为封面列表、深色播放器入口、克制的本地导入动作和真实空状态；播放器使用深色沉浸层、微弱径向光和统一歌词/记录页签。
- 记录首页、记录详情、继续补充栏和权限状态使用统一卡片、芯片、按钮和底部安全区；小桐相册的年龄分组、照片卡片、空状态和详情页复用同一 tokens。
- App 壳层保留 Android 紧凑宽度底部导航和宽屏 NavigationRail；不添加未实现的 Agent 入口。

## 验证

- `flutter analyze --no-pub --no-version-check`：通过。
- `flutter test --no-pub --no-version-check --reporter compact`：42 项通过。
- `packages/tianlai_music`：`flutter analyze` 通过，73 项包测试通过。
- `flutter build apk --debug --no-pub --no-version-check`：通过。
- APK：`tianlai-0.2.5+7-debug.apk`，159,424,209 字节。
- SHA256：`963de31cd08b5c35092d8124c334855624d31cca8f4e79c2dafe5b75cd8049e2`。
- 源码指纹与文件清单见同目录 `candidate-manifest.json`。

## 边界

此轮没有再次进行小米 15 安装或真实媒体验收；真实照片、视频、蓝牙/锁屏播放、网络同步、AI 和 Agent 仍未验证。APK、数据库、原始日志和私人媒体不纳入提交。
