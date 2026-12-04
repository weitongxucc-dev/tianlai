# 成熟产品页型与 A2UI 研究

> 调研日期：2026-12-02
>
> 本文记录成熟产品的公开能力和对天籁之声的设计取舍。它补充 DESIGN.md 的实现判断，不替代 PRD 的产品边界。

## 结论

天籁之声可以借用成熟产品已经验证过的信息组织方式，再用 Blue Hour 的色彩、轻透容器和权限边界重新表达。各模块采用不同页型，保留成熟产品在入口、回看、筛选、来源和状态反馈上的经验。

| 模块 | 主要参考 | 可采用的结构 | 不直接照搬的部分 |
| --- | --- | --- | --- |
| 音乐 | Spotify、Apple Music | 最近播放、本地库、搜索、歌词、队列、独立播放器 | 推荐流、订阅内容、海报化首页、连续曝光的商业入口 |
| 记录 | Day One | 时间线为主，日历和媒体视图为辅，On This Day 回看，文字与媒体同条目 | 连续打卡、社交分享、AI 自动改写默认生效 |
| 相册 | Google Photos | 时间线、记忆、相册高光、日期校正、原图状态、可控分享 | 面向大规模云相册的自动推荐、人物识别默认开放 |
| 生活 | Apple Health | 今日摘要、趋势图、分类详情、来源与权限入口、手动录入 | 健康判断、医疗建议、自动化推断 |
| 陪伴与 Agent | Today | 持续会话、记忆、主动任务、例程与进度、结果回链 | 自动读取全部设备、自动外发、用陪伴话术掩盖权限和失败 |

## 音乐

