# 开发入口与本轮协作

### 2026-12-14 · [#68](https://github.com/weitongxucc-dev/tianlai/issues/68) 资料库与凭据分区

- 正式启动使用 `RecordRepository.openLocal`，原库与原件原地保留，断网可读。旧会话缺少项目标识时不再刷新，需重新登录。仅有用户编号的旧库仍限原账号，核对服务地址和账号后才写入项目标识并继续同步。原账号和项目在同一事务内核对，不能换绑。继续沿用 v20 和现有 sync_settings。
- [ArchiveStorage](../apps/tianlai/lib/records/archive_storage.dart) 为 `RecordRepository.openAccount` 定位资料。只接受通过登录或注册取得且未临期的 VerifiedLogin。按规范化服务地址和主体编号构造目录名，邮箱、称呼及公钥轮换均不参与。已确认的旧库沿用原路径，其他身份独立建库。新库建表与归属在同一事务完成。旧库待确认、重复库、路径为链接或库内归属冲突时停止，不能静默移动、合并或改绑。
- 分区库的同步会话使用独立 Android Keystore 别名及存储键，连接器按资料库和连接器编号共同定位凭据。旧库保留原有键。备份携带项目摘要，已绑定项目的目标库拒绝合并其他项目或缺少项目标识的账号备份。旧账号备份可先恢复到未绑定的本机库，重新登录核对。备份元数据用于一致性校验，不能作为登录证明。
- [分区回归测试](../apps/tianlai/test/archive_storage_test.dart) 使用临时 SQLite、模拟登录及原生通道替身。当前不开放同机切换。待完成原生录音和导入路径、模型配置、缓存、后台任务、投递和通知隔离，验证旧界面销毁、切换中断及真实设备重启。

### 2026-12-14 · 账号归属与会话失效

