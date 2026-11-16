# 天籁之声 · 视觉与交互设计契约

本文件是 App UI 的唯一视觉权威。产品行为仍以 [PRD.md](PRD.md) 为准；真实 Flutter 组件、截图和设备行为是实现证据。

> **2026-11-15 视觉方向已改版**：全站暗色底 + 红色强调取代此前的「冷白纸面 + 深墨播放器 + 信号蓝」。旧方案不再作为当前实现依据，仅保留在历史提交里。改版依据为 PRD §15.1，复验要求见 PRD §17（小米 15 上按正常、空、加载、失败、字体放大五种状态走查）。

## 方向

天籁之声是一间可以随身携带的“听见与留下”空间：音乐页负责沉浸聆听，记录页负责低摩擦留下当下，相册页负责按时间回看。视觉以两级暗色表面承载内容，用一层克制的红标记动作与当前位置；结构参考沉浸式播放器与歌词式转写，气质安静、私密、适合长时间阅读。表达来自内容本身——封面、照片、文字和声音——不用装饰性渐变、海报化大标题或模板化卡片替代功能。

页面先让用户知道自己在哪里、当前内容是什么、下一步能做什么，再展示材质和动效。一个页面只保留一个主要动作；次要动作使用图标按钮、文本按钮或底部表单，不堆叠长条胶囊按钮。

## Tokens

暗色是唯一生效的主题（PRD §15.1）；App 不跟随系统浅色。浅色 token 只保留在 `app_theme.dart` 与测试里，作为后续明确切换主题时的路径，不属于当前产品行为。页面只读语义 token（Flutter 中为 `lib/ui/app_theme.dart` 的 `TianlaiThemeTokens`，页面写法 `context.tianlai`），不写 raw hex，也不用 `Colors.white` 之类的固定前景色。

| Token | 暗色（默认） | 浅色（保留路径） | 用途 |
| --- | --- | --- | --- |
| `surface` | `#0D1014` | `#F6F7FA` | 页面底色（第一级表面） |
| `surfaceRaised` | `#171B21` | `#FFFFFF` | 卡片、输入、底部导航、对话框（第二级表面） |
| `surfaceSunken` | `#090B0E` | `#EDEFF4` | 凹陷层：图片占位、进度槽，不承载正文 |
| `ink` | `#E4E7EB` | `#172033` | 主文案与标题；暗色刻意不用纯白 |
| `muted` | `#98A0AB` | `#6F788A` | 辅助说明、时间与元信息 |
| `line` | `#262C34` | `#E5E8EE` | 分隔线与边框 |
| `accent` | `#D93B33` | `#D93B33` | 唯一强调色（红）：主要动作、选中、播放、删除确认 |
| `accentSoft` | `#331715` | `#FDECEA` | 红色柔和底：选中 chip、导航指示、播放按钮底 |
| `accentText` | `#FF7A6E` | `#B3261E` | 暗底上的红色文字与图标（比 `accent` 更亮） |
| `onAccent` | `#FFFFFF` | `#FFFFFF` | 红色填充上的前景 |
| `memory` | `#E39B88` | `#C47768` | 相册记忆标签与少量强调 |
| `signal` | `#A9BBFF` | `#365BE8` | 退役的信号蓝：仅同步、网络等系统状态 |
| `signalSoft` | `#1B2540` | `#EAF0FF` | 系统状态柔和底 |
| `player` | `#07090C` | `#111823` | 播放器沉浸背景（比页面底更深） |
| `playerText` | `#EDEFF3` | `#F5F7FC` | 播放器前景 |

圆角：页面容器 24dp，内容卡片 18dp，输入与次级控件 14dp；避免所有元素使用同一圆角。边框 1dp、透明阴影优先，只有浮层使用低扩散阴影。间距使用 4dp 基数，页面水平边距 20–24dp。所有可交互目标至少 48×48dp。

## 红色使用边界

红色是唯一的动作色，也是页面里最响的元素，因此必须稀缺：

- **可以用**：主按钮与 FAB、当前选中（导航、chip、筛选）、播放与暂停、录音主按钮、破坏性动作的最终确认（删除、丢弃草稿、覆盖恢复）、输入框聚焦边；待确认的润色版/草稿块可用 `accentSoft` 底提示需要处理。
- **不要用**：整页或整卡背景、装饰性分隔、普通正文、成功提示、只是“重要”的标签、连续多个并列按钮。红色铺开就失去指路作用。
- 破坏性入口平时用 `accentText` 的文字按钮；弹窗里确认用红色填充，取消保持文本按钮，不再铺色块。
- 权限标签（留给小桐、AI 参考）、配置完成、保存目标、空状态图标与时间线圆点等**状态与说明**用 `ink`/`muted` 加图标形状表达，不点亮红色。
- 同步、网络、离线等**系统状态**仍用 `signal` 蓝，与红色动作区分；不要让两者出现在同一个控件上。

## 正文可读性规则

- 暗色正文用 `ink`（`#E4E7EB`），不用纯白；纯白在暗底上对比过高，长文阅读易疲劳。
- 正文行高：`bodyLarge` 1.7、`bodyMedium` 1.62、`bodySmall` 1.5。暗色下宁可松一档，不靠加深字色补救。
- 对比度目标：正文 AAA（`ink` 对 `surface` 约 15:1），辅助文字与暗底红字至少 AA（`muted` 约 7:1、`accentText` 约 7.5:1），红色填充上的白字不低于 4.5:1。
- 层级靠两级表面亮度差（`surface` → `surfaceRaised`）和字重建立，不靠大面积阴影或半透明白。
- 图片、封面、原音占位统一用 `surfaceSunken`，避免解码前闪出亮块；失败态用 `surfaceSunken` + `bodySmall` 说明，不用红色错误大图。

