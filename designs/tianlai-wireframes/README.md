# 天籁之声 · 低保真原型

日期：2026-11-11。使用 OpenPencil / CLI 0.16.0，中文字体为 PingFang SC。

本组是 16 屏可编辑的静态布局评审稿。**陪伴模块已有[新的高保真交互稿](../tianlai-companion/README.md)，该模块不再以本组灰度布局作为视觉方向。**产品需求以 [PRD](../../PRD.md) 为准；入口、返回和保存目标参见 [交互流程](../../docs/design/interaction-flows.md)。页面中的照片、记录、歌曲状态与 AI 回复均为标明的占位示例，不包含真实私人媒体。

## 查看

用 OpenPencil 打开 [tianlai-wireframes.fig](tianlai-wireframes.fig)，左侧切换三个页面。文字、图形、控件和手机画框均可编辑。

| 页面 | 内容 | 导出图 |
| --- | --- | --- |
| 01 · 四个首页 | 音乐、记录、小桐相册、陪伴，共 4 屏 | [首页总览](01-home-overview.png) |
| 02 · 听歌与记录 | 歌曲记录、圆盘、歌词、长录音、润色对照、卡片追加，共 6 屏 | [听歌与记录](02-music-recording.png) |
| 03 · 相册与陪伴 | 照片留声、金句分享、上下文对话、记忆、任务、未来可见预览，共 6 屏 | [相册与陪伴](03-album-companion.png) |

重点看：入口是否容易找到、新建与追加是否清楚、原音与润色是否容易区分、相册和陪伴是否符合预期。未来可见预览中的选择只演示布局，不替代 PRD 中尚待确认的权限规则。

## 复现与导出

先在 OpenPencil 中打开本文件，再运行 `openpencil documents list --json`，核实目标文档 ID。以下 `tab-1` 须替换为实际 ID：

```sh
openpencil eval --document-id tab-1 --stdin --json < designs/tianlai-wireframes/draw.js
openpencil documents save --document-id tab-1
openpencil export --document-id tab-1 --page '01 · 四个首页' -f png -s 1.5 -o designs/tianlai-wireframes/01-home-overview.png
openpencil export --document-id tab-1 --page '02 · 听歌与记录' -f png -s 1.5 -o designs/tianlai-wireframes/02-music-recording.png
openpencil export --document-id tab-1 --page '03 · 相册与陪伴' -f png -s 1.5 -o designs/tianlai-wireframes/03-album-companion.png
```

`draw.js` 会替换目标文件中这组三个生成页，手工修改前先另存副本。不要对其他设计文件运行。保存会重新分配节点 ID，因此按页面名称导出。

## 核验与边界

已在本机 OpenPencil 中生成并保存原生文件，导出三组 PNG 并检查中文排版、页面边界及关键控件。当前没有可点击跳转或真实播放、录音、转写、同步、AI 能力；不是 Android 实机验收，也未覆盖全部设置页和异常状态。下一轮可根据评审意见修正布局，再制作可点击交互与高保真视觉。
