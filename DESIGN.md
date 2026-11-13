# 天籁之声 · 视觉与交互设计契约

本文件是 App UI 的唯一视觉权威。产品行为仍以 [PRD.md](PRD.md) 为准；真实 Flutter 组件、截图和设备行为是实现证据。

## 方向

天籁之声是一间可以随身携带的“听见与留下”空间：音乐页负责沉浸聆听，记录页负责低摩擦留下当下，相册页负责按时间回看。视觉使用冷白纸面、深墨播放器和一线信号蓝建立安静、精确、有记忆感的层次。表达来自内容本身，不用装饰性渐变、海报化大标题或模板化卡片替代功能。

页面先让用户知道自己在哪里、当前内容是什么、下一步能做什么，再展示材质和动效。一个页面只保留一个主要动作；次要动作使用图标按钮、文本按钮或底部表单，不堆叠长条胶囊按钮。

## Tokens

| Token | 值 | 用途 |
| --- | --- | --- |
| `surface` | `#F6F7FA` | 全局背景 |
| `surfaceRaised` | `#FFFFFF` | 内容层、输入层 |
| `ink` | `#172033` | 主文案与标题 |
| `muted` | `#6F788A` | 辅助说明 |
| `hairline` | `#E5E8EE` | 分隔线与边框 |
| `signal` | `#365BE8` | 主要动作、选中、链接 |
| `signalSoft` | `#EAF0FF` | 选中底、轻提示 |
| `memory` | `#C47768` | 相册记忆标签与少量强调 |
| `player` | `#111823` | 播放器沉浸背景 |
| `playerText` | `#F5F7FC` | 播放器前景 |

圆角：页面容器 24dp，内容卡片 18dp，输入与次级控件 14dp；避免所有元素使用同一圆角。边框 1dp、透明阴影优先，只有浮层使用低扩散阴影。间距使用 4dp 基数，页面水平边距 20–24dp。所有可交互目标至少 48×48dp。

## 字体与排版

使用 Android 系统中文无衬线字体，Flutter 以 `sans-serif` 为首选并保留系统回退；不引入未经授权的字体文件。统一使用 Material 3 的 display/headline/title/body/label 层级：页面标题 30–34sp，区标题 20–22sp，正文 16sp、行高 1.65，辅助文字 12–13sp、行高 1.45。标题只在需要建立层级时使用大字号，正文不使用全大写或过度字重。

## 组件与交互

- 底部导航是半透明浅色浮层，选中状态用 `signalSoft` 与图标/文字颜色表达；宽屏切换为 NavigationRail。
- 主操作使用 Material 3 `FilledButton` 或单个 FAB；导入、播放、保存等动作不使用整行描边胶囊。
- 搜索、筛选和分页使用标准输入、ChoiceChip、Tab，而非装饰性长卡片。
- 播放器保持深色沉浸层，圆盘是唯一主视觉；歌词与“当前歌曲记录”通过左右滑动进入，页面顶部提供可识别的页签提示。
- 记录卡片以时间、标题、正文摘要和权限状态形成清晰阅读层级；卡片下的补充沿时间线排列，继续补充固定在底部安全区。
- 相册按年龄分组，照片优先，文字和语音是照片下的注释层；模板分享只在相册内出现。
- 动效只表达导航、播放状态、录音状态和保存反馈。默认 220ms，强调过渡 360–420ms；读取 `MediaQuery.disableAnimationsOf(context)`，关闭动画时使用即时切换。
- 按住录音、松手结束、上滑锁定必须有明确的按压、录音中、锁定和取消状态；声音与触感反馈服务于状态，不制造装饰性声效。

## 状态与可访问性

每个页面都定义加载、空内容、错误、权限拒绝、离线和保存中的可见状态；错误说明原因和下一步，不只显示颜色。浅色和播放器深色都需要保证正文与控件对比度；支持系统字体放大、系统返回手势、屏幕阅读器标签和 48dp 触控目标。小米 HyperOS 与 Android 16 的系统栏使用 edge-to-edge 安全区，底部导航不遮挡内容。

## 参考依据

- [Apple Human Interface Guidelines · Materials](https://developer.apple.com/design/human-interface-guidelines/materials)
- [Apple Human Interface Guidelines · Motion](https://developer.apple.com/design/human-interface-guidelines/motion)
- [Material 3 · Color roles](https://m3.material.io/styles/color/the-color-system/)
- [Material 3 · Typography](https://m3.material.io/styles/typography/applying-type)
- [Android · Responsive navigation](https://developer.android.com/develop/ui/views/layout/build-responsive-navigation)
- [Android · Accessible touch targets](https://developer.android.com/guide/topics/ui/accessibility/apps)
