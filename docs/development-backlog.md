# 研发优先级与验收缺口

2026-12-16 调整。首个日用版本的目标日期为 12 月 22 日，范围按 [PRD §17](../PRD.md)。[当前工单](https://github.com/weitongxucc-dev/tianlai/issues?q=is%3Aissue%20is%3Aopen%20label%3A%22排期%3A当前%22)跟踪实际状态和验证证据。

## 四个并行方向

| 优先顺序 | 牵头工单 | 正在解决的问题 | 下一次验收 |
|---|---|---|---|
| 1 · Agent Loop | [#76](https://github.com/weitongxucc-dev/tianlai/issues/76) [#80](https://github.com/weitongxucc-dev/tianlai/issues/80) | 用 Flash 根据证据调整计划，20 次内按需连续补查 | 真实模型长任务能保留目标，遇到冲突、拒绝或缺资料时及时停止并交付可核对的部分 |
| 2 · 个人数据 | [#81](https://github.com/weitongxucc-dev/tianlai/issues/81) | 按拍摄日找相册原件，区分同日与手札实际附图 | 改日期、移除、私密关联、恢复后仍指向正确对象。下一批接入明确的事项来源 |
| 3 · 快速采集 | [#46](https://github.com/weitongxucc-dev/tianlai/issues/46) [#34](https://github.com/weitongxucc-dev/tianlai/issues/34) | 从长文选取片段，找回中断的原音草稿 | Android 冷启动、重复分享与录音中断，只保存本人确认的内容，不覆盖既有草稿 |
| 4 · 时间与事件 | [#29](https://github.com/weitongxucc-dev/tianlai/issues/29) | 待办交给系统前核对是否已完成、取消或改期 | 锁屏、跨日、重启验证实际送达。已变更的旧提醒不应重发 |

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
