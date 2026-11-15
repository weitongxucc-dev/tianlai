# 天籁之声开发 Issue Backlog

本文件是 GitHub Issues 的本地索引。产品行为仍以 [PRD.md](../PRD.md) 为准，视觉实现以 [DESIGN.md](../DESIGN.md) 为准；本文件只维护执行顺序、依赖和验收入口。Issue 编号与 GitHub Issue 标题中的 `TL-` 编号保持一致。

## 执行顺序

| 编号 | 优先级 | 模块 | 目标 | 依赖 | 状态 |
| --- | --- | --- | --- | --- | --- |
| [TL-001](https://github.com/weitongxucc-dev/tianlai/issues/1) | P0 | UI 底座 | 语义色、排版、形状、状态和安全区统一到 Material 3 主题 | 无 | Ready |
| [TL-002](https://github.com/weitongxucc-dev/tianlai/issues/2) | P0 | UI 验收 | 建立页面状态、字体放大、Reduce Motion 和真机截图基线 | TL-001 | Pending device |
| [TL-003](https://github.com/weitongxucc-dev/tianlai/issues/3) | P1 | 音乐播放器 | 重做音乐首页、Now Playing、歌词/记录页签和队列体验 | TL-001 | In progress · pending device |
| [TL-004](https://github.com/weitongxucc-dev/tianlai/issues/4) | P1 | 记录与 AI | 把原音、转写、修正、润色和确认做成连续工作流 | TL-001 | In progress |
| [TL-005](https://github.com/weitongxucc-dev/tianlai/issues/5) | P1 | 小桐相册 | 照片优先的年龄分组、注释时间线和金句卡预览 | TL-001, TL-002 | Ready |
| [TL-006](https://github.com/weitongxucc-dev/tianlai/issues/6) | P1 | 本地同步 | 冻结本地操作、版本、冲突和媒体同步契约，为 Supabase 接入做准备 | TL-004, TL-005 | In progress |
| [TL-007](https://github.com/weitongxucc-dev/tianlai/issues/7) | P2 | Supabase | 同步文字、关系、权限和媒体状态，支持离线重试与幂等恢复 | TL-006 | In progress · project config pending |
| [TL-008](https://github.com/weitongxucc-dev/tianlai/issues/8) | P2 | Personal Agent | 接入来源检索、记忆纠正、确认写入和一个可恢复任务 | TL-004, TL-006 | Blocked by runtime contract |

## 通用完成标准

- 代码、测试、fixture 和截图使用同一版本号；未验证的设备、网络、模型和供应商能力单独标记。
- 本地原音、照片、视频、导出包和数据库使用合成或隔离资料；fixture 不包含个人媒体、API Key 或真实聊天。
- 每个功能必须覆盖正常、空、加载、失败、权限拒绝和恢复路径；页面 Issue 还需覆盖系统字体放大和 Reduce Motion。
- Issue 完成前更新对应验证文档，并把实际命令、结果、环境和限制写入 Issue 评论或验证摘要。

## 依赖关系

```text
TL-001 ──┬── TL-002 ──┬── TL-005
         ├── TL-003   └── TL-006 ──┬── TL-007
         └── TL-004                  └── TL-008
```

GitHub Issues 是执行入口；本索引用于在代码审查、线程交接和版本发布前检查是否遗漏依赖或验收证据。
