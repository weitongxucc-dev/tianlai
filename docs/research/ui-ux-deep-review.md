# 天籁之声 UI/UX 深度研究与审计

> 研究日期：2026-11-14，状态更新：2026-12-03。本文保留早期 UI/UX 研究和实现建议，不修改产品需求或视觉权威契约。2026-12-03 用户已确认采用 Blue Hour 晨暮微光，手机端继续使用陪伴、记录、相册、生活四个内容入口，音乐使用底部中间独立入口；当前目标和实现状态以 [PRD.md](../../PRD.md) 与 [DESIGN.md](../../DESIGN.md) 为准。早期“纸面出版物”建议保留为历史证据，不再作为当前视觉实现依据。证据分为：**官方来源**、**源码/截图观察**、**设计推断**、**未验证项**。

## 结论先行

当前界面得到“0.5/10”是合理的。它已经能完成少量任务，但还没有形成一个可信的产品视觉系统：音乐、记录和相册都套用了同一套白底、灰边框、圆角卡片和蓝色按钮；重要内容与次要状态没有层级；播放器、AI 和相册没有自己的材质和情绪；等待、失败、权限和离线状态也仍是技术状态的直出。

下一轮应先做一套可落地的“内容优先、层级克制、蓝雾阅读、深靛播放器、低密度悬浮容器”的设计系统，再按陪伴 → 记录 → 音乐的核心路径改真实 Flutter 页面。研究结论不能替代真机体验，第一轮视觉改造仍需在首台目标设备上复核字体、系统栏、触感和动效。

## 1. 当前实现审计

### 1.1 代码事实

- `apps/tianlai/lib/ui/app_theme.dart` 使用大量全局 raw hex（`#F6F7FA`、`#FFFFFF`、`#365BE8` 等），虽然调用 `ColorScheme.fromSeed`，大部分组件仍直接引用常量；这会让深色、动态色和状态色难以一致切换。
- 全局 `CardTheme` 是白底、1dp 灰边框、18dp 圆角；`TianlaiSurface` 又重复同样的白底边框。页面层、内容层、浮层没有清晰的 tonal elevation 关系。
- 全局 Filled/Outlined/TextButton 都有 48dp 最小高度，但页面仍频繁使用整行 `FilledButton`、整行 `OutlinedButton` 和 `FloatingActionButton.extended`，主动作没有被压缩到一个明确的焦点。
- `MusicLibraryView` 有标题、搜索框、深色渐变宣传卡、整行导入按钮、歌曲列表；空曲库仍以单一图标和文案结束。
- `MusicPlayerScreen` 通过 `PageView` 支持记录/播放/歌词，但顶部又放了三个 TextButton 标签；手势和页签的关系没有被解释。播放器的背景是固定的三色 RadialGradient，未根据封面或歌曲状态变化。
- `RecordsScreen` 的卡片、搜索框、权限 chip、歌曲关联和补充数量都使用同一视觉重量；详情页把主记录、原音、AI、附件和补充串成多个白色表面，阅读线被边框切碎。
- `AlbumScreen` 的照片网格使用 `Card` 和日期底栏；年龄分组有功能，但照片、注释、语音和模板分享没有形成“照片优先”的层级。
- AI 设置目前通过记录页菜单进入；AI 详情面板包含状态胶囊、原文框、修正框和两个按钮，功能可见但像配置表单，缺少“保留原音 → 观看转写 → 确认润色”的工作流节奏。

### 1.2 截图证据

现有小米 15 截图（1200×2670）：

- `/tmp/tianlai-xiaomi15-launch.png`：白色空白背景、超大“音乐”标题、浅灰搜索胶囊、深色渐变英雄卡、整行描边导入按钮、底部导航。页面的每个层级都以矩形边界表达，视觉焦点停留在按钮和边框，而不是曲库内容。
- `/tmp/tianlai-record-detail-ui-v2.png`：记录正文、权限 chip、原音、AI 面板和底部继续补充栏均以白色边框表面堆叠；AI 区域的两个大文本框和两枚大按钮让用户先处理“表单”，而不是先理解原音、原文和待确认版本的关系。

### 1.3 0.5/10 的根因

