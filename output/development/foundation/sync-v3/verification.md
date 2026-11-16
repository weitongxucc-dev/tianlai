# TL-007 验证收据：Auth 会话与真实队列写入（sync-v3）

日期：2026-11-15　｜　执行环境：Windows 10 开发机（T14），Flutter 3.41.6 / Dart 3.11.4　｜　App 版本：`0.2.6+18`

## 本轮交付

- 邮箱 + 密码登录（`lib/sync/supabase_auth.dart`）：注册（`/auth/v1/signup`）与登录（`/auth/v1/token?grant_type=password`）直接返回会话，不发送任何邮件。
- 会话持久化：`SupabaseSessionBridge.kt` 通过 Android Keystore AES-GCM 加密存储；共享加密逻辑抽取为 `KeystoreCrypto.kt`，`AiConfigBridge` 改为复用，密文与别名不变。
- `CloudSync` 编排（`lib/sync/cloud_sync.dart`）：登录/注册 → owner 绑定检查 → access token 过期前 60 秒自动刷新并持久化 → 队列单轮发送。
- 账号隔离（PRD §12）：本地库首次发送即绑定 owner（`sync_settings` 表，数据库 v9）；换账号登录或直接 `syncOnce` 到不同 owner 均抛 `SyncOwnerMismatch`，待同步操作不上传。
- 「账号与同步」页面（记录页菜单进入）：未配置/未登录/已登录/登录失败状态，登录后自动同步一次；App 启动时尽力同步，失败不阻塞打开。
- 版本 `0.2.5+17` → `0.2.6+18`。

## 本地验证

- `flutter analyze`：No issues found。
- `flutter test`：73 项中 72 通过；1 项失败为 `recording_store_test.dart` 的真实首版库升级用例，依赖 gitignore 的开发机本地 fixture `output/development/foundation/production-records.sqlite`，本机不存在（环境缺口，与本次改动无关）；该用例的版本断言已同步更新为 9，在拥有 fixture 的开发机应通过。
- 新增测试：`supabase_auth_test.dart`（注册/登录/刷新/错误映射/JSON 往返）、`cloud_sync_test.dart`（首绑 owner、第二账号拒绝、过期刷新、登出保留本地、直接 syncOnce 跨 owner 拒绝、v8 升级、无原生桥读取为空）。

## 真实 Supabase 验证（2026-11-15 下午，本人参与）

项目 `tianlai`（`bcsiymhldhgxkbskitrq`，ap-southeast-1），凭据仅使用 project URL 与 publishable key，未使用 service role 或管理密钥。

1. **账号创建**：`POST /auth/v1/signup`（weitongxucc@gmail.com，密码登录方案）→ HTTP 200，返回会话；owner UUID `7cd6a9e4-6f17-40d7-8b84-1a89383187ea`。前提：项目已关闭 “Confirm email”（邮箱确认），删除了此前 OTP 流程遗留的同名未确认用户。
2. **真实队列写入**：以该会话 Bearer 令牌 `POST /rest/v1/sync_operations`（与 `SupabaseSyncTransport` 相同的端点、头与字段）→ HTTP 201；测试行 `verify-auth-20261115-001`（kind=create，status=succeeded）。
3. **读回核对**：`GET /rest/v1/sync_operations?operation_id=eq.verify-auth-20261115-001` → 返回该行，owner_id 一致。
4. **反向对照**：同一令牌但 `owner_id` 指向其他 UUID → HTTP 403（`42501` new row violates row-level security policy），RLS 隔离生效。
5. 测试行保留在 `sync_operations` 中（可在 Table Editor 删除）；验证后本地含令牌的临时文件已删除。

初始密码已当面交付本人；密码与令牌不出现在仓库、Issue 或本文件。

## 方案变更记录（相对 sync-v2 计划）