- 登录凭据与本机库归属独立。新库首次开启同步通过 [CloudSync.confirmArchiveOwner](../apps/tianlai/lib/sync/cloud_sync.dart) 核对界面展示的主体和当前会话，沿用数据库的原子首次绑定。旧库已有归属时仍由原账号在原服务同步，退出不解绑。还原备份时的原有归属校验仍然保留。
- 上传、单条重试、整队重试、收取、应用外部变更和原件传输只检查归属。它们不能首次绑定本机库。模型、登录邮箱、设备昵称、资料称呼、构建参数均不能代替本人确认。
- 同一进程中，共用会话存储的调用者共享会话版本。退出立即作废旧版本，先清本地会话，再尽力请求服务端注销。采用 [Supabase 当前会话退出范围](https://supabase.com/docs/guides/auth/signout) 和 [服务端的 scope 参数](https://github.com/supabase/auth/blob/master/internal/api/logout.go)。请求已发出的字节无法收回，已发送操作可正常核对完成，尚未发出的操作留待后续重试。迟到的下载需校验当前会话才可发布到目标路径。
- 本期边界是单一本机库与同进程会话。登出云端不会锁定或清空本机内容，尚不能将设备直接交给另一位用户。后续同机切换见 [#68](https://github.com/weitongxucc-dev/tianlai/issues/68)。

### 2026-12-14 · 面向不同用户的实现边界

产品场景见 [PRD](../PRD.md)。本地每份资料库各有一份 [PersonalProfile](../apps/tianlai/lib/records/personal_profile.dart)，从 [RecordRepository](../apps/tianlai/lib/records/record_repository.dart) 读取和保存。新安装与从 v19 升级均为空白，现有用户可自行填回原来的称呼和相册名称。v20 新增本机偏好表，不改动原记录和附件。设置本身不参加同步、备份或未来阅读交付。用户正文和历史回复可能包含人名，仍遵守原记录的保存与导出规则。

| 变化来源 | 应放的位置 | 验收边界 |
|---|---|---|
| 本人称呼、相册名称、未来读者显示名称 | 当前资料库的偏好设置 | 空白可用、可清空。仅主动填写的本人称呼作为对话偏好提供给模型。姓名不决定身份与权限 |
| 记录分类与阅读范围 | RecordCategory、现有记录标记、主记录与补充关系 | 修改显示文字不能改变查询结果。保留历史 for_xiaotong 存储和序列化键以兼容既有数据，对话工具使用 includeInKeepsakes |
| 工具范围和参数 | [AgentToolRegistry](../apps/tianlai/lib/agent/agent_tools.dart) 中的本地读取、外部读取及确认动作 | 新工具明确所属类别和输入参数。任务只从本地读取定义生成工具清单、参数和校验规则。计划、模型和执行器不能通过改标题扩大权限 |
| 行业或个人案例 | 测试夹具、本人确认的记忆、按需技能 | 用不同称呼、不同生活场景和相同对象 ID 的两套合成数据验收。默认提示不得写入某个用户的亲属或私事 |

同一安装目前仍打开单一本机资料库。将来支持同机切换时，以经过验证的主体标识选择独立本机目录，涵盖数据库、媒体、凭据、模型配置、索引、临时文件与任务。切换时中止旧请求、取消旧计划投递、校验回执归属并清空旧界面缓存。对未绑定的已有资料先核对归属，不能直接并入首个登录账号。当前同步绑定校验和独立库测试不证明该切换流程已经完成。

### 首次构建准备 MiSans

先阅读并接受[小米官方许可](https://hyperos.mi.com/font/download)。从仓库根目录运行 `python tools/prepare_misans.py`，再进入 `apps/tianlai` 运行 `flutter pub get` 和 Flutter 测试或构建。首次从小米下载约 218 MiB 的官方 ZIP，提取未改动的 MiSansVF.ttf，并保留原始协议 PDF。已有文件时只校验 SHA-256。离线可传入包含 `MiSansVF.ttf`、`MiSans-license.pdf` 的本地目录。字体和 PDF 只在本机准备，不单独发布。版本或许可校验失败时先核对新版条款、应用内版权说明及协议文本，再更新指纹。

产品依据为 [PRD](../PRD.md)，实现中的视觉与交互规范依据为 [DESIGN.md](../DESIGN.md)。原型与参考研究只用于追溯和评审，不覆盖当前契约。本文件维护工程入口、模块边界和当前执行安排，不另定义产品需求。

2026-12-13 已升级 [DESIGN.md V4.0](../DESIGN.md)。Flutter 已有三空间主题、4+1 外壳与显式保存页。[场景原型](../designs/prototypes/tianlai-v4/README.md)只提供交互评审。迁移和验收按设计规范第 8 节及 [Issue 清单](development-backlog.md)执行，历史阶段记录保留原日期。

> 2026-12-05 阶段收据归档：成长片段和歌曲上下文真机收据见 [TL-016](development-tl016-growth-fragment-2026-12-05.md)，记录页与旧共享导航收据见 [TL-017](development-tl017-blue-hour-records-2026-12-05.md)，相册入口与空状态收据见 [TL-018](development-tl018-blue-hour-album-2026-12-05.md)，生活入口收据见 [TL-019](development-tl019-blue-hour-life-2026-12-05.md)，主动陪伴与成长回声拆分见 [TL-020](development-agent-growth-loop-2026-12-05.md)。

## 2026-11-29 · 20 页宿主验收

从 `apps/tianlai` 运行 `flutter test --no-pub --reporter expanded --dart-define=EDITORIAL_CAPTURES=C:/tlbuild/output/development/stitch-390 test/editorial_viewport_test.dart` 可重建本轮截图。测试使用隔离 SQLite、合成图片/音频和空系统分享队列，不需要设备或账号。四个一级页在真实 `TianlaiHome` 五键底栏中渲染；其余页部分从正常入口进入，部分直接构造，尚不能证明所有返回路径闭环。

- **主控实测**：生活模块交付后，20 页用例用时 26 秒通过。已检查新版 `04`、`4.1`、`1.1` 渲染：390×844 下生活四卡为双列，底栏未盖住卡片；录入页同时显示体重、步数、血压和饮食字段；本机检索回答可见助手身份与引用来源。用例同时核对公开/私密父子记录隔离、快捷追加实际入库，以及无原生分享插件错误提示。不是小米设备截图。
- **执行线程报告**：生活专项 90 项通过，含缺测与零值、大字号和录入事务回滚。Health Connect 使用替身，真机授权未验收。
- **照片切换与留言**：执行线程报告相册专项 13 项通过。主控将 `album_screen_test.dart` 和 20 页用例合跑，7 项通过；用例覆盖迟到的详情读取、切图时尚未完成的保存、失败后重试，检查了 SQLite 中两条留言绑定不同照片 ID 及两张合成原图的字节。未发送文字仅在本次详情页内按图保留，未验证跨进程草稿恢复。
- **本机检索撤权**：`conversation.dart` 对新回复保存可复核的引用，展示及朗读时检查当前权限和版本；旧回复没有可核对来源时保留问题、隐藏回答。执行线程报告陪伴专项 22 项通过；主控另将 `companion_memory_test.dart`、`companion_chat_test.dart` 和 20 页视口用例一起运行，8 项通过，更新了 20 张截图。朗读使用通道替身，未调用外部模型，不以此证明真机语音效果。
- **音乐包**：串行最终全量为 `+138: All tests passed!`。重新定位先匹配指定曲目的内容与大小，选错文件不会按新歌曲导入；本周时长只累计同一首歌连续播放时实际观测的位置增量，不能据此反推旧版聆听历史。未验证真实 NAS、系统文件选择器和真机后台播放。
- **上一轮最终串行收口**：应用全量 `+275: All tests passed!`；音乐包 `+138: All tests passed!`；20 页 390×844 复拍 `+1: All tests passed!`，截图目录为 `C:/tlbuild/output/development/stitch-390-reviewed`；应用静态分析退出码 0，有 7 条既有 `curly_braces_in_flow_control_structures` info，无 error/warning，音乐包静态分析 `No issues found!`；`git diff --check` 退出码 0。独立 `uitest` Debug APK 已构建，SHA-256 为 `a4540ee6e5d66d86e955894e924b18af2efb7cf9b18f151fa2131ea4a1a302bc`，未安装设备。
- **2026-11-30 Issue 收口复验**：2.3 录音草稿、3.1 混合导入预检、3.4 待整理与成长册及相册全套定向回归共 `19 项通过`；应用全量更新为 `+282: All tests passed!`；Issue 审计后的 20 页 390×844 复拍 `+1: All tests passed!`，截图目录为 `C:/tlbuild/output/development/stitch-390-issue-audit`。本轮修正了相册测试夹具：UI 预检只验证页面交互，导入写入、重复跳过和原图保留由隔离数据测试验证，避免把异步文件导入队列误判成 hit-test 超时。当前仍未安装设备。
- **2026-11-30 TL-009 定向复验**：`attachment_store_test.dart`、`record_repository_test.dart`、`record_editor_test.dart` 串行共 `23 项通过`。新增并核对纯照片摘要、纯链接摘要、纯原音摘要与时长、原件 SHA-256、主记录和补充的附件归属、草稿重开、缺失原件失败后重试、重复保存幂等和编辑后原音保留。编辑器已有记录和补充共用照片、视频、链接入口；当前定向 UI 用例实际操作了补充链接，照片／视频仍待 Android 文件选择器和目标设备验收。`AttachmentStore.attach` 对同一记录的媒体 ID 做幂等去重，避免恢复草稿重试重复建立关联。TL-009 继续保持 Partial。
- **2026-12-01 相册循环依赖复验**：`story_screen.dart` 不再导入 `album_screen.dart`，照片详情路由改为由相册页注入回调，保留待整理照片点击、返回刷新和详情页入口。相册、成长册入口、导入预检、日期整理和金句卡定向回归 `14 项通过`，相册相关静态分析 `No issues found`；应用全量回归仍为 `+285: All tests passed!`。成长册 PDF、原音资料包的真实系统保存与跨安装恢复仍未验收。
- **2026-12-01 TL-006／TL-010 定向复验**：TL-006 的本地同步、队列、云同步替身和一致性测试共 `29 项通过`，覆盖 operationId 幂等、变更载荷拒绝、版本、冲突、tombstone、媒体状态、双安装游标和失败退避。TL-010 的生活数据、生活页、布局和降级测试共 `32 项通过`，覆盖 2×2 健康矩阵、7／30 天趋势、缺测、大字号、来源、授权拒绝、录入回滚和饮食确认。TL-006 仍待项目级双端服务验收，TL-010 仍待 Health Connect 真机授权，均不在本轮关闭。
- **2026-12-01 TL-011 备份专项复验**：`local_backup_test.dart` 共 `6 项通过`。现有收据覆盖记录、补充、照片、视频、链接、原音、生活资料、歌曲／歌单引用与完整音频、音色文件、成长故事、同步账号、旧 schema 导入、重复恢复和损坏边界；新增验证选择性导出记忆与会话，并在隔离库恢复后核对记忆来源和本机记录检索会话。仍未完成第二份真实安装的逐项恢复、Android 系统保存位置核对以及真实设备上的换机操作。
- **2026-12-01 小米 15 独立 uitest 验收**：Flutter 3.41.6 通过 `ANDROID_HOME=D:/android-toolchain/android-sdk` 发现 `24129PN74C / a6d2f9b9`（Android 17）。`app.yanzhen.tianlai.uitest` Debug APK 已重新构建，Flutter 内置 `ink_sparkle.frag` 与 `stretch_effect.frag` 已确认进入 APK；刷新依赖并重打包后不再出现 shader 缺失。测试曾连接 VM 并走过陪伴、记录正文不重复、相册、生活血压、大字号和金句编辑入口，但在修正测试输入定位前于“金句卡预览”失败；修正后的版本尚未在小米 15 形成完整通过收据。期间小米系统曾返回 `INSTALL_FAILED_USER_RESTRICTED: Install canceled by user`，之后可再次直接安装独立包。日常包 `app.yanzhen.tianlai` 未安装、卸载或清空。小米 15 仍不能报告为完整通过。
- **2026-12-01 小米 8 独立 uitest 验收**：设备 `MI 8 / 54fa7441`，Android 10。重新定位测试输入到最后一个“制作金句卡”对话框，并在点击前确保“预览 PNG”可见后，`record_music_navigation_test.dart` 通过 `+2: All tests passed!`；真实走过记录正文不重复、相册详情、生活血压与 200% 字号、金句卡 PNG 预览、音乐初始化失败后原地重试、60 秒静音 WAV 导入、真实播放、暂停和 seek。`ui_device_test.dart` 通过 `+2: All tests passed!`，覆盖音乐 UI、空曲库、歌词／队列、130% 字号、Reduce Motion 和导入错误状态。原生录音入口已连接 VM，但在 `request_data` 阶段持续挂起，超过 600 秒后停止，不能计为通过。照片／视频系统选择器、Health Connect、ZIP／PDF／PNG 系统保存位置和第二份安装恢复仍未验收；小米 8 结果不能替代小米 15 的 Android 17 证据。
- **2026-12-02 Android 系统边界回归**：在隔离 Android 15 `sdk_gphone64_x86_64` 模拟器（`emulator-5554`）安装独立 `app.yanzhen.tianlai.uitest` APK，预授予 `RECORD_AUDIO` 后运行 `flutter drive --no-pub --no-version-check --flavor uitest -d emulator-5554 --device-timeout 30 --use-application-binary=C:/tlbuild/apps/tianlai/build/app/outputs/flutter-apk/app-uitest-debug.apk --driver=test_driver/integration_test.dart --target=integration_test/audio_confirmation_android_test.dart`，结果为 `All tests passed.`，日志含 `NATIVE_AUDIO_CONFIRMED: ordered=2 pausePosition=456 completion=true replay=true oldOwnerAbsent=true microphoneStopped=ready`。APK SHA-256 为 `3afa0c4ad41457434d991ff7604baa85ee105c901a31f3ba1f39dc37384dcf0a`。本轮录音服务在停止、通知停止和服务销毁时唤醒阻塞的 `AudioRecord.read()`，释放后清空原生 owner；备份保存／导入启动失败和 Health Connect 探测异常现在会返回可观察错误或降级。模拟器不替代小米 8／小米 15 设备收据，照片／视频真实选择器、Health Connect 授权、系统保存位置和后台锁屏行为仍未验收。
- **2026-12-02 小米 8 原生录音复验**：设备 `MI 8 / 54fa7441`，Android 10。通过 `subst T: D:\天籁之声\tianlai` 避免 Unicode 路径影响构建，在 `T:\tianlai\apps\tianlai` 运行 `flutter test --no-pub --no-version-check -d 54fa7441 --flavor uitest integration_test/audio_confirmation_android_test.dart`，结果为 `All tests passed!`，输出 `NATIVE_AUDIO_CONFIRMED: ordered=2 pausePosition=293 completion=true replay=true oldOwnerAbsent=true microphoneStopped=ready`。设备日志确认 `capture_begin`、`capture_started session=1433`、`request_stop action=stop state=recording` 和 `capture_finally finalState=ready`，非阻塞 `AudioRecord.read()` 已真实进入录音、停止和收尾路径。对应重建 Debug APK SHA-256 为 `3100994a1c5ae1a08b3f974821a607930b70bd3a29df2a1fdd4f85ca9f92cd42`。首次权限请求曾因 VM driver 连接后 Activity 进入 `STARTED` 而挂起，收据使用安装后授予 `RECORD_AUDIO` 的设备前置条件。当前保留 `TianlaiRecording` 原生生命周期日志，继续用于小米 8 的后台、中断和系统边界定位。长录音、来电／耳机中断、锁屏后台、照片／视频系统选择器、Health Connect 授权和系统保存位置仍未验收。
- **2026-12-02 TL-014 小米 8 长录音与中断复验**：新增 `audio_reliability_android_test.dart`，在 `MI 8 / 54fa7441` Android 10 上运行 `flutter test --no-pub --no-version-check -d 54fa7441 --flavor uitest integration_test/audio_reliability_android_test.dart`，结果 `All tests passed!`。长录音真实运行 62 秒并产生 `segments=2 durationMs=61980 state=ready`；通过 `uitest` 包的真实 `AudioManager` 焦点请求触发录音中断，收据为 `state=interrupted files=1`，消息为音频焦点被来电或其他应用占用；锁屏窗口中发送小米 8 电源键事件后收据为 `state=ready durationMs=15040`。设备日志确认长录音 `capture_started session=1489`、停止 `capture_finally finalState=ready`，焦点中断 `request_stop action=interrupt` 和 `capture_finally finalState=interrupted`，锁屏路径 `capture_started session=1545`、停止后 `finalState=ready`。APK SHA-256 为 `6543f653e0c7483203a3b75c8db9b29f81f2ade851c68de167ee9f03e30c565c`。照片／视频选择器、Health Connect 授权、系统保存位置和更长时间后台行为仍未验收。
- **2026-12-02 Health Connect 边界探查**：小米 8 为 API 29，`adb shell pm list packages` 未发现 `com.google.android.apps.healthdata`，因此设备没有可授权的 Health Connect provider。新增 `health_boundary_android_test.dart` 的真实 `readDay` 探查记录为环境阻断，并增加 10 秒边界避免无回调时无限等待，不能把无 provider 写成授权失败或通过。照片／视频系统选择器仍需系统 UI 手动验收。
- **2026-12-03 Android 系统保存位置前置回归**：新增 `system_save_boundary_android_test.dart`，在 Android 15 `emulator-5554` 的 DocumentsUI 中自动确认 `ACTION_CREATE_DOCUMENT`，PNG 文件保存回调为 `true`，输出 `SAVE_BOUNDARY_CONFIRMED: callback=true name=天籁系统保存验收.png`。测试 APK SHA-256 为 `52fa5ac82805e7756f1b73e9daea8eae06bd627a0cdd6fe32fd9ba6dcfff2c348`。该收据证明系统保存通道可用，不能替代小米 8 真机保存位置收据。小米 8 当前处于锁屏密码界面，照片／视频选择器和真机系统保存仍待设备解锁后验收。
- **2026-12-03 Android 隔离备份恢复回归**：在 Android 15 `emulator-5554` 运行 `backup_android_test.dart`，结果 `All tests passed!`。隔离库恢复后核对歌曲关系、照片、视频、链接、原音分片和重复导入幂等，测试 APK SHA-256 为 `7c036b8298106fac3d5b4377526ae9a42865fcc65f33623d97ca85749475939c`。该收据覆盖 Android 集成层的第二库恢复，仍不能替代真实第二安装和系统保存位置。
- **2026-12-03 Android 隔离 UI 截图回归**：在 Android 15 `emulator-5554` 运行标准 `flutter test --no-pub --no-version-check -d emulator-5554 --flavor uitest integration_test/ui_device_test.dart`，结果 `All tests passed!`，用时约 32 秒。截图写入 `output/development/foundation/screens/`，覆盖浅色、深色、歌词、播放器、队列、130% 字号、空曲库和导入错误状态，APK SHA-256 为 `69528ad566c701ed2409676ea1df6fc57ad62a0b85d8c9b6678f41d76aeb4e4a`。该收据验证标准入口和截图管道，不能替代小米 8 真机截图。
- **2026-12-03 Android 附件原件回归**：在 Android 15 `emulator-5554` 运行 `attachments_android_test.dart`，结果 `All tests passed!`。隔离数据库中保存合成图片和链接，详情页显示原件，重开数据库后核对附件 ID、关系和原件文件仍存在，并生成 `android-attachments-detail` 截图。APK SHA-256 为 `ca0c6ac4957de2924f842279002ebbbfe320578e963a1a107cdc93a05bbc77ed`。该收据覆盖 Android 集成层原件关系，不能替代真实系统选择器。
- **2026-12-03 TL-014 系统媒体与保存边界探查**：新增 `media_picker_boundary_android_test.dart` 和 `system_save_boundary_android_test.dart`。小米 8 当时停留在锁屏／系统状态栏层，`uiautomator` 没有返回照片选择器、DocumentsUI 或 `ACTION_CREATE_DOCUMENT` 的可操作节点；媒体选择器用例在 3 分钟边界外停止，系统保存用例未收到回调。两项均不计为通过，未留下截图收据。主控决定停止重复小米 8 媒体／系统保存操作，保留为未覆盖项；Android 15 模拟器的 DocumentsUI PNG 保存收据单独作为系统通道证据。
- **素材差异**：磁带、麦克风和平衡静物为本地重绘，设计稿中的原图链接未返回可解码的图片。不得把测试通过或替代素材写作 1:1 视觉验收通过。

## 2026-11-20 当前实现与 PRD 差距

本节集中记录源码盘点得到的当前状态。PRD 描述完整目标，本表描述实现与目标之间的距离。状态分为“已部分实现”“未接入”“待实证”，不把测试替身、实验项目或导航壳当作正式能力。

| 领域 | PRD 目标 | 当前实现与缺口 | 下一步 |
| --- | --- | --- | --- |
| 导航与全站视觉 | 四个内容入口，音乐为中间悬浮入口；各模块按页型表达 | 四项内容导航、独立音乐入口和播放状态分流已接入；陪伴首页、记录页、相册主入口、生活主入口已完成第一轮 Blue Hour 页面级迁移并在小米 8 截图回归，共享底部导航已统一浅透蓝与深靛选中态，共享空状态已移除开发占位标签；播放器及各主入口多数二级页仍未完成全站迁移 | 继续迁移播放器，复核记录／相册／生活详情、导入、故事、趋势和其他二级页，补导航与播放入口的真机状态走查 |
| 记录编辑 | 已有记录可继续追加文字、照片、视频、链接和语音 | 新建、主记录和补充共用附件／链接入口；本地保存、原件校验、失败保留草稿、重启恢复和重试幂等已有定向证据，照片／视频系统选择器与目标设备仍待验 | 补 Android 选择器和目标设备的照片／视频实测，完成取消、失败重试和关系核对后再评估关闭 |
| 录音、转写与润色 | 长录音可恢复，保留原音、原始转写、修正和确认后的润色 | 原音分片、草稿恢复、回听、MiniMax ASR、待确认润色和备用文本模型已分批实现；真实人声转写质量、长时间目标设备和部分系统中断仍待验证 | 先补真实人声、长录音、来电／耳机／后台和失败恢复证据，再收口页面状态 |
| 相册 | 年龄分组、照片补充、故事、重要时刻、对照作品、成长册和金句分享 | 照片导入、日期修正、年龄分组、照片补充和金句 PNG 已实现；故事、重要时刻、对照作品、可编辑成长册和 PDF 数据／流程尚未接入 | 先冻结故事、事件和成长册数据关系，再做图版页和导出恢复 |
| 生活 | 体重、步数、血压、饮食识别、趋势和来源标注 | 手动录入、趋势、Health Connect 适配和来源状态已实现；饮食识别当前明确为未配置替身，真实视觉模型和蓝牙来源未完成 | 保持手动录入始终可用，分别验证真实识别、Health Connect 和设备来源，不用空结果冒充完成 |
| 陪伴与 Agent | 记忆、主动跟进、对话、检索、研究、任务和恢复 | `lib/agent/` 已建立第 0 阶段契约和第 1 阶段本地 runtime。会话、消息、来源引用、记忆提议、应用内任务和步骤都持久化，启动时恢复中断消息和任务；陪伴工作台已显示离线状态、任务进度、记忆提议和暂停／恢复／取消动作，本地回答仍不调用网络模型。2026-12-05 已根据小米 8 上 Today 与灵光的实机观察冻结今日线索、来源证据、统一捕捉、可见记忆和私人回声的产品规则，但尚未实现首页主动建议和跨模块捕捉编排。飞书、主动通知和外部写入未接入 | 先实现 [主动陪伴与成长回声](development-agent-growth-loop-2026-12-05.md) 的首页工作台和统一捕捉，再验证真实模型、飞书只读、后台 Agent、目标设备跨天恢复和跨设备恢复 |
| 熟悉的声音 | 声音管理与 Agent 文字回复的语音输出 | 标准音色、克隆、试听、授权确认和音色设置已实现；正式 Agent 回复尚未调用 `VoiceService.synthesize()` | 在文字会话稳定后接入语音回复、打断、重听和失败退回，并保留音频来源标识 |
| 同步 | 文字、关系、权限、状态和后续媒体的可恢复同步 | 本地 outbox、幂等、退避、Auth 和 Supabase `sync_operations` 写入已实现；当前不是完整双向资料同步，照片、原音和视频原件按首版边界仍留本机 | 补远端增量读取、冲突展示和账号切换证据；媒体同步另行确认范围后实施 |
| 备份与恢复 | 可恢复完整资料、歌曲、歌单、音色、权限和关系 | 当前 ZIP 主要覆盖记录库及附件原件；清单已读取实际数据库 schema，并继续允许 schema 4–8 历史包导入；生活资料、音乐库、音色、Keystore 会话和全部运行状态未覆盖 | 补完整范围、迁移预检和跨安装核验 |
| 音乐来源 | 本地、自有远程来源、下载和离线管理 | 本地导入、元数据、封面、歌单、队列、歌词和偏移已实现；在线来源、网盘／NAS、下载和真实免费曲目闭环未实现 | 先取得真实来源和完整文件证据，再决定协议、下载和离线策略 |
| 真实设备与服务验收 | 目标 Android 设备上的播放、录音、权限、后台、同步和 AI 可用 | Flutter 3.41.6、Dart 3.11.4、Android SDK 36、JDK 21 可用；App 与音乐包分析、全量测试和 debug APK 构建已通过。小米 8（`MI 8 / 54fa7441`，Android 10）已通过记录／相册／生活／金句 PNG／音乐基础路径、UI 状态入口、短录音、62 秒长录音分片、音频焦点中断和锁屏窗口收据；照片／视频系统选择器、Health Connect provider、系统保存位置、第二份安装恢复和真实服务仍未验收。小米 15（`24129PN74C / a6d2f9b9`，Android 17）已连接并走过部分页面，但修正后的完整入口尚未形成通过收据 | 继续补照片／视频系统选择器、Health Connect provider、ZIP／PDF／PNG 保存位置和第二份安装恢复；小米 8 与小米 15 证据分开维护，不能互相替代 |

本表不改变 PRD 的完整目标，也不把后续工作缩减成只做 UI。完成条件仍以 PRD §15–§17 和对应真实验证证据为准。

执行 backlog 见 [development-backlog.md](development-backlog.md)，fixture 规则见 [fixtures.md](fixtures.md)。GitHub Issues 使用同一组 `TL-` 编号；fixture 和设备证据必须在对应 Issue 中回链。既有 `development-tl016` 至 `development-tl019` 是 2026-12-05 验收记录，主动陪伴与成长回声主线对应 GitHub Issue #16，业务编号为 TL-020。

## 首次交付

第一条真实闭环：选择手机音乐文件 → 完整导入并播放 → 从当前歌新建文字记录 → 在卡片下追加 → 重启后找回歌曲、记录及关联。第一步先验证这条链路，再加入长录音、相册、云端同步与真实 Agent；完整产品范围仍按 PRD。

开发路线采用 Flutter Android。当前版本已用 Flutter 3.41.6 / Dart 3.11.4、Android Studio JDK 21 与现有 Android SDK 构建，并在隔离 Android 15 模拟器、小米 8（Android 10）和本次实际连接的小米 15（Android 17）上分批验证；小米 8 仍是 PRD 首台目标设备，本次小米 15 结果只作为当前设备证据，不能替代小米 8 验收。小桐信箱的 pubspec、Entry 与 EntryStore 已作源码观察：可复用迁移经验，但当前存储先通知后落盘、全量 upsert 与旧 AI 增强流程不能直接承接新需求。新工程使用独立应用 ID，不覆盖旧 App 或真实资料；旧库导入另做预览与关系校验。

## 写入归属

| 执行线 | 独占写入 | 本轮验收 |
| --- | --- | --- |
| 主控（当前聊天） | 根文档、产品规则、`.gitignore`、本文件 | 确认规则同步、检查各线程结果、集成证据与未验证项 |
| 工程与数据底座 | `apps/tianlai/`、`supabase/`（仅本地开发，未授权部署）、`output/development/foundation/` | Android 工程、持久化记录与补充、隐私/AI 排除、歌曲关联、音乐包集成及实际构建 |
| 音乐 | `packages/tianlai_music/`、`output/development/music/` | 本地导入、播放/队列/歌词、歌曲记录入口及针对性测试；后台效果单独实测 |
| Personal Agent 深研 | `docs/research/personal-agent-deep-research.md`、`designs/research-agent-deep/`、`output/research-agent-deep/` | 有来源的能力、真实 UI、开源底座与实现建议；不修改产品/工程/原型 |

第二轮将现有 Agent 线程转入隔离验证，新增独占 `experiments/agent-runtime/` 与 `output/development/agent-runtime/`。研究报告保持证据性质，实验结果另写实验 README，不改 PRD、App、音乐包或共享迁移。其余线程目录归属不变。

记录与相册后续从底座线程交接；Agent 深研已交接，接入顺序见下方。底座是唯一根工程、依赖及共享数据结构写入者。其他线程通过主控提出调整，不修改彼此目录。根文档由主控维护，线程不得各写一套 PRD。共享变化需通知受影响线程；普通局部修复直接执行。

## 音乐包第一版接入约定

`packages/tianlai_music` 为内部 Flutter package；不是独立运行的第二个 App。公开入口 `lib/tianlai_music.dart`：

```dart
Future<void> initializeMusicPlayback();

// 不包含整段歌词、原件字节或临时签名链接。
class SongReference {
  final String id;
  final String title;
  final String artist;
}

MusicScreen({
  Key? key,
  required Directory storageDirectory,
  required ValueChanged<SongReference> onCreateRecord,
  required Widget Function(BuildContext, SongReference) recordsBuilder,
});
```

底座提供持久目录及两个记录入口，音乐包负责其子目录下的原件副本、曲库身份、播放队列和歌词；记录库保存歌曲 ID 与标题/艺人快照，关系不依赖临时文件路径。复制校验成功才登记可用曲目，导入失败保留原文件且如实显示。私密日记不写进音乐索引。`recordsBuilder` 展示当前歌曲记录并能切全部；新建时捕获当时歌曲，切歌不能改写正在编辑的关联。

`initializeMusicPlayback` 由 App 初始化调用一次。底座通过保持页面实例维持播放会话，不能在切到记录页时销毁播放器。依赖、方法签名如需修改，由主控协调双方后更新此约定。

## 数据与验证边界

- 本地保存必须落盘后反馈成功。记录、补充有独立 ID；重复操作不重复创建；修改保留修订。默认未来交付与 AI 参考按 PRD §9.5、§11，分别持久化；当前不创建实际分享或发送模型请求。
- 本次使用隔离的合成音频及测试文字；不把原型中的歌名当作已有音频，不自动复制私人资料，也不把测试曲加入正式默认曲库。
- 基础验证包括实际 Flutter 分析/测试、持久化重开、真实 APK 构建。小米 15 的安装、后台播放、音频焦点、长录音与双网络仍需实际设备证据，桌面测试不能代替。
- Supabase Free 已建立真实项目并应用同步表/RLS migration；本地队列与 REST 适配已接入，未配置时仍保持离线。真实写入还需要 Auth 用户的 owner UUID 与 access token，不能用 publishable key 绕过 RLS。

## 集成测试包隔离（uitest flavor）

真机集成测试必须使用独立测试包。`apps/tianlai/android/app/build.gradle.kts` 定义了两个 flavor：

| flavor | applicationId | 用途 |
| --- | --- | --- |
| `daily` | `app.yanzhen.tianlai` | 日常包，数据目录与已发布版本一致 |
| `uitest` | `app.yanzhen.tianlai.uitest` | 集成测试包，独立安装、独立数据目录 |

以下命令均在 `apps/tianlai/` 下执行。Windows 开发机若未配置 pub 镜像，先设置 `PUB_HOSTED_URL=https://pub.flutter-io.cn`。

**日常安装（主包）**

```sh
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

无参数 `flutter build apk --debug` 仍走 `daily` flavor，包名为 `app.yanzhen.tianlai`，不需要额外参数。Gradle 的 `assembleDebug` 被映射到 `assembleDailyDebug` 并生成 Flutter 期望的 `app-debug.apk`。

**测试包安装**

```sh
flutter build apk --debug --flavor uitest
adb install -r build/app/outputs/flutter-apk/app-uitest-debug.apk
```

测试包应用 ID 为 `app.yanzhen.tianlai.uitest`，与主包同时安装时互不覆盖；卸载测试包只删除测试包自己的数据。

**跑集成测试**

```sh
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/records_android_test.dart --flavor uitest -d <设备ID>
```

**禁止对主包运行 `flutter drive`，即任何不带 `--flavor uitest` 的 `flutter drive` 或集成测试构建。** 原因：`flutter drive` 在安装前会卸载目标应用包；主包被卸载会连同应用私有目录中的记录、补充、原音、照片和配置一起删除，无法从仓库恢复。测试包使用独立 `applicationId`，卸载或清空它不会影响主包数据。

除流程规则外，Gradle 在配置阶段也会拦截：当 `-Ptarget` 指向 `integration_test/` 且所构建任务不是 `uitest` variant 时，构建直接失败并提示改用 `--flavor uitest`。这条守卫用于防止误操作，不能替代上面的 flavor 使用规则。

## 执行记录

2026-11-11：首轮底座与音乐执行线已交付。主控读取两线程最终反馈、实际实现入口、构建/测试日志与界面截图，并核对 candidate-manifest：22 处源码/配置指纹和最终 APK 校验值全部匹配。本次复核没有重复运行已通过的测试。

- 底座：正式 `lib/main.dart` APK `0.1.0+1`、11 项宿主测试、Android 原生记录测试及模拟器真实系统文件选择→导入校验→播放→歌曲记录→补充/编辑→结束进程→重启恢复。证据见[底座验证](../output/development/foundation/verification.md)。
- 音乐：29 项包测试、分析与格式检查通过；包级交付中的“等待 App 集成”为较早状态，同一 APK 集成结果以底座后续证据为准。小米 15、实际听音、锁屏/蓝牙/来电中断仍未验证。
- Agent：通用深研与 `milind-soni/OpenMausBot` 专项均已完成交接，结论见[研究 §15](research/personal-agent-deep-research.md#15-openmausbot-源码与复用专项)。固定 commit `7776162947298b73a9390fc2b75fdd24cb9087c4`；主控复核 52 份完整源码/文档的 Git blob 与 SHA-256，和交付报告指纹均匹配。结论为值得隔离小样，尚不整套接入；许可分区、原资料撤回与实际工具写入仍需按报告明确的边界适配和运行验证。源码完整性不等于功能验收，当前没有框架采用决定。

当前已集成版本为 Android `0.2.6+18`，包含长录音、原音保存、回听、停止确认、媒体附件、本地 ZIP 导出与隔离恢复、小桐相册核心、三种照片金句 PNG 模板、三种导出比例、超长拒绝和 Android Keystore AI 配置入口。MiniMax 中国区已按 `api.minimaxi.com` 的官方 `asr-1.0`／`/v1/speech_to_text` 与 `/v1/chat/completions` 更新，主用请求失败时保留真实错误；DeepSeek 文本备用已用 App 适配器完成真实请求。同步队列已加入离线重试、进程中断恢复和 Supabase REST 边界；本轮（sync-v3）加入 Auth 会话：邮箱密码登录（不发邮件，规避 Gmail 大陆不可达与免费档限流）、Keystore 加密持久化、owner 绑定与账号隔离、过期自动刷新、「账号与同步」页面和启动尽力同步。已用真实账号验证 `sync_operations` RLS 写入（201）与读回，错 owner 被 42501 拒绝。Windows 宿主 `flutter analyze` 与测试通过（72/73，1 项依赖开发机 fixture）；本轮未构建 APK，模拟器/小米 15 的 App 内登录与真实队列写入未验，AI 接口证据见 `../output/development/foundation/quote-ai-v3/verification.md`，同步证据见 `../output/development/foundation/sync-v3/verification.md`。

2026-11-11 第二轮阶段复核：

- **音乐已交接**：暂停／恢复接口与共享签名一致。主控复核关键实现、受控通道测试和实际日志，24 份文件指纹均匹配；68 项包测试、分析及格式检查通过。详见[第二轮音乐证据](../output/development/music/ROUND-02-VALIDATION.md)。这不证明原生录音、真实听音或小米 15 已通过；同一 APK 的录音集成仍由底座负责。
- **底座修复已集成**：`0.2.1+3` debug APK 已构建并与 75 份 App／音乐源文件联合指纹匹配。主控复核 35 项 App 测试、静态分析、原生集成及最终包回听；录音或回听停止失败、状态不可读、页面销毁和迟到加载均保留音乐占用，直到原生 owner 确认停止。旧 APK、旧库、11 个原音和原有验证记录均保留。隔离模拟器中的正常录音、暂停／继续、跨片回听和模拟来电证据有效；底层故障仍是受控边界模拟，小米 15、真实听音和厂商策略未验。
- **Agent 隔离实验已交接**：主控核对实验入口、运行／验收脚本、真实写入事务与观察记录，96 份固定上游文件双 hash 均匹配，运行副本仅两项明示适配。29 项描述性测试通过，其中 9 项复现缺口；`acceptance` 实际退出码 2，`gateStatus=blocked`，不能直接采用。详见[实验说明](../experiments/agent-runtime/README.md)和[验收收据](../output/development/agent-runtime/acceptance.json)。资料纠正后旧记忆、撤回后的日志／Dream／undo 路径仍有缺口；持久操作收据需由天籁真实接收方补齐；Runtime 与 RoutineManager 的等待恢复语义不同，不能各自重启同一任务。

上述复核复用已有有效运行证据，没有重新执行整套测试；实验没有调用真实模型、访问私人资料或连接手机。原始实验日志与 SQLite 保留本机，仓库仅保存可复现源码、许可和必要摘要收据。

2026-11-11 第三轮 Agent 来源撤回适配已交接并经主控复核：[适配说明](../experiments/agent-runtime/REVOCATION.md)。12 份交付文件、运行输入与证据摘要匹配；97 原件经双 hash 和补丁临时重建校验，9 个记忆消费者显式适配，没有新增 npm 依赖。14 项适配测试与 29 项基线回归通过；原五份收据与 `fdbe379` 逐字节一致，原 `blocked` 结论保留。主控仅重建校验补丁并复核已有测试，没有重复跑整套测试。选定最终／首次失败 TAP 和观察记录随源码保存，其余运行库与原始输出保留本机。

本轮只接受实验覆盖范围：来源纠正／撤回、派生依赖、进程恢复、undo、未知来源拒读，以及端口发送前和结果落盘前复核。按文件绑定来源会连带隐藏仍有效内容；Dream 目前仅支持有完整来源的单条本人原话，独立整理缺少来源时被阻断；原 forget 端点、真实 HTTP/模型驱动与 App 排除入口尚未接入。不能将这份实验适配直接替换正式聊天或称原 9 项上游缺口全部修好。

## 下一轮工作安排

本节是主控根据首轮交付整理的工作安排。2026-11-11 第二轮执行按已获授权的开发目标启动：底座的长录音/原件保存、音乐的录音协调、Agent 的隔离小样并行；具体范围与接口见下节。其余表内能力为后续顺序，未因本轮开始而一并派发。完整产品范围仍按 PRD。

| 顺序与负责人 | 下一项具体工作 | 可观察完成条件 | 依赖与边界 |
| --- | --- | --- | --- |
| 1 · 主控 | 保存首轮可追溯版本；固定录音目标、媒体原件与音乐暂停/恢复的接入规则；对照已认可原型列实际页面差异 | 源码、APK、测试与截图对应同一版本；双方只维护各自职责，页面差异有具体入口 | 先完成共享接口再并行录音与播放协调；保留现有数据与设计 |
| 2A · 工程与数据底座 | 已完成媒体原件、ZIP 导出与隔离安装恢复；下一项准备同步契约和真实设备验证 | 导出包覆盖正文、补充、修订、原件、歌曲关联与两项权限；相同包重复恢复返回 skipped；下一切片先冻结本地资料边界，再评估远端同步 | 独占 `apps/tianlai/` 的存储、迁移及记录入口；不把导出包上传到 Supabase，除非另有明确存储策略 |
| 2B · 音乐 | 配合录音协调暂停与有条件恢复；补真实格式/歌词样本、歌曲信息与封面、歌单/队列基础；核验免费来源的真实可用文件 | 原来暂停的音乐不自启；用户切歌/手动改变状态后不被旧录音回调覆盖；格式/来源与完整文件相符；歌单与队列重启保留 | 独占音乐包；播放器与 App 接口由主控协调。无真实目标设备时保持锁屏/蓝牙/来电项目未验，不用替身顶替 |
| 2C · Agent 隔离验证 | 固定上游及来源撤回小样已完成；下一步审定实际记录工具和任务恢复接口，不继续无目标扩展实验 | 已覆盖消费者在纠正／排除后拒用失效来源，原文和审计保留；14 项隔离适配测试通过 | 仍未接生产记录库或模型；真实写入收据、唯一恢复 owner、多轮来源映射尚待实现，完整验收未通过 |
| 3 · 工程与数据底座 | 已完成本地同步队列、指数退避、REST 适配和真实 Supabase 表/RLS migration | 断网可继续本地使用；恢复／重试不重复建卡；真实写入仍需 Auth owner UUID/access token；媒体上传策略后置 | 真实项目 `tianlai` 已建立并完成表结构检查；不使用 service role，不把所有媒体塞入免费额度 |
| 4 · 记录与相册执行线（后续交接） | 在稳定媒体能力上实现小桐年龄相册、照片文字/语音补充，再做照片金句模板 | 导入真实照片，保留日期来源与原图；未填生日不猜年龄；语音补充可回听；分享结果不改原件 | 共享存储稳定后划分相册独占目录，不提前复制另一套媒体库或让第二线程改同一迁移 |
| 4 · Agent 执行线（候选验证后） | 接入真实会话、允许资料检索/来源、记忆纠错与一次持续任务，随后扩展跨天研究与成果 | 按下节递进验证；授权排除生效，回复能回原文，任务中断不重复动作，成果真实可打开 | 实际模型权益、密钥接入与预算另核验；测试用替身只证明接口，不能报告真实 AI 或后台完成 |

下一份可试用版本优先证明：**本地资料可导出 → 在隔离安装完整恢复 → 相同包不重复建卡 → 断网仍可继续记录**。随后再接 Supabase 的文字与关系同步；转写与确认润色在真实模型接通后加入，网络或套餐失败仍能保住原音和原件。

并行保持主控＋底座＋音乐＋Agent 三条执行线。相册在媒体边界稳定后拆出；数据库始终保留单一 owner。小米 15 实机验证可与后续实现并行，设备接入前不宣称其通过。视觉还原随每个真实页面交付验收，不留到全部功能完成后再集中返工。

## 第二轮执行合同：长录音与 Agent 小样

基线为 Git `4d6f908` 及本节接口；研究固定上游版本见 §15。本轮先交付 **听歌时开始录音 → 音乐暂停 → 原音落为本地草稿 → 确认新建或追加 → 回听 → 重启找回**。相册、ASR/TTS、云同步和完整导出恢复仍按上表继续安排，不在本批用假入口表现完成。

### 底座：记录与原音

写入仍限 `apps/tianlai/`、底座证据目录。建立原件、录音片段/顺序、草稿目标及卡片/补充引用；SQLite 升级保留首版文字、权限、修订和歌曲关联。实现按住、松手结束、上滑锁定、暂停/继续、取消确认、已完成片段恢复及实际回听。原件落盘、草稿保存、正式记录保存分别反馈；模型未接时不生成假转写。现阶段媒体结构服务原音保存，照片/视频消费者后续接入。

麦克风权限拒绝、设备/系统中断、后台/锁屏、空间不足与进程结束有真实处理。测试使用隔离资料和合成音频，不收集宿主环境的私人声音；无法验证的原生输入/锁屏行为明确留待实机。新增页面遵守 DESIGN.md，视觉样式由主控统一集成。

验收包括旧库升级、录音草稿重开、父子关系、原件可播放、长片段顺序与中断后保留、歌曲快照及权限保持；通过后集成音乐包构建新的正式入口 APK。新版本号递增；首版 APK 和证据保留。

### 音乐：暂停与有条件恢复

写入仍限音乐包与音乐证据目录。为 App 增加以下公开接口，保留原有接口：

```dart
Future<MusicRecordingPause> pauseMusicForRecording();

abstract interface class MusicRecordingPause {
  SongReference? get song;
  Future<void> release({bool resumeIfUnchanged = true});
}
```

接口归音乐包实现并从 `tianlai_music.dart` 导出。`song` 是请求暂停时的不可变歌曲快照；无播放器/无曲目可返回空快照和无操作的对象，有实际播放但暂停失败时须显式失败。一次只允许一个录音暂停对象；`release` 可重复调用但只生效一次。进程重启不恢复旧对象，也不自动开始音乐。

App 取得麦克风授权、确认录音目标后调用暂停接口，再开始录音；正常结束或开始失败后释放，系统打断/退出时可用 `resumeIfUnchanged:false` 放弃自动恢复。音乐包判断原先是否播放、歌曲/队列/用户控制是否改变，以及系统音频焦点是否允许；App 不自行执行“录音结束就播放”。通过通知、耳机或页面触发的暂停/切歌也应使旧恢复意图失效。录音期间不会因耳机/通知播放操作与录音混响，采用明确且可观察的抑制/协调行为。

新录音草稿在开始时绑定目标和歌曲；已有卡片的追加不改父卡片关联。基础数据与草稿实现不依赖本接口就绪，可先推进；最终 App 集成需要音乐包真实实现，不能留永久替身。

本批音乐测试围绕原来暂停、正常恢复、用户改状态、换歌、重复释放、开始失败、系统打断、旧对象/重启等实际竞争路径；录音与播放集成由底座执行一次。其他歌曲信息、歌单和来源任务仍保留在后续计划，不借本次接口新增扩大改造。

### Agent：有真实上游代码的隔离实验

独占 `experiments/agent-runtime/` 和对应输出目录，采用研究 §15.10 的虚构 A/B 资料、只读工具及有持久操作 ID 的模拟写接收方。至少执行固定 commit 的真实核心模块或明确列出改动的最小适配；记录复制文件、依赖、许可与差异。不能只自写一个通过测试的状态机，再称已验证 OpenMausBot。企业目录不纳入候选，原始上游可放本机忽略目录，实际复用代码保留许可及归属。

验证资料纠正/撤回、已写丢回执、同请求不同内容、进程重启、模型替身切换、等待本人/取消与断连。输出必须包含实际命令、结果、首次失败、上游本身行为与天籁接收方补齐责任、可否进入真实 Agent 接入的结论。若核心依赖耦合无法按范围运行，给具体失败及最小改造边界，不用扩大成部署整套服务来绕过。

本小样不连接私人资料、生产数据库或收费模型，不配对设备。模拟模型仅验证控制与恢复，不证明真实理解、中文记忆质量、跨天服务可靠性或 Android 行为。不得改应用、根文档、PRD 或音乐包；共享变更交主控协调。

### 集成与交付

各线程继续使用现有聊天，不新建线程或下派 Agent；主控统一集成与 Git 提交。每个线程报告改动文件、实际验证、限制和共享接口问题。必要的新依赖按当前官方文档/类型核对并锁定，复用上一轮有效证据，只验证相关变更。小米 15 未接入时推进本地和模拟器工作，实机验收保持未完成。

## 当前派发：录音集成与 Agent 撤回适配

本节承接第二轮阶段交接，产品规则与已认可设计不变；不是启动另一套产品方案。

1. **底座进入下一开发切片**：本地同步契约、队列重试、Supabase REST 适配与 Auth 会话（sync-v3）已完成；真实账号的 RLS 写入已人工验证。开发机已产出 debug APK 并在小米 15 安装，App 内邮箱密码登录成功（页面显示 owner 前缀、Keystore 会话持久化）。下一项是在设备上新建一条真实记录后复核队列写入与启动同步，再推进媒体上传与删除策略。
2. **音乐先支持当前集成**：本轮代码保持稳定；仅针对底座提交的具体接口／原生行为缺陷修复，并将变更和新指纹反馈底座。主控收到同一 APK 交接后，再派发文件元数据／封面、真实格式与歌词、歌单队列及免费来源的后续工作，避免在验收中途更换播放器实现。
3. **Agent 撤回工作包已交付**：按上方第三轮证据接受为隔离适配，保持原始基线和新适配的独立验收。已发送给模型的内容无法追溯收回，真实驱动若延迟联网还须在发送点检查。暂不扩大成整套服务器部署或接私人资料；实际 App 数据源、多轮来源和记忆逐条失效须在正式接入时补齐。
4. **下一批 Agent 接入边界待冻结**：[REVOCATION.md](../experiments/agent-runtime/REVOCATION.md)末尾已有具体接收方与唯一恢复 owner 建议，仍非已实现接口。记录 owner 负责内容、关系、来源／父版本检查与操作收据同事务；按原 operationId 查询未知结果，不更换 ID 重写。任务持久化问题与已接受回答，由唯一协调器恢复，调度器不能覆盖未回答问题。主控在底座本轮修复交接后协调正式接口与独占目录，期间不让 Agent 线程修改 App 或共享迁移，不默认接受上游两个恢复循环并行运行。
5. **主控集成与下一阶段**：已检查录音／详情截图：停止和恢复错误有可见反馈，但详情底部“继续补充”仍有省略截断，“有序片段”等技术信息暴露在主内容中，字体及材质还未完成原型还原。这些列为下一轮页面修正项。接下来先由底座实现媒体附件、导出和隔离恢复，再交接相册；Supabase 与 Agent 正式接入继续后置，数据库保持单一 owner。

本轮可以继续的软件工作不依赖新产品确认。小米 15 的连接与实际系统版本、真实模型凭据和权益、Supabase 实际项目及网络可用性仍是后续实机／服务验收输入，不把它们假设为已经具备。

## Agent 研究交接与后续接入

2026-11-11 已收到并核对[深度研究](research/personal-agent-deep-research.md)及其[证据索引](../output/research-agent-deep/2026-11-11/EVIDENCE.md)。完成的是公开资料、公开 UI、原型实查、源码/许可观察与成本假设；没有真实模型、跨天 worker 或小米 15 运行证据。Flutter 首版及现有目录归属继续有效，报告中的端侧方案比较不重开已启动的工程选型。

后续 Agent 执行按以下顺序接入，不改变本轮音乐与记录的交付范围：

1. **应用工具接入**：基于底座真实记录库读取原文、补充、修订与歌曲引用，逐次核对当前 AI 参考范围和父对象限制；写入复用稳定操作 ID 与原记录事务，不让模型直接改库。未来交付、AI 参考和当前阅读授权保持独立。正式接入前明确新目录 owner，不让多个线程修改同一数据库。
2. **连续交流与资料来源**：接入已启用的模型后，验证引用回原位置、记忆纠错、排除资料后停止检索及依赖记忆处理；保持原文、助手回复和确认归档分别保存。录音/选图由相应真实能力接入，不用样例补齐。
3. **跨天执行与成果**：沿用 PRD §9.6 状态，完成真实公开资料研究、等待本人、暂停/取消、进程中断恢复、关闭 App 后继续和回到原会话；到次日验证实际跟进时间，成果能打开、修改并导出。未知写入先查原操作，模型切换不重复动作。

上述是同一完整 Agent 场景的递进验证；PRD 的 G01–G15 均保留。短信/通知、隔离浏览器/代码/设备操作和技能随后按具体来源与任务接入，不能把“已完成聊天”写成全部 Agent 完成。

运行框架尚未采用。后续用同一任务比较候选的中断恢复、等待本人、记忆纠错、资料排除和写入防重；比较与 OpenMausBot 具体边界见研究 §11、§15.9–15.10。优先验证一个最小运行主线，不叠加全部候选框架；早期 nanobot/OpenClaw 观察仍可作候选证据。Supabase 承担数据与状态的方向不变；长任务实际执行环境、预算和双网络效果须验证。供应商模型名、计费口径与套餐权益以研究 §9 的有日期证据和实际接入核验为准，不把套餐月费解释成所有语音及后台工作无限可用，也不沿用未获来源支持的禁止性断言。

当前工程入口：[Android App](../apps/tianlai/README.md)、[音乐包](../packages/tianlai_music/README.md)。首轮 APK 集成证据已交付，后续按上述工作安排接入应用工具与数据权限；研究结果本身不触发部署、付费开通或真实私人资料上传。

### 2026-11-15 TL-007 实际接入收口

- 真实 Supabase 项目 `tianlai` 已创建于 `ap-southeast-1`，状态 `ACTIVE_HEALTHY`；`sync_operations`、`sync_media_states`、`sync_conflicts` 均已存在并启用 RLS。
- 安全与健康 advisor 无 lint；媒体 owner 索引提示已通过 `sync_media_owner_index` migration 修复。
- 未认证的 publishable-key REST 写入得到 HTTP 401，RLS/Auth 门禁生效。
- **sync-v3 已完成 Auth 会话**：关闭邮箱确认后采用邮箱密码登录（OTP 方案因 Gmail 大陆不可达、免费档限流与链接预取被放弃，过程记录见收据）；真实账号注册返回会话，`sync_operations` 正确 owner 写入 201 并读回一致，错误 owner 写入被 42501 拒绝。App 侧为 `0.2.6+18`，账号隔离（owner 绑定）、Keystore 会话存储与自动刷新已实现；debug APK 已在小米 15 安装并完成 App 内密码登录，App 内真实队列写入与启动同步复验待完成。

### 2026-11-15 本轮派发：同步收尾、视觉改版、生活模块

产品依据已写入 [PRD §21](../PRD.md)（生活模块）与 §15.1（全站暗色＋红）。本轮由主代理担任总控，负责接口约定、集成、真机验收与文档；实现工作按线程派发，每个线程只改自己归属的文件。

| 线程 | 归属文件 | 本轮交付 | 进入条件 |
| --- | --- | --- | --- |
| W0（主控） | `lib/sync/*`、构建与装机 | UTF-8 编码修复已合入 main（`4a83023`）；`0.2.7+19` debug APK 已于 2026-11-16 重建成功（154.2 MB，SHA-256 `ec1168…b26159e`），装机、中文记录上云复验与五种状态走查待设备连接 | 构建已完成；装机后补同步与视觉验收 |
| W1（视觉主题） | `lib/ui/app_theme.dart`、导航外壳、`DESIGN.md` | 暗底两级表面 + 红色强调的语义 tokens；全站现有页面在暗色下不出错；四项内容入口与独立音乐动作外壳已接入 | 无依赖，最先开工；其他线程只引用 tokens，不写 raw hex |
| W2（音乐） | `lib/music/*`、播放器与音乐首页 | 沉浸式播放器（封面主视觉）、「我的音乐」首页、歌词式转写时间轴 | 等 W1 的 tokens 落地后开工，避免同一屏改两遍 |
| W3（生活） | 新建 `lib/life/*`；唯一有权改数据库版本与 `record_repository` 迁移 | 体重/步数/血压/饮食表（v10）、手动录入与校验、今日概览、30 天趋势、单日修订、饮食照片本地保存 | 与 W1 可并行；不碰主题与音乐文件 |
| W4（饮食识别） | `lib/life/diet_*`、AI 适配层 | 拍照 → 识别 → 用户确认入库；未配置模型时只存照片与手填菜名 | 必须先取得一次真实食物照片的识别证据与价格，未证实不动手；可与 W3 分阶段 |

冲突规则：

- `app_theme.dart`、`main.dart`、`record_repository.dart` 同时只允许一个线程修改，其余线程先把接口需求报给主控。
- 数据库版本只由 W3 递增；其他线程本阶段一律不加表、不改迁移。
- 生活模块的 Health Connect、BLE 广播与饮食识别只在适配层实现，失败退回手动录入，不得让页面依赖授权或模型成功。
- 饮食照片属于个人原件：先落本机，再按用户明确同意上传识别；识别结果一律待确认。
- 每个线程交付须附：改动文件、`flutter analyze` 与相关测试结果、未验证项。主控负责真机走查（正常、空、加载、失败、字体放大五种状态）与文档更新。

线程额度说明：2026-11-15 首次派发时 worker 模型返回 HTTP 402（额度用尽），W1、W3 均未启动。额度恢复后按上表重新派发；期间由主控承担可由单线程完成的收尾工作。

### 2026-11-16 第二轮派发：生活自动来源、音乐入库、同步状态

第一轮交付（均已由主控独立复跑 `analyze` 与测试）：

- W1 暗色 tokens `b385b22`、W2 沉浸式播放器与「我的音乐」`a8e2b4f`（分支 `weitongxucc-dev/chat-greeting`）。
- W3 生活模块数据层与手动录入 `58e6dc4`、W4 饮食拍照与待确认流程 `66df152`（分支 `weitongxucc-dev/greeting`）。
- 主控同步修复 `4a83023`：请求体改为 UTF-8 字节，修复中文标题/正文导致的上传失败。

| 线程 | 归属文件 | 本轮交付 | 不做什么 |
| --- | --- | --- | --- |
| W5（生活，palolo） | `lib/life/*`、`android/` 清单与通道、`record_repository.dart` 迁移（唯一有权升版本，v12） | Android 真拍照通道（CAMERA + FileProvider/MediaStore，拒绝与无相机降级选图）；Health Connect 读取步数/体重/血压，未授权静默降级手动并标注来源 | 不碰 `app_theme.dart`、`lib/music/*`、`main.dart`；不凭印象选依赖，先核维护与许可 |
| W6（音乐，tubesnout） | `packages/tianlai_music/*`、`lib/music/*`、音乐页面 | 本地音乐批量导入闭环：多选、私有目录副本、哈希去重、元数据与封面、导入后编辑、失败分类提示、部分成功状态 | 不做任何平台下载或破解；不加表、不改 DB 版本；不碰 `main.dart`（接线由主控做） |
| W7（同步，sheepshead） | `lib/sync/*`、同步相关页面 | 队列状态可见（待上传/上传中/已上传/失败分类）、单条与全部重试（operationId 幂等）、失败不影响本地保存 | 不改已定触发时机（启动时 + 手动）；不实现保存后自动同步（待决策）；不碰主题、音乐、生活与 DB |

### 2026-11-16 第三轮派发：自动来源收口、音乐状态自查、同步一致性

| 线程 | 归属文件 | 本轮交付 | 不做什么 |
| --- | --- | --- | --- |
| W8（生活，palolo） | `lib/life/*`、`android/` 清单与 `HealthBridge.kt` | Health Connect 收口：独立权限说明页（rationale）、生活页内「自动来源」设置入口（授权/撤销/重新授权）、拒绝与无数据状态文案；撤销授权后已写入数值保留并标注手动 | 不改 DB 版本、不碰 `app_theme.dart`/音乐/`main.dart`；不接第三方模型 |
| W9（音乐，tubesnout） | 音乐包与音乐页面、音乐相关测试 | 五种状态自查与无障碍收口：空/加载/失败/部分成功/字体放大下音乐页与播放器的实际布局；暗色对比度与减少动效；大库（500 首模拟）滚动与导入耗时基线 | 不改令牌、不加依赖、不碰 DB 与 `main.dart`；性能结论只报测量值，不预设优化 |
| W10（同步，sheepshead） | `lib/sync/*` 与同步测试 | 一致性审计：失败分类与实际错误来源对齐（网络/登录失效/服务器拒绝/内容校验），补启动同步成功与失败的集成级测试（假 transport）；确认重试不改变触发时机 | 不改 `main.dart` 与触发时机；不动主题、音乐、生活与 DB；不接真实网络 |

### 2026-11-16 第四轮派发：真实音乐文件暴露的标签缺陷、生活降级路径

主控用 App 自己的校验器检查了本机 18 首 MP3（用户提供的个人文件，只读、不入库）：18 首全部通过格式校验，但暴露两个标签解析缺陷——UTF-16 标题被截断（`你离开了南京，从此没有人和我说话` 读成「你离」）、GBK 标签解出乱码（`光辉岁月`、`谁伴我闯荡`），另有 `天空之城` 无标签。该证据派给音乐线修复，并以合成 ID3 帧做测试，不依赖个人文件。

| 线程 | 归属文件 | 本轮交付 | 不做什么 |
| --- | --- | --- | --- |
| W11（音乐，tubesnout） | `packages/tianlai_music/*`、音乐页面与测试 | 修 ID3 终止符扫描（UTF-16 按 2 字节对齐）；不可识别编码一律返回 null 并回退文件名；补元数据缺失时的展示回退 | 不加 GBK 解码依赖、不改 DB、不碰 `main.dart`、不提交用户音乐文件 |
| W12（生活，palolo） | `lib/life/*` 与相关测试 | Health Connect 五种不可用状态的页面降级复查；「授权但无数据」文案不承诺数据来源；生活页与权限说明页 2 倍字体不溢出 | 不改 DB、主题、音乐与 `main.dart`；不加依赖 |

线程仍须汇报后停下；主控负责合并、文档与真机验收。第一轮的 `production-records.sqlite` 缺口由主控处理（改为合成 v1 库），不派给线程。

冲突规则沿用上一轮，并补充：`main.dart` 的导航与音乐接线、跨模块集成、合并与真机验收全部由主控执行；任何线程需要共享文件改动先报告，不得自行合并其他线程分支。`main` 只由主控合并。

集成状态（2026-11-16，主控本地运行）：W1–W10 全部分支已合入 `main`，并接线 `loadRecordLinks` 与「仅暗色主题」（`d7edc95`）。最终合并态：`flutter analyze --no-pub` 无问题；App 测试 **184 项全通过**；音乐包 **98 项全通过**。原来失败的首版库升级用例已改为：真实副本存在时用真实库，否则用同一版 schema 的合成库，并断言 `RecordRepository.schemaVersion`（`476c6f4`），不再依赖个人数据文件。W5 把 `minSdk` 提到 26（Health Connect 客户端要求），已作为设计默认记入 PRD §18，待本人确认；真机走查（五种状态）与 APK 构建仍待执行。

### 2026-11-16 第五轮派发：分享接收、歌单、相册导入（W13–W15）

W12（生活降级与大字体，`deb62ab`）已由主控合并：自动来源状态合并为一行提示，已授权但无数据的指标也会提示；日期移出固定宽度 leading。合并后 App 测试 196 项、音乐包 108 项全部通过。

| 线程 | 归属文件 | 本轮交付 | 不做什么 |
| --- | --- | --- | --- |
| W13（分享接收，share-receive） | `android/` 清单与入口、新增 `lib/share/*`、`main.dart` 的接收接线 | 系统分享 text/URL/图片/音频/视频/文件进草稿：先落本机附件与草稿，用户确认后才建正式记录；冷启动与热启动都只处理一次 | 不改音乐包、相册页面、生活页与主题；不抓取 URL 内容；不申请无关权限 |
| W14（歌单，music-playlists） | `packages/tianlai_music/*` 与其测试 | 本地歌单 CRUD、加歌/移出/排序、按歌单顺序播放；删除歌单不删歌 | 不改应用层、主题与其他模块；不加网络或云同步 |
| W15（相册导入，album-import-dates） | `lib/album/*`、附件选择与仓储 | 多选批量导入（共用一次拍摄日期）、详情页修改拍摄日期；未配置生日时仍可导入与整理 | 不改音乐、生活、记录列表与主题；不把 EXIF 上传网络；不新增无关权限 |

共同约束沿用：`main` 只由主控合并；线程只在自己的 worktree 提交，不改其他模块；不构建 APK；报告需附改动文件、测试实际结果与真机未验证项。

### 2026-11-16 第六轮派发：记录日历、歌词偏移（W16–W17）

W13–W15 已合入 `main` 并复跑：App 208 项、音乐包 120 项通过，静态分析无问题；真机走查待本轮 APK。媒体同步范围按用户确认收口：首版只同步文字、补充关系与状态，照片/原音/视频原件留在本机（已写入 PRD § Storage）。

| 线程 | 归属文件 | 本轮交付 | 不做什么 |
| --- | --- | --- | --- |
| W16（记录日历，records-calendar） | `lib/records/records_screen.dart`、`record_repository.dart` 与测试 | 月历入口、有记录日期标记、按天过滤并与搜索/歌曲筛选组合；仓储按本地日期范围查询，不加表 | 不改分享、播放器内嵌面板、主题与 `main.dart`；不升 schema |
| W17（歌词偏移，lyrics-offset） | `packages/tianlai_music/*` 与测试 | 每首歌持久化歌词偏移，提前/延后/重置，高亮、滚动与点歌词跳转一致 | 不改应用层、歌单与队列行为；不加依赖、不联网 |

线程仍只在自己的 worktree 提交；合并、真机验收与文档由主控负责。下一批（分享媒体真机、陪伴 Agent 契约、同步媒体）等这些合入和用户对陪伴范围的决定。

### 2026-11-16 第七轮派发：陪伴页第一版（W18）

用户确认首版同时交付「问候、记录回顾、找照片」。首版为本地检索版，不接云端模型、不伪造记忆；结果必须能点回原记录/照片。

| 线程 | 归属文件 | 本轮交付 | 不做什么 |
| --- | --- | --- | --- |
| W18（陪伴，companion-v1） | 新建 `lib/companion/*` 与测试；必要的只读仓储查询 | 真实数据问候；关键词＋时间范围记录回顾；按范围/文字找照片；统一结果入口 | 不改 `main.dart`/主题/音乐包/生活页；不做语音、主动通知、形象动画；不上传、不联网 |

主控已完成四项内容入口与独立音乐动作接线，真机验收与后续形象/语音评估仍待完成。

### 2026-11-16 第八轮：全局 UI / 交互打磨（W19，主控直做）

用户确认功能基本跑通后集中打磨 UI 与交互，目标是贴近网易云音乐的层级、字重与留白，并删除长期占据版面的解释性文案。本轮由主控直接改 App 层与 `packages/tianlai_music` 的播放器/歌词，不再新开线程。

| 范围 | 主要改动 | 验证 |
| --- | --- | --- |
| 外壳 | 底部导航 62dp、无指示底、选中提亮；迷你播放条常驻；宽屏 Rail 同步 | widget 测试 + 小米 8 截图 |
| 音乐/播放器 | 首页层级、搜索与歌单行、播放器顶部收敛、歌词距离衰减、双播放条消除 | 音乐包测试 + 真机 |
| 记录 | 详情顶部栏时间/编辑/修订、空正文不占位、补充为空隐藏、转写按真实阶段显示、底部文字动作；列表卡片与内嵌面板去掉重复 AppBar | App 测试 + 真机 |
| 其他页面 | 相册 1:1 网格与照片详情、生活紧凑状态/“记录一餐”/录入面板、陪伴筛选收进菜单、AI 配置/账号同步/来源页删说明 | App 测试 + 真机 |
| 文案 | 删除流程说明与空状态解释；只保留状态、后果与动作标签；首次引导暂未实现 | DESIGN.md「文案边界」 |

App 232 项、音乐包 127 项测试通过，静态分析无问题；`0.2.15+27` debug APK 已在小米 8 覆盖安装并逐页走查。本轮后半段还统一了弹窗取消样式、重排日历底部动作，删除记录详情/编辑器与分享提示里的常驻说明，提亮播放器标题并去掉重复队列入口，并修复金句卡关闭时控制器提前释放造成的红屏（同类问题一并修到“添加链接”）。没有模型 key，转写/润色真实链路仍未验证。下一轮继续：记录详情的真实模型状态、播放器队列/歌单的细节、首启一次性引导，以及上一轮遗留的分享媒体与相册多选真机点验。
