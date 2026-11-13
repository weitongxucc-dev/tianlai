# 小桐相册核心候选 0.2.4+6

日期：2026-11-13。范围为 `apps/tianlai/` 与本证据目录；保留当前 `packages/tianlai_music/` 及其他协作者改动，未修改根文档或 Agent 实验，未提交或推送。

## 交付绑定

- APK：`tianlai-0.2.4+6-debug.apk`，versionName `0.2.4`、versionCode `6`、minSdk `24`、targetSdk `36`。
- APK SHA256：`124837e4b79fbd1a5a2fa4052336b9de37b29d0a3fb2345fd8947731d5f674f3`；大小 `159424417` 字节。
- 最终 APK 已安装到 Android 15/API 35 隔离模拟器，设备内 `base.apk` hash 相同，见 `installed-apk-sha256.txt`、`installed-package.txt`。
- 源码指纹和变更范围见 `candidate-manifest.json`。

## 相册核心

- `album_photos` 只引用已有 `media_originals` 图片，照片文件不复制第二份；添加照片仍经过 `AttachmentStore` 的 bytes／SHA256／MIME 校验。
- `album_age_config` 只保存用户明确配置的出生日期，来源固定为 `user_birth_date`。没有配置时页面明确提示，不按照片、文件名、设备信息或元数据猜年龄。
- 配置后按照片明确选择的拍摄日期计算年龄；生日边界按日期处理，出生日前照片显示无法分组提示。
- `album_photo_id` 加入 `entries`。照片下文字补充和语音补充仍使用现有记录、修订、原音、权限和幂等保存链路；相册条目从普通记录列表排除，但可在相册详情查看、编辑和回听。
- 相册详情显示关联记录及其“留给小桐／私密”状态；照片文字、语音补充按钮和原音播放复用现有组件。
- 主导航加入“小桐相册”，页面样式只使用现有 `app_theme.dart` tokens 和 Material 语义组件。

## 数据与备份

- schema 从 4 升至 5，增加 `entries.album_photo_id`、`album_age_config`、`album_photos` 及索引；schema 1→4 迁移路径保留。
- 导出恢复格式升级到 schema 5；旧 schema 4 导出包仍可导入，缺少相册表时按空表处理。相册表随新版导出包一起保存。
- 恢复插入顺序先原件、年龄配置和相册照片，再记录与关系，保持外键约束；原有 `backup_imports` 幂等机制不变。

## 验证

- `flutter test --no-pub --reporter expanded`：42 项通过，见 `app-tests-final.log`。
- `dart analyze --format=machine`：无诊断，见 `analyze-final.log`。
- `flutter build apk --debug --no-pub`：成功；最终 APK 已安装并核对版本／hash。
- `album_store_test.dart` 覆盖未配置年龄不分组、显式出生日期分组、原件复用、照片关联记录权限、文字补充和语音补充关系。
- Android 15/API 35、`-no-audio` 隔离集成通过，见 `integration-album-final.log`：合成 PNG 复用 AttachmentStore，显式出生日期显示 `1 岁`，详情页可见文字／语音补充入口。未采集宿主资料。
- 模拟器已关闭，AVD 数据保留。

## 首次问题与边界

- 初次主机测试发现旧迁移断言仍期望 schema 4，已改为 schema 5；原有记录字段比较改为只比较迁移前存在的列，未丢失旧数据。
- 初次 Android 相册集成使用无效合成图片字节，系统日志报告图片解码失败；已改为有效 1×1 PNG 并重跑通过。
- 未验证真实相册手工选择、真实私人照片、真实语音录制／听音、跨设备恢复、API 24/25、小米 15、照片删除回收、模板、AI、云同步和导出包外发。
