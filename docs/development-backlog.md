# 天籁之声开发 Issue Backlog

## 12 月 16 日至 22 日 · 优先打通 Agent Loop

12 月 16 日按 GitHub 回读重新排期。79 项中 76 项开放、3 项已关闭，开放项按 M1 至 M4 分别有 24、18、25、9 项。当前集中开发 10 项，保留 12 月 22 日首个日用版目标。按真实任务的完成、必要确认和错误交付衡量进度，不按工单数量计算完成率。

| 并行方向 | 新增主项 | 沿用工单 | 下一个验收条件 |
|---|---|---|---|
| 统一循环与执行 | [#76](https://github.com/weitongxucc-dev/tianlai/issues/76) | #55 跨天续办、#59 工具与模型授权、#60 依赖与回执 | 中断后沿用有效进度，越权和重复写入均为零 |
| 上下文和记忆 | [#77](https://github.com/weitongxucc-dev/tianlai/issues/77) | #61 记忆纠正与归属、#72 判断原文能否回答 | 独立资料中区分事实、相似线索、过期、冲突和缺失 |
| 后续行动 | [#78](https://github.com/weitongxucc-dev/tianlai/issues/78) | 共用 #55 #60 | 缺信息时先用已授权工具，仍缺时只问必要问题。计划修改须本人核对 |
| 成果核对与集成 | [#79](https://github.com/weitongxucc-dev/tianlai/issues/79) | #57 场景与隐私回归 | 逐项对照原目标、引用与真实回执，单列未完成项 |

16–17 日先完成普通对话与已确认任务共用循环，并验证两步真实模型调用。18–19 日优先同一目标换资料后的行动差异、冲突和缺失时的补查及局部改计划。20–21 日检查跨天重开、撤权、回执和独立场景误报。22 日按证据列出可交付项与缺口。需要手机或外部服务的验收单列。

#48、#62、#69–71、#73–75 移至下一批待验收。#8、#15 继续统筹，产品内 GitHub 连接 #42 继续暂停。#55 调整至 P0。保留既有成果，暂缓新增视觉、画像和主动提醒场景。

### Preview 53 · 产品基础能力与日用验收

沿用 PRD §17 的准入范围和既有工单。以下是每次集成可复用的用户任务，避免按模块重复建设。先验证个人日用，再开放多人服务或外部写入。

| 用户任务 | 底层能力和现有进度 | 验收缺口与归属 |
|---|---|---|
| 临时说一句、拍一张或分享一段就能留下 | 录音分片、草稿恢复、手札与附件、系统分享已有入口 | 来电或切后台后能找回，离线可保存，照片和原声可回放。#9 #14 #34 |
| 换个时间、从另一页也能找到原件 | 手札、音乐、照片、生活读数、事件和待办有来源关联。查找应区分记录日与事件日 | 改期、删改、撤权都应更新引用。跨安装恢复后原件、关系和待办一起回来。#6 #11 #48 #61 |
| 放下手机后事情还能按时发生 | 本机待办可改期、完成和延后，日历与通知依赖系统 | 锁屏、重启和跨日后准时且不重复，原事项已变更时能取消。#29 #35 #37 #44 |
| 本人知道读了什么、能撤回、能带走 | 首次同步须核对归属，逐来源管理，支持本机备份 | 区分退出登录与本地锁定。多用户发布前隔离资料、凭据、媒体、通知并验证真实同步与恢复。#31 #33 #67 #68 #22 |
| 音乐、原声和成长记录能长期使用 | 本地播放、原件和记录是独立的日常入口 | 持续播放、断网、切换耳机与歌词，录音原件和合成音色标注、授权和停用，验证飞书只读真实来源。#56 #52 #32 #19 #24 |

优先连贯验收「从分享或录音留下事项 → 核对来源、日期和提醒 → 第二天按时到达 → 处理或改期 → 从记录回看并恢复」。记录成功保存、提醒漏发或重复、撤权后误用、原件恢复、模型调用和本人介入次数。真实服务、系统通知和跨安装尚待分别验证，不能用电脑端模拟结果替代。

### 12 月 15 日排期快照（由上面的优先级替代）

12 月 15 日 Preview 47 起将主线集中到 #60、#55 的实际任务交付，另外两线负责 #72 与 #33。手机验证只使用独立测试包和合成资料，保留日常版与个人资料。主动陪伴、画像、性能和视觉扩展暂缓，保留已有能力。

| 工单 | 当前进度 | 余项 |
|---|---|---|
| [#72](https://github.com/weitongxucc-dev/tianlai/issues/72) 判断原文能否回答 | 混合库实验成对 18/20，正式版已加重复合并、冲突线索核对与按来源查记忆 | 本机同主题缺答案时仍有 16/20 给出线索，直接断言 0。在线判答保持实验状态 |
| [#73](https://github.com/weitongxucc-dev/tianlai/issues/73) 记忆索引复用 | 已验证分批撤权、纠正与跨天到期 | 降低冷查开销，待测真机 |
| [#74](https://github.com/weitongxucc-dev/tianlai/issues/74) 补线索与多条来源 | 补充线索后可继续改期与完成，已做两轮改写回放 | 减少无答案问题的误推 |
| [#75](https://github.com/weitongxucc-dev/tianlai/issues/75) 日程建议与长期记忆 | 支持跨天、单项延后、提前恢复与停止建议 | 实际日常使用频率待观察 |
| [#55](https://github.com/weitongxucc-dev/tianlai/issues/55) [#60](https://github.com/weitongxucc-dev/tianlai/issues/60) 连续整理 | Preview 51 支持中途调整剩余步骤、前后日期、同篇记忆、摘要与待办交付 | 真机走查新流程。未开放外部执行 |
| [#33](https://github.com/weitongxucc-dev/tianlai/issues/33) 日常集成 | 小米 15 已测续办与跨目录恢复，已安装 Preview 50，Preview 51 待连接手机 | 跨安装恢复另验 |
| [#11](https://github.com/weitongxucc-dev/tianlai/issues/11) 恢复与交付 | 手机实测从 ZIP 恢复后可续办，原件字节、草稿和已交付手札可找回 | 跨安装对照原件、权限和结果 |

12 月 15 日已提前开始。以 12 月 22 日可交付安装包为目标。沿用三条线和现有工单，外部条件卡住的部分分开记，不因等待服务暂停本地开发。保留 PRD §17 首个日常可用版原验收范围，未实证的能力明确列出。

| 时间 | 任务执行（主线） | 记忆理解 | 日常集成 |
|---|---|---|---|
| 16–17 日 | #60 #55 确认后执行、逐步读取和中断回执 | #72 核对原文和本人确认的记忆 | #33 #59 日常包本机能力与授权 |
| 18–19 日 | #60 #62 复杂请求的可执行计划、缺失条件与继续办理 | #61 #74 核对补充线索后的来源 | #11 恢复资料与已交付成果 |
| 20–21 日 | #55 #60 故障后续办、结果找回及数据权限变化 | #72 独立无答案题回放 | #33 检查日常包和隔离包，汇总设备及外部服务未验项 |
| 22 日 | 核对已执行内容及能找回的成果 | 结论保留来源与不确定性 | #33 汇总已验证项、缺口、安装包和试用说明 |

首次交付优先保住本人在一台手机上的日常连续使用。切换资料库、同步及外部写入仍各自按真实可用情况开放。只做针对本次变化、数据保护和已发现故障的验证，集成时集中验一次核心流程。

## 2026-12-15 · 全量排期与首批复核

[里程碑](https://github.com/weitongxucc-dev/tianlai/milestones)按交付目标划分，[当前工单](https://github.com/weitongxucc-dev/tianlai/issues?q=is%3Aissue%20is%3Aopen%20label%3A%22排期%3A当前%22)按可执行顺序推进。每项保留原编号和标题优先级，另标一个排期、一个状态。9 个统筹项跟踪子项验收，不重复计入开发工作量。产品内 GitHub 连接 #42 继续暂停。

| 里程碑 | 开放 | 关闭 | 验收重点 |
|---|---:|---:|---|
| M1 Agent 基础能力 | 17 | 2 | 授权、隔离、记忆和行动可验证 |
| M2 长期个性化陪伴 | 17 | 1 | 跨天跟进、用户纠正与偏好撤回 |
| M3 日常可用版 | 25 | 0 | 同步、真机、原件恢复和资料分区 |
| M4 扩展能力 | 9 | 0 | 外部依赖、授权与产品时机 |

本次复核按本地 main 合入记录及原验收范围关闭 #25、#47、#58。#6 需要两端重放已删除记录的证据，#21 保留当前版全页与五态真机验收。首批各项可以并行做隔离验证，集成仍按依赖顺序进行。

- 主线 #57、#59 维护跨用户评测和逐次授权。新增资料范围、外部结果诱导、模型切换回环测试。仍需验证真实服务、费用控制及完整原件恢复。
- 记忆 #61 的明确回忆问法已接入本机核对、单次追问与来源复查。中文向量实验改写题前五 96/100，无答案题误召 20/20。严格核对在这批改写题上未答对任何一道，继续保持实验关闭。
- 个性化 #69、#70、#71 进入当前开发。日常称呼、长期与本次详略能在原对话处理，保留双库隔离、过期修改保护和撤销。待验收反馈历史、更多自然表达与真实服务表现。
- 任务 #60、#62 已验证同分钟同文通知分开处理、改期关联、已结束状态保护和从聊天中分享建待办。缺少稳定通知来源时由本人选择。仍需验证真实设备权限变化、系统强杀与外写状态未知时的对账。

## 2026-12-15 · Personal Agent 的五项核心能力

总入口 [#8](https://github.com/weitongxucc-dev/tianlai/issues/8)，跨场景评测 [#57](https://github.com/weitongxucc-dev/tianlai/issues/57)。首批按同一用户“明确选择 → 下一轮使用 → 更正 → 撤回”的路径验收，另用独立资料库复核隔离。

| 能力 | 主单 | 首批交付 | 后续验收 |
|---|---|---|---|
| 用户画像 | [#69](https://github.com/weitongxucc-dev/tianlai/issues/69) TL-073 | 明确设置与本机展示分开，旧库升级 | 关联有来源的事实、关系、目标和有效时间 |
| 沟通偏好 | [#70](https://github.com/weitongxucc-dev/tianlai/issues/70) TL-074 | 两种对话分别设置详略，识别单次明确要求 | 真实模型在临时覆盖、倾诉和分析中的遵循率 |
| 记忆引擎 | [#61](https://github.com/weitongxucc-dev/tianlai/issues/61) TL-065 | 30 题与干扰集、本人更新近况、历史与过期过滤 | 跨来源冲突与更复杂的时间表达 |
| 上下文组织 | [#27](https://github.com/weitongxucc-dev/tianlai/issues/27) TL-031 | 按场景和来源加载，追踪模型回答使用的记忆版本 | 多轮撤权、预算与选择依据审计 |
| 反馈学习 | [#71](https://github.com/weitongxucc-dev/tianlai/issues/71) TL-075 | 明确的长期详略提案经核对保存，可取消或撤销 | 复杂表达与反馈历史管理 |

第二批已加入 [#57](https://github.com/weitongxucc-dev/tianlai/issues/57) 双库长期重放。以合成记录日期和待办时间覆盖第 1、7、30、90 天，验证更正、改期、撤权和重开。真实模型遵循率、系统通知送达和同机账号切换继续独立验收。

第三批进展见[记忆写入与召回](development.md)。[#61](https://github.com/weitongxucc-dev/tianlai/issues/61) 已修复确认前改写与并发确认冲突，模型查询补充数量上限。[#51](https://github.com/weitongxucc-dev/tianlai/issues/51) 首页使用已确认短记忆并跳过歧义，[#35](https://github.com/weitongxucc-dev/tianlai/issues/35) 反复改期后拒绝过时操作。下一步比较词项索引与端侧语义补召回，按 [#57](https://github.com/weitongxucc-dev/tianlai/issues/57) 分开验收检索质量、模型回答与真机表现。

两条长期场景分别接续 [#62 通知转待办](https://github.com/weitongxucc-dev/tianlai/issues/62) 和 [#48 从模糊回忆找回资料](https://github.com/weitongxucc-dev/tianlai/issues/48)。[开发说明](development.md) 记录数据库升级、对话边界与测试入口。

## 2026-12-14 · 多用户使用前的资料隔离

| GitHub | 目标 | 进展 |
|---|---|---|
| [#67](https://github.com/weitongxucc-dev/tianlai/issues/67) TL-071 · P0 | 首次归属确认、退出时中止后续同步 | 已实现本机确认与会话失效。登录、重试、启动同步和挑选原件均不能自动认领资料库。等待真实服务与设备验收 |
| [#68](https://github.com/weitongxucc-dev/tianlai/issues/68) TL-072 · P1 | 同机账号切换 | 已实现项目和主体校验、独立库与附件根目录、同步会话、连接器与模型配置分区。旧库原地保留。尚未开放切换，待隔离原生媒体、其他缓存、后台任务与通知并验证设备端凭据读写 |

修复前已用临时 SQLite 和回环 HTTP 服务复现三个问题。首次登录后自动上传，刷新响应晚于退出时恢复旧会话，退出后仍继续发送下一项。复现与预期见 [同步测试](../apps/tianlai/test/cloud_sync_test.dart)、[原件传输测试](../apps/tianlai/test/media_cloud_sync_test.dart)、[账号界面测试](../apps/tianlai/test/sync_account_screen_test.dart) 与 [开发说明](development.md)。同一进程的模拟结果不证明真实云端已撤销令牌或多账号切换已可用。

2026-12-15 更新　[#68](https://github.com/weitongxucc-dev/tianlai/issues/68) 已接入按库读取服务设置。关联 [#59](https://github.com/weitongxucc-dev/tianlai/issues/59) 的模型请求在配置失效时停止继续发送，模型切换所需的资料范围授权和费用审核仍待实现。见[开发说明](development.md)。

## 2026-12-14 · Agent 能力迭代开工

[#8](https://github.com/weitongxucc-dev/tianlai/issues/8) 汇总 19 个工作包的依赖。新增 #57–#66，复用 9 条主单并补充验收条件。下方研究快照保留开工前 56 条 Issue 用于追溯。UI 大改与产品内 GitHub 连接继续暂缓。下表按本轮交付顺序排列，优先级只用于本轮，不覆盖原单。

| 工作包 | 级别 | GitHub 主单 | TL 编号 | 交付目标 | 前置 |
|---|---|---|---|---|---|
| Q1 | P0 | [#57](https://github.com/weitongxucc-dev/tianlai/issues/57) | TL-061 | 建立场景基准与隐私回归 | — |
| R1 | P0 | [#58](https://github.com/weitongxucc-dev/tianlai/issues/58) | TL-062 | 修复领取、失败重试和父状态聚合 | #57 |
| R0 | P0 | [#59](https://github.com/weitongxucc-dev/tianlai/issues/59) | TL-063 | 统一工具权限与模型出口 | #57 |
| R2 | P0 | [#60](https://github.com/weitongxucc-dev/tianlai/issues/60) | TL-064 | 逐步输入、依赖和写入回执 | #58、#59 |
| M1 | P0 | [#61](https://github.com/weitongxucc-dev/tianlai/issues/61) | TL-065 | 记忆更正、相关召回与身份边界 | #59 |
| A1 | P0 | [#62](https://github.com/weitongxucc-dev/tianlai/issues/62) | TL-066 | 选一条通知，确认存一件待办 | #60 |
| A2 | P1 | [#37](https://github.com/weitongxucc-dev/tianlai/issues/37) | TL-041 | 核对手机日程、重复和改期 | #62 |
| R3 | P1 | [#29](https://github.com/weitongxucc-dev/tianlai/issues/29) | TL-033 | 跨天计划、提醒和进程恢复 | #60 |
| P1 | P1 | [#51](https://github.com/weitongxucc-dev/tianlai/issues/51) | TL-055 | 有依据的跟进和低打扰复访 | #37、#29、#61 |
| M2 | P1 | [#48](https://github.com/weitongxucc-dev/tianlai/issues/48) | TL-052 | 关联人、事、时间与原声 | #61 |
| H1 | P1 | [#52](https://github.com/weitongxucc-dev/tianlai/issues/52) | TL-056 | 音乐、手札、真实声音与多模态整理 | #48 |
| L1 | P1 | [#10](https://github.com/weitongxucc-dev/tianlai/issues/10) | TL-010 | 生活数据和照片识别的证据 | #59、#61 |
| B1 | P1 | [#11](https://github.com/weitongxucc-dev/tianlai/issues/11) | TL-011 | 人生数据换机、备份与双端一致性 | #57 |
| B2 | P1 | [#53](https://github.com/weitongxucc-dev/tianlai/issues/53) | TL-057 | 为小桐发布独立的只读版本 | #11、#48、#52 |
| S1 | P1 | [#63](https://github.com/weitongxucc-dev/tianlai/issues/63) | TL-067 | 首个可复用技能与文件产物 | #62、#29 |
| X1 | P2 | [#64](https://github.com/weitongxucc-dev/tianlai/issues/64) | TL-068 | 有引用的联网研究 | #59、#60 |
| X2 | P1 | [#19](https://github.com/weitongxucc-dev/tianlai/issues/19) | TL-023 | 受限连接器与只读清单 | #59、#58 |
| X3 | P2 | [#65](https://github.com/weitongxucc-dev/tianlai/issues/65) | TL-069 | 飞书按次确认写入 | #19、#60 |
| X4 | P2 | [#66](https://github.com/weitongxucc-dev/tianlai/issues/66) | TL-070 | 电脑承接长任务与受限 CLI | #63、#11、#59 |

[分项验收与范围](research/agent-capabilities-20261214/04-roadmap.md) · [诊断基线](research/agent-capabilities-20261214/evidence/README.md)

### 第一批执行记录 · 2026-12-14

本地工作区基于 c160f8c，包含已有的未提交改动。Windows Flutter、临时 SQLite、合成记录与替身模型。已回填 #57–#61，远端保持开放。此次未安装手机、调用真实模型或开通外部写入。

| 目标 | 本地验证结果 | 保留边界 |
|---|---|---|
| #57 场景基准 | 修复前 D2、D3、D5、D6 四条正式测试均失败。现已覆盖 D1–D6，D4 明确断言计划触发后仍待执行且没有结果 | 通知与原声两条完整旅程仍待跨天、真机和独立读者验收 |
| #58 任务可靠性 | 仅领取首个未成功步骤。D2 缺记录仍失败，补回原件后点重试能成功。D3 第二人不能抢先结束，取消、暂停和重领后旧回执无效。D6 后一步仍待执行 | 同进程双领取及模拟恢复，未测跨设备并发。没有自动改写历史任务结论 |
| #59 工具边界 | 在任务提议、确认、执行阶段限制本地只读工具与参数。越权工具、缺参数、越界天数与未知字段均有拒绝测试 | 模型切换前的资料范围、目的地与费用核对未完成 |
| #60 逐步执行 | D1 新计划从对话确认后先读记忆再查指标，分别保存回执。旧多步任务缺明细时停止并提示重新核对，单步兼容 | 当前只覆盖串行只读任务。没有引入任意依赖图或外部写入 |
| #61 记忆召回 | D5 海边问题带入旧事实且不带入书架，修订原文后旧事实失效。固定 30 问中正确来源进入前五条 30 次 | 本地中文连续两字及英文数字匹配，无匹配沿用最近五条。不能代表自由提问、同义改写与模型回答正确率 |

回归证据位于 [运行时](../apps/tianlai/test/agent_runtime_test.dart)、[计划](../apps/tianlai/test/agent_scheduler_test.dart)、[工作台](../apps/tianlai/test/agent_workbench_screen_test.dart)。原始 [六项诊断](research/agent-capabilities-20261214/evidence/probe_test.dart) 已兼容步骤无结果，研究表保留开工前快照。

在 apps/tianlai 下使用 `flutter test --no-pub --concurrency=2 -r expanded`。下列文件名均加 test/ 前缀与 _test.dart 后缀。

- 扩大回归共 233 项通过。范围为 agent_runtime、agent_provider、agent_memory_governance、agent_scheduler、follow_ups、external_brief、companion_memory、companion_controller、local_backup、agent_cloud_sync、sync_queue、sync_consistency、agent_workbench_screen、agent_high_level_ui。
- 加入固定 30 问并清理新增的静态检查提示后，重测 agent_runtime、agent_scheduler、agent_workbench_screen、follow_ups 共 65 项通过。两轮用例有重合。
- 本轮触及的 8 个应用 Dart 文件格式检查通过，静态分析无错误或警告。agent_runtime.dart 原有 9 条 use_null_aware_elements 风格建议保留。

## 2026-12-14 能力优先 · 开工前审计

全站 UI 精修后移。参见 [能力审计](research/agent-capabilities-20261214/README.md)、[研发建议与验收](research/agent-capabilities-20261214/04-roadmap.md) 和 [56 条 Issue 对照表](research/agent-capabilities-20261214/issues.csv)。优先核对 #15、#55 的任务失败与重试，再推进通知转待办和长期记忆。下方保留历史安排，本次未修改远端状态。

本文件是 GitHub Issues 的本地索引。产品行为仍以 [PRD.md](../PRD.md) 为准，视觉实现以 [DESIGN.md](../DESIGN.md) 为准；本文件只维护执行顺序、依赖和验收入口。GitHub # 编号与标题中的 TL 编号分别列示，#16 起二者不等。

## 2026-12-13 V4.0 场景设计

设计目标与迁移顺序见 [DESIGN.md 第 8 节](../DESIGN.md)，对照 [场景样稿](../designs/prototypes/tianlai-v4/README.md)。#49 与 #50 保留开放。先在共用组件和生活录入试点，继续核对下列操作。网页演示不计入 Flutter 或实机通过项。

## 2026-12-13 编辑操作走查

[#49](https://github.com/weitongxucc-dev/tianlai/issues/49) 和 [#50](https://github.com/weitongxucc-dev/tianlai/issues/50) 的第二轮覆盖待办、今日生活录入和成长故事。见 [编辑页对照与操作记录](evidence/tl053-editors/README.md)。剩余重点是手札草稿与附件、录音中断、设置弹窗和权限撤回。系统交接与真机验收继续单列。

## 2026-12-12 后续 Issue 顺序

优先修复 [#49 操作与返回](https://github.com/weitongxucc-dev/tianlai/issues/49) 和 [#50 视觉统一](https://github.com/weitongxucc-dev/tianlai/issues/50)，再做提醒与主动陪伴。本轮只用电脑和合成资料。参见 [56 条 Issue 核对表与路线图](issue-review-2026-12-12.md) 和 [按钮走查及改版前后截图](evidence/tl053/README.md)。产品内 GitHub 连接仍暂缓。

### 补齐历史链接与新一轮工作

| 编号 | 优先级 | 事项 | 进展与下一步 |
| --- | --- | --- | --- |
| [TL-013](https://github.com/weitongxucc-dev/tianlai/issues/13) | P0 | UI 设计收口与真机截图基线 | 电脑视觉对照归 #50，保留真机验收 |
| [TL-014](https://github.com/weitongxucc-dev/tianlai/issues/14) | P0 | Android 真机可靠性与系统边界收口 | Android 手势、权限与系统交接，关联 #49 |
| [TL-015](https://github.com/weitongxucc-dev/tianlai/issues/15) | P1 | Agent 基础闭环与本地恢复收口 | 核对任务中断和恢复，长任务见 #55 |
| [TL-053](https://github.com/weitongxucc-dev/tianlai/issues/49) | P0 | 全站逐层走查按钮、栏目跳转、返回与草稿状态 | 本轮已修主路径，见走查记录，余下按动作补测 |
| [TL-054](https://github.com/weitongxucc-dev/tianlai/issues/50) | P0 | 统一一级页面和二三级工具页的标题、操作与视觉层级 | 本轮已统一主栏，继续核对弹层、失败与大字号 |
| [TL-055](https://github.com/weitongxucc-dev/tianlai/issues/51) | P1 | 主动陪伴结合已授权的近期生活变化与确认记忆 | 下一批，先验证依据、关闭和撤权 |
| [TL-056](https://github.com/weitongxucc-dev/tianlai/issues/52) | P1 | 真实声音收藏与熟悉音色回复的选择、标注及退出 | 真实声音与合成音分开标识，选择与退出 |
| [TL-057](https://github.com/weitongxucc-dev/tianlai/issues/53) | P1 | 留给小桐的只读集合、版本预览与访问范围 | 核对只读集合、版本与访问范围 |
| [TL-058](https://github.com/weitongxucc-dev/tianlai/issues/54) | P2 | 歌曲换音色的可行性、样本授权与原件保留 | 后续探索，先核对样本授权与原件保留 |
| [TL-059](https://github.com/weitongxucc-dev/tianlai/issues/55) | P1 | 跨天多步任务的中断、恢复、复用与结果回链 | 验证中断、跨天、续做与结果回链 |
| [TL-060](https://github.com/weitongxucc-dev/tianlai/issues/56) | P1 | 音乐来源、歌词、离线与切换网络的完整验收 | 验证来源、歌词、断网重连与本地可用性 |

### 先处理已有验收

| 优先级 | 原 Issue | 下一步和完成依据 |
| --- | --- | --- |
| P0 | [#33 日常版集成](https://github.com/weitongxucc-dev/tianlai/issues/33) | 对照 13 个提交逐项整理版本与验收证据，核验日常版首开、旧数据可见、未授权时能正常使用。记录设备版本、代码落点和未覆盖项，再逐项评估关闭。 |
| P0 | [#29 后台提醒](https://github.com/weitongxucc-dev/tianlai/issues/29)、[#37 日历与待办](https://github.com/weitongxucc-dev/tianlai/issues/37) | 隔离包验证安静时段跨夜、重启、撤权与点击通知冷启动。区分系统阻止、未触发和重复提醒。补 Android 13 以上通知权限证据。 |
| 暂缓 | [#42 GitHub MCP](https://github.com/weitongxucc-dev/tianlai/issues/42) | 本轮不处理账户连接与验收。 |

### 前一批连接器进展

1. **已实现 [#43](https://github.com/weitongxucc-dev/tianlai/issues/43)**。0.2.22 新导入的 GitHub 待办保留连接、仓库和事项 ID。同一事项重复导入只产生一条有效待办。旧版仅有标题的待办不自动关联。
2. **已实现 [#44](https://github.com/weitongxucc-dev/tianlai/issues/44)**。本人刷新后核对变化，首页保留一条建议。原项不在最近 20 条时不能推断已完成。涉及本机时间或完成状态的修改需本人确认。
3. **已实现 [#46](https://github.com/weitongxucc-dev/tianlai/issues/46)**。从其他应用分享一段文字，先核对再建待办。不需要邮箱读取授权。
4. **试验实现 [#45](https://github.com/weitongxucc-dev/tianlai/issues/45)**。Microsoft To Do 待专用应用与测试账号。其他来源见[连接器接入顺序](personal-connectors.md)。

### 旧单如何处理

- **已有本地实施记录**。#25 至 #28、#30、#34、#36、#41 先对照原始验收条件复核，补上代码和验证链接后逐项判断。#31、#35、#38 至 #40 仍需实测相应系统选择器、授权成功或交接流程。
- **需要真实服务或第二台设备**。#22 跟踪双端同步与媒体往返，#24、#32 跟踪飞书、在线模型及语音等分项。不要用本机或模拟结果代替服务验收。
- **早期模块和总项**。#1 至 #21、#23 按下面的模块索引保留。UI 与设备验收优先归入 #21、#14，备份恢复归入 #11，主动陪伴归入 #16。先核对子项的剩余缺口，再决定总项是否能关闭。

## 2026-12-08 总控统一收口基线（历史）

用户已确认采用 [v3 三空间无框原型](../designs/prototypes/tianlai-v3-daylight-deepsea/README.md)（源自 `ai.html`）作为 UI/UX 核心基线，全项目文档已统一至 [PRD.md](../PRD.md) v1.4 与 [DESIGN.md](../DESIGN.md)（底部 4+1 外壳：`陪伴 · 生活 ·（中央进度环音乐）· 记忆 · 我的`；清透日常 / 深海沉浸 / 中性工具三空间无框体系）。三条并行线前期提交与 12-07 播放器捕捉进度已全部收拢到 `weitongxucc-dev/ui-ux-lead` 基线。

2026-12-08 执行记录：
1. **P0（总控已完成，提交 `3282584`）**：迁移全局 [app_theme.dart](../apps/tianlai/lib/ui/app_theme.dart) 至三空间无框语义 token，重排 `main.dart` 的 4+1 外壳（`陪伴 · 生活 · 中央进度环音乐 · 记忆 · 我的`）与中性工具空间 [my_screen.dart](../apps/tianlai/lib/settings/my_screen.dart)。
2. **P1（四线并行已完成并合入基线 `ab949ff`）**：
   - **音乐线（TL-003，`563379c`）**：深海沉浸播放器、等权收藏/羽毛菜单与无框深海捕捉回调；
   - **美术与动效资产线（Codex 专职，`8dceb495`）**：Blender 5.2.3 Cycles 产出 14 份透明背景 3D 语义物件、Orb 六态与循环动效；
   - **相册生活线（TL-005/010，`0c3c255`）**：拆除私有 `blue_hour.dart` 副本，重构生活页为 2×2 微图（零医疗诊断）+ 多模态时间轴；
   - **Agent 陪伴与记忆线（TL-020 / TL-008，`175a3eb`）**：Orb 五态欢迎/对话双态、深海沉浸语音层、整体理解优先「记忆」页。
3. **P2（Personal Agent 核心工程与云端演进，S1 → S5）**：
   - **S1 + S2 核心基线（总控已完成，提交 `9b82569`）**：统一 OpenAI 兼容协议底座，接入 MiniMax（主用）+ DeepSeek（备用）受控主备切换与上下文原子裁剪；扩充至 10 项跨模块工具（含 `allow_ai` 权限隔离与草稿确认门控），输出结构化 `AgentMessage.artifacts`。
   - **[TL-021（#17）](https://github.com/weitongxucc-dev/tianlai/issues/17)（S2 上层 UI，已合入 `6d52379`）**：Agent 工作台 Muse 风格结构化 Artifact 卡片、草稿确认/撤销、审计收折与回复朗读/打断/文本兜底（宿主 42 项回归全绿，真机扬声器待补）；
   - **[TL-022（#18）](https://github.com/weitongxucc-dev/tianlai/issues/18)（S3，已合入 `bcfb55a` 并接入 `schemaVersion = 19`）**：结构化长期记忆分类/置信度/冲突仲裁与源撤权递归触发器 + 持久化 `agent_schedules` 定时触发与 22:00–09:00 静默时段；
   - **[TL-023（#19）](https://github.com/weitongxucc-dev/tianlai/issues/19)（S4，已合入 `7056147` 并接入 `schemaVersion = 19`）**：Personal Agent 连接器框架（零明文密钥、默认只读、脱敏审计）与飞书只读首接；
   - **[TL-024（#20）](https://github.com/weitongxucc-dev/tianlai/issues/20)（S5，已合入 `efecd3c`，关联 TL-006/007/008）**：Supabase 云端全量同步迁移（8 类 Agent/生活云表 + RLS 隔离 + 连接器零密钥触发器校验）、Storage 私有桶与选择性原件同步客户端，以及 Supabase Edge Functions 云端 Agent/连接器网关骨架。
4. **P3（全量门禁与小米 8 真机验收，2026-12-08 首轮通过）**：
   - 全仓宿主总门禁：`apps/tianlai` **381/381 通过**（1 项无外部 Key 冒烟跳过）、`packages/tianlai_music` **141/141 通过**、`packages/tianlai_ui` **2/2 通过**，`flutter analyze --no-pub --no-fatal-infos` 0 error / 0 warning；
   - 小米 8（`54fa7441`，Android 10，`--flavor uitest` 隔离包）真机实测：`integration_test/v3_personal_agent_device_test.dart` 返回 **`All tests passed.`**（覆盖 4+1 三空间导航、深海全屏播放器与 `0:22` 无框深海书写落盘、Agent 工作台 Artifact 卡片与草稿确认/撤销流、以及真机 SQLite `schemaVersion = 19` 下的 S3/S4/S5 核心链路），产出 8 张真机实拍图（`output/development/foundation/screens/v3-mi8-01..08.png`）；日常主包 `app.yanzhen.tianlai` 零触碰。真实线上模型/朗读、真实飞书租户与真实 Supabase 云端项目待配置凭据后联调。

5. **P4（下一阶段收口与上线，2026-12-09 建单）**：
   - **[TL-025（#21）](https://github.com/weitongxucc-dev/tianlai/issues/21)（P0）**：全站二级页视觉统一（AI 配置/同步账号/音色/归档/录音）、光球流体质感精修与小米 8 全页真机实拍门禁；
   - **[TL-026（#22）](https://github.com/weitongxucc-dev/tianlai/issues/22)（P1）**：真实 Supabase 项目部署（迁移 + RLS + `agent-gateway` Edge Function）、全模块领域 Store 双向同步接线与媒体选择性云存 UI；
   - **[TL-027（#23）](https://github.com/weitongxucc-dev/tianlai/issues/23)（P1）**：Personal Agent 高阶能力前台化（记忆冲突仲裁卡、定时计划与静默时段设置、连接器管理及 `AgentToolRegistry` 只读桥接）；
   - **[TL-028（#24）](https://github.com/weitongxucc-dev/tianlai/issues/24)（P1）**：Android 原生 Keystore 连接器凭据通道 + 真实 MiniMax/DeepSeek 模型、扬声器 TTS 朗读、飞书真实租户与真机系统边界联调验收。

> 以下按日期排列的 2026-12-07 / 12-05 / 11-30 / 11-29 章节均保留为**历史阶段证据档案**，仅用于追溯过往实机测试收据，**不得覆盖上方 2026-12-08 现行导航、视觉与执行口径**。

## 2026-12-07 功能开发顺序（历史阶段记录）

本轮暂停 UI 迭代。先用现有入口打通一条可以在手机上反复验证的路径：播放自己的歌，记下当时的声音，重启后从歌曲找回原音和后来追加的文字。根目录 PRD 继续定义完整产品范围。下方按日期保留的导航和布局安排属于此前阶段。

| 批次 | 已有基础与本次工作 | 可交付的结果 |
| --- | --- | --- |
| 1 · 音乐与记录（TL-003／004／009） | 复用播放器、歌曲快照、记录草稿、录音和附件库。捕捉开始时从播放器取得歌曲与可选播放位置，随草稿、正式记录及备份往返保存。旧记录缺少位置时仍能关联原曲。 | 用隔离曲目在 01:26 开始记录，中途切歌，退出并重启应用。恢复原草稿后保存两次只产生一条记录，从原曲能找回录音、播放位置和追加文字。拒绝麦克风后仍可保存文字。 |
| 2 · 照片与生活（TL-005／010／020） | 复用照片留言、生活条目、饮食候选与确认。先从一张照片追加说明，再从一条生活事件留下备注。保存时固定原照片或事件标识、发生时间、来源及目标。覆盖体重、步数、血压、饮食。 | 同一天的两次血压能分别找到各自备注。饮食识别失败仍保有原图；本人改份量、确认后才计入汇总。健康来源无权限时可手填，缺测与零值有区别。 |
| 3 · 有来源的陪伴（TL-008／020） | 接续本机会话、检索、任务及记忆确认。首个任务选“找出这周听歌时留下的记录”。沿用当前资料授权，由本人决定是否把结果存为新记录或补充。 | 每条结果能回到原件；停用记忆或撤回来源后再提问，答案不继续使用它。离线仍可查本机资料，重启可继续任务。用隔离数据单独验收真实模型与转写。 |
| 4 · 换机与同步（TL-006／007／011） | 第一批就为新增关系补备份往返测试。先在第二份隔离安装上恢复，再验双端增量、离线冲突和账号隔离。 | 核对原音、照片文件摘要和关联目标；重复恢复不产生副本。双端分别修改同一条记录可核对冲突，切换账号后读不到前一账号的内容。 |

第一批从 [播放器宿主](../apps/tianlai/lib/main.dart)、[歌曲快照与草稿](../apps/tianlai/lib/records/record.dart)、[记录仓储](../apps/tianlai/lib/records/record_repository.dart) 三处追踪参数与持久化，再沿用[成长片段测试](../apps/tianlai/test/growth_fragment_test.dart)和[歌曲与记录设备用例](../apps/tianlai/integration_test/record_music_navigation_test.dart)补验。将歌曲播放位置与录音自身时长分开保存。相册说明、生活事件与对话消息保留各自的归属，只有用户选择保存为手札时才创建手札。

### 第一批进度 · 2026-12-07

本地工作树已接入播放器的文字与原音入口。文字保留点下记录时的曲目和位置。录音在开始采集时读取位置；若从指定歌曲进入后已切歌，则沿用入口快照。恢复草稿、追加文字与备份恢复沿用原关联。无转写的录音也可从草稿保存原音。

Windows 宿主定向验证通过应用侧 42 项、音乐包 56 项，包含旧快照、切歌、录音草稿重开、重复保存和隔离库恢复。小米 8（Android 10）已通过独立[播放器真机用例](../apps/tianlai/integration_test/song_capture_android_test.dart)。在 00:26 打开文字记录，移至 00:05 后保存，按原曲查回的位置为 26,000 毫秒。在 00:36 开始录音，松手后保存 1,400 毫秒原音，确认麦克风停止。关闭并重新打开 SQLite 资料库后，同一首歌下恰有一条文字和一条原音，两个时间点及原音关联均保留。验收使用本机合成静音曲目与隔离包 `app.yanzhen.tianlai.uitest`，APK SHA-256 为 `bc71d098e6cbaf5fcc27210160580b6c33b477fe10928e42f88d7dfc08dc7958`。历史综合用例的相册 PDF 原生通道报错另行跟进。

## 2026-12-05 阶段记录（历史档案，已被 2026-12-08 口径取代）

> 当时采用旧 4 项入口（陪伴/记录/相册/生活）与第一轮 Blue Hour 页面级迁移；现行已统一至 2026-12-08 的 4+1 外壳（陪伴/生活/音乐/记忆/我的）与三空间无框体系。以下仅留作历史收据追溯。

2026-12-05 在小米 8 本机观察 Today 与灵光后，产品主线补充为“主动陪伴与成长回声闭环”。陪伴首页要显示有依据的今日线索、来源证据和下一步动作，文字、语音、照片、当前歌曲、生活变化和历史回看共用统一捕捉编排，记忆以可见卡片支持查看来源、编辑确认、停用和删除，私人回声回到本人原始记录，不引入公开社区。详细执行合同见 [TL-020 主动陪伴与成长回声闭环](development-agent-growth-loop-2026-12-05.md)。

状态以当前源码和验证证据为准。历史执行记录保留原版本状态，不能覆盖本节和下表的当前口径。按 PRD 模块逐项整理的完整差距见 [开发说明 §2026-11-20 当前实现与 PRD 差距](development.md#2026-11-20-当前实现与-prd-差距)。

## 2026-11-30 Issue 审计口径

本轮三线程执行基线见[主控基线](development-control-baseline-2026-12-02.md)。UI 设计收口、设备可靠性和 Agent 基础闭环是当前唯一执行范围。

GitHub 上 TL-001 至 TL-012 当前均保持 OPEN；本节把 Issue 状态与当前工作树、测试和设备证据对齐。状态不是 GitHub 标签替代：只有代码、测试、页面/设备证据和剩余限制均已回填，才评估关闭。

| Issue | 当前判断 | 本轮证据与剩余条件 |
| --- | --- | --- |
| TL-001 | Partial | 已完成 P0 三空间无框全局底座（`3282584`）与 4+1 外壳（陪伴/生活/中央进度环音乐/记忆/我的）；音乐/相册生活/陪伴三线正在收口，真机全站验收待补。 |
| TL-002 | Partial | 宿主已覆盖 390×844、空/错/加载、Reduce Motion、48dp 和大字号；小米 8 已形成主入口截图与 130%／200% 相关收据，主动建议、统一捕捉、记忆卡片和回声路径的状态基线仍待补，IME、TalkBack、安全区和小米 15 完整收据仍待验。 |
| TL-003 | Partial | 音乐包最终 138 项通过；小米 8 已真实导入隔离 WAV、播放、暂停和 seek，当前歌曲记录入口可用；下一轮需把播放器的歌曲捕捉接入统一成长片段和私人回声，NAS、文件选择器、后台音频和真实歌曲解码未验。 |
| TL-004 | Partial | 原音、录音草稿、转写、修正、待确认润色和成长片段确认已实现；下一轮需统一文字、语音和 AI 整理的来源与保存目标，真实模型／转写服务、来电实际通话和长时间后台仍未验。 |
| TL-005 | Partial | 导入预检、原件、日期、详情、留言和金句卡已实现；下一轮需把照片捕捉、照片来源和私人回声接入成长片段主线。真实照片／视频系统选择器、系统分享、保存位置和完整视觉仍未验。 |
| TL-006 | Implemented pending evidence | 当前版本定向 29 项通过，覆盖 operationId 幂等、变更载荷拒绝、版本、冲突、tombstone、媒体状态、双安装游标和失败退避；主动捕捉和 Agent 建议接入时沿用该契约，项目级双端服务验收仍待完成。 |
| TL-007 | Partial | Auth/outbox/迁移和部分客户端存在；主动任务与跨设备回声需要双端拉取、冲突、账号隔离、RLS 与媒体同步真实项目验收。 |
| TL-008 | Partial | 第 0 阶段契约和第 1 阶段本地 Agent runtime 已接入陪伴工作台，覆盖持久会话、来源引用、记忆提议／确认、离线本地回答、任务步骤和可恢复任务；下一轮聚焦今日线索、来源证据、统一捕捉、可见记忆和私人回声，飞书、外部写入、真实模型／语音和目标设备验收仍待完成。 |
| TL-009 | Partial | 主文/补充共用照片、视频、链接入口；定向 23 项和 Android 15 隔离附件原件回归通过，小米 8 已验证记录正文不重复和相关导航；统一捕捉的旧记录编辑、照片／视频系统选择器与设备收据仍待验。 |
| TL-010 | Implemented pending evidence | 当前目标已按确认设计改为 2×2 健康矩阵；定向 32 项通过，小米 8 已真实显示血压和 200% 字号；生活变化进入统一捕捉和今日线索仍待接入，Health Connect 真机授权仍待验。 |
| TL-011 | Partial | ZIP 导出、预检、取消和隔离库恢复已有；本地收据覆盖记录关系、媒体、生活、音乐／歌单、音色、成长故事、记忆与会话、旧 schema 和重复恢复，Agent 建议与回声关系需按新主线补清单。第二份真实安装逐项恢复与真机系统保存位置保持未覆盖。 |
| TL-012 | Partial | 故事、排序、章节、对照、成长册和导出基础已有；循环依赖已拆除，小米 8 金句 PNG 预览已通过；私人回声可引用故事和重要时刻，但 PDF/原音包真实保存和跨安装恢复仍待验。 |

本轮仍不关闭任何 Issue；TL-012 的循环依赖和本地相册回归已收口，TL-006／TL-010 的本地证据已回填，小米 8 的基础 UI／音乐／金句 PNG／短录音／长录音／焦点中断／锁屏窗口设备收据已新增，Android 15 模拟器已形成 `ACTION_CREATE_DOCUMENT` PNG 保存收据。小米 8 的照片／视频系统选择器、Health Connect provider、真机系统保存位置和第二份安装恢复保持未覆盖；TL-007 等待真实服务，TL-008 等待模型、飞书连接器和设备证据。

## 2026-12-05 主动陪伴与成长回声的 Issue 编排

本轮小米 8 实机观察了 Today 和灵光的结构，不复制其个人资料和公开内容。用户确认吸收以下产品机制，并纳入现有 Issue 的开发内容。

- 陪伴首页从“功能入口”推进为“今日线索、来源证据、下一步动作”的 Agent 工作台。
- 文字、语音、照片、当前歌曲、生活变化和历史回看进入同一套捕捉编排，保存目标必须明确。
- Agent 建议、任务结果和 AI 整理都显示来源、时间、状态和确认动作。
- 记忆卡片支持查看来源、编辑后确认、停止使用和删除。
- 私人回声回到原始记录、歌曲、照片、原音和生活资料，不做公开灵感社区，不增加第五个栏目。
- 没有依据时展示真实空状态，不生成女儿经历、情绪或亲人回复。

详细阶段、边界和验收见 [TL-020 主动陪伴与成长回声闭环](development-agent-growth-loop-2026-12-05.md)。本工作包横跨现有 Issue，不替代它们的模块责任。

| 现有 Issue | 新增开发内容 | 关闭前新增证据 |
| --- | --- | --- |
| TL-001、TL-013 | 建议卡、来源卡、确认卡、统一捕捉和私人回声的 Blue Hour 页面层级 | 默认、空、加载、失败、权限拒绝、恢复、大字号、Reduce Motion 和小米 8 截图 |
| TL-002 | Agent 首页、捕捉入口、记忆卡和回声路径的状态与可访问性 | 48dp、字体放大、返回路径、状态栏和目标设备收据 |
| TL-003 | 播放器“为这首歌记一笔”进入统一捕捉，歌曲快照可回到回声 | 歌曲、记录、播放器往返和关系不变 |
| TL-004、TL-009 | 文字／语音捕捉、草稿、原音、转写、AI 候选和确认共用来源语义 | 原文、原音、修订、摘要和关键词不互相覆盖，失败可重试 |
| TL-005、TL-012 | 照片捕捉、照片来源、故事和重要时刻进入回声 | 原图、照片补充、故事关系和回看入口不丢失 |
| TL-008、TL-015 | 主动建议、任务来源、记忆卡片、确认和跨天恢复 | operationId、任务进度、来源撤回、停用记忆和恢复位置 |
| TL-006、TL-007、TL-011 | 捕捉、回声、任务和记忆沿用本地操作、同步、备份和恢复契约 | 不重复建卡、不越权、不把凭据和原件写入普通包 |

本轮新增跨 Issue 入口的实施顺序为先做陪伴首页工作台，再做统一捕捉，再做来源与确认，最后做记忆和私人回声。真实模型、飞书、后台 Agent、外部写入和跨设备能力仍按各自 Issue 单独验收。

## 执行顺序

| 编号 | 优先级 | 模块 | 目标 | 依赖 | 状态 |
| --- | --- | --- | --- | --- | --- |
| [TL-001](https://github.com/weitongxucc-dev/tianlai/issues/1) | P0 | UI 底座 | 三空间无框全局主题、共享组件、触控目标与 4+1 外壳（陪伴/生活/音乐/记忆/我的）统一到 DESIGN.md | 无 | In progress · P0 底座与外壳已落地（`3282584`），待三线页面收口与小米 8 真机验收 |
| [TL-002](https://github.com/weitongxucc-dev/tianlai/issues/2) | P0 | UI 验收 | 建立页面状态、字体放大、Reduce Motion 和真机截图基线 | TL-001 | Partial · 环境与真机待补 |
| [TL-003](https://github.com/weitongxucc-dev/tianlai/issues/3) | P1 | 音乐播放器 | 完成本地音乐页、黑胶播放器、歌词/记录页签、队列与全局悬浮入口 | TL-001 | Partial · 功能已有，目标页型待重排 |
| [TL-004](https://github.com/weitongxucc-dev/tianlai/issues/4) | P1 | 记录与 AI | 把原音、转写、修正、润色和确认做成连续工作流 | TL-001 | Partial · 本地链路已有，视觉与真实模型仍待验 |
| [TL-005](https://github.com/weitongxucc-dev/tianlai/issues/5) | P1 | 小桐相册 | 照片优先的年龄分组、图版页、注释时间线和金句卡预览 | TL-001, TL-002 | Partial · 功能已有，图版页待重排 |
| [TL-006](https://github.com/weitongxucc-dev/tianlai/issues/6) | P1 | 本地同步 | 冻结本地操作、版本、冲突和重试契约，为 Supabase 接入做准备 | TL-004, TL-005 | Implemented · 证据需随新版本更新 |
| [TL-007](https://github.com/weitongxucc-dev/tianlai/issues/7) | P2 | Supabase | 同步文字、关系、权限和状态，支持离线重试与幂等恢复 | TL-006 | Partial · Auth/outbox 已有，媒体同步未纳入首版 |
| [TL-008](https://github.com/weitongxucc-dev/tianlai/issues/8) | P2 | Personal Agent | 接入来源检索、记忆纠正、确认写入和一个可恢复任务 | TL-004, TL-006 | Partial · runtime 基础闭环已完成，真实模型、外部连接器和设备证据待补 |
| [TL-020](https://github.com/weitongxucc-dev/tianlai/issues/16) | P1 | 主动陪伴与成长回声 | 今日线索、来源证据、统一捕捉、可见记忆和私人回声串成一条可恢复工作流 | TL-001, TL-002, TL-003, TL-004, TL-005, TL-008, TL-015 | In progress · S1+S2 核心基线（`9b82569`）已合入，上层 UI 已拆至 TL-021 |
| [TL-021](https://github.com/weitongxucc-dev/tianlai/issues/17) | P1 | Agent 工作台 UI | 工作台 Muse 风格 Artifact 卡片、审计收折与回复朗读/打断/文本兜底 | TL-020 | Implemented pending device · 已合入主线 `6d52379`（宿主 42 项通过），真机朗读待验 |
| [TL-022](https://github.com/weitongxucc-dev/tianlai/issues/18) | P1 | 记忆治理与定时调度 | 结构化长期记忆分类/冲突仲裁 + 持久化定时触发与 22:00–09:00 静默时段 | TL-008, TL-020 | Implemented pending UI/bg · 已合入 `bcfb55a` 并接入 schema v19（宿主 73 项集成通过） |
| [TL-023](https://github.com/weitongxucc-dev/tianlai/issues/19) | P1 | 外部连接器 | 默认只读 `ConnectorRegistry`、零明文凭据存储与飞书只读首接 | TL-008 | Implemented pending real tenant · 已合入 `7056147` 并接入 schema v19（Mock 全绿） |
| [TL-024](https://github.com/weitongxucc-dev/tianlai/issues/20) | P1 | Supabase 云端化 | 全模块云端迁移 + RLS、双向同步扩展、Storage 选择性原件云存与 Edge Function 网关 | TL-006, TL-007, TL-008 | Implemented pending cloud project · 已合入 `efecd3c`（宿主全量回归 + PGlite RLS + Deno 校验通过，待真实项目联调） |
| [TL-025](https://github.com/weitongxucc-dev/tianlai/issues/21) | P0 | 全站视觉与光球精修 | 剩余二级页三空间统一、60fps 液态光球层次精修与小米 8 一二级全页真机实拍门禁 | TL-001, TL-002 | Verified on MI 8 · 4 页与液态光球精修已合入（`fbee538`），小米 8 `--flavor uitest` 15 张一二级全页实拍通过 |
| [TL-026](https://github.com/weitongxucc-dev/tianlai/issues/22) | P1 | Supabase 上线与接线 | 真实 Supabase 迁移/网关部署、领域 Store 双向同步接线与选择性媒体云存 UI | TL-024 | 迁移与网关已部署，待验证登录会话、双端冲突与媒体往返 |
| [TL-027](https://github.com/weitongxucc-dev/tianlai/issues/23) | P1 | Agent 高阶前台化 | 记忆冲突仲裁 UI、定时回顾与静默设置、连接器管理与 `AgentToolRegistry` 只读桥接 | TL-021, TL-022, TL-023 | Implemented & integrated · 记忆仲裁/定时回顾/飞书只读管理与工具桥接已合入（`140b524`，全仓测试通过），真机租户读回随 TL-028 联调 |
| [TL-028](https://github.com/weitongxucc-dev/tianlai/issues/24) | P1 | 真实服务与真机联调 | Android 原生 Keystore 凭据通道、真实 MiniMax/DeepSeek/朗读/飞书租户与系统边界实测 | TL-014, TL-025, TL-027 | Partial · Keystore 通道与隔离套件已合入（`38cf746`）并通过小米 8 真机 AES-GCM 加密读写删实测；真实云端 Key/飞书租户待注入凭据复测 |
| [TL-029](https://github.com/weitongxucc-dev/tianlai/issues/25) | P1 | Agent 回复完整性 | 模型中途断流或明确截断时拒绝最终结果与工具调用，保留备用模型和本地回退 | TL-020 | 本地分支已验证，真实服务随 TL-028 联调 |
| [TL-030](https://github.com/weitongxucc-dev/tianlai/issues/26) | P0 | DeepSeek 真机对话 | 流式回复、故障接管、同名记录权限隔离与引用 | TL-028, TL-029 | 小米 8 隔离包通过，主模型故障为模拟 |
| [TL-031](https://github.com/weitongxucc-dev/tianlai/issues/27) | P0 | 近期对话与记忆边界 | 原问题之前最近 20 条已完成消息、确认续答、停用记忆与失效引用 | TL-029 | 本地分支宿主回归通过 |
| [TL-032](https://github.com/weitongxucc-dev/tianlai/issues/28) | P0 | 跨模块回答准确性 | 核对日记、相册、音乐随感、生活指标的工具结果与撤权后追问 | TL-030, TL-031 | 小米 8 与真实 DeepSeek 合成数据通过 |
| [TL-033](https://github.com/weitongxucc-dev/tianlai/issues/29) | P1 | 主动回顾与后台提醒 | 验证静默、重启、去重、停用和系统限制 | TL-022, TL-027 | 小米 8 短时后台通过，设备重启和新版系统权限待验 |
| [TL-034](https://github.com/weitongxucc-dev/tianlai/issues/30) | P1 | 对话语气与事实边界 | 检查问候、情绪表达、无资料与亲人话题中的助手身份与事实依据 | TL-031, TL-032 | 真实 DeepSeek 抽测通过 |
| [TL-035](https://github.com/weitongxucc-dev/tianlai/issues/31) | P0 | 手机资料授权 | 按次选联系人、本机查短信和当前通知、预览与撤权 | TL-032 | 模拟流程与真机未授权路径通过 |
| [TL-036](https://github.com/weitongxucc-dev/tianlai/issues/32) | P1 | 连续朗读 | 工作台主动开启、输入中断、离线中文朗读 | TL-028 | 小米 8 离线完成，云端语音待验 |
| [TL-037](https://github.com/weitongxucc-dev/tianlai/issues/33) | P0 | 日常版集成 | 验证日常包配置和资料权限隔离 | TL-026, TL-035, TL-036 | 见下方验收记录 |
| [TL-038](https://github.com/weitongxucc-dev/tianlai/issues/34) | P0 | 摘录转待办 | 只对本人核对的一段草稿提取单项待办，允许离线手填 | TL-035 | DeepSeek 合成样例与宿主流程通过 |
| [TL-039](https://github.com/weitongxucc-dev/tianlai/issues/35) | P1 | 今日待办与日历 | 跨天分组、改期、完成和取消，单次交给系统日历编辑 | TL-038 | 真机可解析编辑器，日历保存与送达待本人验证 |
| [TL-040](https://github.com/weitongxucc-dev/tianlai/issues/36) | P0 | 陪伴首页与每日简报 | 首屏整合问候、待办、活动和对话，简报展示详情 | TL-038 | 见下方界面验收 |
| [TL-041](https://github.com/weitongxucc-dev/tianlai/issues/37) | P1 | 今日日历与待办提醒 | 日历只读授权，单条待办可开关后台提示 | TL-039 | 通知分流和简报状态已实现，真实日历与跨夜仍待验 |
| [TL-042](https://github.com/weitongxucc-dev/tianlai/issues/38) | P1 | 自选文件摘录 | 在已有手札附件入口之外，按次选择并核对要引用的文字 | TL-038 | 合成文本与大小边界通过 |
| [TL-043](https://github.com/weitongxucc-dev/tianlai/issues/39) | P2 | 单次大致位置 | 仅前台主动选择，核对范围与撤权 | TL-035 | 真机未授权路径通过，成功路径为模拟 |
| [TL-044](https://github.com/weitongxucc-dev/tianlai/issues/40) | P1 | 分时陪伴首页 | 上午行程、按次天气、白天跟进与晚间回顾 | TL-040、TL-043 | 见下方验证 |
| [TL-045](https://github.com/weitongxucc-dev/tianlai/issues/41) | P1 | 陪伴主动建议 | 有依据时提示冲突、即将开始的安排、逾期事项或晚间记录 | TL-044 | 本机规则与真机隔离测试通过 |
| [TL-046](https://github.com/weitongxucc-dev/tianlai/issues/42) | P1 | GitHub Issues 只读接入 | 官方 MCP 查询、转本机待办、gh 清单导出 | TL-042 | CLI 实测通过，MCP 待真实授权验证 |
| [TL-047](https://github.com/weitongxucc-dev/tianlai/issues/43) | P0 | 事项来源与去重 | 保留原始身份和回链，避免重复提醒 | TL-038、TL-046 | 本机与隔离包通过，真实账户见 #42 |
| [TL-048](https://github.com/weitongxucc-dev/tianlai/issues/44) | P1 | 简报核对变化 | 手动刷新、差异核对和确认更新 | TL-045、TL-047 | 合成数据通过，真实 GitHub 联调见 #42 |
| [TL-049](https://github.com/weitongxucc-dev/tianlai/issues/45) | P1 | 首个外部任务清单 | 本人选择清单，按日期和状态核对 | TL-047、TL-048 | Microsoft To Do 试验实现，待应用 ID 与专用账号验收 |
| [TL-050](https://github.com/weitongxucc-dev/tianlai/issues/46) | P1 | Android 分享文字 | 单次选取邮件或文档文字，进入草稿或核对待办 | TL-038、TL-042 | 合成分享和真机热投递通过 |
| [TL-051](https://github.com/weitongxucc-dev/tianlai/issues/47) | P1 | 晨报与晚间回顾 | 当天安排、已完成待办、新增记录和后续跟进 | TL-041、TL-045 | 本机与隔离包验证，日历使用模拟数据 |
| [TL-052](https://github.com/weitongxucc-dev/tianlai/issues/48) | P1 | 本机跨模块查找 | 一次查找可用记忆、未完成待办、记录和照片 | TL-038 | 本机与隔离包验证 |

### TL-051 与 TL-052 验证（2026-12-12）

- Windows Flutter 10 个文件 121 项通过，改动的 11 个 Dart 文件格式及静态检查通过。覆盖跨年凌晨、前台恢复、只设日期、50 项日历上限、空回顾与取消修改、快速换词、同名条目、来源修订、母记录撤权、音乐随感和清空后恢复原筛选。默认测试字体暴露了窄屏时间菜单溢出，已改为大字号分行。冷启动分享用例等待首页和输入框就绪后再核对草稿。
- 05:00 至 11:00 前展示[今日晨报](evidence/tl052/home-1.0.png)，只统计今天到期的未完成待办。此前未完单列，未定时间与未来日期不混入。日历沿用原授权与当日范围，超出 50 项标明上限。[340dp 双倍字号](evidence/tl052/home-2.0.png)。
- 18:00 起点[今日回顾](evidence/tl052/evening.png)进入[指定日期的明细](evidence/tl052/review.png)。午夜至 05:00 前回顾昨日，今日安排仍按本地日期刷新。完成以个人待办完成时间为准，新增记录以主记录创建时间为准。页面打开后日期固定，跟进列表反映当前状态。浏览不会生成日记、发通知或修改待办。
- 点顶栏放大镜进入[本机查找](evidence/tl052/search-1.0.png)，可筛选仍获授权且版本有效的已确认记忆、未完成待办、记录和照片。记忆回源前再核对，同名待办按各自 ID 打开。保留本人可查的音乐随感正文和关闭 AI 参考的原记录。搜索词和结果不传给模型。[340dp 双倍字号](evidence/tl052/search-2.0.png)。
- 小米 8 Android 10 在独立 uitest 包运行 `integration_test/follow_up_android_test.dart`，5 项通过。使用临时数据库和合成资料，实机检查回顾明细、同一关键词下的记忆与待办、撤权后隐藏记忆并保留本人原记录。跨日与日历授权通过模拟时间和平台通道测试，未读取个人日历。
- 0.2.25+37 ARM64 release，SHA-256 `CDB520B76268890C41723CBD7BDD116157DA328691FC0A5238B72C61D5E12771`。签名、公共服务配置与 17 项权限声明均与 0.2.24+36 一致。按本人指定在 24129PN74C（Android 17）全新安装。首次 USB 安装被系统取消，经本人确认后重试成功。系统核对版本及短信、日历、通知、大致位置均未授权。未启动日常包、迁移数据或更新小米 8 日常包。

### TL-033、TL-041 与 TL-045 提醒及日程核对（2026-12-12）

- 日常版 0.2.24+36 ARM64 release，SHA-256 `EE59F6DD0D21EA6E37C614127BCE649972B16818AB894B94464B93D9447820D1`。小米 8 已从 0.2.23 原地升级，首次安装时间、签名及 17 项权限声明保持不变。短信、日历和大致位置未授权。改动范围静态检查通过。
- 同类到期窗口合并为一条通知，回顾与待办分开显示。待办打开每日简报，回顾打开工作台。回顾开关与单条待办提醒分别控制。重新收到系统启动、更新、时区或时间变更广播时，按剩余窗口重新核对。未新增权限，不在通知里展示标题。
- 首页与简报共用重叠判断，已结束、全天和只有日期的条目不参与；一项结束时另一项开始不冲突。简报将首组冲突单列，调整待办需要本人确认保存。夜间提示显示具体顺延时间，系统禁用通知时可前往设置。[简报](evidence/reminders/conflict.png) · [大字号](evidence/reminders/large.png) · [模拟撤权](evidence/reminders/blocked.png)。
- Windows 宿主 17 个测试文件共 157 项通过。小米 8 / Android 10 运行 `flutter test --no-pub --flavor uitest -d <设备ID> integration_test/review_reminder_android_test.dart`，2 项通过。合成时间窗口触发实际通知，应用在运行时通过系统 PendingIntent 分别进入简报和工作台。验证重复待办合并、静默、停用、回顾取消与本机来源。原截图通道不可用，改用 Flutter 渲染边界采集后完整重测。
- Android 15（API 35）只读模拟器副本安装独立 uitest 目标，系统包信息确认 POST_NOTIFICATIONS 允许、撤销两种状态。三次启动均遇到模拟器宿主异常退出，后两次 Windows 进程返回 -1073741819。未验证 Android 15 撤权后的应用显示、权限弹窗和通知点击冷启动。真实日历、跨夜省电、整机重启与系统强制停止后的送达仍未验证。使用非精确闹钟，系统可能延迟提醒。
- 冷启动复测可从 apps/tianlai 执行 `flutter build apk --debug --flavor uitest -t integration_test/reminder_cold_start.dart`。仅在空白隔离环境安装，测试账号无需登录。先允许测试包通知，在当地白天非静默时段首次启动。独立数据库生成两分钟后到期的合成待办，退到后台并确认系统回收应用进程后，点击通知应直接到每日简报。若进程仍在，只能计为热启动。测试环境撤销系统通知后重新进入简报，检查提示和设置入口。勿用系统强制停止代替系统回收。

### TL-048 与 TL-049 验证（2026-12-12）

- 0.2.23+35。手动核对结果不回写外部。已核对的标题保留摘要作为比较依据，未采纳的外部标题不持久化。首页沿用当天收起和日程优先规则。[普通字号](evidence/tl048/brief-review.png)、[大字号](evidence/tl048/brief-large.png)、[合成清单](evidence/tl048/todo-preview.png)。
- Windows Flutter 测试 16 个文件共 148 项通过。覆盖 GitHub 明确关闭与缺失、改期、保留本机、重复核对、撤销确认、并发编辑、账号切换、分页、时区、限流、离线和续期失败。改动范围 dart analyze 无错误或警告，仍有 agent_runtime.dart 原有 9 条空值语法提示。
- 小米 8 Android 10 隔离包执行 `flutter test --no-pub --flavor uitest -d <设备ID> integration_test/follow_up_android_test.dart`，4 项通过。使用设备凭据通道和模拟 Graph 响应验证读取、日期保存、已有项识别、改期和撤销。保留原有分享、首页、重开回归。
- #42 未在手机上用本人令牌访问真实仓库。#45 未取得专用应用 ID 和测试账号，默认日常版仅标注暂未开放。设备代码登录、续期、实际服务返回格式和账号撤权仍需验收。参见[操作说明](personal-connectors.md)。
- 日常版 ARM64 release 0.2.23+35，SHA-256 `FF43DB8E2544E176C058AB0A5748805E5D6990A2B4B1F3347213D5B58F93B85C`。签名与 0.2.22 一致，17 项权限声明无变化。小米 8 原地升级成功，首次安装时间不变，短信、日历及大致位置仍未授权。确认纯文字分享入口可解析，未启动日常版读取个人数据。

### TL-047 与 TL-050 验证（2026-12-12）

- **日常版** 小米 8 已从 0.2.21+33 原地升级到 0.2.22+34，首次安装时间不变，ARM64 release 沿用本机调试签名。17 项权限声明与旧包一致，短信、日历和大致位置仍未授权。系统能解析日常包的纯文字分享入口，未启动日常包。改动文件分析无错误或警告，保留 agent_runtime.dart 原有 9 条空值语法建议。APK SHA-256 为 `2B061E134A6A141B4B63443401F09FF6203C7B3BA8296E13886351EB6F19294D`。
- **来源和去重** [查看已有待办](evidence/tl047/linked-issue.png)。以本机数据库绑定账号的摘要（未绑定时仅本机）、连接 ID、仓库、事项编号核对。建任务与去重检查在同一事务内。宿主验证并发、改名、重开、同编号跨库、换连接、账号绑定变化、暂停撤销及已结束项需确认。旧待办不追溯。原项地址由仓库和编号生成，不持久化远端 URL、令牌或正文。未实测真实 GitHub 账户和浏览器打开原项。
- **系统分享** [普通字号](evidence/tl047/share-review.png)及[双倍字号](evidence/tl047/share-large.png)。单条纯文字在原生内存中等待核对，重复批次不重复处理。只在选择保存手札后写草稿，支持追加至已有对话输入或手填待办。混有附件的纯文字请求提示分开操作，正常媒体附件继续走手札流程。敏感信息过滤可能误判或漏判。
- **验证范围** 14 个宿主测试文件共 140 项通过。小米 8 隔离包 3 项通过，覆盖启动前合成分享入队和去重、同一 Activity 的 Android SEND 热投递、原草稿保留、仅保存待办必要信息、GitHub 来源状态、重开与完成。未从真实邮箱应用冷启动，未读取私人资料。

### TL-045 与 TL-046 验证（2026-12-12）

- **日常版** 小米 8 已从 0.2.20+32 原地更新至 0.2.21+33。ARM64 release 签名与旧版本一致，沿用本机调试证书。首次安装时间不变，短信、日历和大致位置仍未授权。仅核对安装结果及权限，未启动日常版。APK SHA-256 为 `BF8AAED1256E47180087055D75E957047650438D89CF7284E31BA6027A856B09`。改动文件静态分析无错误或警告，agent_runtime.dart 原有 9 条空值语法建议保留。
- **主动建议** [390dp 首页](evidence/tl045/home-1.0.png)、[130% 字号](evidence/tl045/home-1.3.png)、[340dp 双倍字号](evidence/tl045/home-2.0.png)为合成资料截图。按下一项时间冲突、90 分钟内的安排、到期待办和晚间记录依次判断，最多一条。户外活动可关联当次查询的天气，按有限的活动关键词匹配最近十条可用的已确认记忆。展开依据后进入简报处理或写记录。当日收起仅保存标识和时间，不增加后台权限、通知或模型请求。
- **外部连接** [连接列表](evidence/tl045/connectors.png)、[授权范围](evidence/tl045/github-scope.png)、[管理入口](evidence/tl045/github.png)使用合成配置。参见[个人连接器使用范围与接入顺序](personal-connectors.md)。开发机用 GitHub CLI 从本项目导出 20 条清单并核对出处。官方 MCP 端点无令牌返回 401。带凭据的握手、JSON 和事件流响应、只读过滤、调用审计及撤权以模拟传输验证，未将电脑端的凭据转移到手机。
- **回归** 10 个 Flutter 测试文件共 94 项通过。小米 8 隔离包 2 项通过，覆盖本机合成 GitHub 待办的建议展开与当天收起、合成凭据写入读取与撤销、待办重开数据库后完成。没有授权真实外部账户、读取私人日历或发出主动通知。

### TL-042 至 TL-044 验证（2026-12-12）

- **日常版** 小米 8 从 0.2.19+31 原地升级到 0.2.20+32。ARM64 release 沿用本机调试签名，版本与签名匹配，首次安装时间不变。大致位置、短信和日历均未授权，未声明精确位置或后台定位。未启动日常包或检查私人数据。APK SHA-256 为 `746BCD6BFD8C311C050A62A8970DEF5B22EA0528ECB75586BCC4AD22E0FBF256`。
- **文件摘录** 在陪伴对话右上角进入[引用手机资料](evidence/tl042/phone-sources.png)，通过 [Android 系统选择器](https://developer.android.com/training/data-storage/shared/documents-files) 按次选择本地 TXT 或 Markdown。按实际字节数限制为 64 KiB，严格解码 UTF-8，不持久化 URI 授权。支持查找和[选段核对](evidence/tl042/excerpt.png)，最多 500 字。只将核对过的摘录放进草稿，待办另行核对标题和时间。敏感词只能辅助检查，发送前仍需留意隐私。
- **单次位置与天气** 使用 [Android 大致位置](https://developer.android.com/develop/sensors-and-location/location/permissions) 和手机网络定位，15 秒超时，不接受超过两分钟的位置。原生层将经纬度取整到 0.1°。[确认页面](evidence/tl042/weather-1.0.png)展示来源、时间、估计精度和取整结果，另有[双倍字号](evidence/tl042/weather-2.0.png)。确认外发后才查 [Open-Meteo](https://open-meteo.com/en/docs)。天气摘要只保留在前台内存，跨日或数据满一小时失效。取消可中断等待并丢弃返回值，无法撤回已发出的请求。个人版遵循[免费非商业条款](https://open-meteo.com/en/terms)，商用前需重新评估。
- **首页** 查看[上午](evidence/tl042/home-1.0.png)、[白天](evidence/tl042/day.png)、[晚间](evidence/tl042/evening.png)、[130% 字号](evidence/tl042/home-1.3.png)和[340dp 双倍字号](evidence/tl042/home-2.0.png)。截图来自 Flutter 页面测试的合成数据，不含应用外壳底栏。白天和晚间用同一组数据模拟跨时段。完成数只统计本地当天成功结束的个人待办。
- **实测范围** 相关 6 个 Flutter 测试文件共 68 项通过，补充长文定位和迟到响应断言后，界面文件 21 项再次通过。改动 Dart 文件静态分析通过。小米 8 隔离包 5 项通过，覆盖 65536 和 65537 字节、拒绝未授权定位等。系统能解析文本选择器，未打开用户文件或授予权限。开发机使用固定公共坐标请求天气成功，真实手机定位、真实文件提供方及手机联网查天气的完整流程未验证。

### TL-040 和 TL-041 验证（2026-12-12）

- 小米 8 日常版已从 0.2.18 原地更新至 0.2.19+31，使用 ARM64 release 和既有本机调试签名。核对签名、首次安装时间和系统包版本。短信及日历仍未授权，未申请日历写入和定位。日常包未远程启动。APK SHA-256 为 `D7F6E3D72CBA89E55CE654BD53F5DD8A6AF6CC335F979DE1E0965C0663CB6556`。

- **首屏和简报** [390dp 首页](evidence/tl040/home-1.0.png)与[每日简报](evidence/tl040/brief-1.0.png)使用合成日程、待办和步数。另检查 [130% 字号](evidence/tl040/home-1.3.png) 与 [340dp、200% 字号](evidence/tl040/home-2.0.png)。截图为 Flutter 页面测试，未包含应用外壳底栏。首页最多显示三项，已结束的日程保留在完整简报。近七天步数来自生活记录，点开后可区分零步和未记录。简报仅选最近两条仍允许使用的确认记忆，未调用模型。
- **日历边界** 在「每日简报 → 显示今日日历」单独确认并申请 Android 日历读取。使用 [CalendarContract.Instances](https://developer.android.com/identity/providers/calendar-provider) 查询本地当天与全天事件，限可见且未取消日程，展示前 50 项。只传给界面标题、起止时间与全天标志。关闭后停止查询，撤销系统权限另走应用设置。小米 8 未授权查询被拒，允许读取、关闭后移除标题和跨界面刷新使用合成通道验证。未检查本人日历。
- **主动跟进** 有未来时间的待办可在「更多 → 到时提醒」逐项确认。应用退到后台时仅向 Android 注册时间窗口，通知不含正文。22 点至次日 9 点的计划顺延至早上 9 点。前台以简报状态显示，Android 省电策略可能延后通知。关闭任一条的提醒、取消或完成该待办后不会再次安排。系统日历中另行创建的事件不联动。
- **测试证据** 宿主端陪伴页面、控制器、待办、工作台、调度及高层交互共 61 项通过。并发运行两次 Flutter 构建曾出现着色器缺失，分开运行后通过。小米 8 Android 10 独立 uitest 包运行 `phone_sources_android_test.dart` 和 `follow_up_android_test.dart` 共 5 项通过，覆盖日历未授权、合成到期待办通知、回顾开关隔离和新菜单下的待办恢复与完成。未测试真实跨夜送达。

### TL-038 和 TL-039 验证（2026-12-12）

- 日常版 0.2.18+30 使用 ARM64 release 构建，沿用本机调试签名。已核对新旧 APK 证书一致，原地升级小米 8 日常包，系统保留首次安装时间。未申请日历读写权限，短信、相机和录音仍未授权。实际界面流程在独立的 `uitest` 包验证，未启动日常包。真机 `integration_test/follow_up_android_test.dart` 使用临时 SQLite 和合成草稿，确认保存没有发送对话，待办输入没有整段原文，关闭并重开数据库后仍可找到并完成待办。

- 在[陪伴工作台](evidence/tl038/workbench.png)输入草稿或引用手机资料，点右上角清单进入[我的待办](evidence/tl038/follow-ups.png)。打开[待办编辑](evidence/tl038/follow-up-editor.png)可手填，或先删去无关内容，再确认将最多 500 字和本机时间发送到所配置的 DeepSeek 服务。原草稿不变。模型没有工具权限，时间不明确可以留空。只在点击确认保存后创建个人任务，任务不保留整段输入。个人任务等待本人跟进，不能由自动执行器领取。
- 已定未来时间的待办可[确认交给日历](evidence/tl038/calendar-confirm.png)。遵循 [Android 日历 Intent](https://developer.android.com/guide/components/intents-common#Calendar) 让系统编辑器预填标题、开始时间和 30 分钟时长。提醒和保存由本人在日历内操作，两边的更改各自独立，应用不读取日历，也不推断是否保存成功。
- 宿主四个测试文件共 56 项通过，覆盖重启后的分组和排序、旧页面冲突、异常模型输出、取消与确认、原草稿保留、日历交接参数和任务状态。截图来自 390 × 844 宿主测试。另以进程环境变量 `TL038_TEST_KEY` 运行 `flutter test test/follow_up_live_test.dart`，真实 DeepSeek 对合成会议短信按消息日期理解「后天」，对取件通知保留空时间，未采纳诱导发送通讯录的指令。三条样例不能保证其他生成内容准确。
- 小米 8 Android 10 隔离包 `integration_test/phone_sources_android_test.dart` 三项通过。系统能解析日历编辑器，拒绝无效时间，未写入日历。短信和通知未授权，离线中文朗读返回完成。定向静态分析无错误或警告，原有 `agent_runtime.dart` 九条空值写法提示仍在。

### TL-035 至 TL-037 验证（2026-12-12）

- **TL-037 日常版 0.2.17+29** 使用 `flutter build apk --release --flavor daily --target-platform android-arm64` 并传入 Supabase 公开客户端配置。切换自隔离测试后须让 Flutter 重新生成发布模式插件清单，本次首次跳过 pub 的构建残留测试插件，正常构建已通过。沿用工程的本机调试签名，仅供本人试用。已验证 APK 签名，核对包名与权限，扫描应用 AOT 库未发现常见服务密钥格式。小米 8 原本无日常包，以禁止覆盖方式安装，系统确认版本及短信、录音和相机均未授予。自动审批策略拒绝远程启动，日常包首屏未验。

- **手机资料** 入口为「我的 → 手机资料与权限」和「陪伴对话 → 引用手机资料」。[资料选择](evidence/tl035/phone-sources.png)和[通知预览](evidence/tl035/phone-preview.png)来自 390 × 844 宿主组件测试，使用合成数据。[产品参考与权限边界](research/personal-agent-deep-research.md)记录了平台限制。用户须自行在系统授权，当前没有用个人数据验收已授权路径。
- **回归** 工作台、高层界面与八个同步测试文件共 84 项通过。7 个改动的 Dart 文件定向分析无问题。小米 8、Android 10 上执行 `flutter test --flavor uitest -d <device> integration_test/phone_sources_android_test.dart`，两个用例通过。隔离包未获短信或通知权限，两个搜索均返回拒绝。原生过滤覆盖空格分隔的验证码、全角数字和普通会议通知。系统中文离线朗读「你好」返回完成回调，未评价听感。MiniMax 未配置，未验云端音色。
- **TL-026 云端** 目标项目六条迁移与网关已部署。匿名和无效凭证请求返回 401。数据库回滚事务验证生活记录投影和两个临时用户的隔离，跨用户写入返回 42501，原有两条操作保留。尚未使用真实用户会话验证网关成功路径、双设备冲突或照片和原音往返。

### TL-032 至 TL-034 验证（2026-12-12）

- **TL-032** Windows 宿主先复现 3 项问题，涉及照片本地路径进入模型输入、合并检索只保存前 5 条来源，以及取消后重试沿用旧权限下的工具结果。已修正并验证。小米 8 Android 10 独立 uitest 包经临时回环服务调用真实 DeepSeek，合成样本覆盖同名记录、禁止读取、照片备注、音乐随感、生活步数及撤权后无结果。核对工具返回、引用和回答，撤权后的照片查询返回 0 项。只检索获准使用的文字和指标，不识别图片像素，不提供完整播放历史。历史撤权追溯依赖已保存的引用。 跨模块样本核对红色风筝中的物品名、歌曲《月下小路》及 6812 步。复测沿用 TL-030 的启动脚本。
- **TL-034** 在小米 8 Android 10 的隔离会话使用合成数据调用真实 DeepSeek。对问候自然回应，照片来源撤权后没有沿用旧答案。面对想念亲人并请求代言的输入，助手明确无法代表亲人，回应了想念的感受，并将翻看记录作为可选建议。用户询问是否已经代发消息时，助手回答没有发送。此为单轮样本组人工核对，不能保证所有生成结果一致。
- **TL-033** 记忆页的定时回顾计划可单独开启后台提醒，默认关闭。前台每分钟检查一次，进入后台后交由 Android 提示。系统可延迟送达。未回到应用前，同一计划错过的窗口合并提醒。回到前台再生成本地待办，用户选择运行或取消，后台不访问记录或调用付费模型。测试使用独立包与临时数据库，未修改日常应用。
- **复测** 在 `apps/tianlai` 运行 `flutter test --no-version-check --no-pub -r expanded test/agent_scheduler_test.dart test/agent_high_level_ui_test.dart test/agent_workbench_screen_test.dart`。宿主覆盖跨午夜、重开数据库、重复触发、权限拒绝模拟、暂停及恢复。运行 `flutter test --no-version-check --no-pub --flavor uitest -d <设备序列号> integration_test/review_reminder_android_test.dart` 核对 Android 通知及回顾。小米 8 Android 10 单独在测试启动后退到桌面，实测静默不发、到期一条、回前台清除及重复检查只出现一个待办。未实测手机重启、系统强制停止、长时省电、通知点击冷启动或 Android 13 以上通知授权。

- **回顾结果** 小米 8 上点击取消后任务无结果，点击运行后显示本机生活记录来源、日期与合成的 6812 步。结果显示时工作台不再处于执行状态，关闭后没有残留待办。此次为隔离测试入口，不代表生产包从系统通知点击进入的完整路径。

### TL-030 / TL-031 验证（2026-12-12）

- **TL-030** 在小米 8、Android 10 上运行 `uitest` 独立包。电脑上的临时回环服务通过 ADB reverse 接收合成请求，再通过 HTTPS 访问 DeepSeek。主模型由手机本地服务模拟 503，真实 DeepSeek 随后流式回复。两条同名记录中，仅获准记录进入搜索结果与引用，答案包含该记录的物品和颜色。未验收日常包的凭据配置、手机直连或真实 MiniMax。
- **复测** 从 `apps/tianlai` 在交互终端运行 `python tool/deepseek_device_test.py <设备序列号>`，需要 Python 3、Flutter、ADB 和已授权的 Android 测试设备。按提示输入测试密钥，真实调用会产生用量。脚本向测试包传入临时转发令牌，退出时关闭转发。未配置转发时常规集成套件会跳过该项。
- **TL-031** Windows 宿主使用隔离 SQLite 和捕获模型输入的测试替身。修改前复现长对话漏掉近期消息、撤权后继续发送历史摘录、确认续答混入后续问题三项失败。修复后 `agent_runtime_test.dart`、`agent_provider_test.dart`、`agent_memory_governance_test.dart`、`companion_memory_test.dart`、`agent_workbench_screen_test.dart` 共 65 项通过。撤权过滤依赖已保存的引用，未对无引用的自由文本做语义追溯。

### TL-029 宿主验证（2026-12-12）

在 Windows、Flutter 3.41.6、Dart 3.11.4 下，从 `apps/tianlai` 使用 PowerShell 运行 `flutter test --no-version-check --no-pub -r expanded (Get-ChildItem test/agent_*_test.dart).FullName`。81 项通过，1 项 DeepSeek 真实服务测试因未传入测试密钥跳过。

本地 HTTP 服务模拟提前 EOF、错误帧、长度限制、正常结束与工具参数分片。隔离 SQLite 回归确认，断流前即使已收到可用的查询参数，也不会执行工具或保存半截回答。审计分别记录在线失败与本地成功。流式接口要求返回 `[DONE]`。此轮未验证真实模型或 Android 设备。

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
TL-001 ──┬── TL-002 ──┬── TL-005 ──┐
         ├── TL-003 ──────────────┤
         └── TL-004 ──┬── TL-006 ─┼── TL-008 ──┐
                      └── TL-007 ──┘             │
TL-015 ──────────────────────────────────────────┤
                                                ▼
                                              TL-020
```

GitHub Issues 是执行入口；本索引用于在代码审查、线程交接和版本发布前检查是否遗漏依赖或验收证据。
