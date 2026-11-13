# 记录附件本地原件闭环候选 0.2.2+4

日期：2026-11-13。范围为 `apps/tianlai/` 与本证据目录；未改 `packages/tianlai_music`、根文档或 Agent 实验，未提交或推送。

## 交付绑定

- APK：`tianlai-0.2.2+4-debug.apk`，versionName `0.2.2`、versionCode `4`、minSdk `24`、targetSdk `36`。
- APK SHA256：`cf244bcf435adbb69fe43f9584946ac2e7d4d9e9df66783b2a7c2635862b9061`；大小 `197123870` 字节。
- 安装后的 `base.apk` 与交付包 hash 相同，见 `installed-apk-sha256.txt` 和 `installed-package.txt`。
- 当前源码 HEAD：`83d2b2b2075e4024466b29296f464c212b0647d7`；70 份 App 源码／配置指纹见 `candidate-manifest.json`。

## 实现

- Android `ACTION_OPEN_DOCUMENT` 按照片／视频类型选择；选择后复制到 `files/media-originals/`，使用随机 ID、临时不可替换目标、SHA256、MIME、文件大小和图片尺寸／视频时长校验，并将原件设为只读。
- `AttachmentBridge.kt` 处理取消、类型不支持、空间不足、读取失败、元数据缺失和 FileProvider 打开；链接只接受 `http`／`https`，以校验后的 URI 和 hash 保存。
- `media_originals` 复用现有媒体原件表，新增 `display_name`、`source_uri`、`width`、`height`；`entry_media` 新增可空 `media_id`，旧 `recording_id` 继续保留。
- 数据库从 schema 2 升至 3。迁移创建 `entry_media_v3`，逐行复制旧录音关联，再替换旧表；原有 `entries`、录音草稿、片段和操作回执不删除。新建数据库直接使用完整 schema 3。
- `RecordDraft` 保存附件 ID；附件草稿可重启回读。正式保存时正文、修订、幂等操作回执、附件关系、录音关系和草稿删除在同一 SQLite 事务中提交。编辑既有记录不重绑歌曲、目标、权限或已有附件。
- 详情页实际显示图片；视频通过 FileProvider 打开系统播放器；链接通过系统 URL handler 打开。录音查询过滤 `recording_id IS NOT NULL`，不会把附件关联误当成录音。

主要文件：

- `apps/tianlai/lib/media/attachment_store.dart`
- `apps/tianlai/lib/media/attachment_device.dart`
- `apps/tianlai/android/app/src/main/kotlin/app/yanzhen/tianlai/AttachmentBridge.kt`
- `apps/tianlai/android/app/src/main/kotlin/app/yanzhen/tianlai/MainActivity.kt`
- `apps/tianlai/lib/records/record_repository.dart`
- `apps/tianlai/lib/records/record_editor.dart`
- `apps/tianlai/lib/records/record_detail.dart`
- `apps/tianlai/lib/media/recording_store.dart`

## 验证

### 主机

- `flutter test --no-pub --reporter expanded`：39 项全部通过，见 `app-tests-final.log`。
- `flutter analyze --no-pub`：`No issues found!`，见 `analyze-final.log`。
- `flutter build apk --debug --no-pub`：成功，见 `build-final.log`。
- 附件单元测试覆盖：原件 bytes／SHA256、链接、草稿重开、正式事务、重复保存、卡片补充目标、原件缺失失败；现有录音与停止确认测试继续通过。

### Android 隔离验证

- 设备 `tianlai_foundation_api35` / `emulator-5554`，Android 15/API 35，模拟器使用 `-no-audio`，未采集宿主资料。
- `attachments_android_test.dart`：合成图片和 https 链接写入隔离数据库，详情页显示图片／链接，关闭并重开 repository 后重新读取关联与原件；通过，见 `integration-attachments-final.log` 和 `android-attachments-detail.png`。最终 APK 已重新安装并单独核对 hash。
- `records_android_test.dart`：原有 SQLite 记录、补充、修订、权限和重启流程继续通过，见 `integration-records-final.log`。
- 最终包已通过 `adb install -r` 安装，包版本与 SHA256 已核对。模拟器保留运行数据，未执行卸载清理。

## 首次失败与修正

1. 首次 native 编译把 `AudioServiceActivity` 当作 `ComponentActivity`，`AttachmentBridge` 改为兼容宿主的 `startActivityForResult`／`onActivityResult`。
2. 首次 Android 附件截图出现“原音读取失败”，原因是旧录音查询把新的附件关联行的空 `recording_id` 强转为字符串；已在 `RecordingStore.forEntry` 过滤空值并重跑通过。
3. 首次 schema 迁移在旧 version 1 库上先创建最新媒体表后又执行 version 3 `ALTER`，产生重复列；已让 `<2` 迁移直接创建完整 schema 并结束，version 2→3 才执行表替换。
4. 首次编辑器 UI 测试因附件按钮增加了列表高度，测试直接查找尚未构建的下方开关；改为滚动到开关后验证，产品行为未放宽。
5. 曾尝试直接用最终普通 debug APK 运行 `flutter drive --use-application-binary`；该 APK 不包含 integration driver extension，已终止该次等待并改用标准 `flutter drive` 对最终源码验证。失败日志保留为 `integration-final-apk.log`，不计入通过证据。

## 边界

- 本轮 Android 集成使用应用内合成图片和链接，验证了本地复制、数据库关联、详情展示和重启回读；没有人工点击系统选择器，也没有真实私人照片或视频。
- 视频元数据、系统播放器／URL handler、真实图库删除后的人工流程、空间耗尽、权限拒绝、API 24/25 实机和小米 15 尚未完成目标设备验收。
- 未做导出／恢复、云同步、ASR、AI 或 Supabase；原音与停止确认实现保持原样，音乐包接口和源码未改。
