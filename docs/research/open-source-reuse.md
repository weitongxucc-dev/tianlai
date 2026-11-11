# 天籁之声：开源复用候选与组合建议

调研日期：2026-11-11。范围：个人自用 Android 应用的音乐、日记、相册、Agent、语音与同步备份。产品需求以 [PRD](../../PRD.md) 为准；本文是选型建议，没有更改已选供应商或决定端侧技术栈。

后续研究入口：Agent 的持续执行、记忆与运行栈补充比较见[个人 Agent 深度研究 §11](personal-agent-deep-research.md#11-开源候选先检验适配成本)。本页的 nanobot/OpenClaw 为此前候选观察，不是已采用的 Agent 底座；当前 Flutter 工程与已接入依赖以[开发说明](../development.md)和真实工程为准。

## 1. 结论与证据边界

可以复用大量成熟能力。当前最值得验证的组合是：延续现有 Flutter 方向，以 just_audio 做播放、record 做录音、Flutter Quill 做编辑，服务端评估 nanobot；保留已选 MiniMax／DeepSeek 和 Supabase Free。相册的年龄、补充、故事与分享继续由本应用组织，不先引入完整 Immich 系统。

上述是基于职责与技术栈匹配的判断，不是集成工期或成功率保证。没有发现可直接改名就覆盖全部 PRD 的项目。仍需自行实现歌曲／卡片／照片关系、长录音恢复、AI 结果确认、记忆来源与权限、统一视觉、媒体同步和完整恢复。

研究分三轮，每轮五个仓库，共十五个；读取 GitHub 元数据、README、部分 LICENSE、依赖清单与关键源码。没有安装软件、运行构建、下载模型、部署服务、调用模型或接触私人素材。下表“可用能力”来自项目公开说明或所读代码，不是小米 15 验收结果。默认分支的功能也不能直接等同于稳定版发布。

## 2. 按模块选择

“接入成本”为相对工程判断：低指包级接入，中指需业务适配，高指需迁移框架、独立后台或模型环境；不是测量过的工期。

| 板块／候选 | 可以复用什么 | 接入方式、成本与剩余工作 | 许可证与建议 |
| --- | --- | --- | --- |
| 音乐：[just_audio](https://github.com/ryanheise/just_audio) | Flutter 本地／URL 播放、队列、循环、随机、拖动及无缝播放基础 | 包级接入，低至中；仍要做曲库扫描、歌词、持久离线、后台控制、音频焦点与录音协调。README 的缓存源标为实验性，不能直接作为完整下载管理 | 所读 `just_audio/LICENSE` 为 MIT，包含 ExoPlayer Apache 许可说明；Flutter 路线优先候选 |
| 音乐：[Gramophone](https://github.com/FoedusProgramme/Gramophone) | Android 原生 Media3／MediaStore、曲库、LRC／TTML／SRT、逐字歌词、ReplayGain、系统行为参考 | 完整 App 可个人使用；原生路线可改造。并入 Flutter 不是直接导入一个包，成本中至高；远程来源与日记关系另做 | GPL-3.0；原生路线备选，或用于音乐行为核对 |
| 音乐：[Namida](https://github.com/namidaco/namida) | 官方 README 包含丰富曲库、歌词、声音设置、远程来源及离线方向 | 功能很接近需求，但依赖多个作者分支与专用包，且许可限制明显；不选作直接改名的整应用底座 | 当前 `LICENSE` 为自定义 EULA、source available，并非通常开源许可；详见第 4 节 |
| 日记：[Daily You](https://github.com/Demizo/Daily_You) | Flutter 日记、照片、Markdown、回看、离线与导入／备份方向 | 可先作为独立 App 体验；整体 fork 需迁移存储和 UI，成本中。所读介绍不证明已有语音、多媒体追加树、Agent 或本项目同步规则 | GPL-3.0＋第 7 条附加条款；完整日记候选，不默认取代原小桐信箱 |
| 日记编辑：[Flutter Quill](https://github.com/singerdmx/flutter-quill) | 富文本编辑、Delta 内容结构、嵌入扩展基础 | 包级接入，低至中；媒体嵌入、链接预览、原音、补充、修订与导出仍归业务实现，Delta 不是完整长期备份 | MIT；比整合另一套日记后台更容易保留当前数据模型 |
| 相册：[Immich](https://github.com/immich-app/immich) | Flutter 客户端、照片视频时间线、EXIF、重复处理、相册、备份与检索方向 | 是完整客户端＋独立后端，内嵌成本高；不是改成 Supabase 地址就能运行。可后续独立部署作照片服务，年龄与语音补充、模板、成长册仍需开发 | AGPL-3.0；不建议首版整套并入 |
| 录音：[record](https://github.com/llfbandit/record) | Flutter 录音到文件／流、暂停继续、音量反馈与设备选项 | 包级接入，低至中；前台录音、锁屏／中断、片段落盘恢复、小米权限和播放协调须集成验证。取消 API 会删除文件，须在本人确认丢弃之后才调用 | 所读 `record/LICENSE` 为 BSD 三条款文本；优先候选 |
| Agent：[nanobot](https://github.com/HKUDS/nanobot) | Python 运行时、工具、会话、长期记忆、计划任务、持久工作与 SDK | 可独立运行或用 Python SDK 接服务端，接入成本中；应用工具、权限、记忆来源、原件关系与移动端 API 自己适配 | MIT；应用内 Agent 第一验证候选 |
| Agent：[OpenClaw](https://github.com/openclaw/openclaw) | Gateway、会话、工具、技能、消息渠道与设备节点等完整个人助理方向 | 独立使用路径明确；作为本 App 底座要接 Gateway 协议和权限，成本中至高。Android 是伴随节点，必须有运行中的 Gateway，不在 Android 上托管 Gateway | MIT；完整助理备选，非可直接嵌入 Flutter 的组件 |
| 离线数据：[Brick](https://github.com/GetDutchie/brick) | Dart 模型、SQLite 本地访问、Supabase 适配与离线请求队列 | 成本中；所读版本依赖 Supabase `<3.0.0`，需验证与选定 SDK 兼容；默认排除 Auth／Storage，不自动同步媒体或解决业务冲突 | 所读 Supabase 包 LICENSE 标为 MIT；只列候选，不直接宣告选用 |
| 端侧语音：[sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) | ASR、TTS、VAD 等运行框架，Android／Flutter 支持与演示 | 可评估离线识别、断网转写或语音活动检测；成本中。中文模型、包大小、性能和准确率须实测，不能据框架支持推定所有模型适用 | Apache-2.0 代码；具体模型权重另核对。补充现有 MiniMax 方案，非自动替换 |
| 音色回复：[F5-TTS](https://github.com/SWivid/F5-TTS) | 参考声音＋文本的语音生成，CLI／WebUI 等试验入口 | 在电脑或独立服务先做试听；模型环境、延迟、音色与资源成本另测，不默认塞入 APK 或 Supabase 函数 | 代码 MIT；README 标注预训练模型为 CC-BY-NC，具体权重条款另核对；个人非商用试验候选 |
| 歌曲音色：[RVC](https://github.com/RVC-Project/Retrieval-based-Voice-Conversion-WebUI) | 音色转换训练／推理、音高处理和相关分离流程 | 独立电脑／服务试验，成本高；一般需合适素材与训练，不能承诺几秒声音就得到满意演唱。童声音域、伪影和整曲混音待测 | MIT 代码；外部权重与素材另核对 |
| 人声分离：[UVR](https://github.com/Anjok07/ultimatevocalremovergui) | 既有歌曲人声／伴奏分离的桌面工具与模型处理方向 | 可先单独处理试验素材，成本中；变成自动服务还需封装，并核对模型及依赖，不把 GUI 当现成云 API | MIT 代码；当前 README 指向 UVR6 开发公告，新版尚不能当作已发布可用 |
| 独立备份：[restic](https://github.com/restic/restic) | 加密、增量去重、快照、校验与恢复，支持多种远程存储 | 适合电脑／服务端备份导出的完整资料包，成本低至中；不是 Flutter 手机同步 SDK，也不理解卡片／补充关系 | BSD-2-Clause；长期备份候选，不能替代本 App 可读导出与恢复 |

## 3. 建议组合与需要自己负责的部分

### 3.1 优先验证的应用路线

**原小桐信箱 Flutter 工程评估 → just_audio＋录音 record＋编辑 Flutter Quill → 自有日记／相册业务 → Supabase Free → nanobot 服务＋MiniMax／DeepSeek。**

这条路线沿用现有项目语言，优先采用包或清楚的运行时接口。原小桐信箱尚未完成全仓库和构建评估，不把“已有 Flutter”当成已验证可以直接扩展。音乐后台控制需要配套音频服务组件，选择与许可及版本另验证；目前没有取得一个已跑通的组合。

各模块复用边界：

- 播放库负责音频播放；本应用负责歌曲身份、来源、歌词、离线管理及关联记录。
- 编辑器负责编辑；本应用负责卡片、补充、原音、修订与未来可见集合。
- Agent 框架负责模型与工具运行；本应用负责真实资料、访问范围、任务写入、可修正记忆与来源、停止追问、家庭资料隔离。
- 数据包负责本地与远端数据访问；本应用负责媒体原件、冲突、不重复操作、删除和恢复。
- 语音框架负责推理；具体声音素材、效果、成本与本产品使用流程需要独立确认。

### 3.2 两条可选路线

**原生 Android 路线**：评估以 Gramophone 为音乐底座，原生实现记录／相册界面，Agent 仍独立服务。音乐系统行为可利用更多现成实现，但原 Flutter 日记的界面与存储适配量增加。需要真实构建与数据迁移评估后比较，不现在切栈。

**先使用独立工具路线**：Gramophone 听歌、Daily You 记事、OpenClaw 或 nanobot 体验 Agent；后续 Immich 管照片。能较快体验各项能力，但仍是多个应用，不满足统一入口、歌曲关联记录、照片语音与未来回看的完整 PRD，不能把它算作天籁之声交付。

## 4. 三个会改变选择的实际发现

### 4.1 Namida：个人可用不等于可直接改名整合

当前 [LICENSE](https://github.com/namidaco/namida/blob/main/LICENSE)允许一定的个人使用／源码修改，同时列有禁止再分发、改名打包、限制部分代码用途及私有组件等条款；GitHub API 的许可标识也是 `NOASSERTION`。条款对独立再利用并不等同于 MIT／GPL 授权。

因此不把它当作可直接改名为天籁之声的开源工程。如要采用某个单独开放许可的子组件，先核对该组件许可与依赖；整应用复用应先澄清具体授权。所读 `pubspec.yaml` 还含大量作者 Git 分支与自有包，构建和维护成本不能按普通单包估计。

### 4.2 nanobot：有记忆与 SDK，但还缺我们的资料权限层

读取了 [Python SDK](https://github.com/HKUDS/nanobot/blob/main/docs/python-sdk.md)、[记忆文档](https://github.com/HKUDS/nanobot/blob/main/docs/memory.md)与[供应商注册源码](https://github.com/HKUDS/nanobot/blob/main/nanobot/providers/registry.py)。

- SDK 支持调用 Agent 并保留会话；注册源码有 MiniMax 和 DeepSeek 适配，不等于用户实际 Token Plan 的密钥、站点和音频权益已经验证。
- 记忆分层与历史版本可作为基础，但不是本 PRD 每条事实附原卡片、删除联动和资料范围的现成实现。
- `session_key` 不隔离同一个 Agent 工作区的文件、工具或长期记忆，不能用给女儿换一个会话名来实现隐私隔离。
- Dream 自动记忆整理依赖运行中的 Gateway／调度；单独 SDK 实例不会自动启动相同调度。跨天主动跟进需要持续运行环境，不是 Supabase Free 自动赠送能力。

这是优先验证理由及必须补齐的边界，尚不是已批准架构。

### 4.3 Brick：离线队列覆盖范围比完整同步小

读取 [Supabase 仓库实现](https://github.com/GetDutchie/brick/blob/main/packages/brick_offline_first_with_supabase/lib/src/offline_first_with_supabase_repository.dart)及[依赖声明](https://github.com/GetDutchie/brick/blob/main/packages/brick_offline_first_with_supabase/pubspec.yaml)。

- `clientQueue` 默认忽略 `/auth/v1` 和 `/storage/v1`；录音、照片与视频上传仍需独立可靠处理。
- 部分读取路径捕获异常后返回空集合；本产品必须区分“没有记录”和“远端读取失败”，不能沿用默认行为制造空库假象。
- 默认重试状态码包含鉴权／参数类错误，需按错误根因调整；Supabase 依赖范围尚为 `<3.0.0`，必须和实际选用 SDK 做兼容验证。

因此可节省序列化与本地访问工作，但不能宣称已经解决同步、RLS、原件和冲突。

## 5. 个人自用时如何选择许可

本项目不商用，让 GPL／AGPL 项目和明确允许非商业用途的模型更值得考虑，仍需核对各自的复制、修改、署名、再分发及模型条款。以后给女儿安装 APK 时，也要按具体许可处理相应源码与声明要求；“免费送”不能自动免除它们。

Daily You 的 [附加条款](https://github.com/Demizo/Daily_You/blob/master/ADDITIONAL_TERMS.md)要求修改版采用自己的名称和应用 ID、标明修改来源并保留署名。这与 Namida 的改名限制不同，不能只看 GitHub 一枚许可证徽标。

F5-TTS 的代码与预训练权重许可分开；sherpa-onnx、RVC、UVR 也应对实际使用模型逐项核对。开源软件不自动提供免费模型调用、服务器、云盘或可下载歌曲。此处仅作采用范围核查，没有授权上传私人音色或安装远程执行工具。

## 6. 维护与复查记录

以下为 2026-11-11 GitHub API 返回的观察值。`pushed_at` 代表仓库推送活动，不证明稳定版发布日期、默认分支代码质量或 APK 已可构建；采用前固定实际 tag／commit 和依赖。

| 仓库 | 读取分支 | 最近推送（UTC 日期） | 归档状态 |
| --- | --- | --- | --- |
| namidaco/namida | main | 2026-11-08 | 未归档 |
| Demizo/Daily_You | master | 2026-11-11 | 未归档 |
| singerdmx/flutter-quill | master | 2026-09-16 | 未归档 |
| immich-app/immich | main | 2026-11-11 | 未归档 |
| FoedusProgramme/Gramophone | beta | 2026-11-08 | 未归档 |
| ryanheise/just_audio | minor | 2026-06-29 | 未归档 |
| HKUDS/nanobot | main | 2026-11-11 | 未归档 |
| openclaw/openclaw | main | 2026-11-11 | 未归档 |
| GetDutchie/brick | main | 2026-02-27 | 未归档 |
| llfbandit/record | main | 2026-11-10 | 未归档 |
| k2-fsa/sherpa-onnx | master | 2026-11-11 | 未归档 |
| SWivid/F5-TTS | main | 2026-11-03 | 未归档 |
| RVC-Project/Retrieval-based-Voice-Conversion-WebUI | main | 2026-08-04 | 未归档 |
| Anjok07/ultimatevocalremovergui | master | 2026-10-06 | 未归档 |
| restic/restic | master | 2026-11-06 | 未归档 |

UVR README 指向[维护者公告 #2399](https://github.com/Anjok07/ultimatevocalremovergui/issues/2399)：2026-11-09 更新描述 UVR6 仍在开发、计划迁移界面与依赖。按已发布版本验证，不把承诺的新版本能力提前写为可用。

## 7. 下一步应验证的最小组合

此处为建议，尚未执行；不要求现在把十五个项目全部装上。

1. 评估原 Flutter 工程构建和数据保留，再固定 just_audio、record 与编辑器兼容版本。验证实际音乐、锁屏播放、长录音与切换，结果决定能否沿用现工程。
2. 用隔离资料运行 nanobot，验证 MiniMax 主用／DeepSeek 备用、跨天会话、一个应用工具和任务恢复；记忆／访问边界先证明，再接真实日记。
3. Supabase 的本地追加重发、媒体上传失败、两端修订和恢复分别验收；Brick 只在兼容与异常语义达标后采用。
4. 用有权使用的独立素材，在电脑或专用服务分别试 F5-TTS 与 RVC／UVR；满意后再接入产品。成本和目标硬件未确认前不新增常驻付费服务。

本轮完成的是源码与文档级候选筛选。依赖构建成功、目标机效果和实际集成尚无证据；原 PRD 的验收条件继续有效。

## 8. 源码观察定位

各行以仓库所有者为发布者，以同一仓库为同源证据组（independence key）；读取日期均为 2026-11-11。SHA 为所读 README 的 Git blob 标识，不是可运行版本的 commit，也不能替代后续锁定 tag／commit。表中推送日期只用于新鲜度观察。

| 同源仓库 | 所读文件／来源 | Git blob SHA |
| --- | --- | --- |
| namidaco/namida | [README.md](https://github.com/namidaco/namida/blob/main/README.md) | 5dd7b672dde6fd3eb2973f75acf3b029d159aa59 |
| Demizo/Daily_You | [README.md](https://github.com/Demizo/Daily_You/blob/master/README.md) | ad8bbfc4a0e610e2f6d934a60ea70d5489dd37c2 |
| singerdmx/flutter-quill | [README.md](https://github.com/singerdmx/flutter-quill/blob/master/README.md) | 51d2d53333a2fab0197cd4f63316fc25085367fe |
| immich-app/immich | [README.md](https://github.com/immich-app/immich/blob/main/README.md) | 79d6e2d4672a1a0fbf39c3bfe30cdecb30a2dc5a |
| FoedusProgramme/Gramophone | [readme.md](https://github.com/FoedusProgramme/Gramophone/blob/beta/readme.md) | b454439141ab68c24a97f6136fb5f457f5a35e4b |
| ryanheise/just_audio | [just_audio/README.md](https://github.com/ryanheise/just_audio/blob/minor/just_audio/README.md) | a9a48ebafec80e45390805b6f477c7f9a48541bd |
| HKUDS/nanobot | [README.md](https://github.com/HKUDS/nanobot/blob/main/README.md) | 2c5306f51aafde512473f55b3ad0914c6472b46f |
| openclaw/openclaw | [README.md](https://github.com/openclaw/openclaw/blob/main/README.md) | d4a9d8094ad39c2b54ce8a643e4ce499bbd650f2 |
| GetDutchie/brick | [README.md](https://github.com/GetDutchie/brick/blob/main/README.md) | 95a8e83c6babfe0b41421544fdb0c9469c125649 |
| llfbandit/record | [README.md](https://github.com/llfbandit/record/blob/main/README.md) | c2cb48126f5f1d4c6ebf5bed218a044b5605aff1 |
| k2-fsa/sherpa-onnx | [README.md](https://github.com/k2-fsa/sherpa-onnx/blob/master/README.md) | c250f28678e42f958df40c936e40f3e9217ba169 |
| SWivid/F5-TTS | [README.md](https://github.com/SWivid/F5-TTS/blob/main/README.md) | e0903aea55ae3e02c0cfa77407dcf7a49940633d |
| RVC-Project/Retrieval-based-Voice-Conversion-WebUI | [README.md](https://github.com/RVC-Project/Retrieval-based-Voice-Conversion-WebUI/blob/main/README.md) | 80d0652f22891b426df6d817d50b94f514be085b |
| Anjok07/ultimatevocalremovergui | [README.md](https://github.com/Anjok07/ultimatevocalremovergui/blob/master/README.md) | 93746d4b4f06f301257c1ee5045e914fee23c974 |
| restic/restic | [README.md](https://github.com/restic/restic/blob/master/README.md) | 578b865b57456b07ac0a08b6e8896375a0a51d24 |
