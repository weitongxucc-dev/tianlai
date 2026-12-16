# 研发优先级与验收缺口

2026-12-16 调整。首个日用版本的目标日期为 12 月 22 日，范围按 [PRD §17](../PRD.md)。[当前工单](https://github.com/weitongxucc-dev/tianlai/issues?q=is%3Aissue%20is%3Aopen%20label%3A%22排期%3A当前%22)跟踪实际状态和验证证据。

## 五个并行方向

百分比表示迭代投入权重。主线负责集成和真实模型验收，其他方向按文件边界并行。任务可在等待授权时暂停，本机状态可恢复，在线同意每次重新取得。

| 优先顺序 | 牵头工单 | 正在解决的问题 | 下一次验收 |
|---|---|---|---|
| 40% · Agent Loop 与复杂任务 | [#76](https://github.com/weitongxucc-dev/tianlai/issues/76) [#78](https://github.com/weitongxucc-dev/tianlai/issues/78) [#80](https://github.com/weitongxucc-dev/tianlai/issues/80) | 从本人原话自主规划，获准后按实际证据连续查找、纠错和交付 | 用未见过的问题验收，统计正确交付、必要追问、调用次数及中断后恢复 |
| 25% · 个人数据与记忆 | [#79](https://github.com/weitongxucc-dev/tianlai/issues/79) [#81](https://github.com/weitongxucc-dev/tianlai/issues/81) [#72](https://github.com/weitongxucc-dev/tianlai/issues/72) | 判断多来源内容、记忆与事件之间的关系 | 对照日期相同但事件不同、转述、冲突和证据撤回，避免把相关资料当作事实 |
| 20% · 信息采集与主动服务 | [#55](https://github.com/weitongxucc-dev/tianlai/issues/55) [#29](https://github.com/weitongxucc-dev/tianlai/issues/29) [#46](https://github.com/weitongxucc-dev/tianlai/issues/46) [#34](https://github.com/weitongxucc-dev/tianlai/issues/34) | 让分享、原音和日程进入可续办任务，保留等待确认的状态 | 冷启动、跨日、静默时段与锁屏验证，防止漏办、重复提醒和草稿覆盖 |
| 10% · 数据可靠性与隐私 | [#11](https://github.com/weitongxucc-dev/tianlai/issues/11) [#68](https://github.com/weitongxucc-dev/tianlai/issues/68) | 备份按选择排除记忆，恢复后沿用资料归属与进度 | 跨安装恢复、撤权和不同账号隔离，核对已完成步骤不重做 |
| 5% · 音乐与情感体验 | [#56](https://github.com/weitongxucc-dev/tianlai/issues/56) | 保障音源异常后的队列、切歌与进度 | 断网、音源缺失与重启时的真实播放体验，暂缓大规模视觉精修 |

### 主线依赖

- 决策与执行由 [#78](https://github.com/weitongxucc-dev/tianlai/issues/78) 调整剩余步骤，[#55](https://github.com/weitongxucc-dev/tianlai/issues/55) 续办，[#60](https://github.com/weitongxucc-dev/tianlai/issues/60) 核对依赖和写入回执，[#59](https://github.com/weitongxucc-dev/tianlai/issues/59) 管理工具授权及模型出口。
- 判断与验收由 [#77](https://github.com/weitongxucc-dev/tianlai/issues/77) 准备上下文，[#61](https://github.com/weitongxucc-dev/tianlai/issues/61) 跟进记忆纠正和归属，[#72](https://github.com/weitongxucc-dev/tianlai/issues/72) 判断证据，[#79](https://github.com/weitongxucc-dev/tianlai/issues/79) 核对成果，[#57](https://github.com/weitongxucc-dev/tianlai/issues/57) 维护独立场景回归。

产品内 GitHub 连接 #42 继续暂停。既有身份隔离、备份恢复、音乐、语音和飞书只读等日用验收保持原范围，不因本轮局部验证通过而视作已交付。

## 日用验收路径

沿用 PRD §17 的准入范围和既有工单。以下是每次集成可复用的用户任务，避免按模块重复建设。先验证个人日用，再开放多人服务或外部写入。

| 用户任务 | 底层能力和现有进度 | 验收缺口与归属 |
|---|---|---|
| 临时说一句、拍一张或分享一段就能留下 | 录音分片、草稿恢复、手札与附件、系统分享已有入口 | 来电或切后台后能找回，离线可保存，照片和原声可回放。#9 #14 #34 |
| 换个时间、从另一页也能找到原件 | 手札、音乐、照片、生活读数、事件和待办有来源关联。查找应区分记录日与事件日 | 改期、删改、撤权都应更新引用。跨安装恢复后原件、关系和待办一起回来。#6 #11 #48 #61 |
| 放下手机后事情还能按时发生 | 本机待办可改期、完成和延后，日历与通知依赖系统 | 锁屏、重启和跨日后准时且不重复，原事项已变更时能取消。#29 #35 #37 #44 |
| 本人知道读了什么、能撤回、能带走 | 首次同步须核对归属，逐来源管理，支持本机备份 | 区分退出登录与本地锁定。多用户发布前隔离资料、凭据、媒体、通知并验证真实同步与恢复。#31 #33 #67 #68 #22 |
| 音乐、原声和成长记录能长期使用 | 本地播放、原件和记录是独立的日常入口 | 持续播放、断网、切换耳机与歌词，录音原件和合成音色标注、授权和停用，验证飞书只读真实来源。#56 #52 #32 #19 #24 |

优先连贯验收「从分享或录音留下事项 → 核对来源、日期和提醒 → 第二天按时到达 → 处理或改期 → 从记录回看并恢复」。记录成功保存、提醒漏发或重复、撤权后误用、原件恢复、模型调用和本人介入次数。真实服务、系统通知和跨安装尚待分别验证，不能用电脑端模拟结果替代。

[旧版工作清单与历次排期](https://github.com/weitongxucc-dev/tianlai/blob/e497bca8cb55bd739b2ebe9016ddc6bf639dc1d2/docs/development-backlog.md)仅用于追溯。
