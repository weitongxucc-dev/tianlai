# 04｜研发 Issue 路线图

2026-12-14 · [全景图](README.md) · [能力矩阵](02-matrix.md) · [原 Issue 逐条分流表](issues.csv)

查询仓库 weitongxucc-dev/tianlai，按创建时间读取全部 Issue，本次快照共 56 条，均显示 open。正文使用 GitHub 编号，与 TL 编号分列见 CSV。47 条映射至能力工作，9 条暂缓。开放状态不足以判断代码完成度，已有实现先补验收。本文未修改远端工单。

19 个本地工作包是建议的拆分与验收顺序。括号内为本轮建议优先级，不修改原单标签。Q1 等短代码只在本报告使用，P1 在工作包列专指主动跟进。依赖列为交付前置，测试准备可提前。已有单优先增补验收，涉及新权限、新服务或新执行边界时另拆子任务，不扩大原只读授权。#8 可作为主线索引。

## 开工顺序

1. 先把 D2、D3、D6 的正确预期写成会失败的产品测试，修复 #15、#55 关联的同一状态问题。Q1 第一版提供基准，后续所有包持续追加用例。
2. 再做 R0、R2 和 M1，确保每个步骤知道要做什么、能读什么、如何证明完成。B1 的离线恢复与原件完整性检查从第一批即可并行，家庭发布前必须完成。
3. 第一场演示用一条合成通知贯穿 A1、A2、R3、P1。第二场演示用“海边录音”贯穿 M1、M2、H1、B1、B2。通过后再决定把哪些常用步骤固化为技能。
4. X2 的账号和只读验证可在前置达标后提前。公开研究、第三方写入、电脑代办分别验收，任一未达标不能据此对外宣称通用自动执行。

## 第一批 · 修正结果与来源

<a id="q1"></a>

### Q1　建立场景基准与隐私回归（P0）