- 原计划的邮箱 OTP 验证码登录改为密码登录。原因：单人个人 App 无需邮件环节；Gmail 在大陆日常网络不可达，与 PRD 境内外可靠使用冲突；免费档邮件限流（2 封/小时）与 Gmail 链接预取消费一次性令牌使 OTP 不可靠。实测 OTP 两封邮件的链接均被扫描消耗（`otp_expired`），确认放弃。
- 不需要修改任何邮件模板（密码登录不发邮件）。
- Auth provider 状态实测：email=true、disable_signup=false、mailer_autoconfirm 已按上述操作关闭（即注册即确认）。

## 小米 15 实机验证（2026-11-15 17:0x–17:18）

设备：Xiaomi 15（`24129PN74C`，Android 16 / HyperOS V816），经 adb 安装与操作。

- 构建：debug APK（`flutter build apk --debug`，Flutter 3.41.6，versionName 0.2.6 / versionCode 18），约 154 MB；SHA-256 `da8c1011dac5f1531dd6a8c445a24846f5b0c8521f066ff133612311399e5a78`。构建在 ASCII 路径副本（`D:\tianlai-src`）执行，源码仍以仓库 `D:\天籁之声\tianlai` 为准。
- 安装：卸载上一版测试安装后全新安装。MIUI/HyperOS 拦截普通安装（`INSTALL_FAILED_USER_RESTRICTED`），以 `adb install -r -i com.android.vending` 通过；首次数据为空库（用户已确认旧数据均为测试数据，无需迁移）。
- App 内登录：记录页 → 草稿菜单 → 账号与同步；云端项目显示「已连接」；输入邮箱与密码后提交，页面显示「登录账号 weitongxucc@gmail.com · 0 条待同步 · 7cd6a9e4」，并提示「登录成功，本机记录开始同步」。会话由 `SupabaseSessionBridge` 经 Android Keystore 加密保存。
- App 启动时的后台同步：启动后无崩溃、无阻断，未登录状态静默跳过（本机上次运行未登录时的行为）。
- 说明：新装设备本地记录为 0，因此「最近同步 0 条成功」符合预期；从 App 发起的真实队列写入仍需在设备上创建一条记录后复核。

## 未验证项（保持 pending）

- 从 App 发起的真实队列写入在小米 15 上复核（需先在 App 内新建一条记录再同步；此前服务器侧为等价 HTTP 请求验证）。
- 跨设备恢复、媒体上传策略、release 签名构建仍按 TL-007 剩余范围推进。

## 2026-11-16 重建记录（0.2.7+19）

- 版本 `0.2.6+18` → `0.2.7+19`；本次构建包含 UTF-8 请求体修复（`4a83023`），以及暗色主题、生活模块、音乐导入与同步状态等已合入 `main` 的改动。
- 构建：debug APK，`flutter build apk --debug`，Flutter 3.41.6 / JDK 21；Gradle 堆降到 `-Xmx4G`（仅构建副本 `D:\tianlai-src`），产物 154.2 MB，SHA-256 `ec116881a9bcc83475da818d1d82a7b4b80927051817431717e6e3ea3b26159e`。
- 构建前清理了两次失败构建遗留的 Gradle / Kotlin 守护进程；本机物理内存 15.8 GB，构建时约 3.5–4.6 GB 空闲。
- 尚未安装到小米 15：设备未连接。装机后的验证顺序为：覆盖安装（`adb install -r -i com.android.vending`）→ 冷启动 → 复核 17:34 中文记录是否上云 → 五种状态走查。

## 2026-11-16 小米 15 真机验证与缺陷修复（0.2.7+19 → 0.2.9+21）

设备：小米 15（Android 16 / HyperOS V816，1200×2670，520dpi，系统字号 0.9）。

### 已修复并验证

