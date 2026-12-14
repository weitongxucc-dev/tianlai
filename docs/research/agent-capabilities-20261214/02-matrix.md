# 02｜从单项能力到整件事

[全景图](README.md) · [可筛选表格](capabilities.csv) · [诊断记录](evidence/README.md) · [研发顺序](04-roadmap.md)

基于 [PRD v1.4](../../../PRD.md) 第 9.6 节和 24 项支撑能力。G 编号为产品要求，C 编号为本次拆分。两层有重叠，不能相加计算产品完成率。链接指向主要代码入口，缺失项指向应接入的位置。以 2026-12-14 工作区为准。

| 判断 | 数量 | 本次口径 |
|---|---:|---|
| 已实现 | 3 | 所写的窄范围行为在本地有实现依据，不外推整条链路 |
| 部分 | 25 | 已有可执行环节，完整成功条件尚有缺口或未验证 |
| 仅入口 | 1 | 只证明交给下一应用或打开流程，未获得目标结果 |
| 待外部条件 | 3 | 可见实现，但最终结论依赖外部服务、账号或设备条件 |
| 缺失 | 6 | 在对应运行时、工具注册和功能入口中未找到可完成该目标的路径 |

## 14 项 Agent 产品要求

| ID | 验收目标 · 点击看源码 | 现状 | 已有依据 | 缺口与边界 | 路线 |
|---|---|---|---|---|---|
| G01 | [有出处的自然语言查找](../../../apps/tianlai/lib/agent/agent_tools.dart) | 部分 | 6 种本地读工具，2 种外读接口 | 旧事实会被近期条目挤出首轮上下文，撤权及真实回答仍待测 D5 | [M1](04-roadmap.md#m1) |
| G02 | [整理本周回顾和成长片段](../../../apps/tianlai/lib/agent/agent_artifact_cards.dart) | 部分 | 可提议周回顾和成长草稿 | 逐条对齐原文、照片和日期，检查错引 | [M2](04-roadmap.md#m2) |
| G03 | [把对话变成可补充的记录](../../../apps/tianlai/lib/agent/agent_runtime.dart) | 部分 | 确认动作可产出草稿与记忆候选 | 补齐任选片段、指定旧记录、原文回链 | [A1](04-roadmap.md#a1) |
| G04 | [确认和修正长期记忆](../../../apps/tianlai/lib/agent/agent_memory_governance.dart) | 部分 | 已有冲突处理和仲裁路径 | 追踪更正对历史上下文、索引及未执行任务的影响 | [M1](04-roadmap.md#m1) |
| G05 | [规划多步骤任务](../../../apps/tianlai/lib/agent/agent_task_runner.dart) | 部分 | 步骤和操作标识可落库 | 不同步骤共用同一输入，需保存独立参数和依赖 D1 | [R2](04-roadmap.md#r2) |
| G06 | [退出后继续并返回原对话](../../../apps/tianlai/lib/agent/agent_runtime.dart) | 部分 | 有中断恢复和重试 | 父子状态不一致，前序失败仍可越过 D2 D3 D6 | [R1](04-roadmap.md#r1) |
| G07 | [在应用内执行动作](../../../apps/tianlai/lib/agent/agent_tools.dart) | 部分 | 4 个确认类工具，含创建任务 | 对话到真实待办仍需独立写入、回读及撤销 | [A1](04-roadmap.md#a1) |
| G08 | [研究公开网页并留引用](../../../apps/tianlai/lib/agent/agent_tools.dart) | 缺失 | 未发现通用公开网页研究工具 | 先测双来源比对、冲突声明、引用和访问时间 | [X1](04-roadmap.md#x1) |
| G09 | [飞书只读检索](../../../apps/tianlai/lib/connectors/feishu_connector.dart) | 待外部条件 | 有专用适配器 | 受限租户实查、撤权和文档位置回链 | [X2](04-roadmap.md#x2) |
| G10 | [飞书草稿确认后写入](../../../apps/tianlai/lib/connectors/feishu_connector.dart) | 缺失 | 现有只读范围不足以证明写入 | 限定目标、差异确认、回执核对、重试不重复 | [X3](04-roadmap.md#x3) |
| G11 | [计划、暂停、提醒与执行](../../../apps/tianlai/lib/agent/agent_scheduler.dart) | 部分 | 有日周间隔调度和静默时段 | 触发只生成待执行任务，提醒送达和任务完成分验 D4 | [R3](04-roadmap.md#r3) |
| G12 | [选文件生成可取回的产物](../../../apps/tianlai/lib/share/shared_text.dart) | 部分 | 有分享文字和文件摘录，另有专用导出 | 跨步产物需绑定来源、校验和及失败说明 | [S1](04-roadmap.md#s1) |
| G13 | [保存并复用一次成功流程](../../../apps/tianlai/lib/agent/agent_tools.dart) | 缺失 | 未见通用技能包安装与版本校验 | 首个只读技能包、版本固定与撤回 | [S1](04-roadmap.md#s1) |
| G14 | [隔离的电脑执行和设备协作](../../../apps/tianlai/lib/agent/agent_task_runner.dart) | 缺失 | 未发现跨设备执行租约 | 限定目录、短期授权、断线接续和可验证回传 | [X4](04-roadmap.md#x4) |

## 24 项跨模块支撑能力

| ID | 验收目标 · 点击看源码 | 现状 | 已有依据 | 缺口与边界 | 路线 |
|---|---|---|---|---|---|
| C01 | [人格和称呼](../../../apps/tianlai/lib/agent/agent_runtime.dart) | 部分 | 已有系统指引和上下文 | 角色扮演诱导、旧事实与称谓纠错需回归 | [M1](04-roadmap.md#m1) |
| C02 | [同一对话近期上下文](../../../apps/tianlai/lib/agent/agent_runtime.dart) | 已实现 | 组装最近已完成消息并过滤失效引用 | 限当前线程和窗口，不能当跨年记忆 | [M1](04-roadmap.md#m1) |
| C03 | [按词查已确认的本地记忆](../../../apps/tianlai/lib/companion/companion_memory.dart) | 已实现 | D5 显式查海边命中一条 | 限直接匹配，同义和人物关系另验 | [M1](04-roadmap.md#m1) |
| C04 | [人物、事件、日期、地点关联](../../../apps/tianlai/lib/records/record_repository.dart) | 部分 | 有记录、补充和媒体关联基础 | 同名人物消歧、不同时间有效的事实不可误合并 | [M2](04-roadmap.md#m2) |
| C05 | [模型流式输出与故障切换](../../../apps/tianlai/lib/agent/agent_provider.dart) | 部分 | 有 DeepSeek、MiniMax 和后备路径 | 断流不可执行半段工具参数，切换须核准资料范围和费用 | [R0](04-roadmap.md#r0) |
| C06 | [按隐私、费用与能力选模型](../../../apps/tianlai/lib/agent/agent_provider.dart) | 缺失 | 未见完整的逐任务策略路由 | 本地优先、云端最小摘录、超预算停下 | [R0](04-roadmap.md#r0) |
| C07 | [一次分享或摘录成待办](../../../apps/tianlai/lib/agent/follow_ups.dart) | 部分 | 有提取和待办管理 | 同一事项跨渠道重复和改期需联验 | [A1](04-roadmap.md#a1) |
| C08 | [短信、通知、日历联合判断](../../../apps/tianlai/lib/agent/phone_agenda.dart) | 部分 | 已有手机资料与日程读取路径 | 按事项去重、时间冲突、撤权和拒绝后降级 | [A2](04-roadmap.md#a2) |
| C09 | [按次选联系人或文件](../../../apps/tianlai/lib/agent/phone_sources_screen.dart) | 部分 | 存在选择入口与处理路径 | 取消选择不留副本，不扩大成全库访问 | [A2](04-roadmap.md#a2) |
| C10 | [待办交给系统日历](../../../apps/tianlai/lib/agent/follow_up_screen.dart) | 仅入口 | 按最终写入衡量，只认交接入口 | 系统编辑页返回不足以证明保存，需回读或标为待核对 | [A2](04-roadmap.md#a2) |
| C11 | [主动晨晚回顾与变更](../../../apps/tianlai/lib/agent/external_brief.dart) | 部分 | 可核对外部事项变化 | 跨天去重、静默和已拒绝事项复访 | [P1](04-roadmap.md#p1) |
| C12 | [连接器暂停、撤销与访问记录](../../../apps/tianlai/lib/connectors/connector_registry.dart) | 已实现 | 有本地管理与读取审计 | 限本地状态，仍要验服务端撤销与旧缓存 | [X2](04-roadmap.md#x2) |
| C13 | [Microsoft To Do 实际清单](../../../apps/tianlai/lib/connectors/microsoft_todo.dart) | 待外部条件 | 有适配器与应用 ID 配置检查 | 需有效注册和授权账号，缺配置不报已连接 | [X2](04-roadmap.md#x2) |
| C14 | [MCP 与命令行扩展](../../../apps/tianlai/lib/connectors/github_issues.dart) | 部分 | 有专用 GitHub MCP 客户端 | 该连接继续暂缓，通用工具审批及隔离另做 | [X2](04-roadmap.md#x2) |
| C15 | [生活指标、饮食与运动](../../../apps/tianlai/lib/life/life_store.dart) | 部分 | 有生活记录、指标查询与健康来源 | 实机校正来源、单位、时间和重复导入 | [L1](04-roadmap.md#l1) |
| C16 | [照片与饮食图像理解](../../../apps/tianlai/lib/life/diet_recognition.dart) | 部分 | 有专用识别路径 | 图像外送前核范围，保留修正与原件 | [L1](04-roadmap.md#l1) |
| C17 | [手札、补充和录音](../../../apps/tianlai/lib/media/recording_store.dart) | 部分 | 有原声存储与记录关系 | 中断、旧记录追加、迁移后原件可播放 | [H1](04-roadmap.md#h1) |
| C18 | [照片故事与成长册](../../../apps/tianlai/lib/album/growth_book_export.dart) | 部分 | 有 PDF 和原音导出路径 | 跨安装后按时间和原音关系复核 | [H1](04-roadmap.md#h1) |
| C19 | [音乐、歌词与离线记忆](../../../apps/tianlai/lib/records/song_moments.dart) | 部分 | 歌曲与记录关联，另有音乐归档 | 断网、切网、原唱版本和完整文件须实测 | [H1](04-roadmap.md#h1) |
| C20 | [真实原声与合成朗读](../../../apps/tianlai/lib/agent/agent_voice_playback.dart) | 部分 | 原声播放与朗读有独立模块 | 音色选择、撤回、打断和标识需实机验证 | [H1](04-roadmap.md#h1) |
| C21 | [备份与完整换机](../../../apps/tianlai/lib/export/local_backup.dart) | 部分 | 已有本地备份及相关测试 | 新安装恢复后按文件摘要、关系及权限重验 | [B1](04-roadmap.md#b1) |
| C22 | [云端同步与设备一致性](../../../apps/tianlai/lib/sync/agent_cloud_sync.dart) | 待外部条件 | 本地队列与同步测试可跑 | 真实双端并发修改、冲突、删除和媒体回传未验 | [B1](04-roadmap.md#b1) |
| C23 | [小桐只读访问独立版本](../../../apps/tianlai/lib/album/album_share_store.dart) | 缺失 | 分享图和成长册导出不证明存在独立访问域 | 白名单副本、更新、撤回和越权测试 | [B2](04-roadmap.md#b2) |
| C24 | [回归评测与现场诊断](../../../apps/tianlai/lib/agent/agent_contract.dart) | 部分 | 有独立测试和本轮诊断 | 缺统一端到端任务集及错误成功率门槛 | [Q1](04-roadmap.md#q1) |

## 这些数字怎么用

- 单独看 G05，已有步骤表。用“列出记忆，然后读取步数”验证，两个步骤都调用记忆工具，标题和执行结果脱节。见 D1。
- 单独看 G11，计划按时触发。查同一个任务的状态仍是 pending。用户需要区分计划到点、工作已做、提醒送达、本人已处理。
- C10 的目标是确认系统日历里确有事件。现有应用已准确提示用户去日历核对，交接功能本身可以保留。没有读取资格时不得推断保存成功。
- C23 指独立读者的持续访问。已导出 PDF 是用户持有的文件，撤销在线权限无法收回已交付文件。
- 软件可见入口、测试通过、真机可用、家庭长期可托付分开记录。下轮更新时保留输入、预期、实际结果、版本和验证环境，再调整判定。
