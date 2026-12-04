# 天籁之声开发 Issue Backlog

本文件是 GitHub Issues 的本地索引。产品行为仍以 [PRD.md](../PRD.md) 为准，视觉实现以 [DESIGN.md](../DESIGN.md) 为准；本文件只维护执行顺序、依赖和验收入口。Issue 编号与 GitHub Issue 标题中的 `TL-` 编号保持一致。

## 2026-12-03 当前状态口径

用户已确认手机端使用陪伴、记录、相册、生活四个一级内容入口，音乐通过底部中间的独立入口进入。当前代码已接入四项内容导航、独立音乐入口和播放状态分流，导航外壳的真机验收仍待补。视觉目标采用 Blue Hour 晨暮微光，视觉 token、组件和页面重排尚待实现。

状态以当前源码和验证证据为准。历史执行记录保留原版本状态，不能覆盖本节和下表的当前口径。按 PRD 模块逐项整理的完整差距见 [开发说明 §2026-11-20 当前实现与 PRD 差距](development.md#2026-11-20-当前实现与-prd-差距)。

## 2026-11-30 Issue 审计口径

本轮三线程执行基线见[主控基线](development-control-baseline-2026-12-02.md)。UI 设计收口、设备可靠性和 Agent 基础闭环是当前唯一执行范围。

GitHub 上 TL-001 至 TL-012 当前均保持 OPEN；本节把 Issue 状态与当前工作树、测试和设备证据对齐。状态不是 GitHub 标签替代：只有代码、测试、页面/设备证据和剩余限制均已回填，才评估关闭。

| Issue | 当前判断 | 本轮证据与剩余条件 |
| --- | --- | --- |
| TL-001 | Partial | 主题、字体、导航和页面底座已接入；小米 8 的四项导航与中央音乐入口已走通，20 页仍有页型差异，真机与全站返回路径未收口。 |
| TL-002 | Partial | 宿主已覆盖 390×844、空/错/加载、Reduce Motion、48dp 和大字号；小米 8 的 130%／200% 路径与 UI 状态入口通过，IME、TalkBack、安全区和小米 15 完整收据仍待验。 |
| TL-003 | Partial | 音乐包最终 138 项通过；小米 8 已真实导入静音 WAV、播放、暂停和 seek，曲库、队列、播放器和重试入口可用；NAS、文件选择器、后台音频和真实歌曲解码未验。 |
| TL-004 | Partial | 原音、录音草稿、转写、修正、待确认润色和撤权状态已实现；小米 8 已通过短录音、62 秒长录音分片、音频焦点中断和锁屏窗口收据，真实模型／转写服务、来电实际通话和长时间后台仍未验。 |
| TL-005 | Partial | 导入预检、原件、日期、详情、留言和金句卡已实现；Android 15 隔离附件原件和详情回归已通过，小米 8 金句卡 PNG 预览已通过。真实照片／视频系统选择器、系统分享、保存位置和完整视觉仍未验。 |
| TL-006 | Implemented pending evidence | 当前版本定向 29 项通过，覆盖 operationId 幂等、变更载荷拒绝、版本、冲突、tombstone、媒体状态、双安装游标和失败退避；项目级双端服务验收仍待完成。 |
| TL-007 | Partial | Auth/outbox/迁移和部分客户端存在；双端拉取、冲突、账号隔离、RLS 与媒体同步需真实项目验收。 |
| TL-008 | Partial | 第 0 阶段契约和第 1 阶段本地 Agent runtime 已接入陪伴工作台，覆盖持久会话、来源引用、记忆提议／确认、离线本地回答、任务步骤和可恢复任务；飞书、外部写入、真实模型／语音和目标设备验收仍待完成。 |
| TL-009 | Partial | 主文/补充共用照片、视频、链接入口；定向 23 项和 Android 15 隔离附件原件回归通过，小米 8 已验证记录正文不重复和相关导航；照片／视频系统选择器与旧记录媒体编辑的设备收据仍待验。 |
| TL-010 | Implemented pending evidence | 当前目标已按确认设计改为 2×2 健康矩阵；定向 32 项通过，小米 8 已真实显示血压和 200% 字号；Health Connect 真机授权仍待验。 |
| TL-011 | Partial | ZIP 导出、预检、取消和隔离库恢复已有；本地收据覆盖记录关系、媒体、生活、音乐／歌单、音色、成长故事、记忆与会话、旧 schema 和重复恢复，Android 15 隔离安装集成也已通过。第二份真实安装逐项恢复与真机系统保存位置保持未覆盖。 |
| TL-012 | Partial | 故事、排序、章节、对照、成长册和导出基础已有；循环依赖已拆除，小米 8 金句 PNG 预览已通过；PDF/原音包真实保存和跨安装恢复仍待验。 |

本轮仍不关闭任何 Issue；TL-012 的循环依赖和本地相册回归已收口，TL-006／TL-010 的本地证据已回填，小米 8 的基础 UI／音乐／金句 PNG／短录音／长录音／焦点中断／锁屏窗口设备收据已新增，Android 15 模拟器已形成 `ACTION_CREATE_DOCUMENT` PNG 保存收据。小米 8 的照片／视频系统选择器、Health Connect provider、真机系统保存位置和第二份安装恢复保持未覆盖；TL-007 等待真实服务，TL-008 等待模型、飞书连接器和设备证据。

## 执行顺序

| 编号 | 优先级 | 模块 | 目标 | 依赖 | 状态 |
| --- | --- | --- | --- | --- | --- |
| [TL-001](https://github.com/weitongxucc-dev/tianlai/issues/1) | P0 | UI 底座 | Blue Hour 主题、页型、状态、触控目标和四项导航 + 中间音乐入口统一到 DESIGN.md | 无 | Partial · 导航已接入，视觉 token、页型与真机验收待补 |
| [TL-002](https://github.com/weitongxucc-dev/tianlai/issues/2) | P0 | UI 验收 | 建立页面状态、字体放大、Reduce Motion 和真机截图基线 | TL-001 | Partial · 环境与真机待补 |
| [TL-003](https://github.com/weitongxucc-dev/tianlai/issues/3) | P1 | 音乐播放器 | 完成本地音乐页、黑胶播放器、歌词/记录页签、队列与全局悬浮入口 | TL-001 | Partial · 功能已有，目标页型待重排 |
| [TL-004](https://github.com/weitongxucc-dev/tianlai/issues/4) | P1 | 记录与 AI | 把原音、转写、修正、润色和确认做成连续工作流 | TL-001 | Partial · 本地链路已有，视觉与真实模型仍待验 |
| [TL-005](https://github.com/weitongxucc-dev/tianlai/issues/5) | P1 | 小桐相册 | 照片优先的年龄分组、图版页、注释时间线和金句卡预览 | TL-001, TL-002 | Partial · 功能已有，图版页待重排 |
| [TL-006](https://github.com/weitongxucc-dev/tianlai/issues/6) | P1 | 本地同步 | 冻结本地操作、版本、冲突和重试契约，为 Supabase 接入做准备 | TL-004, TL-005 | Implemented · 证据需随新版本更新 |
| [TL-007](https://github.com/weitongxucc-dev/tianlai/issues/7) | P2 | Supabase | 同步文字、关系、权限和状态，支持离线重试与幂等恢复 | TL-006 | Partial · Auth/outbox 已有，媒体同步未纳入首版 |
| [TL-008](https://github.com/weitongxucc-dev/tianlai/issues/8) | P2 | Personal Agent | 接入来源检索、记忆纠正、确认写入和一个可恢复任务 | TL-004, TL-006 | Partial · runtime 基础闭环已完成，真实模型、外部连接器和设备证据待补 |

## 2026-11-29 设计差距与开发安排

本轮对照本地 `0.2.16+28` 工作区（含未提交改动）、[视觉契约](../DESIGN.md)和 [PRD](../PRD.md)。下表记录本次审查发现的待办及关闭条件。小米 15 已验证音乐入口与两侧栏目的触控；已取得该设备测试包内 100%／130%／200% 字号截图，播放器进度拖动通过；小米 8 及 Android 系统字号组合仍待验证。[当前实现与设备验证记录](development.md#2026-11-20-当前实现与-prd-差距)

### 第一批：记录可读、音乐入口和失败恢复

| 执行项 | 范围与复现输入 | 完成时能观察到什么 |
| --- | --- | --- |
| [TL-009](https://github.com/weitongxucc-dev/tianlai/issues/9) 记录摘要与旧记录编辑（P1，关联 TL-004） | 无标题两段文字、纯照片、纯链接、纯原音；编辑已有主文或补充 | 正文首段只出现一次；纯附件展示对应媒体或链接，只有真实录音才显示原音及时长；编辑可添加照片、视频或链接，重启再读仍关联原对象。取消或保存失败时原文、附件与修订关系可核对。依据 PRD J02–J05。 |
| [TL-002](https://github.com/weitongxucc-dev/tianlai/issues/2) 记录大字与导航触控 | 同一条记录在默认、130%、200% 字号下显示；窄屏逐个点击四个内容入口和中央音乐入口 | 默认时日期在页边，两个大字号档切到行内，时间和正文均可读；中央入口两侧保留各自 48dp 触控目标。注明 APK、机型及实际结果，小米 15 与目标小米 8 分别记载。 |
| [TL-001](https://github.com/weitongxucc-dev/tianlai/issues/1) 中央音乐入口 | 未播放、播放中、暂停各从内容页点一次 | 入口使用设计指定的播放记号；播放中可辨认当前歌曲并进入完整播放器；暂停或未播放进入曲库。点击相邻栏目仍打开对应内容页。 |
| [TL-003](https://github.com/weitongxucc-dev/tianlai/issues/3) 播放器与就地重试 | 播放一首本地曲目并切到歌曲记录；制造一次可恢复的初始化失败 | 进度刻度可见且可拖动，歌曲记录按深色 Blue Hour 内页排版；失败时有原因和重试动作，同一次应用运行内恢复后能重新打开音乐，记录仍可用。 |

**第一批实现与本地验证（2026-11-29）**　`0.2.16+28` 工作区已实现按媒体类型展示记录摘要、旧记录及补充添加附件、两档大字号日期布局、中央音乐入口分流、播放器进度刻度及音乐启动就地重试。Flutter 3.41.6 / Dart 3.11.4（Windows）下，应用 `flutter test --no-pub` 255 项、音乐包 127 项通过，两者 `flutter analyze --no-pub` 均通过。记录回归见[附件](../apps/tianlai/test/attachment_store_test.dart)和[列表字号](../apps/tianlai/test/records_calendar_test.dart)。

**小米 15 真机复验（Android 17，TL-001/002/003/009 部分验收）**　确认 APK 包名后使用 `adb install -r` 安装 `app.yanzhen.tianlai.uitest`，启动独立测试 Activity，通过仅转发到该进程的本机端口运行项目 `test_driver/integration_test.dart`。首次跑到「重新读取」时复现 `setState() callback argument returned a Future`。修复回调后覆盖安装，重跑[同一设备用例](../apps/tianlai/integration_test/record_music_navigation_test.dart)，驱动返回 `All tests passed.`。合成两段正文不重复；中央入口两侧记录／相册的触控区域均至少 48×48dp；注入一次启动失败后原地重试成功；导入 60 秒静音 WAV 并真实播放时点入口进播放器，暂停后点入口进曲库。未验证扬声器音质、进度拖动、大字号真机截图或小米 8。

**2026-11-30 TL-009 本地定向收据**　从 `apps/tianlai` 串行运行 `flutter test --no-pub --reporter compact test/attachment_store_test.dart test/record_repository_test.dart test/record_editor_test.dart`，结果为 `+23: All tests passed!`。覆盖纯照片、纯链接和纯原音摘要，原件 SHA-256，主记录与补充的媒体关系，草稿关闭后重开，原件缺失时保留草稿并在恢复原件后重试，重复保存幂等，旧补充新增链接，以及编辑原文后原音仍可回听。主记录与补充的照片／视频选择器路径有统一入口，但本机测试未调用 Android 系统选择器，目标设备仍待验。

通过用例的 `uitest` APK SHA-256：`0e8fac04ec3388af7935c2cf65ee767ce9104bcde712a3212e903ed066b7f154`。同一修复后的 daily debug APK 已重建但未安装，SHA-256：`e03a19048b7842d49a16aa8cb84a25794fa544a0963a8e909eaae0a536e2a94b`；App 静态分析复验通过。

**补验与当前界面证据**　扩展同一用例后，小米 15 渲染的 130%／200% 记录日期均移到正文上方；60 秒静音曲目暂停后做真实手势拖动，底层位置落在 25–45 秒，驱动返回 `All tests passed.`。本轮没有修改系统设置。见[9 张当前画面、测试包指纹与适用边界](../output/development/design-review-2026-11-29/README.md)。

### 第二批：页面按设计重排

| 执行项 | 完成时能观察到什么 |
| --- | --- |
| [TL-005](https://github.com/weitongxucc-dev/tianlai/issues/5) 相册图版与金句预览 | 用横幅和竖幅照片走查列表与详情；日期和图注在照片下方可读，图像不被渐变文字层遮盖。通过底部选择面板或行内选项更换模板、比例，预览与导出的比例一致，原图保持完整。 |
| [TL-010](https://github.com/weitongxucc-dev/tianlai/issues/10) 生活页附录表格（P1） | 体重、步数、血压按行展示，数值等宽右对齐，单位和来源可辨。用含时间与来源的血压记录及缺失值测试，放大字体后仍能查看完整信息并进入编辑。 |
| [TL-001](https://github.com/weitongxucc-dev/tianlai/issues/1) 陪伴便笺页 | 首页用细线和署名组织问候，时间范围改用底部选择或行内展开。空资料和有资料两种情况下都能识别下一步；记录和照片检索结果可打开原件。首版继续使用本地问候与检索。 |

### 完整产品目标：单独验收

| 执行项 | 顺序与关闭条件 |
| --- | --- |
| [TL-011](https://github.com/weitongxucc-dev/tianlai/issues/11) 完整备份与换机恢复（P1） | 可与页面工作并行。先列清记录及关系、媒体、生活资料、音乐与按选择导出的音色等覆盖范围，再在另一安装上恢复并逐项核对。预检能报告损坏和缺失；旧版包仍可读取；音乐原件与仅导出引用两种模式分别验收，普通备份排除凭据。依据 PRD §13.4。 |
| [TL-012](https://github.com/weitongxucc-dev/tianlai/issues/12) 成长故事、对照和成长册（P2） | 先验证照片与故事、事件、日记的关系以及解散故事保留原件，再验证跨年龄对照、成长册排序、重开编辑、PDF 导出及原音资料包。依据 PRD A04–A09；金句图片导出单独在 TL-005 验收。 |
| [TL-007](https://github.com/weitongxucc-dev/tianlai/issues/7) 双向结构化同步 | 接续已有 Auth 和 outbox，验证第二端拉取、离线编辑冲突和账号切换隔离；媒体原件覆盖范围另行记录。换机备份有独立验收。 |
| [TL-008](https://github.com/weitongxucc-dev/tianlai/issues/8) 连续会话、记忆与语音回复 | 先解除正式运行时阻塞，以跨天继续同一话题、来源撤回、任务重启恢复验证文字会话；再将真实回复接入选定音色，验证打断、重听和合成失败时仍可读到原文。单独的音色试听不计入此项。 |

接手时先读对应 Issue 的最新证据。完成单项后，在同一 Issue 勾选验收项、回填实现提交和验证入口，并注明仍未覆盖的设备。

## 通用完成标准

- 代码、测试、fixture 和截图使用同一版本号；未验证的设备、网络、模型和供应商能力单独标记。
- 本地原音、照片、视频、导出包和数据库使用合成或隔离资料；fixture 不包含个人媒体、API Key 或真实聊天。
- 每个功能必须覆盖正常、空、加载、失败、权限拒绝和恢复路径；页面 Issue 还需覆盖系统字体放大和 Reduce Motion。
- Issue 完成前更新对应验证文档，并把实际命令、结果、环境和限制写入 Issue 评论或验证摘要。

## 依赖关系

```text
TL-001 ──┬── TL-002 ──┬── TL-005
         ├── TL-003   └── TL-006 ──┬── TL-007
         └── TL-004                  └── TL-008
```

GitHub Issues 是执行入口；本索引用于在代码审查、线程交接和版本发布前检查是否遗漏依赖或验收证据。
