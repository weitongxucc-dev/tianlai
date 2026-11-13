# 本地导出与隔离恢复候选 0.2.3+5

日期：2026-11-13。范围为 `apps/tianlai/` 与本证据目录；未改 `packages/tianlai_music`、PRD、根文档或 Agent 实验，未提交或推送。

## 交付绑定

- APK：`tianlai-0.2.3+5-debug.apk`，versionName `0.2.3`、versionCode `5`、minSdk `24`、targetSdk `36`。
- APK SHA256：`370daa9beff057305180114bfc5eeed1bb407a2062a7a6d287a2f207f4ad3a3e`；大小 `159360265` 字节。
- 最终 APK 已安装到隔离 Android 15 模拟器，设备内 `base.apk` hash 相同，见 `installed-apk-sha256.txt`、`installed-package.txt`。
- 源码和 APK 指纹见 `candidate-manifest.json`。

## 导出格式

导出包是 ZIP，包含：

- `manifest.json`：格式版本、schema 版本、backupId、数据 hash、每个文件的 bytes／SHA256 和行数。
- `data.json`：`entries`、`revisions`、`operations`、`drafts`、`media_originals`、`recording_drafts`、`recording_segments`、`entry_media` 的完整表快照。媒体路径以 support 相对路径保存，歌曲快照、父子补充、forXiaotong、allowAi 和原音绑定随行。
- `files/recordings/**`：WAV 分片与检查点；`files/media-originals/**`：照片和视频原件。链接没有外部下载行为，只保存校验过的 URI 和对应媒体行。

导出前在 SQLite 读事务中取得表快照，再校验 support 下所有录音／附件文件的 bytes 和 SHA256；写包过程中不修改正式数据库。导出失败不会生成成功结果。

## 恢复事务

- schema 从 3 升至 4，新增 `backup_imports(backup_id PRIMARY KEY, manifest_sha256, imported_at)`；旧 schema 1／2／3 的升级路径保留。
- 导入先解压到 support 临时目录，拒绝目录、符号链接、路径穿越、未知路径、版本不符、缺文件、hash／大小不符、媒体行与原件不符的包。
- 当前没有录音时，先把 `recordings/` 和 `media-originals/` 目录换入临时原件，再在一个 SQLite 事务中清空并插入所有业务表，最后写入 `backup_imports`。事务失败会恢复旧目录。
- 相同 `backupId` 且 manifest hash 相同的包返回 skipped，不重复建卡；相同 ID 但内容不同直接拒绝。
- 记录页的“导出本机资料”和“恢复本机资料”使用 Android 系统文件选择器；恢复前有明确替换确认。导出包取消保存时仍保留 support 临时包路径。

主要文件：

- `apps/tianlai/lib/export/local_backup.dart`
- `apps/tianlai/lib/export/backup_device.dart`
- `apps/tianlai/android/app/src/main/kotlin/app/yanzhen/tianlai/BackupBridge.kt`
- `apps/tianlai/lib/records/record_repository.dart`
- `apps/tianlai/lib/records/records_screen.dart`
- `apps/tianlai/integration_test/backup_android_test.dart`
- `apps/tianlai/test/local_backup_test.dart`

## 验证

- `flutter test --no-pub --reporter expanded`：40 项全部通过，见 `app-tests-final.log`。
- `flutter analyze --no-pub`：`No issues found!`，见 `analyze-final.log`。
- `flutter build apk --debug --no-pub`：成功，见构建命令结果；交付 APK 已安装并核对版本／hash。
- 主机往返测试使用合成图片、视频文件和链接、歌曲快照、权限、主记录、补充、修订和 WAV；导出后恢复到隔离数据库，再次恢复返回 skipped，未重复建卡。
- Android 15/API 35、`-no-audio` 隔离集成通过，见 `integration-backup-final.log`；不采集宿主资料。模拟器已关闭，AVD 数据保留。

## 首次失败与修正

1. 首次导出在 macOS `/var` 与 `/private/var` 符号链接路径下误判原件越界；改为 canonical support／file 路径后通过。
2. 首次导入校验在把媒体相对路径改成绝对路径后才调用相对路径校验，导致合法包被拒绝；调整为先校验 portable 表，再生成目标绝对路径。
3. schema 升级测试初始仍期望 version 3；新增 `backup_imports` 后修正为 version 4，旧数据测试重新通过。

## 未验证边界

- 未在真实小米 15、API 24/25、真实私人照片／视频、外部播放器、跨设备路径差异或磁盘写满场景验证。
- 系统文件选择器的人工点击、跨安装人工选择导出包、加密／签名、云同步、Supabase、AI 和导出包外发策略未实现。
- 导入是本机资料整体替换，当前未提供合并导入；界面已有替换确认。导出包不包含音乐包曲库文件，只恢复记录中的歌曲快照和关联。