1. **冷启动崩溃**：`HealthBridge` 用 `registerForActivityResult`，但 `MainActivity` 继承 `AudioServiceActivity`（不是 `ComponentActivity`），启动即以 `ClassCastException` 崩溃。改为权限契约 + `startActivityForResult`（0.2.7+19 起）后，冷启动正常，进程持续运行。
2. **中文记录同步失败**：修复前队列操作 `failed`，错误为 `Invalid argument (string): Contains invalid characters.`；改用 `request.add(utf8.encode(...))` 后（`4a83023`），同一操作在真机上变为 `succeeded`（attempt_count 5，error 为空）。
3. **ID3 标签乱码/截断**：W11 修复 UTF-16 终止符对齐后，删除 4 条旧导入记录（谁伴我闯荡、光辉岁月、你离开了南京…、和你在一起）并重新导入；18 个本地文件全部入库，标题正确，无乱码，无截断。重复导入同一批文件时报告「重复 3 首」，去重生效。
4. **播放器内「歌曲记录」面板溢出**：真机可见 `BOTTOM OVERFLOWED BY 14` 横幅，AppBar 标题被挤成「歌...」。移除嵌入面板自身的返回箭头（释放 56dp 标题宽度），空状态卡改为「空间够居中、不够可滚动」，重装后横幅消失、「歌曲记录」完整显示。嵌入面板不再叠 FAB（与顶部「+」、卡片按钮重复并遮挡内容），由 widget 测试锁定。

### 已定位、修复待验证

5. **Health Connect 授权页打不开**：点「授权」提示「没能打开 Health Connect 的授权页」。logcat 定位为
   `ActivityNotFoundException: No Activity found to handle Intent { act=androidx.activity.result.contract.action.REQUEST_PERMISSIONS }`。
   本机 HC 是 AOSP 的 `com.android.healthconnect.controller`，其权限页只注册 `android.content.pm.action.REQUEST_PERMISSIONS`；androidx 1.1.0 契约发的动作无接收方。已改为 `activity.requestPermissions(...)` + `onRequestPermissionsResult`（平台运行时权限流程），并让原生把异常类型带回日志。0.2.9+21 已构建（SHA-256 `c02001d8d9dadd00b9d9e83a2d26d998c55100ae5aba478531b8115b15edbd38`），因手机离开未安装，待真机/模拟器验证。

### 本轮测试

- `flutter analyze`：无代码问题（仅临时诊断脚本的 `avoid_print`，该脚本已删除）。
- `flutter test`：186 项全部通过（新增嵌入面板布局与独立记录页 FAB 两项）。

## 2026-11-16 小米 8 真机验证（Android 10 / MIUI，0.2.10+22 → 0.2.12+24）

设备：小米 8（`54fa7441`，MIUI / Android 10，SDK 29，1080×2248，440dpi）。目的：确认旧系统机型（Android 10，低于 HC 系统模块的 Android 14）能否安装与使用。

### 安装与启动

- MIUI 拦截普通 `adb install`（`INSTALL_FAILED_USER_RESTRICTED`）：系统弹出「USB安装提示」，需在倒计时内点「继续安装」；0.2.10 首次安装这样完成。0.2.12 覆盖安装（`adb install -r -i com.android.vending`）直接成功，versionName 0.2.12 / versionCode 24（debug，SHA-256 `ceb43d74…b3bc`，154.2 MB）。
- 0.2.10 首次冷启动显示原始 `MissingPluginException(No implementation found for method status on channel app.yanzhen.tianlai/recording)` 错误页；强制停止后重启正常。定位为启动读取原生录音状态与通道注册的竞态。`main.dart` 改为短重试（3 × 200 ms），仍失败按「没有进行中的录音」继续，`recordings.recover` 照常收尾草稿。0.2.12 覆盖安装后冷启动、强停再启动均正常。

### 已修复并验证

1. **音乐导入误判格式**：MIUI 文件选择器把选中文件缓存为无扩展名文件（`cache/file_picker/…/天空之城`），0.2.10 导入报「这个格式暂不支持」。改为导入时按文件头识别格式（WAV/FLAC/OGG/M4A/AAC/MP3）、路径扩展名兜底；0.2.12 导入「天空之城」成功（「1 首全部入库」，3:35 · 本地副本），播放中媒体会话显示 `state=playing`、描述「天空之城」。单测：`imports audio whose picker name has no extension by reading its header`。
2. **健康页「未安装」文案**：`androidx.health.connect:connect-client:1.1.0` 在 API 28–33 只检查 HC 应用是否安装，没装也返回「需要更新」，0.2.10 在小米 8 上显示「Health Connect 需要更新才能读取」。原生按版本重新映射：API 34+ 保持「需要更新」、API 28–33 为「未安装」、API 26–27 为「不支持」。0.2.12 显示「这台手机还没有 Health Connect：先到应用商店安装……」。
3. **启动竞态**：见上节。