Spotify 的移动端把 Home、Search、Your Library 作为稳定入口，最近播放和已保存内容承担快速回到上下文的作用。Apple Music 继续把歌词和 Now Playing 作为播放过程中的核心阅读界面。天籁之声的本地曲库适合采用“本地库 → 最近播放 → 曲目 → 完整播放器”的路径，歌词保持正文阅读感，播放状态只在曲名、封面下沿和独立入口上使用 Blue Hour 主色。[Spotify Your Library](https://community.spotify.com/forum/en/kb/articles/872-getting-to-know-the-new-your-library)、[Spotify 最近播放](https://www.youtube.com/watch?v=bAhrE0dQlO0)、[Apple Music User Guide](https://support.apple.com/guide/music-web/welcome/web)

设计决策：音乐页继续以曲目列表和当前上下文为中心，列表优先于推荐流。播放队列、歌词、导入来源和失败状态都从当前曲目上下文进入。最近播放是横向封面条，曲目列表保留时长和来源，完整播放器切换深色 Blue Hour 声场。

## 记录

Day One 提供 Timeline、Calendar、Media 等视图，并通过 On This Day 回到过去的条目、照片和地点。它还把文字、照片、视频、音频、转写和导出放在同一条记录关系里。天籁之声应保留时间线作为默认阅读路径，将日历、媒体和回看作为同一资料的不同索引。[Day One Features](https://dayoneapp.com/features/)、[Day One Web Views](https://dayoneapp.com/guides/day-one-on-the-web/getting-started-on-the-web/)、[Day One Calendar View](https://dayoneapp.com/features/calendar-view/)

设计决策：记录页使用正文页型。日期是页边索引，正文和补充按时间排列，媒体和原音在条目内继续展开。搜索、日期和关系筛选使用索引行，正文不套白色卡片。写一笔固定在页脚，分享内容先进入草稿，润色和记忆写入都保持确认步骤。

## 相册

Google Photos 将照片和视频按时间组织，并把精选记忆作为时间线上的可进入内容。记忆可以来自本机内容，用户可以调整记忆和照片的日期时间。这个组合说明相册入口需要同时承担“最近看到”和“回看某段时间”两种任务。[Google Photos Memories](https://support.google.com/photos/answer/9454489?co=GENIE.Platform%3DAndroid&hl=en)、[Google Photos](https://www.google.com/photos/about/)

设计决策：相册使用图版页型。照片优先，图注和日期紧跟其后，年龄分组只是索引，不遮住原始拍摄时间和待确认状态。记忆、成长对照和故事属于照片集合的阅读方式，原图状态、日期修正和分享范围必须可回到来源。

## 生活

Apple Health 的 Summary 先展示 Highlights 和 Trends，再进入具体分类查看周、月、年数据，并提供手动添加、数据来源与访问权限入口。这个层级适合天籁之声的四项指标，但健康应用的判断和建议不适合直接带入个人记录工具。[Apple Health 数据与趋势](https://support.apple.com/en-euro/guide/iphone/iphe3d379c32/26/ios/26)

设计决策：生活使用附录表格。今日摘要先给出数值、单位、时间和来源，趋势图放在之后，单日详情保留修订记录。健康来源和权限是独立入口，授权拒绝、没有数据和读取失败都显示下一步。页面不出现偏高、偏低或医疗建议。

## 陪伴与 Agent

Today 把个人 Agent 首页组织成持续对话、记忆、主动帮助和进行中例程。它将“今天可以继续什么”放在入口处，把记忆和任务作为上下文，而不是把设置页当作 Agent 首页。[Today 官网](https://today.ai/)、[Today 产品页面](https://today.ai/articles)、[Google Play 产品说明](https://play.google.com/store/apps/details?hl=en-US&id=ai.today.android.app)

设计决策：陪伴页改为 Agent 工作台。首屏显示 Agent 身份、当前会话、任务进度、待确认记忆、来源状态和下一步。会话消息、来源引用、任务结果和失败原因进入同一条可恢复的工作流。记录回顾、找照片和声音选择作为上下文入口，不再承担首页主体。主动交流、外部连接和外部写入均显示权限范围与确认动作。

## A2UI 是什么

A2UI 是面向 Agent 的生成式 UI 协议。Agent 通过组件目录和增量消息描述界面，客户端解析、校验并用原生组件渲染，同时把用户动作和函数结果回传给 Agent。它关注的是 Agent 与客户端之间的界面协议、组件目录、数据绑定和渲染生命周期，不是产品导航或视觉风格本身。[A2UI Roadmap](https://a2ui.org/roadmap/)、[A2UI SDKs](https://a2ui.org/reference/renderers/)、[A2UI Step-by-Step](https://a2ui.org/quickstart/step-by-step/)

A2UI 当前路线图列出 React、Lit、Angular、Flutter、SwiftUI 和 Jetpack Compose 渲染方向，Flutter 已有官方渲染器路径。组件目录可以按现有设计系统自定义，官方目录文档明确建议成熟前端定义镜像自身设计系统的目录，避免让 Agent 直接使用通用按钮和卡片替代产品组件。[A2UI Roadmap](https://a2ui.org/roadmap/)、[A2UI Catalogs](https://a2ui.org/catalogs/)、[A2UI Renderers](https://a2ui.org/renderers/)

官方路线图页面与仓库中的旧版路线说明存在版本表述差异。落地前应锁定具体 SDK、协议版本、Flutter 包版本和兼容测试结果，文档中的“支持 Flutter”不能替代本仓库的构建验证。[A2UI Roadmap](https://a2ui.org/roadmap/)、[A2UI GitHub Roadmap](https://github.com/a2ui-project/a2ui/blob/main/docs/public/roadmap.md)

## 能否用于天籁之声

可以使用，但范围应限定在 Agent 工作台的动态界面。适合的场景包括任务进度、来源引用、记忆提议、需要本人确认的权限动作、检索结果集合和外部连接器结果。它们的结构会随任务和来源变化，适合由 Agent 生成，仍需由客户端校验和渲染。

音乐、记录、相册、生活、播放器、底部导航和全局主题应保持静态 Flutter 页面。它们的页型、色阶、字号、触控范围和状态是产品契约，不能交给模型自由生成。A2UI 生成的内容只能嵌入这些页面允许的工作区位置。

## 天籁之声的 A2UI 边界

1. **先建立天籁之声目录**。当前 Flutter 接入已经建立第一版受控 Agent 目录，限定为文本、分组、动作和分隔线，用于承载任务与记忆提议。后续再把 `AgentCitation`、`TaskProgress`、`SourceStatus` 等语义组件补成专用实现。Basic Catalog 的组件实现只作为这组目录的底层原生渲染能力，不把完整 Basic Catalog 暴露给 Agent。
2. **颜色和材质由客户端主题决定**。Agent 只能选择语义状态和内容，不得传入任意颜色、圆角、阴影、字体或布局密度。
3. **业务动作由现有 runtime 执行**。A2UI 组件通过白名单函数触发会话、任务、记忆和来源动作，不能直接访问 SQLite、文件、网络、权限或外部写入接口。
4. **所有生成界面都做双重校验**。服务端或 Agent 输出先按目录和协议校验，客户端再按当前会话、权限、来源版本和设备状态校验。校验失败显示错误页和重新读取动作。
5. **先做单一动态面**。第一阶段只在陪伴 Agent 的任务与记忆提议区域试用，保留静态 Flutter 工作台作为退路。当前锁定 `a2ui_flutter 0.4.0`、`a2ui_core 0.8.x` 和 A2UI protocol 1.0。通过 390×844、200% 字号、离线、来源失效和动作重复测试后，再扩展到其他模块。
6. **记录可观测证据**。保存目录版本、协议版本、生成界面、用户动作、函数结果、失败原因和退出位置，支持复现和回滚。

## 后续设计验收

- 每个模块先写“参考产品能力 → 天籁之声采用结构 → 明确不采用的能力”，再进入页面实现。
- 视觉验收覆盖 390×844、系统字体 130%/200%、加载、空、失败、离线、权限拒绝和保存中状态。
- Agent 动态界面额外验证来源引用可回链、记忆确认幂等、任务暂停与恢复、动作重复不会重复写入。
- A2UI 已进入陪伴工作台的实现清单，固定目录和协议版本已写入代码。由于当前环境没有 Flutter CLI，真实构建、390×844 和 200% 字号截图仍待在可用 Flutter 环境中验证。
