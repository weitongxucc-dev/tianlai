# Tianlai Music 队列编辑验证

日期：2026-11-14。版本切片：队列删除、清空、拖动排序，并在变更后保持当前歌曲与播放意图。

## 实现

- `MusicSession.reorderQueue`：拖动后保留当前歌曲身份、播放位置和播放/暂停状态。
- `MusicSession.removeFromQueue`：移除当前歌曲时切到相邻歌曲；移除其他歌曲时保持当前歌曲和位置。
- `MusicSession.clearQueue`：清空队列并停止当前播放，不删除曲库原文件或歌单源歌曲。
- 播放队列底部表单改为可拖动列表，支持逐项移除和清空。

## 验证

- `flutter analyze --no-pub --no-version-check`：通过。
- `flutter test --no-pub --no-version-check`：74 项通过。
- 新增 `music_session_test.dart`：覆盖排序、移除、清空和播放意图保持。

## 边界

本轮验证使用合成音频和 FakePlayback；小米 15 的真实队列拖动、通知队列同步和蓝牙控制仍待后续设备验收。曲库、歌单源文件和歌曲记录关系未因队列编辑而删除。
