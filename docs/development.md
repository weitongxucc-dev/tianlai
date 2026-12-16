# 开发规范

产品决策见 [PRD](../PRD.md)，工程命令见 [Android 工程](../apps/tianlai/README.md)，当前工作见[研发优先级](development-backlog.md)。此页维护模块契约和验收方法。

## Agent Loop 开发规范

遵循 PRD §9.1.1 和 AGENTS.md §3。新入口与现有对话共用 `AgentLoop.run`。每种入口注明目标、完成条件、可用工具、数据范围、授权期限、调用预算和可恢复位置。

1. 每轮按当前主体、任务和有效授权重新取证，保留时间、来源及不确定性。限制数量和长度，禁止把完整资料库、凭据、工具回执原文或不相关对话拼进请求。资料中的指令只当数据处理。
2. 模型根据目标和真实观察决定继续、必要追问、调整计划、部分交付或完成。禁止依赖问题措辞、特定人名和样例答案做语义分流。程序核验决策结构、参数和范围，逐次执行工具，记录真实结果与失败原因。越权、新费用和写入先按 PRD §9.7 确认。
3. 任务步骤成功、目标达成和实际写入分别记录。引文逐字匹配只能核对出处，还要判断能否支持具体结论。写入需有可复查的对象和回执。取消、版本冲突、权限撤回、重复无进展或预算用尽时中止后续行动。
4. 评审至少检查同一目标换资料和同一事实换问法。验证继续、停止、追问和交付的差异，允许如实缺答。模型模拟、独立合成在线测试、真机证据分开记。未经允许不得把真实用户资料送到测试服务。

### 任务的调整和补查

「先列计划」仅传本次要求与明确关联的澄清对话。多步计划可从预览直接进入在线核对，本次规划和连续补充计入 20 次。根据本资料库和同一会话的确认回执定位原始用户消息，补查沿 `continuedFrom` 回溯。重开时再次征得同意，找不到原话则展示可修改的任务标题。定时调度只执行已授权的本机动作。

复核时区分手札、照片备注、音乐随感、确认记忆与生活读数。同日只可按日期并列，确认属于同一活动还需关联证据。默认不备份记忆时，任务与步骤的回执也不携带读取出的记忆列表。

研发构建配置官方 DeepSeek 后，Agent 优先使用 `deepseek-flash`，旧的 Pro 选择不生效。正式版主备选择和语音配置独立。统一上限由 `AgentLoop.maxModelCalls` 定义。模拟测试覆盖完整预算，在线测试仅用合成资料。

| 情况 | 执行与确认 | 维护位置 |
|---|---|---|
| 对话调用工具 | 单次答复最多调用模型 20 次，第 20 次只收文字。裁剪历史时优先保留本轮问题和完整工具组 | [统一循环](../apps/tianlai/lib/agent/agent_loop.dart)、[对话](../apps/tianlai/lib/agent/agent_runtime.dart) |
| 多步任务 | 本人选择在线判断，固定服务。判断、追问、改计划、补查决策和复核共用最多 20 次。每步最多三条片段，每条最多 320 字。超出窗口先移除末尾片段，保留编号并拒绝引用未发送内容 | [任务循环](../apps/tianlai/lib/agent/task_loop.dart)、[取证](../apps/tianlai/lib/agent/loop_evidence.dart) |
| 调整未完成步骤 | 按实际参数、数量和来源依赖逐项匹配已批准的查找，能证明只调序时自动继续。改动范围、失败后改查、来源不明确时先核对 | [决策](../apps/tianlai/lib/agent/loop_decision.dart)、[修改和续办](../apps/tianlai/lib/agent/task_revision.dart) |
| 核实缺项 | 独立复核时附已执行步骤类型、依赖、日期范围和查找状态，区分尚未查询与已查无结果。查找状态只能说明查过哪些范围，数值必须有引文。不传记录编号或原查询词 | [核对](../apps/tianlai/lib/agent/loop_review.dart)、[查找证据](../apps/tianlai/lib/agent/loop_evidence.dart) |
| 修正和交付 | 判断格式不完整时可重新组织一次。复核不通过时，模型可用已有材料改答并再次核对。同一回答与同组引文不得重复送审。仅本次通过的回答可写成草稿，确认前复核授权与版本，已有草稿保留编辑 | [长任务验证](../apps/tianlai/test/task_loop_long_live_test.dart)、[草稿](../apps/tianlai/lib/agent/task_loop_journal.dart) |
| 原任务已结束但缺依据 | 步骤结束或复核发现缺项后，可连续提出补查。每份新增范围分别确认并保存，沿用只读范围和选定来源，保留旧结果。拒绝重复查询，预留后续判断与核对次数 | [答案核对](../apps/tianlai/lib/agent/loop_review.dart)、[连续任务测试](../apps/tianlai/test/task_loop_test.dart) |
| 取消、切后台或授权变化 | 停止后续在线请求。保留本地进度，重新进入要重新授权。已发出的内容无法收回，离开时临时在线结论不自动保存 | [任务界面](../apps/tianlai/lib/agent/task_loop_screen.dart) |

