# 天籁之声 Android

本工程是 Flutter Android 本地应用，当前版本 `0.2.16+28`。产品依据为根目录 [PRD](../../PRD.md)，视觉与交互依据为 [DESIGN.md](../../DESIGN.md)，执行归属及音乐公开接口见 [开发入口](../../docs/development.md)。独立应用 ID 为 `app.yanzhen.tianlai`，不会覆盖旧小桐信箱 App。

当前产品与视觉方向已于 2026-12-08 统一收敛：手机端底部采用 **陪伴 · 生活 ·（中央带进度环悬浮音乐入口）· 记忆 · 我的** 4+1 外壳，视觉遵循 [DESIGN.md](../../DESIGN.md) 定义的 **清透日常 / 深海沉浸 / 中性工具** 三空间无框体系；小桐相册从陪伴首页 3D 场景卡与生活入口直达。当前代码正在从旧暖纸/分散模块主题统一迁移至全局 `lib/ui/app_theme.dart` 底座并完成全站页面收口。

## 运行与构建

首次构建前请阅读[MiSans 授权和准备说明](../../docs/development.md#首次构建准备-misans)。同意官方许可后，在本目录运行 `python ../../tools/prepare_misans.py` 准备原版字体和协议。该步骤适用于本地测试及 APK 构建，文件已就绪时只校验、不联网。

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

`pubspec.lock` 固定应用依赖。`path_provider_android` 当前固定为 2.2.19，因为 2.3.x 的 JNI 实现会在小米 15（Android 17）启动时解析 `android.content.Context` 失败。已缓存依赖时可用 `flutter pub get --offline`。不用修改全局 Flutter 或 Java 配置。SDK 路径是本机已发现的位置，换电脑需调整。debug APK 为 `build/app/outputs/flutter-apk/app-debug.apk`，仅供本地安装验证；未准备正式发布签名。

## 当前功能

- 音乐采用同一 APK 中的内部包 `../../packages/tianlai_music`。应用启动初始化一次，底部切页通过 `IndexedStack` 保持播放页面实例。曲库与歌曲文件归音乐包所有，记录库不写音乐索引。
- 记录无需登录。可保存短句、长文与换行，可选标题、发生日期；列表搜索包含主文和卡片下补充。详情提供独立补充、主文与补充各自编辑、修订历史及旧版正文恢复。
- 输入与两项权限变更立即排队写入 SQLite 草稿；草稿入口可找回未完成记录、歌曲草稿、卡片补充和编辑草稿。保存事务同时提交正文、修订、操作回执和草稿移除，落盘后才提示成功。失败保留编辑内容并展示错误。
- 正式内容默认“留给小桐”和“供 AI 参考”，两个布尔字段独立保存。私密主卡片阻止补充成为未来可见内容，排除 AI 的主卡片也阻止补充被参考；这是本地资料选择，本版没有公开链接、阅读账号或模型请求。
- 从歌曲创建时捕获歌曲 ID、歌名、艺人快照；后续切歌、元数据变化或编辑正文不会改写关联。播放器歌曲记录与全部记录读取同一 SQLite 库。
- 每次新建/补充/编辑使用稳定操作 ID。同一请求重发返回已有结果，变更载荷不能复用已提交的操作 ID；编辑按已读取修订号比较，过期编辑拒绝覆盖并保留草稿。恢复旧正文生成新修订。
- 记录页麦克风入口新建原音，卡片详情的“语音补充”追加到该卡片。先授予麦克风权限，再按住录音；松手结束，上滑锁定后可暂停、继续和结束，也可点按开始并锁定。录音开始时固定新建/补充目标和歌曲快照；追加保持父卡片歌曲及权限约束。
- 原音先落为本机草稿，再由用户确认用于新记录或追加，最后在编辑页保存正式记录。可只存原音，或补写文字；准备、原音落盘与正式保存分别显示。草稿菜单的“本机原音草稿”可找回中断片段，回听支持按序播放，取消只隐藏本次草稿，不删除已落盘原音。
- 新建卡片和卡片补充可从 Android 系统文件选择器添加照片或视频，也可添加 http/https 链接。所选媒体先复制到应用 support 目录并登记 MIME、字节数、SHA256、尺寸及视频时长；详情页显示照片并可打开视频或链接。复制失败、类型不支持、空间不足和原件校验失败会保留草稿，不提示保存成功。

## 金句卡与 AI

- 相册照片详情支持清透、深墨和胶片纸感三种金句卡模板，比例可选 1:1、3:4、9:16；长边至少 2048 像素。Android Canvas 会在绘制前检查金句可用高度，过长会拒绝生成，原照片只读并以 SHA256 前后校验保护。
- 记录页草稿菜单提供“AI 配置”。MiniMax 用于原音转写和文本润色，DeepSeek 只作为文本润色备用；API key 通过 Android Keystore 加密后放入普通偏好存储，未写入 SQLite、导出包或日志。配置入口只显示是否已配置，输入框使用密码样式。
- AI 保留初始转写原文、用户修正、待确认润色和已确认润色。没有 key 时记录 `not_configured`，不发起模型请求；关闭记录的 AI 权限时不创建 AI 请求。

## 原音录制与恢复

原生 Android `AudioRecord` 前台服务写入 PCM16、单声道、16 kHz WAV，每 60 秒切片，每秒更新文件头并同步写入检查点。暂停结束当前片段并释放麦克风，继续创建下一片。后台和锁屏录音使用 microphone 前台服务及录音期间的 partial WakeLock；通知可结束并保留原音。需麦克风及前台录音服务权限，只有应用可见时可启动；没有预设讲述时长，但受本机空间、电量和系统策略限制。

录音通过音乐包 `pauseMusicForRecording()` 取得暂停对象。先获取麦克风权限、固定目标，再暂停音乐及开始原生录音；正常结束由音乐包决定是否恢复，系统打断、离开录音页和进程重启不自动恢复。权限拒绝不暂停音乐。回听使用 App 自有 Android MediaPlayer 桥接并复用同一协调接口，开始录音前停止已有回听。暂停/释放必须取得匹配会话的原生确认，不能依据 Dart 乐观播放状态释放音乐占用。

启动结果失败但麦克风仍可能采集、停止命令失败、回听暂停或释放未确认时，保留音乐暂停对象并显示“确认停止音频”。页面退出不会丢弃错误的恢复 owner；点击后再次向原生确认，失败继续显示并保持音乐暂停，成功后才解除占用且不自动播放。查询状态不会自动重复启动或停止命令。Android 7/7.1 使用旧版焦点接口，Android 8 及以后使用 AudioFocusRequest。

设备断开、焦点被占用、系统静音、读写失败和空间不足有中断处理；进程强停后从实际 WAV 字节修复文件头、登记哈希和片段顺序，保留已落盘部分，不自动重录。损坏检查点与单个坏片段显示恢复问题，其余有效片段可找回；正式保存前校验原音字节数与 SHA256。异常退出时最后一次尚未写入磁盘的采样不保证保留。目标设备的真实声音、来电、耳机及厂商后台策略仍需实机验收。

## 数据边界

`getApplicationSupportDirectory()` 下的 `records.sqlite` 为本地记录库：`entries` 保存主卡片与补充及权限、歌曲快照；`revisions` 保存不可覆盖的版本；`operations` 保存幂等回执；`drafts` 保存编辑草稿。数据库启用外键和 `synchronous=FULL`，SQLite 事务统一维护写入。

schema 3 在 schema 2 的 `media_originals` 和 `entry_media` 上扩展附件元数据及 `media_id` 关联，同时保留旧 `recording_id` 行。原音放在 support 目录的 `recordings/<会话ID>/segment-000000.wav`；照片和视频放在 `media-originals/`，链接以校验后的 URI 保存。记录、附件引用、原音引用和保存回执在一个事务中提交；编辑原文保持已有附件和原音关联。音频、附件与数据库同属本机资料，不是缓存。

音乐包使用同一 support 目录中的自有子目录。应用不读取旧 App 数据，不自动导入个人资料，不预填原型示例或测试歌曲。Android 自动备份关闭，避免把本地私密内容交给未经选择的系统云备份。卸载会删除应用本地数据；本地导出包由用户明确选择位置，恢复前需要确认整体替换。

当前备份实现仍是记录与媒体附件的本地导出，不等于完整应用迁移。导出清单现在读取已打开数据库的实际 schema 版本，继续允许导入 schema 4–8 的历史包；当前 ZIP 仍明确未覆盖音乐库、音色、生活资料、完整同步设置、Keystore 会话及所有应用运行状态。该范围仍不能被描述为完整备份。

本版已接入本地同步队列和 Supabase REST transport，但默认不联网；只有通过 `--dart-define` 提供项目 URL、publishable key、owner UUID 和 Supabase Auth access token 才会发送队列。publishable key 不是用户身份，未取得 Auth token 时会保持本地待同步。AI 只在用户明确配置凭据并允许记录参考时发起请求，未配置时原音不会生成模拟转写。真实模型质量、网络失败恢复、真实私人照片和小米 8（Android 10）实机仍需单独验收。

测试构建可使用以下变量注入（不要提交到源码或日志）：

```sh
flutter build apk --debug \
  --dart-define=SUPABASE_URL=https://<project-ref>.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=<publishable-key> \
  --dart-define=SUPABASE_OWNER_ID=<authenticated-user-uuid> \
  --dart-define=SUPABASE_ACCESS_TOKEN=<auth-access-token>
```

## 验证

```sh
flutter test --no-pub --reporter expanded
flutter drive --driver=test_driver/integration_test.dart \
  --target=integration_test/records_android_test.dart \
  --flavor uitest --device-id=<实际Android设备ID> --no-pub
flutter drive --keep-app-running --driver=test_driver/integration_test.dart \
  --target=integration_test/attachments_android_test.dart \
  --flavor uitest --device-id=<实际Android设备ID> --no-pub
flutter drive --keep-app-running --driver=test_driver/integration_test.dart \
  --target=integration_test/album_android_test.dart \
  --flavor uitest --device-id=<实际Android设备ID> --no-pub
flutter drive --keep-app-running --driver=test_driver/integration_test.dart \
  --target=integration_test/ai_config_android_test.dart \
  --flavor uitest --device-id=<实际Android设备ID> --no-pub
```

宿主测试在临时目录使用 SQLite FFI，覆盖落盘重开、补充关系、重复请求、载荷冲突、修订/CAS、歌曲快照、独立权限、附件原件 hash、附件草稿恢复和缺失失败；界面测试验证实际输入与开关。Android 集成测试使用 sqflite 原生插件和隔离的 `foundation-acceptance-*.sqlite`，不写正式记录库；截图由 driver 保存至 `output/development/foundation/screens/`。

2026-11-13：`0.2.2+4` 附件闭环候选完成。39 项 App 宿主测试、静态分析、Android 附件集成及既有记录集成通过；Android 15/API 35、`-no-audio` 模拟器验证合成图片和链接的复制、SQLite 事务、详情展示及重启回读。最终 APK、迁移字段、截图和边界见 `output/development/foundation/attachment-v1/verification.md`。系统选择器的人工点击、真实私人照片／视频、外部播放器可用性、小米 15 实机和导出恢复仍未验。

2026-11-13：`0.2.3+5` 加入 ZIP 本地导出与隔离恢复。导出包包含 manifest、SQLite 表快照、照片／视频／链接原件、WAV 和歌曲／权限关系；导入逐项校验并在 schema 4 事务中替换本地数据，相同导出包重复恢复不会重复建卡。Android 15/API 35 隔离集成已通过；真实文件选择器点击、跨设备恢复、加密、云同步和导出包外发仍未验。

2026-11-13：`0.2.4+6` 加入小桐相册核心。照片复用 `AttachmentStore` 原件，年龄分组只使用用户明确配置的出生日期；未配置时不显示猜测年龄。照片详情支持文字补充、语音补充、照片关联记录和既有权限语义。schema 5 及 Android 15/API 35 隔离验证通过；模板、云同步、AI、跨设备相册和真实照片仍未验。

2026-11-13：`0.2.5+7` 加入相册金句 PNG 三模板和 AI 转写／润色状态模型；本轮补齐 1:1、3:4、9:16 比例、超长金句拒绝、MiniMax/DeepSeek 模型字段、Android Keystore 配置入口和配置清除。Android 15/API 35 隔离集成验证了三种 PNG 尺寸、超长拒绝及配置桥保存/读取/清除；真实模型调用、真实照片、真实 API key 和小米 15 仍未验。

2026-11-17：`0.2.15+27` 按「组件贴在屏幕上、缺少悬浮感」的反馈重做层次。新增两级阴影（卡片 `0 2 10 / 5%`，浮层 `0 6 20 / 10%`），卡片去掉 1dp 描边；迷你播放条改为 16dp 外边距、26dp 圆角并加悬浮阴影；底部导航改用白色与浅灰页面分层；歌单卡显示首曲封面而不是灰色占位；音乐包空状态去掉白底方块；照片详情的金句卡入口移到顶部栏，删除整行描边按钮，「修改拍摄日期」降为中性色；日期选择器取消改中性、确定保留红。App 233 项测试通过，静态分析无问题；小米 8（54fa7441）装机复查音乐首页、生活、相册、照片详情与日期选择器。详见 `output/development/foundation/sync-v3/verification.md`。

2026-11-17：`0.2.15+27` 按用户反馈重做空状态与生活页指标区。新增 `lib/ui/empty_state.dart` 作为全站空状态：40dp 单色图标、18sp 标题、可选一句说明、最多一个红色主动作，图标不再套白底方块（避免读成可点卡片），次要动作降为中性文字按钮；相册两处、记录页三处空状态改用它，记录页 34sp 口号降为 18sp。生活页体重／步数／血压合并为一张卡三列，保留「手动 · 今天」来源行，一屏可同时看到今日指标、饮食、趋势与按日列表。App 233 项测试通过，静态分析无问题；真机 `a6d2f9b9`（24129PN74C，Android 16）复查相册空态、生活页与记录日期空态，APK SHA-256 `a23c27a0…c1f34ad6`。小米 8 与真机大字号仍待补验。详见 `output/development/foundation/sync-v3/verification.md`。

2026-11-17：`0.2.15+27` 按用户确认改为**全站浅色外壳 + 播放器沉浸暗色**。浅色 token 改为近白页面底、纯白卡片、近黑正文与中性灰辅助文字，辅助灰压暗到 `#6B6B6B` 以满足 AA；Android 普通窗口改为浅色、启动窗口用品牌红；MaterialApp 根层声明深色系统栏图标，播放器路由单独套暗色主题并声明浅色图标。音乐首页区标题提到 20sp / w700，搜索框改为灰色胶囊，最近播放卡片放大到 148dp，歌单封面 52dp，记录数量改为柔和红标签；播放页加入唱臂，播放键改为 46sp 纯图标，上一首/下一首与循环/队列分别 30sp、27sp。App 233 项、音乐包 127 项测试通过，静态分析无问题；APK SHA-256 `053b5714…d3c1c642`。本轮构建时小米 8 未连接，浅色外壳与暗色播放器的真机走查待补，详见 `output/development/foundation/sync-v3/verification.md`。

2026-11-16：`0.2.15+27` 完成全局 UI/交互打磨。底部导航去掉指示底、选中项提亮到 `ink`；迷你播放条常驻五个一级页面；播放器顶部只留歌名/歌手与记录、队列，歌词按距离衰减；记录详情把时间与编辑/修订放进顶部栏，空正文不再占位，转写只显示当前可做的阶段，播放器内嵌记录面板去掉第二层 AppBar；记录编辑器改为无边框书写面；生活状态行与录入面板、相册照片详情、陪伴筛选、AI 配置与账号同步移除常驻说明文案。弹窗取消统一降为次要色，日历底部加分隔线并拆成取消／全部日期，金句卡不再自动弹键盘。修复金句卡关闭后输入框控制器提前释放导致的 `_dependents.isEmpty` 红屏和“添加链接”弹窗同类问题。记录详情权限收为“留给小桐/私密”，编辑器去掉开关说明与常驻保存文案，原始录音只留时长，分享草稿提示收为“已存为草稿”；播放器歌名提到 18.5sp、歌手 13sp，顶部去掉重复队列入口，已有歌词时“更换歌词”降为次要色；相册网格日期从照片中间移回底部，底部渐变收窄为日期条；歌曲、歌单与恢复资料菜单的删除类入口标红，删除歌单不再重复提示，AI 配置页去掉常驻 Keystore 说明，播放队列的当前行去掉整条色块只保留红色歌名与波形图标。按同机网易云音乐 9.6.22 逐页对照后，歌曲与歌单列表歌名提到 16.5sp 并加行距，迷你播放条改为 22dp 圆角胶囊与圆形封面，队列标题提到 20sp、行文改为“歌名 · 歌手”单行。App 233 项、音乐包 127 项测试通过，静态分析无问题；小米 8（Android 10）覆盖安装并逐页走查，复验金句卡取消、分享文字接收、陪伴搜索与照片详情、歌词页、相册日期位置、歌单新建/重命名/删除及队列面板，APK SHA-256 `3b10bce7…1b70d0`。详见 `output/development/foundation/sync-v3/verification.md`。

2026-11-16：`0.2.13+25` 自绘 Android 图标与暗色启动窗口；音乐可读内嵌歌词、纯文本歌词、换封面/移除封面，歌词居中并跟随播放高亮；全站排版与文案按网易云级密度收紧，相册未配置生日时用「待整理」浏览。App 196 项、音乐包 108 项测试通过，静态分析无问题；小米 8（Android 10）覆盖安装走查，APK SHA-256 `aa195e20…74a0a`。详见 `output/development/foundation/sync-v3/verification.md`。

2026-11-11：静态分析无问题，11 项宿主测试与 Android 原生记录集成测试通过；正式 `lib/main.dart` debug APK 已在隔离 Android 15 模拟器安装。通过系统文件选择器导入合成 WAV 并核对应用副本 SHA256，完成播放→歌曲记录→追加→编辑→强制结束进程→重启恢复歌曲、记录与关联；切换记录页后 MediaSession 仍为 PLAYING。播放器内歌曲记录复用本应用主题。

交付 APK 为根目录 `output/development/foundation/tianlai-debug.apk`；详细版本、校验值、截图、原始日志及证据边界见 [底座验证记录](../../output/development/foundation/verification.md)。模拟器无音频输出，小米 15 的安装、后台播放、听音、音频焦点、系统锁屏及目标设备表现均需单独实测，模拟器不能替代。

第二轮 `0.2.0+2`：23 项宿主测试通过，覆盖首版库逐表迁移、旧保存回执复用、分片修复、坏检查点/坏片段隔离、原音保存/追加/权限/编辑保持、完整性、手势与异常释放；静态分析通过。隔离 Android 15 模拟器完成按住、锁定、后台/锁屏续录、暂停继续、取消确认、原音正式保存、强停重启恢复和回听状态验证。使用 `-no-audio`，不采集宿主声音，不能证明真实麦克风质量或听音效果。新 APK、媒体检查与完整步骤见 [第二轮验证记录](../../output/development/foundation/recording-v2/verification.md)，首版 APK 和证据保留。

停止确认修复 `0.2.1+3`：35 项 App 宿主测试通过，加入底层仍在采集/播放的停止失败、释放延迟、退出后的恢复、迟到加载及错误会话回执反例；原音桥接的 Android 集成场景验证有序分片、暂停/继续、完成重播、旧 owner 隔离、录音停止。音乐包源码与第二轮候选一致，未重跑其 68 项测试。Android 集成测试请使用 `flutter drive --keep-app-running`：默认清理会卸载同包应用，应使用隔离设备并预先备份。首次运行遗漏该参数导致隔离模拟器同包测试资料被移除，已从原库与原音备份恢复并逐行/逐文件核对；不将其描述为无间断升级。具体安装包、原始失败及恢复证据见 [停止确认验证记录](../../output/development/foundation/audio-stop-v3/verification.md)。

2026-11-17：`0.2.15+27` 修通真实照片导入并真机验证导出恢复。图片/视频选择改三级候选（Android 13+ 系统照片选择器、旧设备相册 `ACTION_PICK`、文档 UI 兜底），小米 8 的 Documents UI 切图片页整页退出的问题不再触发；多选两张真实照片导入相册并生成清透模板金句卡 PNG。修复 `onActivityResult` 请求码撞号（backup 的 705/706 与相机、Health Connect 冲突）：金句卡保存与 ZIP 导出曾因结果被别的 bridge 吞掉而永久转圈、留下 0 字节文件，现按 70x/72x/73x 分域唯一，金句卡保存出现成功提示且文件 301,551 字节。草稿菜单恢复本机资料走通本机闭环：恢复后记录无重复、相册 3 张照片完整。二级页面按层次/主次/假按钮走查：AI 配置的 radio 假按钮改为身份图标，「创建账号」降为中性文字按钮；记录详情、编辑器、草稿菜单、播放器歌词页符合契约未改。字体放大 200% 复查音乐/生活/记录三页无破碎。App 233 项测试通过，静态分析无问题；APK SHA-256 `4d3201bf…2df50f05`。详见 `output/development/foundation/sync-v3/verification.md`。

2026-11-17：`0.2.16+28` 加入「熟悉的声音」音色管理（schema 12），小桐音色已在真机克隆成功并可试听。陪伴页右上角进入声音管理：9 个 MiniMax 标准音色、默认回复音色、逐条试听（播放时暂停音乐，标注「AI 合成」）与删除；「添加我的音色」可用已保存记录里 10 秒到 5 分钟的原音，也可从文件导入 mp3 / m4a / wav 或含声音的视频（原生抽音轨，不重编码）；建立前逐项确认本人/监护人授权、上传范围与合成标识，多段原音在本地拼成一个 WAV 上传，上传副本随后删除。AI 配置新增「MiniMax 克隆 key（可选）」与「语音合成模型」：token plan 主 key 不含 `voice_clone`（2061），克隆请求走单独的按量付费 key；克隆音色的合成也走这把 key（主 key 对克隆音色返回 1008），预设音色仍走主 key。真机把 53 秒小桐 WAV 导入、建立 `Xiaotong` 音色并试听，`preview.mp3` 35,305 字节、2.04 秒、32 kHz 单声道，系统音频焦点记录播放约 2.3 秒。真机用电脑外放小桐原声录 18 秒，应用内转写→润色跑通；首次因电平过低返回空文本，提示改为「没有识别到语音」并说明可能太轻/太远。App 251 项测试通过，静态分析无问题；克隆确认弹窗明示供应商按音色收取一次性克隆费（官方价约 9.9 元，以账单为准）。APK SHA-256 `a53e037d…b90b88`。详见 `output/development/foundation/sync-v3/verification.md`。

2026-11-17：`0.2.15+27` AI 配置改为 OpenAI 兼容通用配置。新增可折叠「接口与模型」：MiniMax / DeepSeek 的 baseUrl、润色模型，以及可选的完整转写地址；文本请求统一发往 `<baseUrl>/chat/completions`，转写默认 MiniMax `speech_to_text`，可改为任意 OpenAI 兼容 ASR。默认模型改为实测可用的 `MiniMax-M3` 与 `deepseek-flash`。推理模型的 `<think>` 标签会先剥离再入库；只返回思考过程、或转写返回空文本时按失败处理，不再写入空原文；失败原因显示在按钮下方。修复两处 `setState` 回调返回 Future 的断言错误（记录详情 AI 面板、日历重试）和录音取消对话框双红按钮。真机录入两把 key、保存并在重启后保持「已配置」；真实转写请求已发出，因所选原音只含音乐而返回空文本，界面正确显示失败原因。真实人声的转写→润色链路待补验。App 237 项测试通过，静态分析无问题；APK SHA-256 `00944c4b…581fc54d`。详见 `output/development/foundation/sync-v3/verification.md`。
