# 天籁之声 · 2026-12-12 Issue 核对表

> 历史快照，仅记录当日结论。当前范围见[研发优先级](development-backlog.md)，逐项进度见 GitHub Issue。

本次查询仓库得到 56 条 Issue，全部为 Open。下表是工作安排与核验要点。已有实现、电脑通过、实机验收和关闭是四种不同状态。未逐条确认原验收条件前保留总单。TL-016 至 TL-019 沿用历史本地编号，GitHub #16 对应 TL-020。

## 版本安排

1. **当前修复版**先处理 #49、#50。[返回路径与图片](evidence/tl053/README.md)记录电脑复现、已修问题和缺口。#13、#14、#21 按同一证据逐项核对。日常版 #33 在验证升级、数据隔离前不发布。
2. **下一批**先补 #29、#37 的后台与日历核验，再接 #51 主动陪伴和 #55 多步任务。#47、#48 已有本地代码，先回归来源和撤权。服务与账号相关的 #22、#24、#32、#45 单独排期。
3. **声音、交付与音乐**按 #52、#53、#56 拆分，保留 #11 的跨安装恢复要求。#54 排在后面。#42 按本人决定继续暂缓。

优先级沿用 Issue 标题，未标优先级的 #41 归入陪伴复核。这里只列相对顺序，未承诺发布日期。