### 功能走查（0.2.12+24）

- 文字记录：新建、草稿保存、详情页正常；强停重启后记录仍在。
- 生活：手动录入体重 62.5 kg 成功，显示「手动 · 今天 09:46」；步数、血压同样提供手动入口。
- 录音：麦克风权限走系统对话框（「仅在使用中允许」）→ 锁定录音 16 秒 → 落盘为 1 个有序片段 → 确认用于新记录 → 保存；详情页原音可播放（片段 1 · 00:03），并自动关联当时播放的「天空之城」。
- 小桐相册：空状态与「配置出生日期」入口正常。
- 冷启动后两首记录（「一段原音」「Xiaomi8-verify-1116」）与曲库均保留。

### 局限

- 未在该设备登录云同步账号，同步队列未上传；HC 自动来源在 Android 10 无可用应用（手动录入为可用路径）；未验证外接音频设备、后台长时间播放与省电策略下的录音。
- 小米 8 冷启动后「音乐」标签页需数秒完成播放器初始化（期间显示加载圈，记录与生活页不受影响）；未做耗时基准，仅记录该机型观感。

### 本轮测试

- `flutter analyze`：No issues found。
- `flutter test`（App）：186 项通过；`packages/tianlai_music`：105 项通过（含新增无扩展名导入用例）。



## 2026-11-16 小米 8 真机验证（Android 10 / MIUI，0.2.13+25）

设备：小米 8（`54fa7441`，MIUI / Android 10，SDK 29，1080×2248，440dpi）。APK：debug，154.2 MB 级，SHA-256 `aa195e206d84952df97227a1c86bc3f9a347be90e25b0c8523afc627d4174a0a`；`adb install -r` 覆盖安装成功。

### 本轮改动

- 启动图标改为应用自绘的自适应图标（红底白弧，含 monochrome 变体），启动窗口改为暗色并居中同款标记，冷启动不再闪白。
- 音乐：解析内嵌 ID3 USLT、Vorbis `LYRICS`/`UNSYNCEDLYRICS`、M4A `©lyr`；支持纯文本歌词（保留段落空行、不自动高亮）；歌词文件可选 `.lrc`/`.txt`；可换封面/移除封面，封面存入私有目录并原子替换。播放器歌词改为居中排版，跟随播放高亮并在切到歌词页时自动定位。
- 排版与文案：页面标题 28sp，区标题 22sp/19sp，正文 16sp，辅助 12sp w400；去掉卡片描边、重复说明、重复入口和“点这里可以……”式文案；记录卡片间距统一 12。
- 相册：未配置出生日期时不再拦住已有照片，显示「待整理」网格；空相册只保留居中「添加照片」一个主入口，配置生日为次级文本按钮；照片详情改用「未配置出生日期」，去掉解释性脚注。
- 生活：自动来源异常合并为一行提示；已授权但无数据的指标也会提示；未安装 Health Connect 的说明压缩为一句，保留安装与「自动来源」路径。

### 真机走查（0.2.13+25）

- 桌面图标与启动：图标为红底白弧；冷启动显示暗色启动页与白色标记，无白闪；小米 8 首次进入音乐页约 10 秒，期间显示「正在打开曲库」加载态（本构建已含）。
- 音乐首页：全部歌曲在最近播放之前；导入入口移到标题栏「+」；歌曲行显示封面、标题、时长与更多菜单；自定义封面同步到歌曲行、最近播放和播放器。
- 播放器歌词：外部 LRC 显示 7 行，当前行加粗放大并居中，其余为辅助色；顶部「记录 / 播放 / 歌词」页签指示当前页；播放进度与歌词高亮同步。
- 相册：添加一张照片（2026-11-16）后进入「待整理」网格；未配置生日时照片可正常打开；详情标题为「未配置出生日期」，无多余说明；相册有照片时出现「添加照片」FAB。
- 记录：两条既有记录保留，卡片只显示日期、标题、歌曲与补充数；主记录页只有 FAB「新记录」。
- 生活：体重 62.5 kg 保持「手动 · 今天 09:46」；步数、血压显示「还没有记录」与「录入」；Health Connect 未安装说明压缩为两行。