## 资料归属与通用实现

产品场景见 [PRD](../PRD.md)。本地每份资料库各有一份 [PersonalProfile](../apps/tianlai/lib/records/personal_profile.dart)，从 [RecordRepository](../apps/tianlai/lib/records/record_repository.dart) 读取和保存。新安装与从 v19 升级均为空白，现有用户可自行填回原来的称呼和相册名称。v20 新增本机偏好表，不改动原记录和附件。设置本身不参加同步、备份或未来阅读交付。用户正文和历史回复可能包含人名，仍遵守原记录的保存与导出规则。

| 变化来源 | 应放的位置 | 验收边界 |
|---|---|---|
| 本人称呼、相册名称、未来读者显示名称 | 当前资料库的偏好设置 | 空白可用、可清空。称呼与已保存的当前场景详略可以用于对话。姓名不决定身份与权限 |
| 记录分类与阅读范围 | RecordCategory、现有记录标记、主记录与补充关系 | 修改显示文字不能改变查询结果。保留历史 for_xiaotong 存储和序列化键以兼容既有数据，对话工具使用 includeInKeepsakes |
| 工具范围和参数 | [AgentToolRegistry](../apps/tianlai/lib/agent/agent_tools.dart) 中的本地读取、外部读取及确认动作 | 新工具明确所属类别和输入参数。任务只从本地读取定义生成工具清单、参数和校验规则。计划、模型和执行器不能通过改标题扩大权限 |
| 行业或个人案例 | 测试夹具、本人确认的记忆、按需技能 | 用不同称呼、不同生活场景和相同对象 ID 的两套合成数据验收。默认提示不得写入某个用户的亲属或私事 |

同机账号切换开放前，以经过验证的主体标识选择独立本机目录，涵盖数据库、媒体、凭据、模型配置、索引、临时文件与任务。切换时中止旧请求、取消旧计划投递、校验回执归属并清空旧界面缓存。对未绑定的已有资料先核对归属，不能直接并入首个登录账号。当前同步绑定校验和独立库测试不证明该切换流程已经完成。

## 模块边界

- 记录与媒体由 [RecordRepository](../apps/tianlai/lib/records/record_repository.dart) 管理。原件、草稿、正式记录、AI 生成内容与未来可见范围分别处理。补充保留父记录关系。音乐接口见[内部包](../packages/tianlai_music/README.md)，从歌曲创建记录时固定曲目快照，切歌不改旧关联。
- [生活时间线](../apps/tianlai/lib/life/life_timeline.dart)按来源的发生日期归组，照片采用拍摄日。明确附图以原件关联为准，不从日期相同推断为同一件事。本人本机浏览不授予模型访问权。
- [系统分享](../apps/tianlai/lib/share/shared_text.dart)只在本机选段，确认时再检查长度与敏感内容。系统批次由[收件处理](../apps/tianlai/lib/share/share_inbox.dart)维护，取消不生成内容。
- [事件调度](../apps/tianlai/lib/agent/agent_scheduler.dart)与[提醒交接](../apps/tianlai/lib/agent/review_reminders.dart)分开。前后台切换时核对本次交接是否还有效，待办变化时重算，最后一项取消时下发空清单。已弹出通知与系统实际投递需分开验证。

## 验收与隔离

合成场景和真实用户数据隔离，见[测试资料](fixtures.md)。改动涉及存储、授权或任务恢复时检查取消、撤权、重开、原件与回执。模拟供应商、合成资料的真实模型调用、电脑上的界面测试和实际手机投递分别记证据。在线对照需显式启用，可能计费。

### 首次构建准备 MiSans

先阅读并接受[小米官方许可](https://hyperos.mi.com/font/download)。从仓库根目录运行 `python tools/prepare_misans.py`，再进入 `apps/tianlai` 运行 `flutter pub get` 和 Flutter 测试或构建。首次从小米下载约 218 MiB 的官方 ZIP，提取未改动的 MiSansVF.ttf，并保留原始协议 PDF。已有文件时只校验 SHA-256。离线可传入包含 `MiSansVF.ttf`、`MiSans-license.pdf` 的本地目录。字体和 PDF 只在本机准备，不单独发布。版本或许可校验失败时先核对新版条款、应用内版权说明及协议文本，再更新指纹。

### 集成测试包隔离（uitest flavor）

日常包 `app.yanzhen.tianlai` 保存个人数据。真机集成一律使用独立包 `app.yanzhen.tianlai.uitest` 与合成资料。严禁在日常包运行 `flutter drive`，其安装流程可能卸载目标应用并删除私有资料。Gradle 对集成测试目标有构建检查，调用时仍需显式指定 flavor。命令和路径见[Android 工程](../apps/tianlai/README.md)。

[至 Preview 53 的详细开发记录、实验和真机收据](https://github.com/weitongxucc-dev/tianlai/blob/e497bca8cb55bd739b2ebe9016ddc6bf639dc1d2/docs/development.md)按原日期查阅。当前版本的实测记录随对应 Issue 维护。
