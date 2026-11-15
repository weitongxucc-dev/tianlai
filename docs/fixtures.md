# Fixture 体系

Fixture 是可重复、隔离、可清理的验证输入。它们用于测试和截图构建，不代表产品默认内容，也不替代真实设备、真实网络或真实模型验收。

## 目录与来源

| 领域 | 代码入口 | Fixture 位置 | 负责人 |
| --- | --- | --- | --- |
| 记录/相册/附件 | `apps/tianlai/test/` | `apps/tianlai/test/fixtures/` | App 数据底座 |
| 音乐/歌词/队列 | `packages/tianlai_music/test/` | `packages/tianlai_music/test/support/` 与 `test/fixtures/` | 音乐包 |
| Agent 隔离运行 | `experiments/agent-runtime/test/` | `experiments/agent-runtime/src/fixture-store.mjs` | Agent 研究线 |
| 真机回归 | `integration_test/` | `integration_test/fixtures/` | 主控 |

根清单：[test-fixtures/manifest.yaml](../test-fixtures/manifest.yaml)。新增输入先登记 fixture ID、生成方式、隐私等级和失效条件，再进入测试或截图流程。

## 命名与数据规则

- ID 使用 `领域/行为/版本`，例如 `music/queue-reorder/v1`、`record/ai-confirm/v1`、`album/quote-card/v1`。
- 文件名包含行为和格式，例如 `speech-zh-7s.wav`、`lyrics-offset.lrc`、`photo-portrait.png`。
- 音频、图片和视频优先由代码生成；不能把个人照片、私人录音、真实 API 响应或模型 Key 提交到仓库。
- 所有生成器必须确定输出目录、可重复的 seed/参数和清理方式；测试结束删除临时副本。
- Fixture 的成功条件只证明对应层级行为：包测试不能证明 Android 真机，截图不能证明数据持久化，模型 HTTP 成功不能证明中文质量。

## 验证命令

```sh
cd apps/tianlai && flutter test --no-pub --no-version-check
cd packages/tianlai_music && flutter test --no-pub --no-version-check
cd apps/tianlai && flutter analyze --no-pub --no-version-check
```

真机 fixture 需要在 Issue 中记录 ADB serial、Android 版本、APK SHA256、步骤、截图和未验证边界；没有设备时保留为 `pending-device`，不能用模拟器结果替代。