### 测试与静态检查

- `flutter analyze`：App 与 `packages/tianlai_music` 均无问题。
- `flutter test`：App **196 项**通过；音乐包 **108 项**通过（含内嵌歌词、纯文本歌词、封面替换/移除、生活降级与大字体用例）。

### 局限

- 未在小米 15 / Android 15 上复验；Health Connect 授权对话框、内嵌记录面板 FAB 仍待该设备。
- 批量导入、照片日期修改、歌单、系统分享接收为本轮新派线程（W13–W15），尚未合入，不在本 APK 内。
- 内嵌歌词只在合成 ID3/Vorbis/M4A fixture 与一首真实 LRC 上验证；未覆盖所有编码与多段 USLT。

## 2026-11-16 W13–W17 合并与真机补充（0.2.13+25 中间构建）

APK：debug，SHA-256 `f26d32c21295b6eb7e8e24d1eaa00093d53494e043ee719ac7defc63b62ba13b`，`adb install -r` 覆盖安装成功。该构建已含分享接收、歌单、相册批量导入/改日期、记录日历与歌词偏移；版本号尚未递增。

### 合并验证

- W13 分享接收：`ShareIntentBridge` 的 Kotlin 泛型推断在 Gradle 编译时报错（`Cannot infer type for T`），改用 `getParcelableArrayListExtra<Parcelable>(key)?.filterIsInstance<T>()` 后构建通过；该修复由主控完成。
- W14 歌单：音乐包测试增至 120 项；App 测试通过。
- W15 相册批量导入/改日期：App 测试增至 201 项；测试文案对齐「未配置出生日期」。
- W16 记录日历：App 测试增至 216 项；日期查询按本地时区当天边界，无新增表/索引。
- W17 歌词偏移：音乐包测试增至 127 项；偏移持久化在曲库索引，旧索引默认 0。

### 真机走查（小米 8 / Android 10）

- 分享文字：冷启动与热启动都能进入记录页并提示「已存为本地草稿，确认后才会正式保存」；「继续编辑」打开草稿，正文保留原文；草稿日期使用分享时间。冷启动首次测试因 adb 参数未转义丢失 URL，修正转义后完整保留。
- 记录日历：标题栏日历入口可用，11 月 16 日有红点；选日后列表只显示当天两条记录，顶部出现「只显示 2026年11月16日」与「全部日期」，清除后恢复。
- 歌单：标题栏歌单按钮可新建「Night」；歌曲菜单「加入歌单」成功，提示「已加入歌单《Night》」，歌单显示 1 首；进入歌单点「播放」后播放器显示正在播放。
- 歌词偏移：歌词页调音入口打开「提前 0.5 秒 / 延后 0.5 秒 / 重置偏移」；选择延后后显示 `+0.5s`，高亮随播放推进。
- 相册：未配置生日时「待整理」网格仍正常；批量多选与改拍摄日期的真机操作尚未完成（widget 测试已覆盖）。

### 未验证

- 分享图片/音频/视频/文件与失败路径只在单元/通道测试覆盖，真机尚未跑。
- 歌单排序、重命名、删除确认未逐项真机点验。
- 相册多选（需选择器长按多选）与日期修改后的归组未真机点验。
- 小米 15 / Android 15：Health Connect、字体放大、内嵌记录面板仍未复验。

## 2026-11-16 全局 UI/交互打磨第二轮（0.2.15+27）

APK：debug，179.0 MB，SHA-256 `c00ccd1b7a30a0ce4a4977633ebf79e2e93b1c6732c34b51288faf7537444ef2`；`adb install -r` 覆盖小米 8（Android 10 / API 29）成功，versionName 0.2.15 / versionCode 27。

