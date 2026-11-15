# 音乐页面改造验证 `0.2.5+12`

日期：2026-11-15。对应 GitHub Issue [TL-003](https://github.com/weitongxucc-dev/tianlai/issues/3)。

## 改动

- Now Playing 从固定宣传渐变改为深墨沉浸表面，使用语义色和明确的层级。
- 页签增加选中状态、可访问性 selected 语义和“左滑歌词 · 右滑歌曲记录”提示。
- 圆盘使用主题色绘制唱片纹理，移除固定装饰渐变；真实封面仍优先显示。
- 播放、暂停、进度、上一首、下一首、循环和队列继续保持原有行为。
- 歌词空状态、歌词行和导入动作读取播放器主题，不再散落固定颜色。
- 队列增加空状态、选中行语义表面和统一移除/拖动操作。
- 音乐首页移除重复的顶部导入按钮，保留一个明确的本地导入主动作。
- 播放状态、失败和提示使用图标加文字，不再只依赖颜色。

## 验证

- `packages/tianlai_music`: `flutter test --no-pub --no-version-check`：74 项通过。
- `packages/tianlai_music`: `flutter analyze --no-pub --no-version-check`：通过。
- `apps/tianlai`: `flutter test --no-pub --no-version-check`：52 项通过。
- `apps/tianlai`: `flutter analyze --no-pub --no-version-check`：通过。
- 音乐页面 widget 测试：8 项通过，包含空曲库、导入失败、左右滑歌词/歌曲记录、队列关联和记录回调。
- Android debug APK 构建成功，SHA-256 为 `ce387b89f6dcafdd9301bdb0af3300b2f09978121a8c7c5ed621d42a4b1244a8`。
- 受控 widget 截图：
  - [播放器](music-ui-v2-player-widget.png)
  - [歌词](music-ui-v2-lyrics-widget.png)
  - [空曲库](music-ui-v2-library-empty-widget.png)

## 未完成边界

- 小米 15 未出现在 ADB，真实安装、锁屏/蓝牙、字体放大、Reduce Motion 和队列触控仍为 `pending-device`。
- 真实音频听感、封面取色和真实 LRC 文件仍需设备/媒体验收；widget 合成音频只证明布局和交互路径。