| 层级 | 现象 | 影响 |
| --- | --- | --- |
| 视觉系统 | 所有模块共用白底、灰边框、同一圆角、同一蓝色；渐变只用于宣传卡 | 没有产品性格，像默认 Flutter demo 的主题覆盖 |
| 信息架构 | 音乐页的导入、搜索、播放、歌曲列表权重接近；AI 藏在记录菜单；Agent 没有可见入口 | 用户不知道“现在该做什么”，也看不出产品的核心故事 |
| 内容层级 | 时间、标题、正文、权限、关联歌曲、补充数都在卡片内争夺注意力 | 长记录阅读被分割成许多边框，情感内容显得廉价 |
| 控件 | 整行描边按钮、长胶囊、扩展 FAB 反复出现；图标按钮缺少状态对比 | 操作看起来模板化，重要动作没有稀缺性 |
| 材质 | 记录/相册没有纸张、照片或时间的材质差异；播放器固定渐变 | 不能表达“聆听、保存、回望”三种不同场景 |
| 状态 | 加载为普通 spinner，错误 snackbar 直接打印异常，空状态只有图标+说明 | 用户得不到下一步，也感受不到产品在照看内容 |
| 动效/触感 | 代码有基础页面转场和 PageView，但没有保存、录音、播放状态的连续反馈 | 手势是实现细节，不是可学习的交互语言 |
| Android 适配 | 已有 SafeArea、NavigationRail 和 48dp theme 默认值，但尚未完成系统字体放大、深色、动态色、预测返回和边缘手势验收 | 真机上仍可能出现文字截断、底部遮挡或暗色对比问题 |

## 2. 对标研究

### 2.1 Apple HIG：层级、材质和克制

