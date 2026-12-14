# 01｜哪些约定值得沿用

2026-12-14 · [总览](README.md) · [天籁落地方案](03-architecture.md)

**文件分工有成熟先例，六个固定文件没有统一的跨项目契约。** 可以共享技能的说明格式。跨天谁来继续执行、谁有资格看哪一段原声、删除后旧摘要还能不能进模型，这些行为取决于宿主程序。甚至相同的 MEMORY.md，在 Hermes 和 OpenClaw 中也有不同的范围和加载时机。

## 逐个核对文件

| 用户提到的名称 | 公开实现里实际在做的事 | 采用建议 |
|---|---|---|
| USER.md | Hermes 存用户偏好，OpenClaw 存服务对象和称呼等信息 | 本人确认的称呼、沟通偏好按会话投影。资料可纠正，不自动写家人隐私 |
| MEMORY.md | 有的仅主私聊载入精炼事实，有的冻结为会话快照，另有历史检索 | 保留来源、时效、冲突裁决和删除能力。单独导出人可读快照 |
| SOUL.md / IDENTITY.md | 语气、风格、名称等长期设定，拆法各异 | 可版本化编辑。天籁不能冒充小桐，身份与原声边界也要有程序检查 |
| SKILL.md | [Agent Skills 规范](https://agentskills.io/specification)要求每个技能目录有此文件，头部含 name、description，正文按需加载，可附资源 | 采用兼容子集。allowed-tools 为实验字段，至多收窄候选，不授予权限。首版不载入第三方脚本 |
| TOOL.md / TOOLS.md | [OpenClaw 工作区](https://docs.openclaw.ai/concepts/agent-workspace.md)当前把环境备注放 AGENTS.md 的 Tools 段，[历史变动](https://github.com/openclaw/openclaw/issues/91704)解释了旧模板差异 | 从实际工具注册表生成说明和输入定义，按当前会话过滤。不允许改文档来打开短信或外发 |
| HOOKS.md | [OpenClaw](https://docs.openclaw.ai/automation/hooks/writing-hooks.md) 使用 HOOK.md 和处理程序，[Hermes](https://hermesagent.com/docs/user-guide/features/hooks) 的网关使用 HOOK.yaml 和 Python 处理程序 | 仅开放编译进应用的事件处理器。可读配置选择触发时机，处理器负责去重、拒绝和留痕 |
| AGENTS.md、按日日志、定期检查 | 引导规则、工作记录、周期调用是三件事。[OpenClaw 定期执行说明](https://docs.openclaw.ai/gateway/heartbeat.md)还涉及旧 HEARTBEAT.md 迁移 | 仓库 AGENTS.md 只给开发者。产品规则随版本发布，日记归本人，定时计划以数据库为准 |

## 七个开源参照，各回答一个工程问题

以下为公开文档、源码阅读和许可证初筛。未部署横向跑分，未对真实个人数据做互通实验。链接随主分支变化，正式引入依赖需复核选定版本、传递依赖和各自许可证。模型、插件、音色和品牌授权另计。

| 参照与证据 | 可借鉴的机制 | 与天籁的取舍 |
|---|---|---|
| OpenClaw · [工作区](https://docs.openclaw.ai/concepts/agent-workspace.md) / [源码](https://github.com/openclaw/openclaw/blob/main/src/agents/workspace.ts) / [MIT](https://github.com/openclaw/openclaw/blob/main/LICENSE) | 工作区分身份、用户、精炼记忆、每日记录。私有主会话与共享场景的加载范围不同 | 先判定谁在看，再组成上下文。女儿阅读副本没有父亲的私人提示词和历史 |
| Hermes Agent · [记忆](https://hermesagent.com/docs/user-guide/features/memory) / [实现](https://github.com/NousResearch/hermes-agent/blob/main/tools/memory_tool.py) / [MIT](https://github.com/NousResearch/hermes-agent/blob/main/LICENSE) | 小容量 USER 与 MEMORY 在会话开始形成稳定快照，另以 session_search 回看历史，专用工具更新 | 采用小常驻区加历史检索。天籁撤权或纠错须即时失效，不能等新会话 |
| nanobot · [上下文](https://github.com/HKUDS/nanobot/blob/main/nanobot/agent/context.py) / [记忆](https://github.com/HKUDS/nanobot/blob/main/nanobot/agent/memory.py) / [MIT](https://github.com/HKUDS/nanobot/blob/main/LICENSE) | 工作区引导、长期记忆、知识条目和历史记录分层，区别项目说明与个人信息 | 分开原始记录、可修订事实和事件索引。自动整理只产候选，保留证据 |
| PicoClaw · [Go 上下文构造](https://github.com/sipeed/picoclaw/blob/main/pkg/agent/context.go) / [MIT](https://github.com/sipeed/picoclaw/blob/main/LICENSE) | 轻量环境中先给技能摘要，再按需读完整定义，长期记忆与每日笔记分开 | 优先用现有 Dart 做小型技能目录，测首轮上下文大小和误触发，无需再起一套 Go 服务 |
| NanoClaw · [隔离设计](https://github.com/nanocoai/nanoclaw/blob/main/docs/SECURITY.md) / [MIT](https://github.com/nanocoai/nanoclaw/blob/main/LICENSE) | 按组隔离容器和挂载，由主机组合只读 CLAUDE.md | 电脑侧做短时受限目录任务。手机向电脑交付一次任务选中的副本，避免挂载整个档案库 |
| Letta · [记忆块](https://docs.letta.com/v1-sdk/memory/memory-blocks) / [Apache-2.0](https://github.com/letta-ai/letta/blob/main/LICENSE) | 带标签、大小限制和只读选项的结构化记忆，可按场景复用 | 借用分块与读写分离。read_only 仍然允许读取，家庭隔离必须在加载之前完成 |
| LangGraph · [持久化](https://docs.langchain.com/oss/python/langgraph/persistence) / [暂停恢复](https://docs.langchain.com/oss/python/langgraph/interrupts) / [MIT](https://github.com/langchain-ai/langgraph/blob/main/LICENSE) | 用检查点与线程标识恢复。恢复可能重跑节点开头的逻辑 | 确认前只拟草稿，执行后保存回执。优先在现有 SQLite 任务表实现同样的恢复语义，暂不引入 Python 常驻服务 |

**选型结论**　保留 Flutter、SQLite 与 Android 原生桥。第一阶段只引入格式与可独立验证的机制，不采购或移植完整运行时。以后若确有手机离线时持续研究的需求，再对自建电脑执行器与现成框架做相同输入的断电、撤权、费用、回执对比。

## 产品侧看用户最终能得到什么

| 公开样本 | 可观察能力与天籁应验证的结果 |
|---|---|
| [Today](https://today.ai/articles/blog/what-is-today) | 产品介绍强调云电脑承接持续工作。天籁先区分本机已排队、电脑已接单和产物可打开，断网时说清在等谁 |
| [豆包插件日历接口](https://open.doubao.com/apps-plugin/docs/js-api/device/calendar/addPhoneCalendar) | 用户给的两张截图能说明按应用发现、连接和查看结果。日历接口另有应用与系统能力边界，不能据此推断短信全量可读。验收看日历是否真的增加目标事件 |
| [华为小艺](https://consumer.huawei.com/cn/support/content/zh-cn16093962/) | 适配设备上可记待办、提醒和回看。借鉴从一条信息到可复访事项，保留原始出处。第三方应用需独立测权能 |
| [灵光](https://www.antgroup.com/hk/news-media/press-releases/1776672000000) | 自然语言生成并迭代闪应用。先让天籁把跑通的整理过程保存为可检查、可再次使用的技能 |
| [ChatGPT Tasks](https://help.openai.com/en/articles/10291617-scheduled-tasks-in-chatgpt) | 一次或重复安排要能查、改、停。测试应覆盖未打开应用时能否拿到结果 |
| [Claude Code Skills](https://code.claude.com/docs/en/skills) | 从技能描述发现并按需加载工作流。用同一份脱敏 SKILL.md 验证格式兼容，单独测试宿主权限 |

公开功能说明仅证明厂商描述的场景。没有证据据此判断其后端也使用某组 Markdown 文件。

## 工程边界

- [MCP 工具规范](https://modelcontextprotocol.io/specification/2025-11-25/server/tools)定义发现、输入和调用返回。对未受信服务的注解不能直接采信。即使服务自称只读，也应由本地适配器核准具体方法、出口与返回字段。
- [Android 持久任务](https://developer.android.com/develop/background-work/background-tasks/persistent/how-to/manage-work)提供唯一工作等机制。唯一入队只解决部分重复问题，外部系统写入仍需回执与核对。
- [Google Play 短信和通话记录政策](https://support.google.com/googleplay/android-developer/answer/10208820?hl=en)对分发有额外限制。个人安装验证、系统授权、商店资格分别记录。首个场景保留用户点分享或粘贴的路径。
