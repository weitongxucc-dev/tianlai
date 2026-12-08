# 天籁之声

听见心里熟悉的声音，也把自己的生活与声音留下来。

Android 个人应用：音乐、独立日记、小桐相册、持续了解本人的个人 Agent，以及熟悉声音的陪伴。

代码仓库：[weitongxucc-dev/tianlai](https://github.com/weitongxucc-dev/tianlai)（公开）。

## 从哪里开始

1. **[PRD.md](PRD.md)**：完整产品需求、设计默认、关键待定、交付建议与验收场景。当前唯一产品需求依据。
2. [PRODUCT.md](PRODUCT.md)：简短定位与文档入口。
3. [AGENTS.md](AGENTS.md)：长期适用的开发工作规则。
4. [开发 Issue Backlog](docs/development-backlog.md)：执行顺序、依赖、完成标准和 GitHub Issue 编号。
5. [Fixture 体系](docs/fixtures.md)：测试输入、真机回归和隐私隔离规则。

## 当前交互设计

实现中的视觉权威是 [DESIGN.md](DESIGN.md)：Blue Hour 晨暮微光设计契约。当前产品外壳基线为陪伴、记录、生活、我的四项底部入口，以及中央独立音乐动作。相册从陪伴首页和内容上下文进入。[当前标杆 HTML 原型](designs/prototypes/benchmark-2026-12/index.html)覆盖陪伴、播放器、生活时间线与记录工作区。下面的原型与参考图板用于追溯产品结构和评审来源，不能覆盖 DESIGN.md。

[当前界面草图](designs/wireframes/app-wireframes-2026-12.html) 按模块查看 38 张草图，从图下可跳到相关操作或返回路径。

[四模块完整交互原型](designs/tianlai-v2/FLOW.md)：保留页面结构、手势和内容关系的历史评审稿。音乐、记录、小桐相册的真实实现按 DESIGN.md 重新落地；AI／陪伴仍单独评审，不因原型演示而视为已接入。

[页面结构与关键交互流程](docs/design/interaction-flows.md)：产品架构评审中的页面目录、关键路径、新建／追加／对话的保存目标，以及返回和中断规则。当前为流程评审稿。

[OpenPencil 低保真原型](designs/tianlai-wireframes/README.md)：16 屏可编辑布局，包含三个页面的导出图片；用于评审入口与核心操作，陪伴模块已另行制作下方的高保真交互稿。

[陪伴模块旧高保真与交互演示](designs/tianlai-companion/README.md)：用户已要求重新设计，不能作为视觉定稿或开发依据；保留用于交互试验与问题对照。

[视觉参考图板与改稿建议](designs/tianlai-reference-study/index.html)：直接对照 Mobbin 可见截图、网易云音乐、Today 与 Mento 官方素材，包含来源、吸收点及取舍。研究建议不等于已确认设计。

[UI/UX 深度研究与审计](docs/research/ui-ux-deep-review.md)：基于当前 Flutter 实现和小米 15 截图，整理 0.5/10 的具体原因、对标依据、语义 tokens、组件规则与页面改造优先级；Mobbin 受限页面未作为证据。

## 参考资料

以下文件只维护证据，不定义另一套产品需求：

- [产品参考与技术证据](docs/research/reference-and-technical-evidence.md)
- [视觉参考研究与证据边界](docs/research/visual-reference-study.md)
- [开源复用候选与组合建议](docs/research/open-source-reuse.md)
- [Today 与个人 Agent 参考](docs/research/today-personal-agent.md)
- [Personal Agent 深度研究与取证](docs/research/personal-agent-deep-research.md)：公开 UI、长期记忆、持续任务、权限、开源候选与成本假设；未完成真实模型或小米 15 验收。
- [音乐获取核验记录](docs/music-acquisition.md)

## 当前工作区状态

截至 2026-12-07，[Android 工程](apps/tianlai/README.md)版本为 `0.2.16+28`。Blue Hour 晨暮微光已写入 PRD 与 DESIGN.md。产品架构正在收敛一级导航、陪伴首页状态和各模块二级／三级页面关系，HTML 原型与 Flutter 页面暂不视为最终契约。实现与 PRD 的逐模块差距见 [开发说明的当前差距清单](docs/development.md#2026-11-20-当前实现与-prd-差距)。

2026-11-15：[Android 工程](apps/tianlai/README.md)已推进到 `0.2.6+18`。在附件闭环、ZIP 导出恢复、相册核心和音乐元数据基础上，加入三种照片金句 PNG 模板、1:1/3:4/9:16 比例、超长金句拒绝，以及 Android Keystore AI 配置入口。AI 保留原文／修正／待确认润色／已确认润色；MiniMax 中国区已按 `api.minimaxi.com` 的当前 ASR 与 OpenAI 兼容接口更新，DeepSeek 文本备用已用真实请求验证。同步队列支持离线重试、进程中断恢复和 Supabase REST 边界；本轮加入 Auth 会话（邮箱密码登录，Keystore 加密持久化、账号隔离与自动刷新），并用真实账号完成 `sync_operations` 的 RLS 写入与读回验证，错 owner 写入被 42501 拒绝；61 项以上 App 测试、静态分析通过。`0.2.6` debug APK 已构建并在小米 15 安装，App 内邮箱密码登录成功、owner 绑定与 Keystore 会话持久化生效；App 内新建记录后的真实队列写入与启动同步复验仍待完成；详见 `output/development/foundation/sync-v3/verification.md`。

2026-11-16：工程版本升到 `0.2.13+25`。启动图标与暗色启动窗口改为自绘；音乐补齐内嵌歌词（ID3 USLT / Vorbis / M4A）、纯文本歌词、换封面/移除封面与歌词居中高亮；全站排版与文案收紧（标题 28sp、正文 16sp、去掉重复说明与入口）；相册未配置生日时改为「待整理」可浏览。App 测试 196 项、音乐包 108 项通过，静态分析无问题；debug APK SHA-256 `aa195e206d84952df97227a1c86bc3f9a347be90e25b0c8523afc627d4174a0a` 已在小米 8（Android 10）覆盖安装并走查。

2026-11-16：工程版本升到 `0.2.15+27`。完成第二轮全局 UI/交互打磨：底部导航改为无指示底、选中项提亮，全局迷你播放条常驻；播放器顶部收敛为歌名/歌手与记录、队列，歌词按距离衰减；记录详情顶部栏承载时间与编辑/修订，空正文不再占位，转写时间轴只显示真实可做的阶段，播放器内嵌记录不再叠 AppBar；记录编辑器改为无边框书写面；生活、陪伴、相册照片详情、生活录入面板、AI 配置与账号同步移除常驻说明文案；弹窗取消统一降为次要色，日历底部拆成取消／全部日期，金句卡不再自动弹键盘。修复金句卡取消后输入框控制器提前释放导致的 `_dependents.isEmpty` 红屏，以及“添加链接”弹窗同类释放顺序问题。记录详情权限收为“留给小桐/私密”，编辑器去掉开关说明与常驻保存文案，原始录音只留时长，分享草稿提示收为“已存为草稿”；播放器歌名提到 17sp、歌手 12.5sp，顶部去掉重复队列入口，已有歌词时“更换歌词”降为次要色。App 测试 232 项、音乐包 127 项通过，静态分析无问题；debug APK（154.3 MB，SHA-256 `bb86a9b1db8c692aa4f37393cf48f2cb3e4cfd1c3fc33579aac2a1b57678141b`）已在小米 8（Android 10）覆盖安装，逐页走查音乐、记录、详情、编辑、播放器、生活、相册与陪伴，并复验金句卡关闭、分享接收、陪伴搜索与播放器歌词页。

2026-11-16：工程版本升到 `0.2.7+19`。全站改为暗色底＋红色强调；「我的音乐」加入沉浸式播放器、歌词式转写时间轴和本地导入闭环（批量导入、哈希去重、元数据编辑、删除只删私有副本）；新增「生活」页（体重、步数、血压、饮食，手动录入＋Health Connect 自动来源＋饮食拍照待确认）；修复中文记录同步失败的 UTF-8 编码缺陷；同步队列补上状态可见与幂等重试。App 测试 184 项、音乐包 98 项通过，静态分析无问题。debug APK 已重建成功（154.2 MB，SHA-256 `ec116881a9bcc83475da818d1d82a7b4b80927051817431717e6e3ea3b26159e`），装机与五种状态真机走查待设备连接后执行。

[OpenMausBot 隔离实验](experiments/agent-runtime/README.md)已运行固定上游核心：29 项描述性测试中有 9 项复现缺口，原始接入门槛仍未通过。后续[来源撤回适配](experiments/agent-runtime/REVOCATION.md)的 14 项隔离测试及原 29 项基线回归通过，已覆盖消费者会核对来源版本与当前许可；混合记忆文件可能整体隐藏，多轮 Dream、正式记录接收方与统一任务恢复仍待接入。实验不代表真实模型或手机 Agent 已可用。完整证据边界、下一轮分工见 [开发说明](docs/development.md)。

## 仓库内容与运行

- Android 应用：`apps/tianlai/`；实际环境及构建命令见[工程说明](apps/tianlai/README.md)。
- 音乐内部包：`packages/tianlai_music/`；接口及验证见[音乐包说明](packages/tianlai_music/README.md)。
- Agent 隔离实验：`experiments/agent-runtime/`；固定来源、运行命令、首次失败与接入限制见[实验说明](experiments/agent-runtime/README.md)。
- 产品与研究：`PRD.md`、`docs/`；交互原型和设计素材在 `designs/`。
- 验证摘要、源码指纹、结构化实验收据与选定截图在 `output/development/`。完整运行日志、实验 SQLite、上游源码缓存、研究原始抓取、模拟器、APK 和构建缓存仅保留在开发电脑；收据中的本机路径及研究取证链接不随仓库提供。Agent 实验可按固定来源与依赖重新生成本地证据。

仓库不包含运行数据库、个人媒体原件、模型密钥或签名密钥。开发安装默认从空资料开始，按系统文件选择器导入。

原有小桐信箱仓库是候选复用与数据迁移对象，本轮没有修改它。工作区目录保留原路径，产品正式名称统一为“天籁之声”。