**官方来源。** Apple HIG 的 [Materials](https://developer.apple.com/design/human-interface-guidelines/materials) 将材质定义为区分前景控件与背景内容、建立层级的视觉效果；透明材质应让背景内容透出，但不应把 Liquid Glass 作为内容层的装饰。其 [Design principles](https://developer.apple.com/design/human-interface-guidelines/design-principles/) 强调简洁、层级和 craft；[Motion](https://developer.apple.com/design/human-interface-guidelines/motion) 要求动效服务状态、反馈和方向，并支持减少动效。

**吸收。** Tianlai 应把材质限制在播放器顶部、底部导航和短暂浮层；记录正文和照片使用稳定的不透明内容表面。重要动作靠位置、尺寸和语义层级表达，不靠更粗的边框和更亮的蓝色。

**设计推断。** 这不是照搬 iOS 的 Liquid Glass。Android 版本应优先遵守 Material 3 的语义色和系统导航，再使用少量半透明浮层形成品牌气质。

### 2.2 Material 3 与 Android：语义色、响应式导航、可访问性

**官方来源。** [Material 3 color roles](https://m3.material.io/styles/color/the-color-system/) 要求用 surface、on-surface、primary、container 等角色表达关系；[Typography](https://m3.material.io/styles/typography/applying-type) 把文字分为 display、headline、title、body、label 五个角色。[Android responsive navigation](https://developer.android.com/develop/ui/views/layout/build-responsive-navigation) 建议紧凑宽度使用底部导航，中等宽度使用 NavigationRail，宽屏使用 rail 或 drawer；[Android accessibility](https://developer.android.com/guide/topics/ui/accessibility/apps) 建议每个交互目标至少 48×48dp，并提供可读的描述。[Material motion](https://m3.material.io/styles/motion/overview/how-it-works) 当前推荐可预测的 standard/expressive spring；官方页面注明 Flutter 尚无该 physics system 的现成实现。

**吸收。** 将 raw hex 收敛为语义 token；设计 light、dark、播放器沉浸三套方案；保留现有 compact/rail 分支；Flutter 中用统一的 `AnimationController`/`SpringSimulation` 封装有限的 standard motion，并在 `MediaQuery.disableAnimationsOf` 时即时切换。

### 2.3 音乐产品：播放器要让内容成为主角

**官方来源。** [Spotify Play Queue](https://support.spotify.com/pg/article/play-queue/) 明确了 Now Playing → Queue 的入口、长按拖动排序和滑动移除；[Spotify Now Playing](https://support.spotify.com/nz/article/now-playing/) 将保存、队列和设备控制放在当前播放上下文。Spotify 官方新闻稿也把 shuffle、repeat、sleep timer、队列编辑作为播放体验的一部分。[Apple Music lossless support](https://support.apple.com/en-us/118295) 说明 Android 端的播放质量和下载设置集中在音频设置，而不是打断 Now Playing 的主路径。网易云官网的[产品矩阵](https://app.wyyunmusic.com/products.html)明确覆盖歌词、桌面歌词、歌单和设备连接；网易公司公开材料对其移动端描述为“上方深色背景+封面/歌单信息、下方歌曲列表”，并强调评论、一起听和年度报告等围绕音乐的内容层。

**吸收。** 播放器主场采用封面/圆盘 + 曲名/艺人 + 进度 + 播放控制；队列、歌词、歌曲记录作为同一 Now Playing 里的可达面板。左滑/右滑必须通过顶部轻提示、页指示器和首次手势提示让用户学会。记录入口应保留在当前歌曲上下文，而不是把用户送到另一套普通表单。

**不吸收。** Tianlai 没有商业曲库，不能复制推荐流或付费下载承诺；只实现本地/NAS 可验证的导入、元数据、歌词和播放状态。

### 2.4 Today：Agent 的价值在于上下文和下一步

**官方来源。** [Today.ai 官网](https://today.ai/)把产品描述为“了解你并在你开口前行动”的 personal assistant，核心页面展示 Memories、Proactive、Capabilities、Tasks 和 daily brief。其 [Google Play listing](https://play.google.com/store/apps/details?id=ai.today.android.app)公开列出文字/语音/图片/文件输入、memory、后台任务、日程式 follow-up、连接服务和权限控制。

**吸收。** Tianlai 的 Agent 首页应该是“今天有什么值得留下/回看/确认”的工作台：一条主动提示、相关记录来源、明确的“查看依据/确认执行”操作、可暂停的计划，而不是泛用聊天气泡。每条建议显示来源范围、生成时间、是否已确认和是否会触发外部动作。

**设计推断。** Today 官网是营销页面，不能证明其 Android 真实交互细节；这里吸收的是公开能力模型与信息架构，不是逐像素复刻。

### 2.5 Mento、Dots、Muse/Allume：让记录成为可问、可回看、可展开的内容

**官方/公开来源。** [Mento 官网](https://mentoapp.app/)与 [App Store listing](https://apps.apple.com/us/app/mento-ai-journal-diary/id6786782587)公开描述：语音记事转写、富文本、照片/视频、离线优先、可问自己的历史、逐条关闭 AI、周/月反思、On This Day 和密码锁。Mento 的公开隐私页还说明语音转写会发送音频到转写服务，因此产品需要清晰的 AI 开关和数据去向提示。

[Muse 已更名 Allume，官方页面](https://allume.com/)强调 nested boards、暗/亮主题、一个画布容纳文字/图片/视频/PDF/链接、简单手势、local-first 和“无 UI clutter”。这与 Tianlai 的卡片下继续补充相似：内容可以先留下，组织关系随后建立。

Dots 的公开能力和权限讨论可参考 [OpenAI Dots 公开报道](https://www.tomsguide.com/ai/openai-just-launched-dots-heres-why-most-chatgpt-users-cant-try-them-yet)；其核心启示是主动 Agent 应区分只读背景研究、需要用户批准的动作和禁止动作。本文没有把二手报道当成官方 UI 规范。

**吸收。** 记录详情应把原音、原始转写、用户修正和 AI 建议放在一条可回溯的时间线上；AI 只提供可确认的候选版本。相册详情使用照片作为主角，文字/语音/链接作为注释层；金句模板是导出动作，不应侵入普通记录编辑。

## 3. 新的可执行设计方向

### 3.1 视觉概念：一间有三种光线的房间

- **纸白记录层**：温冷的低对比背景，正文像真实纸面，边界靠留白和微弱 tonal surface，不靠每段一圈描边。
- **深墨播放器层**：播放器全屏使用深墨底、封面取色后的低饱和光晕和清晰的白色控制；圆盘是唯一主视觉。
- **暖色记忆层**：相册只使用很少的暖琥珀/珊瑚作为年龄和照片注释的语义强调，照片本身承担色彩。
- **信号蓝**：仅用于当前动作、链接、选中和可确认状态；不能作为整屏装饰色。

### 3.2 语义 tokens（建议实现到统一 theme）

| 类别 | 建议 token | Light | Dark/Player | 用法 |
| --- | --- | --- | --- | --- |
| 画布 | `surface.canvas` | `#F5F7FA` | `#0E151F` | 页面背景 |
| 内容层 | `surface.content` | `#FFFFFF` | `#151F2C` | 记录正文、设置页 |
| 下沉层 | `surface.sunken` | `#EBEEF3` | `#0A1018` | 输入、时间线轨道 |
| 主字 | `ink.primary` | `#111827` | `#F5F7FC` | 标题、正文 |
| 次字 | `ink.secondary` | `#667085` | `#B9C5D6` | 日期、说明 |
| 线 | `stroke.subtle` | `#DDE3EC` | `#2B394A` | 极少分隔线 |
| 信号 | `accent.signal` | `#3157E8` | `#AFC2FF` | 主动作、链接 |
| 信号底 | `accent.container` | `#E8EDFF` | `#23345C` | 选中/确认 |
| 记忆 | `accent.memory` | `#D58A73` | `#E2A18C` | 相册年龄/注释 |
| 错误 | `state.error` | `#BA1A1A` | `#FFB4AB` | 可恢复失败 |

不把以上 hex 直接散落在页面；先映射 Material 3 `ColorScheme` 角色，再由播放器主题覆盖 surface/on-surface。

### 3.3 字体、间距和形状

- 使用 Android 系统中文无衬线回退（Flutter `sans-serif`，小米上观察真实字形）；不在当前阶段捆绑未经授权字体。
- 建议层级：display 32/38、headline 24/32、title 18/26、body 16/27、label 13/18，全部使用 `sp`，正文优先 400/500，标题最多 650/700。中文不使用英文式全大写字距。
- 4dp 基数；页面边距 20dp，内容段落间距 24–28dp，列表项 12–16dp；长文本最大阅读宽度 640dp。
- shell 28dp、卡片 20dp、输入/按钮 14–16dp；同一页面最多三种 shape。照片圆角随图片比例，避免所有元素都成为胶囊。
- 阴影只用于浮层和播放器控件；正文层用 tonal surface 和留白表达层次。透明/模糊只用于浮动导航、Now Playing mini bar 和照片上的临时控件。

### 3.4 组件和交互规则

- **主动作稀缺**：一个页面一个主要动作；导入/新建用单个 FAB 或顶部图标，不再同时出现整行导入按钮和扩展 FAB。
- **按钮**：FilledButton 只用于确认/保存/播放等最终动作；Tonal/Text 用于次要动作；Outlined 仅用于需要边界的筛选或次要选择。不要用描边按钮包裹整段文案。
- **图标**：图标按钮保持 48dp 触控区，图标本体 20–24dp；所有非通用图标提供语义 label。权限、AI、离线状态同时显示图标和文字，不只靠颜色。
- **搜索**：保留一个安静的搜索入口，聚焦后再展开过滤；不要让搜索胶囊成为首屏最大元素。
- **播放器**：封面取色的深色光晕 + 圆盘 + 进度；顶部显示“记录 / 播放 / 歌词”的当前位置和页数，提供一次性手势提示；队列使用 bottom sheet，记录入口为当前歌曲的次级动作。
- **记录**：主记录是一块连续阅读表面；权限和 AI 参考用轻量 meta row；补充沿时间线展开。录音 composer 是底部 sheet/浮层，按住显示波形、时长、上滑锁定和取消。
- **相册**：年龄组标题作为时间轴锚点，照片网格优先；照片详情先显示照片，再显示文字/语音/链接注释；金句卡生成使用独立预览，不把模板按钮放进每张照片卡。
- **Agent**：首页采用“brief + evidence + action”三段结构：一句主动提示、来源记录/时间、查看依据/确认/稍后。聊天是详情，而不是默认首页；语音入口使用有状态的圆形 voice orb。

### 3.5 状态、动效和声音

- 加载：使用与真实内容轮廓一致的低对比 skeleton，避免全屏 spinner；初始化仍保留明确的“正在打开你的声音空间”。
- 空状态：说明为什么为空、下一步动作和数据边界（例如相册未配置出生日期时不猜年龄）。
- 错误：说明原因、是否已保存原件、下一步可重试；将技术异常写入调试记录，不直接把异常字符串当产品文案。
- AI 状态：`未配置 → 排队 → 转写中 → 待确认 → 已保存 → 失败可重试`，每个状态都显示原音是否保留、数据是否上传和可执行动作。
- 录音：按下 80–120ms 触感确认，录音中持续轻微波形/计时，松手保存；上滑锁定，取消时二次确认，恢复时显示原音片段数。
- 页面转场采用 180–240ms 的 fade-through/shared-axis；播放器进出 280–360ms；保存成功用短暂 check/轻振动。读取系统 Reduce Motion，关闭后切换为即时或淡入淡出。
- 不用装饰性提示音；播放/录音的声音反馈只表达状态。

## 4. 页面改造优先级

### P0：统一底座

1. 将 `app_theme.dart` 改成语义 `ColorScheme`、Material type scale、shape/spacing/motion tokens。
2. 提取 `TianlaiSurface`、状态行、图标按钮、空状态、错误状态和安全区容器，减少页面自行拼装。
3. 完成 light/dark、系统字体 1.3x、Reduce Motion、Android 16 edge-to-edge 和 48dp 目标检查。

### P1：音乐与记录

1. 重做音乐首页的空曲库、导入入口、歌曲列表和 mini player；移除宣传式大渐变卡。
2. 重做播放器的封面取色、圆盘、队列 sheet、歌词/记录页签和手势提示。
3. 把记录详情改为连续阅读表面，AI 改成可回溯工作流，底部 composer 只保留一个主入口。

### P2：小桐相册

1. 先做照片优先的年龄分组网格、照片详情和注释时间线。
2. 再做金句模板预览、字体/版式选择、导出分享；模板必须限定在相册。

### P3：Agent

1. 先做 brief、来源、权限与确认状态的可视模型。
2. 再做语音入口、日程 follow-up、只读资料范围和操作审批；不先做“女儿声音回复”等高风险拟人化路径。

## 5. 证据边界与未验证项

### 已有证据

- 本地 Flutter 源码静态观察：`apps/tianlai/lib/ui/app_theme.dart`、`records/records_screen.dart`、`records/record_detail.dart`、`album/album_screen.dart`、`ai/ai_config_screen.dart`、`packages/tianlai_music/lib/src/music_screen.dart`、`player_screen.dart`。
- 小米 15 截图观察：`/tmp/tianlai-xiaomi15-launch.png`、`/tmp/tianlai-record-detail-ui-v2.png`，均为 1200×2670。
- 官方网页和帮助文档：Apple HIG、Material 3、Android Developers、Today.ai、Google Play Today、Spotify Support、Apple Support、网易云官网产品矩阵、Mento、Allume/Muse。

### 未验证

- 本轮没有在真实小米 15 上逐屏重新检查当前版本的深色模式、系统字体放大、TalkBack、动态色、预测返回、横竖屏和动画关闭。
- 没有实际使用 Apple Music、Spotify、网易云、Today、Mento、Dots 或 Allume 的登录后应用；产品对标结论来自官方页面、帮助文档、应用商店描述和公开报道。
- Mobbin 本轮没有登录或付费访问，因此没有声称看过其受限页面，也没有把 Mobbin 作为证据。
- Flutter 尚未直接提供 Material 3 Expressive motion physics；建议的 spring 参数需要在真实设备上调校，并检查小米 HyperOS 的系统动画设置。
- 颜色对比度、字体回退、截图与动效性能需要在代码完成后使用 Android Accessibility Scanner、真实设备和录屏分别验收。

## 6. 给实现线程的短合同

- 先改统一 tokens/components，再改页面；音乐、记录、相册不得各自定义颜色、圆角和按钮。
- 每个页面提交前至少提供：正常、空、加载、错误/权限拒绝、系统字体放大五种截图或测试证据。
- 任何“看起来更高级”的改动都必须说明它改善了哪个层级、状态或动作；不接受只换渐变、阴影或图标的表面修改。
- 现有数据、录音、照片、视频、导出恢复和 AI 原件保留契约优先于视觉重构。