## 字体与排版

使用 Android 系统中文无衬线字体，Flutter 以 `sans-serif` 为首选并保留系统回退；不引入未经授权的字体文件。统一使用 Material 3 的 display/headline/title/body/label 层级：

- 页面主标题 `headlineLarge` 28sp / 1.2 / w600；空状态的大标题可用 `displayLarge` 32sp。
- 区标题 `headlineSmall` 22sp 或 `titleLarge` 19sp / w600；卡片标题 `titleMedium` 16sp。
- 正文 `bodyLarge` 16sp / 1.7；次要正文 `bodyMedium` 14sp / 1.62；辅助信息 `bodySmall` 12sp / 1.5 / w400。
- 字重只分三档：标题 w600、强调标签 w500、正文与辅助 w400。不用 w700 以上制造“重要感”。

标题只在需要建立层级时使用大字号，正文不使用全大写或过度字重。空状态与按钮不写“点这里可以……”这类操作说明：用标题、图标层级和单一主操作表达下一步，说明文字只在状态无法自明时保留一句。

## 组件与交互

- 底部导航是 `surfaceRaised` 半透明（94%）浮层，选中项用 `accentSoft` 指示底 + `accentText` 图标与文字；未选中用 `muted`。上限五个一级入口（音乐、记录、生活、小桐相册、陪伴）；宽屏切换为 NavigationRail，配色规则相同。
- 主操作使用 Material 3 `FilledButton`（红色填充）或单个 FAB；导入、播放、保存等动作不使用整行描边胶囊。
- 搜索、筛选和分页使用标准输入、ChoiceChip、Tab，而非装饰性长卡片。输入框底色 `surfaceRaised`，聚焦边为 `accent`。
- 对话框与底部表单使用 `surfaceRaised`，标题 `titleLarge`、正文 `bodyMedium`；浮动提示（SnackBar）同样用 `surfaceRaised` + `line` 描边 + `ink` 正文，不再用反色块。
- 播放器是深色沉浸层：封面放大模糊、去饱和成背景光晕，圆盘封面是唯一主视觉；播放中圆盘外圈用一条细红线表示正在播放，暂停即消失。进出播放器 320ms 淡入上滑，减少动效时立即切换。歌词与“当前歌曲记录”通过左右滑动进入，页面顶部的页签指示当前页。
- “我的音乐”首页只放本地歌曲、最近播放和按记录关联的歌，保留搜索与导入；没有数据时说明下一步导入，不出现推荐位或社区内容。
- 记录卡片以时间、标题、正文摘要和权限状态形成清晰阅读层级；卡片下的补充沿时间线排列，继续补充固定在底部安全区（`surfaceRaised` + 顶部 `line` 描边）。
- 转写按“原音 → 转写原文 → 我的修正 → 待确认润色 → 已确认润色版”的时间轴连续阅读，句子逐行排列；当前待处理阶段用 `accentSoft` 底与 `accentText` 标题标出，完成阶段用中性节点；原音仍由上方播放器回听。
- 相册按年龄分组，照片优先，文字和语音是照片下的注释层；模板分享只在相册内出现。记忆标签用 `memory`，不用红色。
- 动效只表达导航、播放状态、录音状态和保存反馈。默认 220ms，强调过渡 360–420ms；读取 `MediaQuery.disableAnimationsOf(context)`，关闭动画时使用即时切换。
- 按住录音、松手结束、上滑锁定必须有明确的按压、录音中、锁定和取消状态；录音主按钮为红色填充（`accent` + `onAccent`）；声音与触感反馈服务于状态，不制造装饰性声效。

## 状态与可访问性

每个页面都定义加载、空内容、错误、权限拒绝、离线和保存中的可见状态；错误说明原因和下一步，不只显示颜色。暗色与浅色路径都要保证正文与控件对比度，浅色为保留路径而非默认；支持系统字体放大、系统返回手势、屏幕阅读器标签和 48dp 触控目标。小米 HyperOS 与 Android 16 的系统栏使用 edge-to-edge 安全区，底部导航不遮挡内容。

改版完成后在小米 15 上按正常、空、加载、失败、字体放大五种状态复验（PRD §17）。构建通过或组件渲染成功不等于视觉验收通过。

## 参考依据

- [Apple Human Interface Guidelines · Materials](https://developer.apple.com/design/human-interface-guidelines/materials)
- [Apple Human Interface Guidelines · Motion](https://developer.apple.com/design/human-interface-guidelines/motion)
- [Material 3 · Color roles](https://m3.material.io/styles/color/the-color-system/)
- [Material 3 · Typography](https://m3.material.io/styles/typography/applying-type)
- [WCAG 2.2 · Contrast minimum](https://www.w3.org/TR/WCAG22/#contrast-minimum)
- [Android · Responsive navigation](https://developer.android.com/develop/ui/views/layout/build-responsive-navigation)
- [Android · Accessible touch targets](https://developer.android.com/guide/topics/ui/accessibility/apps)
