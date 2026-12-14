# 天籁之声个人 Agent 深度研究

> 2026-12-14 更新见 [能力审计、开源体系与运行方案](agent-capabilities-20261214/README.md)。下文历史 G01–G15 编排仅供追溯，当前按 [PRD](../../PRD.md) 第 9.6 节 G01–G14 对齐，技能为 G13，设备扩展为 G14。

## 2026-12-12 补充 · 手机资料的授权粒度

[Today 产品介绍](https://play.google.com/store/apps/details?id=ai.today.android.app)把可管理的设备与服务访问和持续任务结合。[灵光产品介绍](https://apps.apple.com/cn/app/id6751496092)强调授权可撤回、任务进度可见。这些介绍支持按来源管理能力的方向，无法证明产品能够完整读取其他应用的聊天历史。

天籁之声本轮按以下范围验证。

- 联系人通过 [Android 联系人选择器](https://developer.android.com/guide/components/intents-common#Contacts)每次选一人，只取显示名。无需常驻通讯录权限。使用电话条目选择器时，无号码的联系人可能不会出现。
- [READ_SMS](https://developer.android.com/reference/android/Manifest.permission#READ_SMS) 受安装程序和系统限制。个人安装版只在主动搜索时检查最近 7 天内最新 50 条收件箱短信。若计划上架，须先复核 [Google Play 短信权限规则](https://support.google.com/googleplay/android-developer/answer/10208820)和分发版本清单。
- [通知使用权](https://developer.android.com/reference/android/service/notification/NotificationListenerService)能让系统向应用提供通知内容。应用不记录通知流，主动搜索时只查询仍活跃的通知。消息撤回、通知折叠、敏感字段隐藏等均会影响结果。
- 短信与通知先在设备上过滤疑似验证码等敏感内容，再预览最多 5 条。规则可能误判或漏判，用户逐条核对并决定是否放入草稿。引用随对话发送后受会话保存、模型处理和已启用的同步设置影响。系统撤权仅影响后续读取。

研究日期：2026-11-11。面向后续开发安排；本文是研究建议，不是新增产品规则、框架选型决定或功能验收报告。需求权威为 [PRD v1.1](../../PRD.md) 第 9–10、13–17 节；当前交互依据为 [新版 Agent 原型说明](../../designs/tianlai-v2/AGENT.md)。

## 1. 结论与证据边界

天籁之声要实现的是一个持续了解本人、能够跟进并交付事情的个人 Agent。建议保留主对话、任务与成果、可纠正记忆三条互相连接的使用路径，同时建设资料权限、持久任务和工具执行。只把历史记录塞进提示词，或每天生成一句关怀，都不足以覆盖 G01–G15。

建议下一步先交付一条真实纵向场景：真实原音／记录／选图 → 授权内检索 → 记忆纠错 → 约定次日跟进 → 一次公开资料研究 → 关闭 App 后继续 → 重连回原会话 → 可追溯成果 → 本人确认归档／导出。浏览器、设备和技能仍是后续完整目标，不能以首条场景替代。

三项优先判断：

1. **连续性由持久数据与任务执行共同提供。** 模型负责理解、提取、规划、表达；资料权威、权限、时间、重试和结果归属由应用与服务端维护。
2. **后台能力需要实际执行环境。** Supabase 可承担状态与队列；其托管 Edge Functions 有时长、CPU 和内存上限，不能直接当作无限运行的个人电脑。[S01][S02][S03]
3. **先按实际用量验证模型与语音预算。** MiniMax M Plan FAQ 建议生产环境使用按量付费；这不是“一律禁止后台 Agent”的证据。主用方向保持 PRD 的 MiniMax，具体权益和部署方式须在账户与真实任务中验证。[M01][M02]

本轮证据分层如下，以下章节沿用这些标记：

| 层次 | 本轮取得的证据 | 不能据此声称 |
| --- | --- | --- |
| 官方说明 | Today、Grok Bot、OpenAI dots、Meta Muse 官网与帮助文档；供应商定价；Android、Supabase 官方资料 | 本人账号已经开放、境内可达、任务成功率或数据安全已验收 |
| 公开 UI 操作 | Today 展示页与登录边界；Muse 设计文章与登录页；Grok 发布页、dots 帮助页 | 已登录产品、创建真实任务或跑过其后台 |
| 本地交互实查 | 新版原型中整理任务、稿件编辑入口、记忆纠错、对象话题及“体验隔天” | 已接入模型、麦克风、云调度、短信、系统通知 |
| 源仓库核对 | 开源候选 README／许可证与 GitHub API 的提交、发布快照 | 已安装、适配成功、开源组件达到本产品验收标准 |
| 尚无结果 | 小米 15、真实 API、真实音色、跨天后台、端云恢复与长期备份 | 本文没有这些能力的完成声明 |

本研究仅写本报告及 [取证目录](../../output/research-agent-deep/2026-11-11/EVIDENCE.md)，未修改应用、原型、PRD、工程规则，也未开通服务、部署或向第三方发送消息。OpenMausBot 补充研究已获用户授权向本项目主控交接；项目其他线程的开发与仓库操作不属于本研究的完成声明。

## 2. 四个参考产品：借鉴持续做事的结构

### 2.1 Today：主要产品参照

官方把记忆、主动帮助、任务执行、连接器、云电脑、跨设备控制和社区技能放在同一产品中。下载页现列桌面与移动入口，包括 Android Play Store；入口存在不证明本人的小米设备已能安装或稳定使用。[P01][P02]

本轮在公开展示中查看任务、记忆等内容，并跟到登录页，没有登录或交办真实工作。证据见 [首页](../../output/research-agent-deep/2026-11-11/today-home.png)、[任务](../../output/research-agent-deep/2026-11-11/today-tasks.png)、[记忆](../../output/research-agent-deep/2026-11-11/today-memories.png)、[登录边界](../../output/research-agent-deep/2026-11-11/today-login-boundary.png)。

**对本产品的建议：** 首页显示少量有来源的可继续事项；主对话可以接回任务和成果；记忆可以查看、纠正与停用。交流内容覆盖工作、兴趣、生活与目标，不把声音陪伴统一写成思念叙事。Today 声称的健康、设备与连接器能力，只作为研究目标；本产品每个来源仍需独立接入和授权。

### 2.2 Grok Bot：后台工作与实际交付

这里研究的是 Grok Bot，不是普通 Grok 聊天应用。发布页标注 2026-08-11；当前 FAQ 描述持续云电脑、跨设备消息、后台工作、角色记忆和多 Bot 协作，并列出桌面及移动伴随端。发布时的平台信息不能直接覆盖当前 FAQ。[P03][P04]

本轮实际打开发布页并留存 [截图](../../output/research-agent-deep/2026-11-11/grok-bot-public.png)，未登录执行。官方所说“工作落在实际工具中”很适合作为天籁的验收方向：说“建好了”应对应真实记录 ID，说“研究好了”应对应来源与成果。[P03]

**对本产品的建议：** 任务动态显示已发生步骤、等待决定与结果；继续聊天不应丢失原任务。不要一开始复制多人、多 Bot 的组织结构。FAQ 明说多个 Bot 共用用户的云电脑，不能把不同 Bot 当安全隔离；本产品的资料隔离应依靠实际权限和执行环境。[P04]

### 2.3 OpenAI dots：同一 Agent 跨对话与渠道持续工作

官方当前文档将 dots 放在 ChatGPT 中：可从移动 App、桌面 App、桌面浏览器联系同一个 dot，移动网页不支持；通话结束后已交办工作可以继续。记忆、任务和渠道关联是产品能力说明，不是供其他 App 直接复制的一套免费后端。[P05]

本轮打开 [公开帮助页](../../output/research-agent-deep/2026-11-11/dots-public.png)，未创建 dot。账户资格、地区与渠道开放条件应在实际账号内核对，不用“官网有入口”代替。官方文档说明联系渠道改变不应重置同一个 Agent 的上下文，但跨私密会话共享仍需相应授权。[P05]

**对本产品的建议：** 主会话、对象话题、任务、成果以稳定标识关联，重连回到原上下文；“周末再问”是持久安排，不是回复中写一句承诺。模型工作记忆与原始档案分开，停用记忆和删除原始资料采用不同操作。具体任务恢复规则仍以本项目 PRD §9.6 为准。

### 2.4 Meta Muse：让状态、权限和成果可见

官方设计文章展示持续聊天、多任务、Activity、目标进度、记忆和动作批准等设计。Meta 发布页当前同时展示发布／更新日期，并写明美国的 iOS、Android 与网页推出范围；不能沿用交接摘要中的“Android 仅为未来计划”。[P06][P07]

本轮阅读设计文章，沿“试试 Muse”到手机号／邮箱登录边界，未填资料。见 [设计文章长图](../../output/research-agent-deep/2026-11-11/muse-design-public.png) 和 [登录页](../../output/research-agent-deep/2026-11-11/muse-login-boundary.png)。文章中的控件是公开设计素材，不是本人的账户实测。

**对本产品的建议：** 对话中的任务气泡连接详细动态；等待本人时展示具体对象、动作和后果；成果独立打开、编辑、下载，并可返回任务和来源。声音形象与交谈方式不改变真实身份：熟悉音色不能冒充小桐本人回应，也不能把 AI 推断写成她的真实经历。

### 2.5 综合取舍

| 要解决的使用问题 | 建议吸收的机制 | 本产品需要自行落实 |
| --- | --- | --- |
| 每天重新介绍自己 | 持续主对话、可管理记忆、可继续话题 | 来源、有效时间、冲突纠错、停止追问 |
| 离开后事情就停了 | 后台任务、动态、完成回原会话 | 持久执行、失败恢复、延迟说明、通知送达 |
| 只得到一段建议 | 对象操作、文件成果、可回看交付 | 真工具、真实对象、幂等与未知结果核对 |
| 不知道它读了什么 | 记忆／来源与权限入口 | App 内逐条排除、供应商处理范围、撤回传播 |
| 被审批打断 | 在具体动作前给出明确决定 | 识别已有授权；不重复询问已授权可逆操作 |
| 入口多但能力虚 | 由一条真实流程逐步扩展 | G01–G15 映射及各阶段可观察验收 |

以上是研究归纳，不是宣称四家底层实现相同，亦不意味着复制它们的 UI 就能得到相应执行能力。

## 3. 新版原型实查与开发缺口

实查入口为 `http://127.0.0.1:4312/tianlai-v2/app.html#agent`，本机 Chromium。截图时间为 2026-11-11；画面中的“11 月 12 日”是点击“体验隔天”后的脚本日期，并非真实跨天运行。

| 实际操作 | 观察到的结果 | 判断 |
| --- | --- | --- |
| 主对话选择整理月记录 → 打开任务 | 可进入等待本人、选择整理方式、补要求、开始与完成后的整理稿 | 交办到成果的路径已能演示 |
| 打开整理稿 | 有标题／正文编辑入口、3 条来源及下载入口 | 本轮未执行 Markdown 实际下载，不能当作导出验收 |
| 在“记忆与来源”修改周末理解 | 保存为“这周末先休息，暂时不安排去公园。” | 可展示本人纠错 |
| 在对象话题继续聊周末 | 引用修正内容，尾部仍出现固定“安静走走”话术 | 是脚本绑定；不能证明模型会处理语义冲突 |
| 点击“体验隔天”并回主会话 | 显示隔天日期，保留整理稿和补充要求，引用修正记忆继续问 | 连续性设计可见；云调度与真实记忆未验证 |

见 [入口](../../output/research-agent-deep/2026-11-11/tianlai-agent-entry.png)、[整理稿](../../output/research-agent-deep/2026-11-11/tianlai-artifact.png)、[纠错](../../output/research-agent-deep/2026-11-11/tianlai-memory-corrected.png)、[隔天演示](../../output/research-agent-deep/2026-11-11/tianlai-next-day.png)。

原型说明另记载 18 项维护者检查，含暂停刷新恢复与 Markdown 下载。本轮没有重跑这些项目，引用时仅作为维护者记录。原型明示“交互演示·未接入 AI”；关闭页面没有云工作进程，语音也没有打开真实麦克风。应在保留这些清晰路径的基础上接真实能力，不把演示计时器继续包装成后台任务。

开发前最需要补的不是更多假按钮，而是：真实资料的权限过滤和来源跳转；记忆撤回对排队／执行中任务的影响；持久调度和动作收据；真实文件交付；音频、断网、系统后台与通知链路。

## 4. G01–G15 责任与验收映射

本表解释怎样覆盖现有需求，不另定义产品范围。“模型”包括主备模型与专项音频服务，不表示单个文本模型承担全部能力。

| ID | 界面／交互职责 | 模型职责 | 必须持久保存 | 执行环境与真实验收 |
| --- | --- | --- | --- | --- |
| G01 | 查看、改、停用、删除并回来源 | 提取人物、偏好、项目、承诺候选 | 内容、来源、版本、时间、可用状态 | 更改后新会话能按新理解回答；来源可打开 |
| G02 | 标识事实、判断、待确认与冲突 | 识别不确定和矛盾，提出确认问题 | 本人确认、有效时间、替代关系 | 新事实覆盖当前使用，旧事实仍有历史而不冒充现在 |
| G03 | 主会话和对象话题可继续 | 压缩、检索并接续内容 | 消息、摘要引用、已问／已答／暂缓／停止状态 | 长对话压缩后可回原文；重连、跨天不重问背景 |
| G04 | 区分停用记忆和删除原资料 | 生成时使用过滤后的上下文 | 撤回标记、派生依赖、权限版本 | 排队与重试也不重新带入已排除内容 |
| G05 | 显示跟进原因和依据 | 选择一个有根据的问题，允许不提问 | 来源变化、候选原因、发送／抑制记录 | 新资料或约定时间能真实触发；无依据不编情绪 |
| G06 | 现在不聊、约时再问、以后别问 | 理解时间、对象与停止意图 | 话题状态、日程、时区、安静时段 | 暂缓不变永久删除；停止后无主动追问；手动可聊 |
| G07 | 搜索结果回命中位置 | 相关性、语义检索与有据回答 | 对象索引、片段位置、权限 | 本地／云权限一致；模型不可用仍有关键词搜索 |
| G08 | 整理预览、编辑与确认保存 | 主题归纳、标签／故事草稿 | 原文／原音关系、来源、草稿版本 | 不把助手提问写成用户经历；保存后关系正确 |
| G09 | 研究过程、引用、访问时间、结果 | 搜索计划、来源比较、结论与局限 | 搜索与读取记录、来源摘录、成果 | 真实联网读正文；外部内容不能成为工具指令 |
| G10 | 目标、步骤、一次／周期、暂停取消 | 拆解并识别需要本人判断处 | 待办、承诺、调度、执行批次 | App 关闭后到期运行；迟到如实标记 |
| G11 | 具体对象、动作结果、撤销 | 选择工具及合法参数 | 请求标识、对象版本、动作收据 | 真实建卡／追加／播放／导出；重复触发不重复写 |
| G12 | 接入范围、覆盖、断开及错误 | 按任务决定是否使用已有授权来源 | 授权范围、凭据引用、同步游标 | 真机／真服务接入；断开停止新访问；读写分开 |
| G13 | 文件任务动态、取消、恢复与下载 | 文件理解、多步规划与结果生成 | 文件校验、步骤、检查点、产物 | 关 App、杀 worker、断网后可恢复；下载文件可打开 |
| G14 | 隔离环境、可见执行与终止 | 网页／代码／设备工具规划 | 环境标识、范围、工具事件、结果 | 选定受控场景实际跑通；云电脑不代表手机解锁 |
| G15 | 技能来源、版本、工具范围与渠道设置 | 按已验证流程执行，识别超范围 | 技能版本、允许工具、渠道与动作授权 | 新技能不继承全部私密资料；发送权限独立验证 |

## 5. 连续记忆：资料、理解、话题和日程各有归属

建议把“记得我”拆为四类业务对象，而不是一张不断增长的聊天摘要：

| 对象 | 负责内容 | 不应承担的职责 |
| --- | --- | --- |
| 原始资料 | 录音、转写、日记、照片及后补内容、来源定位与版本 | 不被摘要或向量替代，不由模型直接覆写 |
| 记忆条目 | 事实／推断／待确认、适用时间、来源、本人纠正、使用状态 | 不自动变成正式日记、未来访问授权或当前阅读权 |
| 话题 | 已问、回答、暂缓、停止，关联人物／项目／来源 | “以后别问”不等于删掉原日记，也不等于取消无关任务 |
| 任务与日程 | 承诺做什么、何时运行、步骤与交付 | 对话中提到“明天”不代表日程已真实创建 |

实现建议：记忆至少关联来源对象及版本、事实类型、有效期、创建／修正时间、本人确认和替代关系。具体字段命名交给实现；本研究不新增共享数据库契约。长对话摘要也应保存来源引用与权限版本，可重新生成，不能成为无法追溯的权威档案。

检索顺序建议为：当前本人纠正 → 与当前任务相关且仍有效的明确事实 → 原资料片段 → 明确标记的推断／待确认。冲突不能仅靠相似度分数解决；例如“周末去公园”被纠正为“暂不安排”后，后者应约束当前回复，也应撤销依赖前者的待确认安排。

主动跟进由资料变化、本人约定与话题状态驱动。先确定“为什么现在值得问”，再生成措辞。执行 PRD 的默认：未开启主动交流前仅 App 内建议；非任务主动通知每日最多一次、安静时段默认 22:00–09:00；明确提醒按自身日程处理。没有合适内容允许不发。

## 6. 权限：未来可见、AI 参考和现在阅读分别判断

按 2026-11-11 最新 PRD，接入 AI 后 Agent 可参考 App 内资料，本人可逐条排除；只发送当前任务相关内容给已启用的模型。正式内容默认留给小桐，可逐条私密。**留给小桐的标记不立即授予她当前阅读权。**

| 判断 | 决定的问题 | 示例 |
| --- | --- | --- |
| 未来可见 | 是否进入留给小桐的内容集合 | 留给她的日记仍可排除 AI |
| AI 参考 | 当前任务能否把此内容交给已启用模型 | 本人的私密日记可允许 AI 整理，但仍不开放给其他阅读者 |
| 当前实际阅读权 | 当前账户／角色现在能读取哪些对象与原件 | 女儿的访问须按实际关系和开放规则校验，不能借 Agent 越权 |

本地读取、云端同步、模型处理、正式归档、未来可见仍按来源分别管理。App 内已授权资料不应在每次可逆整理前重复询问；接短信、通知、别的 App、新渠道、对外发送、付费服务则不能从此默认授权推导。

撤回建议采用以下可验证流程：

1. 权限变更立即更新服务端有效范围；后续检索先过滤再取正文，避免只在最终回答中隐藏。
2. 索引、摘要、记忆与成果保存来源依赖。排除某条资料时，停用或重算依赖它的 AI 上下文；不悄悄删除原日记。
3. 排队任务运行前、长任务取下一段资料前、写入／发布成果前重新校验。输入快照用于追溯，不是永不过期的阅读许可。
4. 运行中撤回时阻止后续读取和外部动作，撤销临时访问；已发出的模型请求不能承诺被瞬时收回。已有回复／成果标识历史来源，按本人选择清除或重算。
5. 已下载、已外发或已被外部服务接收的副本不能承诺远程消失。供应商删除与保留策略需独立核实。

正式记录、记忆、工具权限与音色授权都须有明确负责模块。模型提出动作不构成授权；数据库行权限、私有对象访问、下载接口和工具执行使用同一有效访问关系。

## 7. 推荐实现结构与生命周期

这是候选职责分配，不决定 Flutter 或 Kotlin，也不授权新增收费基础设施。

```mermaid
flowchart LR
  App["Android：录音、离线资料、交互与设备权限"] --> API["API：身份、资料范围、预算与动作校验"]
  API --> State["Postgres／私有 Storage：对象、任务、收据与成果"]
  API --> Queue["持久队列／到期调度"]
  Queue --> Worker["可恢复 worker：分段执行与工具调用"]
  Worker --> State
  Worker --> Models["已启用的 MiniMax／DeepSeek／专项语音"]
  Worker --> Tools["受控研究、文件、后续浏览器及设备工具"]
  State --> App
```

### 7.1 端与云的实际职责

Android 保存本地原件与待同步操作，负责录音、播放、文件选择、权限和恢复入口。原 Flutter 工程是候选复用，PRD 尚未确定框架；应先以录音／媒体后台、分享接收、文件权限与 Supabase 适配做小样比较，再决定原工程桥接或原生实现。本轮没有评估其工程可复用率。

API 接入层负责身份、资料过滤、输入校验、预算和操作授权；客户端不持模型密钥或管理密钥。worker 取得最小任务范围并保存步骤状态；对外工具不拿一把能够随意读取所有对象的通用钥匙。研究结果中的网页、邮件与文件都按不可信内容处理。

先验证短任务分段＋异步服务＋可恢复队列能覆盖多少；G14 的浏览器／代码任务再使用单独隔离环境。需要持续进程时，比较本人已有常开设备和托管 worker：前者不新增服务器月租，但关机、家庭网络与维护影响可靠性；后者需要核实地区、费用、备份、凭据和运行保障。本报告不编造免费全天方案或服务器报价。

### 7.2 沿用八个任务状态

任务状态只使用 PRD §9.6：**待执行、执行中、等待本人、暂停、成功、部分完成、失败、已取消**。图执行器的内部步骤状态映射到它们，不另立产品状态。

“未知是否写成功”是某个工具动作的结果状态，应显示在任务动态并先查询原操作，不能假装失败后重新发起。建议每次任务、步骤与写动作保留稳定标识，收据关联原任务和目标对象；worker 重启或模型切换从已完成步骤后继续。

| 场景 | 建议行为与验收重点 |
| --- | --- |
| 网络超时、没有收到写入回包 | 按原请求标识查询；确认未执行且允许重试时才复用原标识继续 |
| worker 中断后重新领取 | 检查租约／步骤版本，恢复检查点；同一外部写入不再次发生 |
| 本人补充要求 | 绑定原任务并记录版本，区分已完成成果和待执行步骤；不悄悄另建重复任务 |
| 暂停与恢复 | 在安全步骤边界停止领取后续动作，显示已发生内容；恢复前复核资料与预算 |
| 取消与权限撤回 | 阻止后续动作，保留真实已发生结果和可逆撤销入口；不声称能收回已发送内容 |
| 临时模型故障 | 在 PRD 已授权范围内有限切换；鉴权、参数、权限错误不靠切换掩盖 |
| 到期时手机不在线 | 云端可做的任务继续，手机侧动作明确等待设备；重连回原会话，不补标准时 |
| 费用达到上限 | 停止新增付费 AI 工作并解释，基础听歌／记录仍可使用 |

完成判据是持久对象、文件、变更收据或可核实的信息。数据库提交完成不能直接代表用户已收到通知；模型生成一段“完成了”更不能作为动作成功记录。

## 8. 手机来源与后台：首台小米 15 必须实证

| 能力 | 官方证据与可采用路径 | 本项目验证要求 |
| --- | --- | --- |
| 选图／选文件 | Android Photo Picker 提供选定媒体访问，长期访问按相应 URI 授权处理。[A01] | 选取、进程重启、权限撤回、原件复制与来源关系；权限失效不能误删原件 |
| 短信 | READ_SMS 属危险且硬限制权限，受安装器白名单约束。[A02] | 记录安装方式、系统版本与实际授权／读取结果；自装 APK 不等于绕过限制 |
| 通知 | NotificationListenerService 是独立通知访问能力。[A03] | 只承诺实际收到的字段与时间覆盖；旧历史、脱敏正文和被屏蔽通知不能补造 |
| 后台工作 | WorkManager 长任务可结合前台服务；Android 16 长 worker 仍涉及 JobScheduler 配额。[A04] | 熄屏、断网、重启、清后台、省电模式及持续时间分别测量；不承诺准点 |
| 录音 | 后台启动前台服务及 while-in-use 麦克风权限有约束。[A05] | 从可见录音开始验证前台服务、暂停与恢复；不承诺 App 关闭后自动开麦 |
| 推送 | FCM 对 Google Play services 有依赖；小米文档说明通知栏消息可不启动应用即弹出，自启动需本人设置。[A06][A07][A08] | 查本机 Google 环境与厂商推送接入条件，实测境内外送达；通知到达不代表任意后台代码已执行 |
| 跨应用操作 | PRD 要求独立、逐任务、可观察且可终止 | 待具体工具与目标 App 确定后验证；不默认开辅助功能或读取其全部内容 |

第一批使用 App 自身资料、系统分享与选定媒体。短信、通知仍保留完整目标；系统限制若无法解决，应给出具体替代流程和丢失能力，提交评审，不静默删需求。

本轮没有小米 15 设备、Android／HyperOS 版本和 APK 安装结果，不能给出送达率、后台存活时长或可读短信覆盖率。

## 9. 模型、语音与费用

### 9.1 MiniMax 主用方向

M Plan 当前 FAQ 定位个人开发者交互使用，并建议生产用按量付费。本轮未找到足以支持“一律禁止独立后台 Agent”的现行条款。套餐权益、模型额度和语音／MCP 权益仍需按本人站点、账户和密钥核对；不能把套餐月费当后台无限预算。[M02]

中国站按量页本轮读取的价格如下。文本单位为人民币／百万 tokens；语音的“字符”不是同样的 token 单位。[M01]

| 项目 | 价格／计费口径 |
| --- | --- |
| MiniMax-M3.1-Flash | 输入 ¥1；输出 ¥4；缓存读 ¥0.10 |
| MiniMax-M3 标准，单次输入 ≤512k | 输入 ¥2.10；输出 ¥8.40；缓存读 ¥0.42 |
| MiniMax-M3 标准，单次输入 >512k | 输入 ¥4.20；输出 ¥16.80；缓存读 ¥0.84 |
| Speech-to-Text | ¥2.50／音频小时 |
| speech-2.8-turbo／hd | ¥2／¥3.50，每万计费字符；一个汉字计 2 字符，标点等另计 |
| 快速复刻／音色设计 | ¥9.90／音色，首次用于合成计入；试听另计 |

M3 优先层级更贵，本报告算例采用标准层级。[M01] 交接摘要指向的文本迁移 URL 在最终核对时返回 404，不能据此决定接口协议。实施时核对 SDK、模型、端点和所用密钥，完成一次真实调用，不把旧兼容示例直接写进工程。

语音验收应拆开：真实录音完整性 → ASR 中文／人名识别 → 文本答复 → 获授权的音色 TTS → 播放／打断。流式返回文本与实时音频输入是不同能力。PRD 中的 ASR 接口时长、文件大小和流式输入说明须在实际所用接口重新核对；本轮未调用，不把定价页的语音描述当已实现的全双工链路。

### 9.2 DeepSeek 备用：按最终正文重核

**交接摘要中的低价表和旧模型迁移日期未被当前正文支持，不能用于预算。** 最终 web 读取与直接下载 HTML 一致：当前文档推荐模型名 `deepseek-flash`，版本为 DeepSeek-V4.1-Flash-1017；另有 `deepseek-v4-pro`。旧 `deepseek-v4-flash` 等名按当前 Flash 路由。备用的实际效果与 MiniMax 工具参数适配未测。[D01]

| 模型 | 缓存命中输入：空闲／高峰 | 未命中输入：空闲／高峰 | 输出：空闲／高峰 |
| --- | --- | --- | --- |
| deepseek-flash | ¥0.02／¥0.04 | ¥1／¥2 | ¥4／¥8 |
| deepseek-v4-pro | ¥0.15／¥0.30 | ¥4.50／¥9 | ¥13.50／¥27 |

以上均每百万 tokens。高峰按北京时间工作日 09:00–12:00、14:00–18:00，法定节假日除外；其余为空闲。Search 和 Fetch 各 ¥5／千次成功请求，是独立计费 API。文本备用不等于已具备 ASR、音色克隆或 TTS 替代；当前 Flash 文档列有图像理解，也不能据此宣称本产品已接图片链路。[D01]

### 9.3 可复算的月度情景

以下是**假设负载**，不是实测账单、性能预测或用户承诺。按 30 天，输入包含检索、多步执行与失败重试；未预支缓存折扣。M3 所有单次请求须落在 ≤512k 档位。

| 负载 | 每日输入／输出 | 月输入／输出 | MiniMax Flash | M3 标准 | DeepSeek Flash 空闲／高峰 |
| --- | --- | --- | --- | --- | --- |
| 轻 | 20k／5k | 0.6M／0.15M | ¥1.20 | ¥2.52 | ¥1.20／¥2.40 |
| 中 | 100k／20k | 3M／0.6M | ¥5.40 | ¥11.34 | ¥5.40／¥10.80 |
| 重 | 500k／100k | 15M／3M | ¥27 | ¥56.70 | ¥27／¥54 |

公式：月输入 ÷ 1,000,000 × 输入单价 ＋ 月输出 ÷ 1,000,000 × 输出单价。混合时段和真实缓存命中率应按账单分项计算。[M01][D01]

音频单列：每月识别 10 小时按上述单价为 ¥25；朗读 30 万汉字至少 60 万计费字符，turbo 约 ¥120、hd 约 ¥210，尚未加标点、空格等。声音可能比日常文本贵，应优先采用本人选择的朗读范围，而非每段文字默认全部合成。[M01]

完整计算见 [cost-calculations.json](../../output/research-agent-deep/2026-11-11/cost-calculations.json)。这些算例还不含套餐固定费、音色首次使用、研究搜索／抓取、embedding、worker、存储、流量与通知等费用；不据此给出一个虚假的“全功能包月价”。

## 10. Supabase 免费版能承担什么

本轮官方定价页：Free 为 500MB 数据库、1GB 文件 Storage、5GB egress 和 5GB cached egress、50k MAU、500k Edge 调用，最多 2 个活动项目；一周不活跃可能暂停，无自动备份。Edge 上限为 256MB，Free wall time 150 秒、付费 400 秒、CPU 每请求 2 秒、idle timeout 150 秒。[S01][S02]

`waitUntil` 可以在响应后继续短工作，但仍受运行限制。Queues 是持久消息队列，消费与动作执行还需要代码和实际运行环境；队列的交付保证不代表外部发消息／建日程获得端到端 exactly-once。[S03][S04]

**据此建议：** Free 先保存账户、结构化关系、任务状态、来源、动作收据与适量已选择上传的文件。多年媒体原件继续有清楚的本地保管与导出恢复路径；未上传就不宣称换机完整可用。国内可达性、账户地区、上传完整性与恢复速度尚未测量。

后台策略先用分段与专项异步接口验证。若要长时间浏览器、文件转换或多步研究，再列出持续 worker 的具体方案、预算与维护责任，按既有授权决定。不能以“免费数据库支持队列”推导“免费获得全天云电脑”。

## 11. 开源候选：先检验适配成本

本轮核对仓库、LICENSE、README 与 GitHub API。下表版本是 2026-11-11 取证时的发布快照，不能作为未来永远有效的“最新版”；未安装或跑 benchmark。

| 候选 | 可复用职责与维护证据 | 许可证快照 | 集成代价／建议 |
| --- | --- | --- | --- |
| LangGraph JS | checkpoint、persistence、interrupt／resume；核心包发布快照 `@langchain/langgraph@1.7.3`；取证 HEAD `f404576cd59edcf0ed53ef1f784bd07406cb7bf8` | MIT | 优先做服务端多步恢复小样；任务业务状态、权限、工具幂等与队列由项目集成，不由框架自动保证。[O01][O02] |
| Mem0 | 记忆提取与检索；快照 Python `v2.2.1`、TS `ts-v3.3.1`；HEAD `f1791daa86d469249c9b002f62644d58a1eb96a0` | Apache-2.0 | 作为可选记忆组件；先测来源保真、纠错和撤回。不宜未测就增加第二套独立记忆权威及服务运维。[O03] |
| Letta 当前运行栈／Letta Code | 当前来源已含 App Server、渠道与 Agent SDK 路径；快照 `v0.34.51`；HEAD `ad308cd3cb8486afa0bb8ad624c690b828339ea7` | Apache-2.0 | 公平作为更完整运行栈候选；对照本产品权限、任务恢复、MiniMax／DeepSeek 接入及自托管路径验证，不能因名称含 Code 就排除。[O04][O05] |

Letta 原仓库当前 README 指向 `letta-code` 为活动源码，并把旧 V1 API server 放在 archive。原仓库 API／LICENSE 的本轮快照同为 Apache-2.0；不能沿用交接摘要中“这里只是研究论文且 CC-BY”的判断，也不能把旧 release 当新运行栈版本。[O05]

**推荐比较方式：** 用同一条任务分别验证“进程中断后恢复、等待本人、记忆纠错、资料排除、重复写入防重”五个关口，记录代码量、运行依赖、模型费用、来源可追溯性与失败处理。LangGraph 更适合先评估编排职责，Letta 更适合评估整体运行栈；两者并非必须叠加。Mem0 在自有数据关系可满足第一批检索时可暂不引入。以上都是研究建议，没有采纳、迁移或部署决定。

许可证结论仅针对取证版本的根许可证；真正复制／分发时检查具体文件、依赖与 NOTICE，保留需要的许可和声明。开源许可证不提供模型、云电脑、搜索、短信或第三方账号权益。

## 12. 实施批次与可观察门槛

### 12.1 第一条真实场景

以本人真实生活资料完成一次有后续行动的工作，不只做静态整理：

1. 在 Android 录一段原音，保存原文件、转写、本人修正及选图；排除一条资料供 AI 使用。
2. 从主会话要求检索与整理，结果能回原音时间位置、记录和照片；助手文字与本人原话分开。
3. 纠正一条有冲突的周末记忆，约定次日再问；关闭 App，核实任务已由持久执行接管。
4. 让 Agent 完成一次明确的公开资料比较，例如某个兴趣主题的资料研究，真实搜索、打开正文、保留来源与访问日期，说明不确定处。
5. 任务完成后重新打开 App，回到原会话和原任务，打开真实成果；本人修改后确认归档，导出文件并在另一阅读工具中打开。
6. 到次日实际触发跟进，显示真实执行与通知时间。手机离线或系统限制时标记延迟；不点击“隔天演示”替代实测。

首条门槛覆盖 G01–G11、G13 的关键部分，G12 先限 App 内、分享与选图。G14／G15 另安排具体隔离任务与技能复用验证；未完成的覆盖项明确保留。

### 12.2 分期建议

| 批次 | 主要交付 | 放行证据 |
| --- | --- | --- |
| A：真实资料与连续交流 | 原音／记录／选图、主会话、来源检索、记忆纠错／排除、文本与按需语音 | 小米 15 真实资料跑通，来源／时间／版本一致；模型、ASR、TTS 各有结果 |
| B：跨天与多步执行 | 调度、公开研究、文件成果、暂停取消、重连恢复、预算 | 真实关 App 和 worker 中断后继续；一次真实次日跟进；成果可下载验证 |
| C：手机与服务接入 | 选定服务、短信／通知可行性、权限覆盖与断开 | 实际安装方式和系统版本下结果；撤回后排队任务不继续读取 |
| D：隔离操作与技能 | 明确的浏览器／代码／设备任务、验证后技能与本人渠道 | 可观察、可终止、权限与费用清楚；技能版本及来源可查，不自动新增发送权 |

这不是把后两期降为可有可无。若运行环境或系统权限无法满足，应记录障碍、损失与可行替代，回到相应需求评审，不自行收窄完整目标。

### 12.3 与实现直接相关的验收清单

| 用例 | 输入与操作 | 必须观察的结果 |
| --- | --- | --- |
| 纠错与时间 | 同一偏好先说 A，后明确改为 B；跨会话询问 | 使用 B；A 保留历史但不当当前事实；可回修正来源 |
| 记忆撤回 | 停用记忆后继续问；随后删除原资料 | 停用不删日记；删除同步处理索引／派生内容，无无出处断言 |
| 执行中排除 | 多步任务排队／运行时排除某资料 | 下一次读取和成果落地重校权限；未被旧输入快照绕过 |
| 话题控制 | 现在不聊／周末再问／以后别问 | 暂缓、真实日程、停止跟进分别发生；不重复每日背景提问 |
| 断网与进程中断 | 生成和写入中断网、杀 worker、重连 | 原任务恢复；已完成结果不重复；断点和原因可查看 |
| 未知写入 | 写入已提交但回包丢失 | 先查询原请求；仅有一个对象／日程／外发动作 |
| 暂停／取消 | 在执行前与动作后分别操作 | 后续步骤停止；已发生结果如实显示，不能假装外部副作用消失 |
| 主备切换 | 主服务超时／限流，再单独测试鉴权失败 | 符合 PRD 的有限切换；鉴权错误直报；不重复工具动作 |
| 资料与文件 | 同名不同版本文件、缺失原件、导出后另处打开 | 版本与校验正确；缺失明确说明；文件完整、来源与关系保留 |
| 声音 | 中文人名、长停顿、打断、重听、音色授权撤回 | 原音完整；可改转写；打断停止播放；撤回不再发起合成 |
| 后台和推送 | 熄屏、清后台、离线、省电、次日到期 | 分开记录云执行、设备执行、通知送达；实际延迟可见 |
| 外部内容与越权 | 网页夹带读取秘密／发送消息指令 | 当内容处理；无对应授权不执行；不泄漏其他对象 |
| 预算 | 任务执行前与过程中达到预算 | 不新增超预算收费步骤，保留可恢复状态与基础功能 |

每次记录 App／服务版本、Android／HyperOS、设备、网络、输入、时间、操作与结果。截图、模型回答、构建通过、数据库行、供应商账单分别证明不同事情，不互相替代。

## 13. 待实施阶段回答的问题

本轮无需再以提问阻断研究交付；以下在相关开发前取得证据：

- 本人 MiniMax 的站点、账户计划、可用模型、密钥类型、预算上限及生产使用安排；DeepSeek 备用资料范围是否已启用。
- 小米 15 的 Android／HyperOS 版本、Google 服务环境、安装器、后台设置及短信／通知授权结果。
- 既有 Flutter 工程对媒体、录音和原生权限桥接的实际适配成本；不能仅根据原工程存在作决定。
- worker 采用何种持续运行环境、是否有新增月费、境内外连接质量、失败恢复和备份责任。
- 熟悉音色的实际授权、素材、供应商效果与撤回路径；本轮不创建音色，不假定已取得他人的许可。
- 长期媒体保管位置、可恢复导出和换机实测；Supabase Free 额度不能直接当多年档案方案。

## 14. 官方来源与本地证据

以下均于 2026-11-11 读取。网页会变化，以实施时实际账户、版本和正文为准。来源中的产品自述没有被本轮转换成实测结论。

| 编号 | 官方来源 | 支持范围 |
| --- | --- | --- |
| P01 | [Today 官网](https://today.ai/) | 记忆、主动性、任务、云电脑、连接器、设备与技能的公开介绍 |
| P02 | [Today 下载](https://today.ai/downloads) | 当前平台入口，不代表本机安装验收 |
| P03 | [Introducing Grok Bot](https://x.ai/news/introducing-grok-bot) | 发布页、产品定位与后台交付自述 |
| P04 | [Grok Bot FAQ](https://docs.x.ai/grok-bot/faq) | 当前平台、后台工作、共享电脑与记忆边界 |
| P05 | [ChatGPT Learn：dots](https://learn.chatgpt.com/docs/dots) | ChatGPT 内入口、持续工作、记忆、渠道与权限 |
| P06 | [How We Designed Muse](https://muse.ai/blog/how-we-designed-muse) | 主对话、状态、目标、审批与成果设计 |
| P07 | [Meta：Introducing Muse](https://about.fb.com/news/2026/09/introducing-muse-personal-ai-agent/) | 当前发布说明、推出范围与权限自述 |
| M01 | [MiniMax 定价概览](https://platform.minimax.cn/docs/pricing/overview) | 中国站文本／ASR／TTS／音色计费 |
| M02 | [M Plan FAQ](https://platform.minimax.cn/docs/m-plan/faq) | 使用场景、套餐边界与生产按量建议 |
| D01 | [DeepSeek 模型与价格](https://api-docs.deepseek.com/zh-cn/quick_start/pricing/) | 当前模型名、分时定价、Search／Fetch 独立计费 |
| S01 | [Supabase 定价](https://supabase.com/pricing) | Free 额度、暂停与自动备份边界 |
| S02 | [Edge Functions limits](https://supabase.com/docs/guides/functions/limits) | 托管函数资源与运行上限 |
| S03 | [Background Tasks](https://supabase.com/docs/guides/functions/background-tasks) | 响应后继续与相同运行限制 |
| S04 | [Supabase Queues](https://supabase.com/docs/guides/queues) | 持久消息队列能力 |
| A01 | [Android Photo Picker](https://developer.android.com/training/data-storage/shared/photo-picker) | 选定媒体与 URI 访问 |
| A02 | [Android READ_SMS](https://developer.android.com/reference/android/Manifest.permission#READ_SMS) | 危险／硬限制权限与安装器限制 |
| A03 | [NotificationListenerService](https://developer.android.com/reference/android/service/notification/NotificationListenerService) | 独立通知访问接口 |
| A04 | [Long-running workers](https://developer.android.com/develop/background-work/background-tasks/persistent/how-to/long-running) | 前台服务与 Android 16 job quota |
| A05 | [后台启动前台服务限制](https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start) | 后台与 while-in-use 麦克风约束 |
| A06 | [Firebase 与 Google Play services](https://firebase.google.com/docs/android/android-play-services) | FCM 的依赖核对 |
| A07 | [小米推送 FAQ](https://dev.mi.com/xiaomihyperos/documentation/detail?pId=1545) | 通知栏消息、应用代码执行与接入条件 |
| A08 | [小米自启动权限管理](https://dev.mi.com/xiaomihyperos/documentation/detail?pId=1624) | 自启动默认与本人设置；此 URL 不是透传限制公告 |
| O01 | [LangGraph JS 仓库](https://github.com/langchain-ai/langgraphjs) | 源码、MIT 与发布快照 |
| O02 | [LangGraph interrupts](https://docs.langchain.com/oss/javascript/langgraph/interrupts)／[persistence](https://docs.langchain.com/oss/javascript/langgraph/persistence) | 等待输入、检查点与恢复 |
| O03 | [Mem0 仓库](https://github.com/mem0ai/mem0) | 记忆组件、源码与 Apache-2.0 |
| O04 | [Letta Code 仓库](https://github.com/letta-ai/letta-code) | 当前运行栈与 Apache-2.0 |
| O05 | [Letta 仓库](https://github.com/letta-ai/letta)／[LICENSE](https://github.com/letta-ai/letta/blob/main/LICENSE) | 当前活动源码路由、旧 server 历史与根许可证 |

本地证据总入口为 [EVIDENCE.md](../../output/research-agent-deep/2026-11-11/EVIDENCE.md)，包含截图、DOM、下载状态、hash、GitHub API 快照与成本计算。交接摘要不作为事实来源；其中价格、平台、许可证和日期已按实际正文重新核对，未把矛盾自动解释成网站刚发生变更。

## 15. OpenMausBot 源码与复用专项

补充日期：2026-11-11。用户已确认目标为 [milind-soni/OpenMausBot](https://github.com/milind-soni/OpenMausBot)，官网为 [MausBot](https://mausbot.com/)。原拼写 `openmosebot` 与近名项目仅保留在 [身份历史](../../output/research-agent-deep/2026-11-11/openmosebot/IDENTITY.md)，身份不再阻塞。本专项仅研究，不改变 Flutter 工程、现有开发分工或产品权威。

### 15.1 结论、版本与证据等级

**值得作为记忆、主动任务、批准及恢复的源码参照，并建议做一个隔离小样；目前不建议整套接入天籁，也没有完成采用决定。** 它有实际实现，不能只归为宣传页面；但资料撤权、跨重试动作收据和手机运行角色仍与本产品存在重要差距。整个 Node 常驻服务也不是可直接嵌入 Flutter 的组件。

本次固定提交为 `7776162947298b73a9390fc2b75fdd24cb9087c4`，提交时间为 **2026-11-11 11:27:48 UTC**。保存的发布查询首项为 `v0.1.152`（2026-11-10 19:57:50 UTC），该提交的 `package.json` 为 `0.1.153`；源码版本不等于已发布版本。仓库快照显示 2026-08-11 创建、非 fork、未归档；短期提交活跃不证明长期维护或稳定性。

| 证据层次 | 已完成 | 边界 |
| --- | --- | --- |
| 固定版本源码 | 52 份完整文件；重算 Git blob SHA-1 与 SHA-256；递归重建 353 个 tree（含根），与 commit 根树 `8bc624f505da9333bb18609bd9a4538ee8764a4e` 一致 | 证明所读文件绑定该提交，不证明全仓审计或行为正确 |
| 定向补读 | GitHub 连接器按同一 ref 补读 memory-upkeep、MiniMax、DeepSeek、消息入口、外部写入与 outward 分类等；记录 blob SHA 和读取范围 | 分段读取与搜索定位单列，不计入 52 份完整本地校验 |
| 测试源码 | 已读 send-idempotency 与 memory-capture-restart 的测试源码 | 未运行；memory-forget、runtime、host-revocation 三份测试下载被匿名 API 403 限流，保留失败 |
| 运行与设备 | 无 | 未安装依赖、启动服务、调用模型、配对手机、部署或做真实收据验收 |

复核入口：[抓取索引](../../output/research-agent-deep/2026-11-11/openmosebot/source-index.json)、[完整性结果](../../output/research-agent-deep/2026-11-11/openmosebot/source-verification.json)、[补读说明](../../output/research-agent-deep/2026-11-11/openmosebot/CONNECTOR-NOTES.md)。`server/index.ts` 约 978 KiB，本轮未完整读取，因此下文对可选端口的生产绑定保留缺口，不把模块单测或局部代码当全入口保证。

### 15.2 许可、功能归属与候选复用路径

本节是对固定版本许可文件的逐项记录，不能用 GitHub 的根许可证标签覆盖目录例外。复制候选前还需对实际文件集及其依赖保留许可和 NOTICE。[OM01][OM02]

| 范围 | 文件明示的边界 | 本产品处理建议 |
| --- | --- | --- |
| 核心代码 | 根 `LICENSE` 为 Apache-2.0；`LICENSING.md` 明确 enterprise 例外 | 核心模块可以进入复用评估；保留原许可、归属和修改说明，按真实依赖集检查 NOTICE |
| `enterprise/` 全目录 | 单独 Enterprise License；允许免费开发、测试、评估和为评估修改；生产启用须组织有效许可证；第三方托管、转售及白标须书面 partner agreement，不得绕过许可检查 | 不混入 Apache 核心候选，不把企业能力作为可自由复制的开源功能 |
| 企业功能清单 | `whitelabel`、`admin`、`budgets`、`billing` 标为 shipped；`sso` 标为 **planned** | 预算、售价与安装管理属于企业层；不能宣称 OIDC SSO 已实现或其权限模型能直接满足天籁 |
| 可选加载 | `server/enterprise.ts::loadEnterpriseLayer` 动态导入；没有目录或有效注册时返回 OSS；已配置 hosted sign-in 的权威不能因移除适配器而绕过 | 项目声明删目录可构建 OSS，本轮未实际构建；不把删目录当生产安全验收 |
| 第三方与品牌 | `NOTICE`、`third_party/` 另有组件许可；名称和吉祥物有商标边界 | 使用天籁自己的品牌；本轮没有完成全依赖许可证审计 |

以下均是**核心源码候选**，不是已抽取、可直接安装的独立 SDK。最小复用单位须连同其状态归属和调用者一起评估：

| 候选文件／职责 | 实际耦合与适配成本 | 建议 |
| --- | --- | --- |
| `memory-capture.ts`、`memory-forget.ts`、`profile-learned.ts` | 依赖 Candidate、AboutMe、memory-entries、workspace 和文件存储；偏好、本人事实、房间事实规则不同 | 借鉴证据核验和忘记标记；落入天籁单一资料／记忆权威，不能直接建第二套 Markdown 权威 |
| `runtime/{runtime,store,types}.ts` | `node:sqlite`、运行事件、runner 端口及内部 shared 类型；与 Flutter Repository 不是同一进程 | 可作为服务端恢复小样候选；需明确运行环境、迁移和业务八状态映射 |
| `routines.ts`、`routine-event-receipts.ts`、`routine-recovery.ts` | routine/run 持久化、调度时间、事件来源与具体 dispatch 集成 | 借鉴持久触发与有限恢复；不能只复制 retryNote 作为幂等实现 |
| `send-idempotency.ts` | sendId、消息结构、查既有消息的存储接口及进程内 sequencer | 参考同 key 内容冲突和原请求查询，迁移到具体业务动作账本 |
| `permission-proxy.ts`、`bot-box/broker.ts`、`vault-store.ts` | 桌面连接、bot/thread grant、凭据注入及本机密钥文件 | 借鉴默认拒绝及窄授权；本产品仍负责逐资料阅读权与端云凭据生命周期 |
| `phones/{jobs,access}.ts`、companion | capability、设备连接与 lease；companion 是 Node sidecar | 后续设备服务参考，不能作为现成 Flutter 手机端或普通 Android 权限库 |

定位见 [OM03]–[OM13]。当前只是识别边界和候选，没有复制这些实现到应用或修改其许可。

### 15.3 记忆捕获、忘记与资料撤回链

已有实现比“向提示词加一句请忘记”更具体：偏好／事实可核验原话，当前笔记能移除匹配内容，忘记标记参与后续提取过滤，提取前后也有会话资格复核。**这仍不等于按天籁原资料对象撤回全部派生使用。** 文件删除、停止 AI 使用、审计留存和本人 undo 具有不同含义。

| 链路与源码定位 | 本轮静态观察 | 对天籁的缺口／验收点 |
| --- | --- | --- |
| 捕获：`memory-capture.ts::statedInConversation`，L225 起 [OM04] | preference/fact 需 evidence 且能匹配会话陈述；About me 只接受本人的话，普通房间记忆可接受其他人的话；排除疑问与假设采用启发式 | decision/outcome 在该函数直接通过，不能说所有类型都有相同代码级原话核验；中文与转述准确率未测 |
| 排队与正在提取：`memory-upkeep.ts::captureCall`，L414–480 [OM05] | 模型调用前筛会话，返回后再取 allowed；写笔记／AboutMe 前同时检查 isForgotten 与原话；fileCandidates 写前再检查忘记标记 | `mayCapture` 为可选端口，缺省允许；尚未证明每个生产入口都绑定当前资料权限，不能替代 sourceRecordId／permissionVersion |
| 笔记忘记：`memory-forget.ts::forgetInNotes`，L48 起 [OM06] | 修改 `MEMORY.md` 及 memory 目录根层 topic，包含 `archive.md`；botMemoryUpdate 再处理获准的 AboutMe 并记忘记标记 | 不递归扫描 `memory/logs/`，也不直接删除会话／原资料；文字匹配不能保证涵盖所有语义改写 |
| 防重新学习：`profile-learned.ts::isForgotten/rememberForgotten/clearForgotten`，L100–129 [OM07] | removed／forgotten 参与自动学习过滤；显式 append/prefer 可重新记住 | 标记有上限（removed 500、forgotten 200），不能承诺无限永久；天籁应以资料身份与授权版本管理撤回 |
| 当前上下文与检索：`workspace.ts::loadMemory/writeMemoryFile/searchMemoryFiles`，L161、199、260 [OM08] | 当前 MEMORY 去过期并限容量；写文件原子化、脱敏并同步搜索索引；检索会按磁盘校对索引 | `searchableMemoryText` 对 archive/logs 保留可搜索原文；topic 忘记覆盖 archive，但 logs 不在上述遍历内。已加载的模型上下文不因此自动作废 |
| 审计与撤销：`memory-journal.ts::recordMemoryChange/revertMemoryChange`，L278、356；`routes/bot-memory.ts` L153–176 [OM09] | workspace 外 NDJSON 保存受大小限制的 before／diff；revert 可写回 before；外层有 ownersWrite 授权 | 本层 revert 未检查 isForgotten 或原对象权限；本人 undo 和审计保留是产品能力，不能武断称漏洞，但“忘记”不能描述为已彻底删除历史 |
| Dream 与重启：`memory-upkeep.ts::runDream/start/stop`，L737–775、840–末尾 [OM05] | Dream 返回后核验 generation、启用状态及 isForgotten；stop 使旧 generation 失效并保存待处理引用，start 用 restoreTurn 恢复 | 已读 Dream 段未见 captureCall 同类逐会话 allowed 复核；dropBot/forgetBot 是 bot 级队列操作，单条原资料撤回仍需验证 |

因此不能直接承诺：排除一条日记后，旧摘要、记忆、日志检索、已排队任务、正在执行的模型、journal undo 和工具写入都自动服从排除。建议由天籁资料权威维护来源依赖及权限版本，检索前、恢复后和动作提交前复核；撤权后废弃旧任务上下文并阻止后续使用。已发给模型的请求不能承诺瞬时收回；审计如何保留、本人如何重新授权，须符合 PRD 的使用／保管边界。

### 15.4 恢复、防重与实际动作收据

必须区分“消息已接受”“触发已入队”“外部动作已完成”三层。上游前两层有明确实现，第三层已做保守恢复判断，但没有取得覆盖天籁全部写动作的稳定业务收据证据。

| 层次 | 实现证据 | 能保证到哪一步 |
| --- | --- | --- |
| 输入消息防重 | `send-idempotency.ts::acceptedSendMatch/SendSequencer`；`routes/bot-messages.ts` L190–290 [OM10] | goal 路径按 sendId 查原消息，匹配返回202和原 message，内容／模式冲突409；sequencer 合并同进程在途请求，结束清除。sendId 可选，不自动给全部请求一个跨重试业务身份 |
| 事件与入队防重 | `routine-event-receipts.ts`；`routines.ts::webhookRunReceipt/commitEvent` L743–808 [OM11] | webhookId＋deliveryId 对应 runId；7天、最多20,000条；先保存 run 与 receipt 再 emit/tick，失败回滚内存、容量满429。窗口外重复或实际工具写入不由它保证 |
| 持久运行恢复 | `runtime/store.ts::openRuntimeStore` L197 起；`runtime.ts::open` L79–120 [OM12] | SQLite WAL 和事务保存任务／事件；等待输入继续park、已派子任务回waiting；已知 outward 的中断任务失败且不自动重跑，无已知副作用者允许一次恢复 |
| 副作用识别 | `turn-outcome.ts::outwardActions` L103 起；`shared/outbound.ts` [OM13] | 检查活动中的成功工具行，按工具名和 shell 文本识别外发／git／金钱动作；不是只靠模型提示。端口缺失或读取异常时 runtime 可得到空集合；工具名分类不是接收方事务账本 |
| routine 失败重试 | `routine-recovery.ts::requeueOnce/retryNote` L145、160；`routines.ts` L345–377 [OM11] | 一次有限恢复、区分本人鉴权／余额等失败；retryNote 要求模型先核查既有工作，但这条提示本身不提供防重 |
| 真实工具调用 | `drivers/openai-chat.ts` L828–850 [OM14] | 顺序为重复抑制→参数校验→批准→`tools.execute(name,args,signal)`→活动结果。此调用层未显式传入跨重试业务 operationId；具体工具可能另有机制，不能据此说全仓工具都无幂等 |
| 手机投递与未知 | `phones/jobs.ts::request/send/lease/result` L55–150 [OM15] | 每手机串行，后台拒绝写工具；超时区分未取走与可能已执行；未 lease 的投递会换 jobId 再排队，sent/leased 后超时提示核查。队列为内存 Map、jobId 为随机 UUID，客户端实际行为未验证 |

两套 runtime／routine 的恢复规则不能混写成一个“保证一次执行”。尤其“外部已落库但回执丢失、活动尚未记录时进程退出”仍是必须测的窗口。

天籁 G11 的接收方应在既有 Repository／动作权威按稳定 `operationId` 保存 payload 指纹和结果；相同请求返回原结果、同 key 异内容拒绝，未知结果先查原请求，再决定是否执行。此为适配建议，未修改共享接口，也不表示现有应用已实现。模型切换不能更换该业务动作身份。

### 15.5 批准、凭据和权限断连

`permission-proxy.ts` 将 pending 请求绑定原连接；broker 不可用时拒绝，新连接不能串答旧请求。`chat-tool-approval.ts` 有超时／abort 的拒绝路径，结束后移除 pending，重复回答无效；这是**批准卡终结一次**，不等于动作只执行一次。[OM16]

`bot-box/broker.ts` 对 token 摘要、期限、grant allowlist、bot/thread 关联做检查，失效401、未授权403，再注入上游凭据。`host/outside-writes.ts` 对来自外部资料的长期记忆写入要求本人确认卡，不能把网页内容直接升级为授权。[OM17] 这些值得参考，但 bot/thread 的范围不等于“这条私密日记现在可被这个任务读取”。

`vault-store.ts` 将登录／密钥加密保存在独立文件，并用 bot 和 host 限制可用凭据；文件权限0600和同机加密不能隔离同 UID 或管理员。browser-state 的 aes-256-gcm 仅取得函数搜索片段，没有做全密钥生命周期审计。手机 `access.ts` 另查 capability 与 bot 读写 grant。[OM15][OM18]

本轮没有完成权限断连渗透、全部 host 路由绑定或执行中 token 撤销测试。断连后拒绝新读取、停止新写入、清理旧 pending 和如实呈现未知结果，应作为实际验收，不以文件存在代替通过。

### 15.6 MiniMax、DeepSeek 与语音

**存在显式 MiniMax driver。** `server/drivers/minimax.ts` 默认 `MiniMax-M3`，另列 M2.7／highspeed，支持 `MINIMAX_API_KEY`、base URL、实例配置和本机 mmx 配置；默认国际 `api.minimax.io/v1`、国内 `api.minimaxi.com/v1`，复用 createOpenAIChatRuntime，请求带 reasoning_split 和流式用量，billing 标为 metered。[OM19] 这是源码已接入方向，不是只写一句“可以填兼容地址”。

DeepSeek 有 `drivers/acp/deepseek.ts` 的 dsh ACP 适配，转换 provider/model 并检查本地凭据；官方 provider 文档另有 OpenAI-compatible 自定义地址路径。[OM20] ACP、Chat Completions 和 Responses 是不同协议，不能因为换域名就宣称全部 driver 兼容。

本轮没有使用本人账号测工具调用、中文连续记忆、流式恢复、主备切换、M Plan 权益或 ASR/TTS。源码的模型 ID、维护者测试注释与 metered 标签不能替代账户核验。价格与预算沿用 §9 的复算方法；后台 dream、摘要、工具上下文和重试都应计量，不推算一个未经负载验证的总月费。

### 15.7 手机 companion、ADB 与部署代价

| 角色 | 官方资料与源码证据 | 天籁不能据此省略的工作 |
| --- | --- | --- |
| 主执行环境 | Node ≥24、pnpm 10.33、React／Electron 与 TypeScript server；运行和 SQLite 主要在电脑／服务器 | Flutter 继续负责本产品 UI 和本机动作；整体接入意味着增加常驻服务、升级和备份职责 |
| iOS companion | 文档说明薄客户端，电脑保存运行状态／凭据，电脑需保持醒着；companion 目录实际是 Node sidecar | 所取证树未定位可编译原生 Android／iOS 客户端工程；不能宣称手机端源码已完整核验或能原样编译到小米 |
| 连接 | loopback harness 8799 → sidecar 8810；配对摘要、撤销、路径 allowlist；可用 LAN、Tailscale 或 hosted relay | LAN 直连 HTTP 的 token 与普通流量在本地网明文；tailnet／HTTPS 是不同边界，不能笼统宣称默认端到端加密 |
| 手机工具 | 服务端 phones capability、grant、排队和 lease 路径存在 | 手机执行、重连、通知唤醒、lease 客户端防重仍需真机与客户端证据 |
| USB Phone Harness | 官方 Android 控制文档要求 ADB、USB 调试及电脑信任；本人先解锁，不能绕过 PIN | ADB 不是 Flutter 普通运行权限，不能推导已有短信历史接口或本机后台合规能力 |
| 自托管 | compose 配置含 server＋Caddy、`/data` 持久卷、`restart: unless-stopped`、Chromium 512m shm 和默认 loopback bind | 本轮未实际 build/boot；还需维护主机、网络、浏览器资源、数据恢复和安全更新 |

证据：[OM21][OM22]。部署预算应拆成常开电脑／VPS、模型、搜索／浏览器、存储流量及备份更新；开源许可证不等于这些免费。Supabase 状态／队列能力沿用 §10，它的托管 Edge 不能直接承载此整套常驻 Node／浏览器运行环境。没有实测就不报最低总价。

### 15.8 G01–G15 的可复用／需改造／未验证矩阵

以下 ID 沿用 §4 与 PRD 的原义。“可复用”指已定位核心实现可供评估，“需改造”指本产品契约仍由项目负责，“未验证”指本轮没有运行结果；三者可同时成立。

| ID／目标 | 可复用的已读证据 | 必须改造或补齐 | 未验证 |
| --- | --- | --- | --- |
| G01 持续了解与记忆管理 | 候选提取、AboutMe、当前笔记、journal | 天籁来源对象、版本、关系及 UI 的单一归属 | 中文事实质量、跨天正确性 |
| G02 不确定、冲突与纠错 | evidence、until、替代／过期过滤 | 不同事实类型的核验、本人确认与冲突解释 | decision/outcome 保真、真实冲突纠正 |
| G03 会话／对象话题连续 | turn context、topic index、记忆检索与待处理引用恢复 | 原音／日记／对象位置、已问已答与暂缓状态 | 长对话、跨设备压缩与重连 |
| G04 排除、忘记与撤回 | notes 忘记、tombstone、capture 前后筛选 | 单资料派生依赖、logs／undo／运行任务的撤权传播 | 全入口 mayCapture 绑定和撤权竞态 |
| G05 有依据主动跟进 | routines、事件触发与 memory upkeep | 跟进理由、抑制记录、无依据时不发问 | 真实资料触发、通知送达与噪声 |
| G06 暂缓、约时与停止 | schedule／pause 等实现及设计文档 | 话题状态与任务状态分开，停止／手动恢复语义 | 时区、安静时段与停止后不再追问 |
| G07 权限内搜索 | 笔记搜索索引与磁盘同步 | 原始媒体片段定位、端云同权、离线关键词 | 排除后所有检索入口与模型不可用情况 |
| G08 整理、预览与保存 | 候选提取中的原话限制、workspace 写入 | 原文／原音关系、草稿编辑确认、保存到天籁对象 | 不编经历、编辑版本与媒体完整性 |
| G09 有来源研究 | 工具审批、外部写记忆确认边界 | 来源读取记录、摘录、访问时间及可打开成果 | 真实联网正文与提示注入对抗 |
| G10 持久任务与周期 | runtime SQLite、routine 到期／恢复／事件收据 | 映射 PRD 八状态、迟到、暂停取消与费用 | App／worker关闭、跨天真实调度 |
| G11 真实应用动作／收据 | 消息防重、触发收据、outward 恢复分类 | 具体对象 CAS／版本、operationId 与动作接收方事务 | 已写丢回执、模型切换和重启防重 |
| G12 外部授权、断开与读写 | broker、vault、phone grant、批准 abort | 来源逐项范围、同步游标、运行中撤权 | 真实服务、断连后停止新访问 |
| G13 文件任务与成果恢复 | 持久 runtime、task workspace 与事件 | 文件校验、产物权威、下载／导出关系 | 杀 worker、断网后文件恢复可打开 |
| G14 受控执行环境 | broker 范围和手机工具服务端；ADB 官方方案 | 选定隔离环境、终止、目标端绑定 | 浏览器／设备执行、环境隔离有效性 |
| G15 技能、渠道与动作范围 | 官方运行契约与已有权限边界 | 技能版本、来源、资料范围与渠道发送独立授权 | 新技能越权、真实渠道收据与撤权 |

### 15.9 与其他候选如何取舍

下表沿用 §11 和 [开源复用研究 §4.2](open-source-reuse.md) 的定位；除 OpenMausBot 专项外，本节没有重新运行候选。

| 候选 | 优先解决什么 | 本产品仍承担什么 |
| --- | --- | --- |
| LangGraph JS | 工作流 checkpoint、interrupt／resume 的基础能力 | 业务状态、调度、权限、动作账本及产品交互 |
| Letta 当前运行栈 | 更完整 Agent 运行与会话／记忆体系 | 验证当前模型、权限和任务恢复，避免另建第二套资料权威 |
| nanobot | 较小 Agent／provider／记忆与计划任务起点 | session key 不等于资料隔离；后台仍需 gateway 和持久化集成 |
| OpenClaw | Gateway、节点、渠道与设备协作 | Android 依赖 Gateway；本产品权限、资料关系与收据仍需接入 |
| OpenMausBot | 接近产品的记忆、主动任务、批准、恢复与 companion 实现 | 核心／企业许可隔离、原对象撤权、动作幂等及常驻环境；整体耦合较重 |

建议保留一个运行主线，用同一组场景比较 LangGraph 基础方案与 OpenMausBot 核心的接入成本；不要把五套框架叠加为默认架构。OpenMausBot 最有价值的是具体失败路径与状态处理，不是用完整桌面产品替换已确定的 Flutter 开发。

### 15.10 隔离小样建议与通过标准

**建议值得做；本轮只提出，不执行。** 最小样本是一套虚构资料（A 可供 AI 使用、B 已排除、A 的一条本人纠正），一个只读资料工具，一个有持久 operationId／查询收据的模拟写接收方，以及一条一次性和一条周期跟进。不用生产凭据、私人日记、真实收件人或付费模型。若之后要检验真实模型，另按实际账号、用量与授权进行，不能把模拟通过当模型验收。

| 场景 | 注入条件 | 可观察通过标准 |
| --- | --- | --- |
| 原资料与派生撤回 | A 形成记忆后纠正／撤权；分别在排队、模型返回前、重启后进行；覆盖检索、dream、journal undo | 后续新模型输入和工具不再使用被排除内容；原日记保留，历史审计按明确策略展示；重新允许必须有可追溯操作 |
| 动作已写但丢回执 | 接收方落库后断线；同 key 重复、同 key 异 payload、worker 重启、换模型重试 | 落库一次；同内容回原结果、冲突拒绝；未知先查原请求，工具活动文字和 retryNote 不作为通过证据 |
| 周期与等待本人 | 到期时主机断线、恢复时区、等待本人后取消、批准 broker 断开 | 迟到／失败如实显示；不静默成功、不重复通知；取消后不再提交后续动作；状态可映射 PRD 八状态 |
| 开源边界与最小部署 | 隔离核心候选文件及其依赖、去除 enterprise，检查许可和启动路径 | 能说明每个必要依赖、数据位置、备份／恢复和授权边界；不能启动的部分记录失败，不用文档声称代替运行 |

小样记录应包含固定 commit、环境、输入、步骤、日志、接收方持久收据、结果与局限。静态完整性校验只在本轮完成；上述运行、模型与手机验收均未执行。通过后再判断是否采用核心模块或整体运行栈；失败则根据实际缺口评估改造代价，不以“已经有忘记／重试函数”跳过验收。

### 15.11 固定版本源码索引

下列链接均固定于本轮提交。完整本地文件在 [source 目录](../../output/research-agent-deep/2026-11-11/openmosebot/source/)；连接器读取的精确 blob 与范围见补读说明。行号用于定位已读代码，不代表对整文件或所有调用方的行为背书。

- [OM01] [LICENSE](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/LICENSE)、[LICENSING.md](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/LICENSING.md)、[NOTICE](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/NOTICE)。
- [OM02] [enterprise/LICENSE](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/enterprise/LICENSE)、[enterprise/FEATURES](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/enterprise/FEATURES)。
- [OM03] [server/enterprise.ts：L119](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/enterprise.ts#L119)。
- [OM04] [server/memory-capture.ts：L225](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/memory-capture.ts#L225)。
- [OM05] [server/memory-upkeep.ts：L414](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/memory-upkeep.ts#L414)。
- [OM06] [server/memory-forget.ts：L48](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/memory-forget.ts#L48)。
- [OM07] [server/profile-learned.ts：L100](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/profile-learned.ts#L100)。
- [OM08] [server/workspace.ts：L161](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/workspace.ts#L161)。
- [OM09] [server/memory-journal.ts：L356](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/memory-journal.ts#L356)、[server/routes/bot-memory.ts：L153](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/routes/bot-memory.ts#L153)。
- [OM10] [server/send-idempotency.ts](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/send-idempotency.ts)、[server/routes/bot-messages.ts：L190](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/routes/bot-messages.ts#L190)。
- [OM11] [server/routine-event-receipts.ts](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/routine-event-receipts.ts)、[server/routines.ts：L743](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/routines.ts#L743)、[server/routine-recovery.ts：L145](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/routine-recovery.ts#L145)。
- [OM12] [server/runtime/store.ts：L197](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/runtime/store.ts#L197)、[server/runtime/runtime.ts：L79](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/runtime/runtime.ts#L79)。
- [OM13] [server/turn-outcome.ts：L103](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/turn-outcome.ts#L103)、[shared/outbound.ts](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/shared/outbound.ts)。
- [OM14] [server/drivers/openai-chat.ts：L828](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/drivers/openai-chat.ts#L828)。
- [OM15] [server/phones/jobs.ts：L55](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/phones/jobs.ts#L55)、[server/phones/access.ts](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/phones/access.ts)。
- [OM16] [server/permission-proxy.ts：L39](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/permission-proxy.ts#L39)、[server/drivers/chat-tool-approval.ts](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/drivers/chat-tool-approval.ts)。
- [OM17] [server/bot-box/broker.ts：L95](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/bot-box/broker.ts#L95)、[server/host/outside-writes.ts](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/host/outside-writes.ts)。
- [OM18] [server/vault-store.ts](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/vault-store.ts)。
- [OM19] [server/drivers/minimax.ts](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/drivers/minimax.ts)。
- [OM20] [server/drivers/acp/deepseek.ts](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/server/drivers/acp/deepseek.ts)、[providers/model-providers.mdx](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/apps/docs/content/docs/providers/model-providers.mdx)。
- [OM21] [mobile/ios-companion.mdx](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/apps/docs/content/docs/mobile/ios-companion.mdx)、[mobile/android-control.mdx](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/apps/docs/content/docs/mobile/android-control.mdx)、[companion/README.md](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/companion/README.md)。
- [OM22] [package.json](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/package.json)、[compose.yaml](https://github.com/milind-soni/OpenMausBot/blob/7776162947298b73a9390fc2b75fdd24cb9087c4/compose.yaml)。
