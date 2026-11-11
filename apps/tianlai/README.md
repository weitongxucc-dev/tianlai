# 天籁之声 Android

本工程是首个 Flutter Android 本地版本。产品依据为根目录 [PRD](../../PRD.md)，执行归属及音乐公开接口见 [开发入口](../../docs/development.md)。独立应用 ID 为 `app.yanzhen.tianlai`，不会覆盖旧小桐信箱 App。

## 运行与构建

在 `apps/tianlai/` 执行。当前验证环境：Flutter 3.41.6、Dart 3.11.4、Android Studio JDK 21、Android SDK API 35/36。

```sh
export JAVA_HOME='/Applications/Android Studio.app/Contents/jbr/Contents/Home'
export ANDROID_HOME='/Volumes/Dujiangyan-VM/dujiangyan-dev-runtime/yaohe-android-sdk'
export PATH="$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH"
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug --no-pub
adb devices -l
flutter run -d <实际设备ID> --no-pub
```

`pubspec.lock` 固定应用依赖。已缓存依赖时可用 `flutter pub get --offline`。不用修改全局 Flutter 或 Java 配置。SDK 路径是本机已发现的位置，换电脑需调整。debug APK 为 `build/app/outputs/flutter-apk/app-debug.apk`，仅供本地安装验证；未准备正式发布签名。

## 当前功能

- 音乐采用同一 APK 中的内部包 `../../packages/tianlai_music`。应用启动初始化一次，底部切页通过 `IndexedStack` 保持播放页面实例。曲库与歌曲文件归音乐包所有，记录库不写音乐索引。
- 记录无需登录。可保存短句、长文与换行，可选标题、发生日期；列表搜索包含主文和卡片下补充。详情提供独立补充、主文与补充各自编辑、修订历史及旧版正文恢复。
- 输入与两项权限变更立即排队写入 SQLite 草稿；草稿入口可找回未完成记录、歌曲草稿、卡片补充和编辑草稿。保存事务同时提交正文、修订、操作回执和草稿移除，落盘后才提示成功。失败保留编辑内容并展示错误。
- 正式内容默认“留给小桐”和“供 AI 参考”，两个布尔字段独立保存。私密主卡片阻止补充成为未来可见内容，排除 AI 的主卡片也阻止补充被参考；这是本地资料选择，本版没有公开链接、阅读账号或模型请求。
- 从歌曲创建时捕获歌曲 ID、歌名、艺人快照；后续切歌、元数据变化或编辑正文不会改写关联。播放器歌曲记录与全部记录读取同一 SQLite 库。
- 每次新建/补充/编辑使用稳定操作 ID。同一请求重发返回已有结果，变更载荷不能复用已提交的操作 ID；编辑按已读取修订号比较，过期编辑拒绝覆盖并保留草稿。恢复旧正文生成新修订。

## 数据边界

`getApplicationSupportDirectory()` 下的 `records.sqlite` 为本地记录库：`entries` 保存主卡片与补充及权限、歌曲快照；`revisions` 保存不可覆盖的版本；`operations` 保存幂等回执；`drafts` 保存编辑草稿。数据库启用外键和 `synchronous=FULL`，SQLite 事务统一维护写入。

音乐包使用同一 support 目录中的自有子目录。应用不读取旧 App 数据，不自动导入个人资料，不预填原型示例或测试歌曲。Android 自动备份关闭，避免把本地私密内容交给未经选择的系统云备份。卸载会删除应用本地数据，当前尚无产品级导出与跨安装恢复功能。

没有修改、连接或部署 Supabase，也没有云端、账户、同步、模型、录音、转写、照片或 Agent 功能。未完成模块仍在既有原型评审，本 APK 只提供真实可用的音乐和记录入口。

## 验证

```sh
flutter test --no-pub --reporter expanded
flutter drive --driver=test_driver/integration_test.dart \
  --target=integration_test/records_android_test.dart \
  --device-id=<实际Android设备ID> --no-pub
```

宿主测试在临时目录使用 SQLite FFI，覆盖落盘重开、补充关系、重复请求、载荷冲突、修订/CAS、歌曲快照、独立权限与草稿恢复；界面测试验证实际输入与开关。Android 集成测试使用 sqflite 原生插件和隔离的 `foundation-acceptance-*.sqlite`，不写正式记录库；截图由 driver 保存至 `output/development/foundation/screens/`。

2026-11-11：静态分析无问题，11 项宿主测试与 Android 原生记录集成测试通过；正式 `lib/main.dart` debug APK 已在隔离 Android 15 模拟器安装。通过系统文件选择器导入合成 WAV 并核对应用副本 SHA256，完成播放→歌曲记录→追加→编辑→强制结束进程→重启恢复歌曲、记录与关联；切换记录页后 MediaSession 仍为 PLAYING。播放器内歌曲记录复用本应用主题。

交付 APK 为根目录 `output/development/foundation/tianlai-debug.apk`；详细版本、校验值、截图、原始日志及证据边界见 [底座验证记录](../../output/development/foundation/verification.md)。模拟器无音频输出，小米 15 的安装、后台播放、听音、音频焦点、系统锁屏及目标设备表现均需单独实测，模拟器不能替代。
