# 天籁之声 · 三空间无框交互原型（v3）

来源：用户 2026-12-08 提供的 `ai.html` 设计思考与交互原型。已将内嵌 Base64 图像拆分为独立资产以便审阅、版本对比与 Flutter 复用。

## 地位与边界

- **视觉与交互权威**：本原型体现的 **三种视觉空间（清透日常 / 深海沉浸 / 中性工具）、去 AI 味零旁白、4+1 导航（陪伴 · 生活 · 音乐 · 记忆 · 我的）、全屏隐藏底栏播放器与无框深海书写面**，已正式写入项目根目录 [DESIGN.md](../../../DESIGN.md) 与 [PRD.md](../../../PRD.md)。
- **演示文案与产品红线区分**：原型内的示例文字（“早安，小桐”、湖畔散步示例、血压“平稳”标签等）仅用于静态/交互排版验证；真实 Flutter 应用必须严格遵守 PRD 业务红线（称呼本人、空资料不编造经历、不对血压/生理数据作医疗诊断、所有触控目标 ≥ 48×48dp）。

## 目录内容

- `index.html`：390dp 交互原型与右侧设计说明面板（已改为引用 `assets/` 下的独立图像）。
- `assets/agent-orb.jpg`：Agent 核心光球（Orb）标准视觉资产。
- `assets/object-voice-journal.jpg`：3D 声音手札语义物件。
- `assets/object-health-diet.jpg`：3D 健康饮食语义物件。
- `assets/object-growth-album.jpg`：3D 成长相册语义物件。
- `assets/sample-lakeside.jpg`、`assets/sample-tea.jpg`、`assets/sample-cover.jpg`：仅用于原型演示的示例配图，不纳入正式 App 默认曲库或用户数据。

## 本地预览

在仓库根目录运行：

```sh
python3 designs/serve-preview.py --port 4312
```

访问 `http://127.0.0.1:4312/prototypes/tianlai-v3-daylight-deepsea/index.html`。