前置 无　·　关联 [#8](https://github.com/weitongxucc-dev/tianlai/issues/8)、[#33](https://github.com/weitongxucc-dev/tianlai/issues/33)

采纳本轮审计。固化 D1–D6、两条用户旅程、越权及原件恢复样本，按设备和模型分报。所有误报成功、跨域读取、重复写入计数均为 0。

<a id="r1"></a>

### R1　修复领取、失败重试和父状态聚合（P0）

前置 [Q1](#q1)　·　关联 [#15](https://github.com/weitongxucc-dev/tianlai/issues/15)、[#55](https://github.com/weitongxucc-dev/tianlai/issues/55)

D2 重试仍缺记录就保持失败。D3 二次领取不改父状态。D6 失败时后继保持阻塞。取消与迟到回执不能覆盖终态。

<a id="r0"></a>

### R0　统一工具权限与模型出口（P0）

前置 [Q1](#q1)　·　关联 [#25](https://github.com/weitongxucc-dev/tianlai/issues/25)、[#26](https://github.com/weitongxucc-dev/tianlai/issues/26)、[#28](https://github.com/weitongxucc-dev/tianlai/issues/28)

逐工具声明范围、输出、后台资格与费用。断流、撤权、回退到未授权模型、网页诱导调用都不得执行。无云端时仍可查看本地资料。

<a id="r2"></a>

### R2　逐步输入、依赖和写入回执（P0）

前置 [R1](#r1)、[R0](#r0)　·　关联 [#55](https://github.com/weitongxucc-dev/tianlai/issues/55)

D1 两步实际调用不同工具，缺输入停下。重复确认只写一笔，杀进程后按操作编号找回同一对象。未知外写先对账。

<a id="m1"></a>

### M1　记忆更正、相关召回与身份边界（P0）

前置 [R0](#r0)　·　关联 [#18](https://github.com/weitongxucc-dev/tianlai/issues/18)、[#23](https://github.com/weitongxucc-dev/tianlai/issues/23)、[#27](https://github.com/weitongxucc-dev/tianlai/issues/27)、[#28](https://github.com/weitongxucc-dev/tianlai/issues/28)、[#30](https://github.com/weitongxucc-dev/tianlai/issues/30)、[#48](https://github.com/weitongxucc-dev/tianlai/issues/48)

D5 海边问题首轮命中旧事实，去除无关书架。准备 30 个有答案问题，前五候选至少 27 个问题命中正确证据。撤权、删除、纠正当轮生效，无冒充。

## 第二批 · 手机上的第一件事

<a id="a1"></a>

### A1　选一条通知，确认存一件待办（P0）

前置 [R2](#r2)　·　关联 [#4](https://github.com/weitongxucc-dev/tianlai/issues/4)、[#34](https://github.com/weitongxucc-dev/tianlai/issues/34)、[#43](https://github.com/weitongxucc-dev/tianlai/issues/43)、[#46](https://github.com/weitongxucc-dev/tianlai/issues/46)

分享和对话走同一草稿。日期不明先追问，取消零写入，重复分享只生成一项，能回读并返回出处。前后两次提交之间改文必重审。

<a id="a2"></a>

### A2　核对手机日程、重复和改期（P1）

前置 [A1](#a1)　·　关联 [#31](https://github.com/weitongxucc-dev/tianlai/issues/31)、[#35](https://github.com/weitongxucc-dev/tianlai/issues/35)、[#37](https://github.com/weitongxucc-dev/tianlai/issues/37)、[#38](https://github.com/weitongxucc-dev/tianlai/issues/38)、[#43](https://github.com/weitongxucc-dev/tianlai/issues/43)

同一通知由分享、短信、通知出现三次只提议一项。日历重叠要指出，拒绝读取仍可保存。改到 17 点只更新原项，系统编辑页取消不算保存。

<a id="r3"></a>

### R3　跨天计划、提醒和进程恢复（P1）

前置 [R2](#r2)　·　关联 [#14](https://github.com/weitongxucc-dev/tianlai/issues/14)、[#18](https://github.com/weitongxucc-dev/tianlai/issues/18)、[#29](https://github.com/weitongxucc-dev/tianlai/issues/29)、[#55](https://github.com/weitongxucc-dev/tianlai/issues/55)

D4 分开记录触发、完成和送达。实机覆盖重启、进程回收、断网、时区变化、静默、禁通知和改期。每一时段至多一次有效执行，延迟有原因。

<a id="p1"></a>

### P1　有依据的跟进和低打扰复访（P1）

前置 [A2](#a2)、[R3](#r3)、[M1](#m1)　·　关联 [#16](https://github.com/weitongxucc-dev/tianlai/issues/16)、[#36](https://github.com/weitongxucc-dev/tianlai/issues/36)、[#40](https://github.com/weitongxucc-dev/tianlai/issues/40)、[#41](https://github.com/weitongxucc-dev/tianlai/issues/41)、[#44](https://github.com/weitongxucc-dev/tianlai/issues/44)、[#47](https://github.com/weitongxucc-dev/tianlai/issues/47)、[#51](https://github.com/weitongxucc-dev/tianlai/issues/51)

只提示有实质变化的事并给出处。办结、关闭和不再问跨天有效。天气按次取用。重复推送与静默时段打扰均为 0。

## 第三批 · 本人记忆与长期保存

<a id="m2"></a>

### M2　关联人、事、时间与原声（P1）

前置 [M1](#m1)　·　关联 [#4](https://github.com/weitongxucc-dev/tianlai/issues/4)、[#9](https://github.com/weitongxucc-dev/tianlai/issues/9)、[#12](https://github.com/weitongxucc-dev/tianlai/issues/12)、[#17](https://github.com/weitongxucc-dev/tianlai/issues/17)、[#48](https://github.com/weitongxucc-dev/tianlai/issues/48)

同名人物不误合并。找到旧原声与照片后追加讲述，区分原件、回忆和推断。摘要每条能回源，缺原件明确标注。

<a id="h1"></a>

### H1　音乐、手札、真实声音与多模态整理（P1）

前置 [M2](#m2)　·　关联 [#3](https://github.com/weitongxucc-dev/tianlai/issues/3)、[#5](https://github.com/weitongxucc-dev/tianlai/issues/5)、[#9](https://github.com/weitongxucc-dev/tianlai/issues/9)、[#12](https://github.com/weitongxucc-dev/tianlai/issues/12)、[#17](https://github.com/weitongxucc-dev/tianlai/issues/17)、[#32](https://github.com/weitongxucc-dev/tianlai/issues/32)、[#52](https://github.com/weitongxucc-dev/tianlai/issues/52)、[#56](https://github.com/weitongxucc-dev/tianlai/issues/56)

断网能播已验证完整的歌曲和原声。转录、合成和原声分开，撤回后停止新合成。成长册导出能按原记录找到附件。

<a id="l1"></a>

### L1　生活数据和照片识别的证据（P1）

前置 [R0](#r0)、[M1](#m1)　·　关联 [#10](https://github.com/weitongxucc-dev/tianlai/issues/10)、[#31](https://github.com/weitongxucc-dev/tianlai/issues/31)

手填与导入冲突可核对。时区、单位与缺测正确。识别结果需确认再写，禁外送时图片不离机。

<a id="b1"></a>

### B1　人生数据换机、备份与双端一致性（P1）

前置 [Q1](#q1)　·　关联 [#6](https://github.com/weitongxucc-dev/tianlai/issues/6)、[#7](https://github.com/weitongxucc-dev/tianlai/issues/7)、[#11](https://github.com/weitongxucc-dev/tianlai/issues/11)、[#20](https://github.com/weitongxucc-dev/tianlai/issues/20)、[#22](https://github.com/weitongxucc-dev/tianlai/issues/22)

先离线异安装恢复，再联调双端。原件摘要、关系、时间、撤权和冲突检查通过。损坏包不覆盖原库，恢复不重发旧任务。

<a id="b2"></a>

### B2　为小桐发布独立的只读版本（P1）

前置 [B1](#b1)、[M2](#m2)、[H1](#h1)　·　关联 [#53](https://github.com/weitongxucc-dev/tianlai/issues/53)

父亲预览与独立阅读者看到相同对象。搜索、旧链接和附件不能越权。更新不自动扩大集合，验证在线撤回并说明已导出副本边界。

## 第四批 · 固化技能与按需扩展

<a id="s1"></a>

### S1　首个可复用技能与文件产物（P1）

前置 [A1](#a1)、[R3](#r3)　·　关联 [#8](https://github.com/weitongxucc-dev/tianlai/issues/8)、[#55](https://github.com/weitongxucc-dev/tianlai/issues/55)

从经验证的通知整理流程提取 SKILL.md。先只读生成可打开草稿。固定来源和版本，超范围工具被拦截，旧版本停用后暂停旧计划。

<a id="x2"></a>

### X2　受限连接器与只读清单（P1）

前置 [R0](#r0)、[R1](#r1)　·　关联 [#19](https://github.com/weitongxucc-dev/tianlai/issues/19)、[#23](https://github.com/weitongxucc-dev/tianlai/issues/23)、[#24](https://github.com/weitongxucc-dev/tianlai/issues/24)、[#45](https://github.com/weitongxucc-dev/tianlai/issues/45)

先验飞书只读或 To Do，逐方法限字段，查得到原对象。失效令牌或撤权后缓存不再进入模型。用合成 MCP 服务测越权，暂缓 GitHub。

<a id="x1"></a>

### X1　有引用的联网研究（P2）

前置 [R0](#r0)、[R2](#r2)　·　关联 [#8](https://github.com/weitongxucc-dev/tianlai/issues/8)

给一个公开问题，至少对比两个独立来源。断链、冲突、只有一个来源时均说明限制。检索词不带私人档案，下载结果可核验。

<a id="x3"></a>

### X3　飞书按次确认写入（P2）

前置 [X2](#x2)、[R2](#r2)　·　关联 [#19](https://github.com/weitongxucc-dev/tianlai/issues/19)

独立于原只读范围立项。本人核对目标和差异。回包丢失后查证，确认远端恰好一个对象。无法查证时不重发。

<a id="x4"></a>

### X4　电脑承接长任务与受限 CLI（P2）

前置 [S1](#s1)、[B1](#b1)、[R0](#r0)　·　关联 [#8](https://github.com/weitongxucc-dev/tianlai/issues/8)、[#20](https://github.com/weitongxucc-dev/tianlai/issues/20)

用已选文件在隔离目录制作一个可校验产物。范围外不可读，断网显示等待，重复领取只接受一个有效回执，撤销后停止新处理。

## 暂缓与验收尺度

- 全站视觉、组件和截图主线暂缓。#1、#2、#13、#21、#49、#50 保留原记录。遇到影响保存、权限、返回和回读的阻断缺陷随当期能力修复。
- #39 等出行场景成立。#42 继续暂缓产品内 GitHub 连接。#54 歌曲换音色单独评估，不阻塞原声回放。
- 建议以「已确认交办中，最终可打开正确结果且不需本人重复录入的比例」衡量效率。分母保留失败、延期与待核对，主动取消单列。另报错误成功、重复副作用、越权、撤销失效、原件恢复不一致的绝对次数，任一出现均不扩展对应动作。
- 首轮每条旅程至少测正常、取消、断网、进程中断、重复提交、撤权、跨天七个变体。固定数据与时钟，记录实际结果 ID、可访问范围和恢复路径。模拟、真机、真实服务独立报告。文中阈值为拟议验收目标，未测项没有通过结论。