| GitHub | 项目编号 | 优先级 | 事项 | 当前工作或待核验条件 |
|---|---|---|---|---|
| [#1](https://github.com/weitongxucc-dev/tianlai/issues/1) | TL-001 | P0 | 建立统一 UI 视觉底座与 Material 3 语义主题 | 主题与各页面实际用色、字号对齐，见 #50 |
| [#2](https://github.com/weitongxucc-dev/tianlai/issues/2) | TL-002 | P0 | 建立 UI 状态、可访问性与真机截图基线 | 合成测试已覆盖部分状态，仍需 Android 大字号、读屏与触控 |
| [#3](https://github.com/weitongxucc-dev/tianlai/issues/3) | TL-003 | P1 | 重做音乐首页、Now Playing、歌词/记录页签与队列体验 | 核对曲库、播放器和队列，离线与歌词见 #56 |
| [#4](https://github.com/weitongxucc-dev/tianlai/issues/4) | TL-004 | P1 | 把记录与 AI 做成可回溯的连续工作流 | 复核追加、撤权后回链和失败恢复 |
| [#5](https://github.com/weitongxucc-dev/tianlai/issues/5) | TL-005 | P1 | 完成小桐相册的照片优先体验与金句卡预览 | 导入预检、相片和金句已渲染，待验证真实导出 |
| [#6](https://github.com/weitongxucc-dev/tianlai/issues/6) | TL-006 | P1 | 冻结本地同步、版本、冲突和媒体操作契约 | 复核版本、冲突与重试契约 |
| [#7](https://github.com/weitongxucc-dev/tianlai/issues/7) | TL-007 | P2 | 接入 Supabase Free 的结构化同步与媒体状态 | 与 #22 联验媒体状态、断网和双端恢复 |
| [#8](https://github.com/weitongxucc-dev/tianlai/issues/8) | TL-008 | P2 | 建立 Personal Agent 的来源、记忆和可恢复任务主线 | 按 #15、#18、#55 分别核验来源、记忆和恢复 |
| [#9](https://github.com/weitongxucc-dev/tianlai/issues/9) | TL-009 | P1 | 修正记录列表摘要并支持编辑旧记录的附件 | 复核旧记录增删附件与重启保留 |
| [#10](https://github.com/weitongxucc-dev/tianlai/issues/10) | TL-010 | P1 | 将生活页指标改为可读的附录表格 | 旧表格方案与三空间指标卡有差异，按现有设计核对数据可读性 |
| [#11](https://github.com/weitongxucc-dev/tianlai/issues/11) | TL-011 | P1 | 验证完整备份与跨安装恢复 | 两份独立安装间恢复，核对媒体、缺件和凭据排除 |
| [#12](https://github.com/weitongxucc-dev/tianlai/issues/12) | TL-012 | P2 | 从照片故事与重要时刻生成可编辑成长册 | 复核跨年龄对照、成长册重开和 PDF 导出 |
| [#13](https://github.com/weitongxucc-dev/tianlai/issues/13) | TL-013 | P0 | UI 设计收口与真机截图基线 | 电脑视觉对照归 #50，保留真机验收 |
| [#14](https://github.com/weitongxucc-dev/tianlai/issues/14) | TL-014 | P0 | Android 真机可靠性与系统边界收口 | Android 手势、权限与系统交接，关联 #49 |
| [#15](https://github.com/weitongxucc-dev/tianlai/issues/15) | TL-015 | P1 | Agent 基础闭环与本地恢复收口 | 核对任务中断和恢复，长任务见 #55 |
| [#16](https://github.com/weitongxucc-dev/tianlai/issues/16) | TL-020 | P1 | 主动陪伴与成长回声闭环 | 用 #51 补齐主动陪伴依据与边界 |
| [#17](https://github.com/weitongxucc-dev/tianlai/issues/17) | TL-021 | P1 | Agent 工作台 Artifact 卡片与回复朗读（S2 上层 UI） | 复核工作台卡片与朗读，关联 #32 |
| [#18](https://github.com/weitongxucc-dev/tianlai/issues/18) | TL-022 | P1 | 结构化长期记忆冲突治理与定时主动触发（S3） | 复核记忆冲突、纠正与定时触发 |
| [#19](https://github.com/weitongxucc-dev/tianlai/issues/19) | TL-023 | P1 | Personal Agent 连接器框架与飞书只读首接（S4） | 飞书只读实际租户验证归 #24 |
| [#20](https://github.com/weitongxucc-dev/tianlai/issues/20) | TL-024 | P1 | Supabase 云端全量同步、选择性媒体云存与云端 Agent 网关（S5） | 按 #22 拆验同步，网关能力单独核对 |
| [#21](https://github.com/weitongxucc-dev/tianlai/issues/21) | TL-025 | P0 | 全站二级页视觉审计、光球流体质感精修与小米 8 真机全页走查 | 逐层操作见 #49，设计收口见 #50，设备项仍待核 |
| [#22](https://github.com/weitongxucc-dev/tianlai/issues/22) | TL-026 | P1 | Supabase 线上项目部署、领域 Store 双向同步接线与媒体勾选 UI | 真实项目、双端和勾选媒体往返 |
| [#23](https://github.com/weitongxucc-dev/tianlai/issues/23) | TL-027 | P1 | Personal Agent 高阶能力前台化：记忆冲突仲裁、定时计划与连接器管理 UI | 复核冲突仲裁、日程、连接器管理 |
| [#24](https://github.com/weitongxucc-dev/tianlai/issues/24) | TL-028 | P1 | 真实云端模型、语音朗读与飞书租户真机联调验收 | 真实模型、语音与飞书租户分项联验 |
| [#25](https://github.com/weitongxucc-dev/tianlai/issues/25) | TL-029 | P1 | Agent 识别模型断流和截断，阻止不完整回复与工具调用 | 已有实现记录，复核截断与错误工具调用 |
| [#26](https://github.com/weitongxucc-dev/tianlai/issues/26) | TL-030 | P0 | DeepSeek 真机流式对话、故障切换与检索验收 | 复核已有对话证据，核对当前构建的故障切换 |
| [#27](https://github.com/weitongxucc-dev/tianlai/issues/27) | TL-031 | P0 | 修复长对话近期上下文丢失并验证记忆边界 | 复核长对话、上下文和记忆边界 |
| [#28](https://github.com/weitongxucc-dev/tianlai/issues/28) | TL-032 | P0 | Agent 跨模块检索的来源、权限与回答准确性 | 复核权限变化、引用与回答准确性 |
| [#29](https://github.com/weitongxucc-dev/tianlai/issues/29) | TL-033 | P1 | 主动回顾与后台提醒的 Android 可靠性 | 重启、跨夜、撤权、冷启动打开通知 |
| [#30](https://github.com/weitongxucc-dev/tianlai/issues/30) | TL-034 | P1 | 陪伴对话的语气、身份与事实边界验收 | 复核事实边界、身份和语气 |
| [#31](https://github.com/weitongxucc-dev/tianlai/issues/31) | TL-035 | P0 | 手机资料授权与本机只读检索 | 设备验证按项授权、拒绝、撤回和只读范围 |
| [#32](https://github.com/weitongxucc-dev/tianlai/issues/32) | TL-036 | P1 | 对话语音连续朗读和中断 | 真实语音服务的连续播放、停止和中断 |
| [#33](https://github.com/weitongxucc-dev/tianlai/issues/33) | TL-037 | P0 | 日常版集成与数据隔离验证 | 核对日常版升级、旧数据与隔离 |
| [#34](https://github.com/weitongxucc-dev/tianlai/issues/34) | TL-038 | P0 | 手机摘录与草稿提取个人待办 | 复核提取、编辑、取消和重复确认 |
| [#35](https://github.com/weitongxucc-dev/tianlai/issues/35) | TL-039 | P1 | 今日待办与系统日历交接 | 真实系统日历交接，检查取消和返回 |
| [#36](https://github.com/weitongxucc-dev/tianlai/issues/36) | TL-040 | P0 | 高密度陪伴首页与每日简报 | 复核首屏密度、待办与简报，见 #49、#50 |
| [#37](https://github.com/weitongxucc-dev/tianlai/issues/37) | TL-041 | P1 | 本机今日只读日历与待办主动跟进 | 与 #29 联验日历授权、提醒与去重 |
| [#38](https://github.com/weitongxucc-dev/tianlai/issues/38) | TL-042 | P1 | 从自选文件摘录内容到陪伴对话和待办 | 真实文件选择、取消与撤权 |
| [#39](https://github.com/weitongxucc-dev/tianlai/issues/39) | TL-043 | P2 | 本次位置与出行待办的授权验证 | 按次授权、拒绝和定位失败验证 |
| [#40](https://github.com/weitongxucc-dev/tianlai/issues/40) | TL-044 | P1 | 分时陪伴首页与按次查询天气 | 按次天气与权限撤回，避免残留旧位置 |
| [#41](https://github.com/weitongxucc-dev/tianlai/issues/41) | TL-045 | 待定 | 陪伴首页主动跟进与依据 | 复核建议依据、收起与次日恢复 |
| [#42](https://github.com/weitongxucc-dev/tianlai/issues/42) | TL-046 | 暂缓 | GitHub Issues 只读 MCP 与 CLI 清单 | 按本人要求暂停产品内 GitHub 连接 |
| [#43](https://github.com/weitongxucc-dev/tianlai/issues/43) | TL-047 | P0 | 外部事项转待办时保留出处并防止重复导入 | 已有实现，复核外部事项唯一标识与重复导入 |
| [#44](https://github.com/weitongxucc-dev/tianlai/issues/44) | TL-048 | P1 | 在每日简报核对外部事项变化，首页只提示最重要的一条 | 已有实现，复核刷新后本人确认与撤销 |
| [#45](https://github.com/weitongxucc-dev/tianlai/issues/45) | TL-049 | P1 | 接入首个只读任务清单，核对后加入今日安排 | 实验接入，待专用应用和测试账号 |
| [#46](https://github.com/weitongxucc-dev/tianlai/issues/46) | TL-050 | P1 | 从邮件或文档分享一段文字，核对后创建待办 | 已有实现，真实分享、取消与冷启动待核对 |
| [#47](https://github.com/weitongxucc-dev/tianlai/issues/47) | TL-051 | P1 | 主动晨报与晚间回顾，点开核对当天明细 | 本地已有晨报和回顾，待合入与实际日历核验 |
| [#48](https://github.com/weitongxucc-dev/tianlai/issues/48) | TL-052 | P1 | 陪伴页跨模块查找已确认记忆和待办，保留来源入口 | 本地已有跨模块查找，待合入与来源回归 |
| [#49](https://github.com/weitongxucc-dev/tianlai/issues/49) | TL-053 | P0 | 全站逐层走查按钮、栏目跳转、返回与草稿状态 | 本轮已修主路径，见走查记录，余下按动作补测 |
| [#50](https://github.com/weitongxucc-dev/tianlai/issues/50) | TL-054 | P0 | 统一一级页面和二三级工具页的标题、操作与视觉层级 | 本轮已统一主栏，继续核对弹层、失败与大字号 |
| [#51](https://github.com/weitongxucc-dev/tianlai/issues/51) | TL-055 | P1 | 主动陪伴结合已授权的近期生活变化与确认记忆 | 下一批，先验证依据、关闭和撤权 |
| [#52](https://github.com/weitongxucc-dev/tianlai/issues/52) | TL-056 | P1 | 真实声音收藏与熟悉音色回复的选择、标注及退出 | 真实声音与合成音分开标识，选择与退出 |
| [#53](https://github.com/weitongxucc-dev/tianlai/issues/53) | TL-057 | P1 | 留给小桐的只读集合、版本预览与访问范围 | 核对只读集合、版本与访问范围 |
| [#54](https://github.com/weitongxucc-dev/tianlai/issues/54) | TL-058 | P2 | 歌曲换音色的可行性、样本授权与原件保留 | 后续探索，先核对样本授权与原件保留 |
| [#55](https://github.com/weitongxucc-dev/tianlai/issues/55) | TL-059 | P1 | 跨天多步任务的中断、恢复、复用与结果回链 | 验证中断、跨天、续做与结果回链 |
| [#56](https://github.com/weitongxucc-dev/tianlai/issues/56) | TL-060 | P1 | 音乐来源、歌词、离线与切换网络的完整验收 | 验证来源、歌词、断网重连与本地可用性 |
