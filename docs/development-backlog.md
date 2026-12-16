# 研发优先级与验收缺口

2026-12-16 更新。按 [PRD §17](../PRD.md) 验收，逐项证据见 [GitHub 当前工单](https://github.com/weitongxucc-dev/tianlai/issues?q=is%3Aissue%20is%3Aopen%20label%3A%22排期%3A当前%22)。下列日期是基于五线并行的预计窗口。工单标题保留原模块优先级，跨模块先后顺序按本文和排期标签执行。

## 什么时候可以用

| 目标窗口 | 交付范围 | 通过条件 |
|---|---|---|
| 12 月 17 至 18 日 | 个人本机试用，先验手札、生活、待办和基础对话 | 不登录、未配模型也能记、改、找回。拒绝授权或中断不会丢草稿。每次写入只有一份 |
| 12 月 19 至 20 日 | 连续两天使用，补齐相册、原音、音乐和提醒 | 独立测试包完成跨应用分享、锁屏和重启、音频中断、原件回看。用已授权的整曲测断网和切网 |
| 12 月 21 至 22 日 | 本机日用候选版 | 在第二个隔离安装恢复整份资料，抽查原件和关系，验证关键页面返回和失败重试。仍有丢失、越权、重复执行或核心操作中断时暂缓 |
| 12 月 23 至 31 日 | 首个符合 PRD 的日常可用版，含飞书只读、自有远程音乐和真实声音收藏 | 以 12 月 18 日前具备隔离真机、获准使用的飞书测试范围、完整曲源及原声样本为估算前提。另验长录音、转写与确认润色、断开授权和标准音色或文字回退。缺任何必需项仍标为本机候选版 |
| 2027 年 1 月上半月 | 同步与跨设备恢复试用 | 有独立云测试项目和两套隔离安装后，实测首次归属、冲突、媒体、撤权和换机。退出登录不锁住本机资料，账号切换须另验隔离 |
| 2027 年 1 月下半月至 2 月 | 完整体验版分项试用 | 按下表依次试用成长册、主动服务、熟悉音色、阅读研究、飞书写入和只读集合。按真实授权、服务及素材到位情况逐项定交付日。公众多用户服务、上架和 iOS 另排 |

外部条件延迟时，独立的本机功能照常验收。12 月 18 日检查依赖，20 日检查设备结果，22 日公布可用、受限、暂缓清单。未实测的能力不能用模拟通过代替。先保住本人现有安装和资料。

## 五个并行方向

每行从左到右是牵头工单的优先次序。交付检查从第一天开始，其他四线并行处理。各线遇到会丢资料、误用授权、错误写入、重复提醒或关键流程无法完成的缺陷，先修复再扩功能。

候选版优先排除四类阻断。取消的录音进入副本，首版原件发生云端传输，操作没有回执却报告成功，失败后暴露内部错误或无法继续。同步范围与副本准入依 [PRD §14](../PRD.md)，三条贯通路径见[开发规范](development.md)。

| 顺序与责任 | 当前工单 | 这轮做到哪里 |
|---|---|---|
| 1 · 主控与整体验收 | [#11](https://github.com/weitongxucc-dev/tianlai/issues/11) [#14](https://github.com/weitongxucc-dev/tianlai/issues/14) [#49](https://github.com/weitongxucc-dev/tianlai/issues/49) [#59](https://github.com/weitongxucc-dev/tianlai/issues/59) | 从首次打开走到备份恢复，验系统权限、错误返回、取消和重试，核对模型能看到的资料 |
| 2 · 记录、生活和相册 | [#4](https://github.com/weitongxucc-dev/tianlai/issues/4) [#5](https://github.com/weitongxucc-dev/tianlai/issues/5) [#81](https://github.com/weitongxucc-dev/tianlai/issues/81) | 文字或原音建手札，补附件和生活记录，从时间线找回原图、原音和关联手札。转写失败仍保留原件 |
| 3 · 采集、待办与提醒 | [#46](https://github.com/weitongxucc-dev/tianlai/issues/46) [#29](https://github.com/weitongxucc-dev/tianlai/issues/29) | 系统分享、核对日期、确认保存、锁屏提醒、隔日完成或改期。原事项变更后不重复提醒 |
| 4 · 音乐与声音 | [#56](https://github.com/weitongxucc-dev/tianlai/issues/56) [#52](https://github.com/weitongxucc-dev/tianlai/issues/52) | 完整曲目、歌词、队列、离线重开、来电恢复、原声收藏与回听。优先验真实原音，熟悉音色合成单独排期 |
| 5 · Agent 日用能力 | [#76](https://github.com/weitongxucc-dev/tianlai/issues/76) [#55](https://github.com/weitongxucc-dev/tianlai/issues/55) [#61](https://github.com/weitongxucc-dev/tianlai/issues/61) [#79](https://github.com/weitongxucc-dev/tianlai/issues/79) | 普通对话能发起、缺线索能问、本人确认后执行、隔天可续、结果可回原文和保存。保留必要的权限和事实核对，暂停扩大题库 |

Agent 保留一条专线。单次漏引和复杂补查在使用中继续跟踪。涉及事实错误、失效来源仍被使用、任务失联或成果无法保存时立即处理。不得靠按问法写分支通过验收。

## 主线依赖

下列工单按交付关系归组。跟随当前路径联验的项目可直接带测，无需等待新一轮独立开发。外部依赖从第一天并行确认。

| 阶段 | 关联工单 | 范围 |
|---|---|---|
| 本机联验 | [#6](https://github.com/weitongxucc-dev/tianlai/issues/6) [#33](https://github.com/weitongxucc-dev/tianlai/issues/33) [#67](https://github.com/weitongxucc-dev/tianlai/issues/67) [#31](https://github.com/weitongxucc-dev/tianlai/issues/31) | 原有数据、版本冲突、安装隔离、资料归属及联系人等权限按次验证 |
| 本机联验 | [#9](https://github.com/weitongxucc-dev/tianlai/issues/9) [#10](https://github.com/weitongxucc-dev/tianlai/issues/10) [#48](https://github.com/weitongxucc-dev/tianlai/issues/48) [#3](https://github.com/weitongxucc-dev/tianlai/issues/3) [#32](https://github.com/weitongxucc-dev/tianlai/issues/32) | 旧手札附件、生活指标可读性、找回原件、播放器与朗读中断 |
| 本机联验 | [#34](https://github.com/weitongxucc-dev/tianlai/issues/34) [#35](https://github.com/weitongxucc-dev/tianlai/issues/35) [#36](https://github.com/weitongxucc-dev/tianlai/issues/36) [#37](https://github.com/weitongxucc-dev/tianlai/issues/37) [#43](https://github.com/weitongxucc-dev/tianlai/issues/43) [#44](https://github.com/weitongxucc-dev/tianlai/issues/44) [#62](https://github.com/weitongxucc-dev/tianlai/issues/62) | 首页简报、草稿、通知转待办、改期去重和日历交接。只读日历受限时保留手动路径 |
| 日用版外部验证 | [#19](https://github.com/weitongxucc-dev/tianlai/issues/19) [#24](https://github.com/weitongxucc-dev/tianlai/issues/24) [#26](https://github.com/weitongxucc-dev/tianlai/issues/26) | 飞书只读与撤权、真实模型和语音、手机网络中断回退。电脑端 Flash 测试不能代替手机实测 |
| 使用中迭代 | [#27](https://github.com/weitongxucc-dev/tianlai/issues/27) [#28](https://github.com/weitongxucc-dev/tianlai/issues/28) [#57](https://github.com/weitongxucc-dev/tianlai/issues/57) [#60](https://github.com/weitongxucc-dev/tianlai/issues/60) [#72](https://github.com/weitongxucc-dev/tianlai/issues/72) [#73](https://github.com/weitongxucc-dev/tianlai/issues/73) [#74](https://github.com/weitongxucc-dev/tianlai/issues/74) [#77](https://github.com/weitongxucc-dev/tianlai/issues/77) [#78](https://github.com/weitongxucc-dev/tianlai/issues/78) [#80](https://github.com/weitongxucc-dev/tianlai/issues/80) | 上下文、召回与索引、场景基准、依赖、动态改计划和连续补查。保留已有回归，优先处理实际失败案例 |
| 使用中迭代 | [#17](https://github.com/weitongxucc-dev/tianlai/issues/17) [#23](https://github.com/weitongxucc-dev/tianlai/issues/23) [#30](https://github.com/weitongxucc-dev/tianlai/issues/30) [#51](https://github.com/weitongxucc-dev/tianlai/issues/51) [#69](https://github.com/weitongxucc-dev/tianlai/issues/69) [#70](https://github.com/weitongxucc-dev/tianlai/issues/70) [#71](https://github.com/weitongxucc-dev/tianlai/issues/71) [#75](https://github.com/weitongxucc-dev/tianlai/issues/75) | 对话呈现、身份偏好、反馈与主动跟进频率 |
| 云端与多人前置 | [#7](https://github.com/weitongxucc-dev/tianlai/issues/7) [#22](https://github.com/weitongxucc-dev/tianlai/issues/22) [#68](https://github.com/weitongxucc-dev/tianlai/issues/68) | 真实线上项目、双设备往返、账号间资料与通知隔离。多人开放另行验收 |
| 完整体验 | [#12](https://github.com/weitongxucc-dev/tianlai/issues/12) [#38](https://github.com/weitongxucc-dev/tianlai/issues/38) [#39](https://github.com/weitongxucc-dev/tianlai/issues/39) [#40](https://github.com/weitongxucc-dev/tianlai/issues/40) [#45](https://github.com/weitongxucc-dev/tianlai/issues/45) [#53](https://github.com/weitongxucc-dev/tianlai/issues/53) [#64](https://github.com/weitongxucc-dev/tianlai/issues/64) [#65](https://github.com/weitongxucc-dev/tianlai/issues/65) | 成长册、文件与手机来源、天气位置、外部清单、留存集合、研究和受控写入 |
| 独立扩展与视觉 | [#21](https://github.com/weitongxucc-dev/tianlai/issues/21) [#50](https://github.com/weitongxucc-dev/tianlai/issues/50) [#54](https://github.com/weitongxucc-dev/tianlai/issues/54) [#63](https://github.com/weitongxucc-dev/tianlai/issues/63) [#66](https://github.com/weitongxucc-dev/tianlai/issues/66) | 大规模视觉精修、歌曲换音色、技能及电脑执行，排在核心日用之后 |
| 统筹 | [#1](https://github.com/weitongxucc-dev/tianlai/issues/1) [#2](https://github.com/weitongxucc-dev/tianlai/issues/2) [#8](https://github.com/weitongxucc-dev/tianlai/issues/8) [#13](https://github.com/weitongxucc-dev/tianlai/issues/13) [#15](https://github.com/weitongxucc-dev/tianlai/issues/15) [#16](https://github.com/weitongxucc-dev/tianlai/issues/16) [#18](https://github.com/weitongxucc-dev/tianlai/issues/18) [#20](https://github.com/weitongxucc-dev/tianlai/issues/20) [#41](https://github.com/weitongxucc-dev/tianlai/issues/41) | 作为跨模块验收索引，不重复计入独立工作量 |
| 暂停 | [#42](https://github.com/weitongxucc-dev/tianlai/issues/42) | 产品内 GitHub 连接继续暂停 |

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