### 本轮改动

- 外壳：底部导航高 62dp、无指示底，选中项图标与文字用 `ink`；播放中在导航上方常驻迷你播放条（46dp 封面、播放/暂停、队列、2dp 进度）。
- 播放器：顶部只保留收起、歌名/歌手、记录与队列；记录/播放/歌词页签下划线 18×2；歌词按行距离逐级衰减，当前行亮白。播放器内嵌记录面板不再渲染 AppBar 与重复歌名，只保留动作行。
- 记录详情：顶部栏显示记录时间并承载编辑、修订；正文卡片只放权限状态、标题与正文，空标题/空正文不占行；补充为空时不显示“继续记”区；底部“继续补充”改为文字动作，语音补充保留红色圆形按钮。
- 转写：没有原音和 AI 产物时整块隐藏；阶段按真实进度出现（转写原文 → 我的修正 → 待确认润色 → 已确认润色版）；模型未配置时只显示一行 muted 状态与红色“去设置”，不画按不动的按钮。
- 记录编辑/录音：书写区去掉边框，标题提示收为“标题”；录音页去掉保存目标与流程说明，只保留父记录标题、歌曲与实时状态。
- 生活/陪伴/设置：生活空饮食改为“记录一餐”动作；陪伴范围筛选收进区标题菜单；AI 配置、账号同步、来源页删除常驻解释段落。
- 生活录入与相册详情：数值面板只显示日期，范围规则改为输入错误时就地提示，取消按钮改中性色；照片详情未配置生日时不再重复状态行，补充为空时隐藏空标题，金句卡改为描边按钮。
- 修复：歌曲艺人为空时列表与详情不再出现结尾“·”。

### 测试与静态检查

- `flutter analyze`：App 与 `packages/tianlai_music` 均无问题。
- `flutter test`：App **231 项**通过；音乐包 **127 项**通过。
- 覆盖：详情转写时间轴（无 AI 产物不显示、逐句分行、确认前不显示已确认阶段）、内嵌记录面板（无 AppBar、无重复歌名、窄小空间不溢出）、陪伴筛选菜单、生活空饮食、日期 chip、歌词字号与主题对比度。

### 真机走查（小米 8 / Android 10）

- 音乐：首页歌单、全部歌曲、最近播放与关联歌曲层级正常；迷你播放条显示封面、歌名、播放/暂停与队列。
- 播放器：播放页圆盘、进度与 transport 正常；记录页签下嵌入面板无第二层 AppBar，动作行与搜索、记录卡对齐。
- 记录：列表卡片日期、权限、标题与歌曲元信息正常；详情页顶部栏时间、编辑、修订可用，空正文录音记录不再留出空白行；AI 未配置时只显示一行配置入口。
- 编辑：标题与正文为无边框书写面，原音、歌曲、发生日期、两个权限开关与草稿状态可见。
- 生活：体重卡显示手动值与修改入口，步数/血压空值用“—”，来源状态行与“记录一餐”入口正常；步数面板只显示“今天”、输入框与保存，错误时再出现范围提示。
- 相册：单张照片以 1:1 双列网格显示，“待整理”与“出生日期”入口可见；照片详情只保留拍摄日期、修改日期、描边金句卡与底部补充动作，不再出现未配置生日和空补充说明。
- 陪伴：问候基于真实记录与照片数，最近记录/照片带范围菜单与结果，照片卡不再显示空补充。

### 局限

- 设备未配置 MiniMax/DeepSeek key，本轮只验证未配置状态；转写、修正、润色、确认的真实模型链路未在真机执行。
- 陪伴页三能力只做页面与既有 widget 测试复核，搜索→详情→返回的完整真机路径未重新逐项点验。
- 歌单排序/重命名/删除、相册多选与改日期、分享媒体失败路径仍沿用上一轮未验证状态。
- 小米 15 / Android 15 未参与本轮；2 倍字体只在 widget 测试与既有布局用例覆盖。
