# 天籁之声

听见心里熟悉的声音，也把自己的生活与声音留下来。

天籁之声是本地优先的 Android 个人应用。用户通过手札、照片、录音、音乐和生活记录积累自己的资料，选择让个人助手查找、核对和跟进。每个人的称呼、关系与授权以本人的资料为准。

## 从这里开始

| 要解决的问题 | 唯一维护位置 |
|---|---|
| 产品为谁服务、边界和验收标准 | [产品需求 PRD](PRD.md)，其中 §9.1.1 定义 Agent Loop，§17 定义日用版准入 |
| 视觉、组件、动效与无障碍 | [DESIGN V5.1](DESIGN.md) |
| 页面入口、返回、保存和中断 | [交互流程](docs/design/interaction-flows.md) |
| 本期先做什么、验收缺口 | [研发优先级](docs/development-backlog.md) 汇总方向，逐项状态看 [GitHub 当前工单](https://github.com/weitongxucc-dev/tianlai/issues?q=is%3Aissue%20is%3Aopen%20label%3A%22排期%3A当前%22) |
| 如何协作和改代码 | [协作规则](AGENTS.md) 与 [开发规范](docs/development.md) |
| 本机准备、构建和测试 | [Android 工程](apps/tianlai/README.md) 与 [合成资料规范](docs/fixtures.md) |

## 工程与证据

- [Flutter 应用](apps/tianlai/) 和 [音乐内部包](packages/tianlai_music/README.md) 共用一个应用外壳。正式包和独立测试包使用不同的应用标识。
- [个人助手调研](docs/research/agent-capabilities-20261214/README.md)、[连接器](docs/personal-connectors.md)、[音乐来源](docs/music-acquisition.md)和[开源复用](docs/research/open-source-reuse.md)用于复核选型。
- [设计评审](designs/prototypes/tianlai-v5-components/README.md)、[界面证据](docs/evidence/)和[历史实验](experiments/agent-runtime/README.md)按当时版本理解。旧版试验不会自动成为产品承诺。

产品版本以 [pubspec.yaml](apps/tianlai/pubspec.yaml) 和实际构建参数为准。仓库不存放个人数据库、原始媒体、模型凭据或发布密钥。
