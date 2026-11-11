# OpenMausBot 隔离运行实验

2026-11-11，执行依据为 [`docs/development.md`](../../docs/development.md)「第二轮执行合同：长录音与 Agent 小样」的 Agent 部分，场景来自[研究 §15.10](../../docs/research/personal-agent-deep-research.md#1510-隔离小样建议与通过标准)。本目录是实验交付，不定义新的产品规则。

**结论：核心可以在小范围内真实运行，但当前不能直接作为天籁完整 Agent 接入。** 29 个描述性测试通过，包含对 9 个缺口的成功复现；这不等于 29 项产品验收通过。`npm run acceptance` 对这些事实给出 `gateStatus: blocked` 并返回 **2**。真实模型、真实跨天服务和手机验收均未完成。

第三轮来源撤回适配及独立验收见 [REVOCATION.md](REVOCATION.md)。它保留原始基线与 `blocked` 收据；下面“只有两个运行副本文件不同”等描述继续指原始 `.cache/runnable/` 基线，第三轮使用单独的 `.cache/guarded/`。

## 固定版本和边界

- 上游：`milind-soni/OpenMausBot`，commit `7776162947298b73a9390fc2b75fdd24cb9087c4`。
- 原始文件清单、原路径、Git blob SHA1、SHA256、字节数：[upstream-lock.json](upstream-lock.json)，共 96 文件；其中包含未执行的原始配置和包清单、许可文件。
- 实际执行上游 `Runtime`、SQLite runtime store、`createMemoryUpkeep`、forget/journal/search、`SendSequencer`、批准 broker、完整 `RoutineManager` 及调度依赖。未启动上游 HTTP 服务、桌面、模型驱动器或企业功能。
- 核心遵循上游 Apache-2.0；保留 [LICENSE](licenses/OpenMausBot-LICENSE)、[NOTICE](licenses/OpenMausBot-NOTICE)、[LICENSING.md 原文](licenses/OpenMausBot-LICENSING.md)。原文内相对链接不重写，以保持字节一致。没有复制 `enterprise/`，没有取得或使用企业授权。
- 隔离目录 `.cache/upstream/` 保留原始字节；`.cache/runnable/` 是运行副本；两者及 `node_modules/` 均被本目录 `.gitignore` 排除。
- 没有改 App、音乐包、PRD、研究报告和根文档，没有部署、真实模型调用、生产库、私人资料、真实收件人、手机连接，也没有提交或推送。

## 最小适配与来源责任

只有两个运行副本文件与原版不同，其余 94 文件字节一致：

| 原路径 | 改动 | 原因与影响 |
| --- | --- | --- |
| `server/config.ts` | 替换为 [adapters/config.ts](adapters/config.ts)，仅导出 `DATA_DIR` | 强制绝对 `OMB_DATA_DIR`；避免加载个人配置、环境凭据和真实数据迁移。这 96 文件的运行 import 仅要求此配置导出，不代表完整服务器适配成功。 |
| `package.json` | 运行副本仅保留 `{"type":"module"}` | 不安装整套桌面依赖、不执行上游安装脚本；原始包清单完整保留并校验。 |

完整差异见 [config.ts.patch](adapters/config.ts.patch) 和 [package.json.patch](adapters/package.json.patch)，由 `verify:upstream` 从原件生成。没有修改上游状态机、调度器或记忆规则来获得通过结果。

实验自行补充的部分：

- [FixtureStore](src/fixture-store.mjs)：虚构 A/B 资料、修订历史、当前参考许可、来源版本校验、操作收据与事务性写入接收方。它不是上游自带的数据权限系统，也未接入真实记录库。
- [support](test/support.mjs)：模型替身、固定时钟、host 可用性、任务线程分配和观察记录；调度器通过真实 API 接收合成运行事件。`Runtime` 和 `RoutineManager` 分别验证，二者的完整生产事件桥未验证。
- [worker](test/worker.mjs)：新进程恢复；只杀死本测试 worker 自身。模型切换是 `stub-alpha` → `stub-beta` 两个确定性端口标记，不是供应商 API 切换。

## 运行方法

实测 macOS arm64、Node `v24.16.0`，直接使用 Node 的 `--experimental-transform-types`、原生 test runner 和 `node:sqlite`。Node 工具仍会提示实验性特性。

```sh
cd '/Volumes/Dujiangyan-VM/雁阵音乐播放器/experiments/agent-runtime'
export PATH="/Users/Zhuanz/.nvm/versions/node/v24.16.0/bin:$PATH"
npm ci --ignore-scripts --no-audit --no-fund
npm run prepare:upstream
npm run verify:upstream
npm test
npm run acceptance
```

其他机器选择已安装的 Node 24 或更高版本，不需使用上述本机路径。`acceptance` 的预期退出码为 **2（实际能力门槛未通过）**；描述性套件本身失败时不会生成通过评估。不要把该命令接成忽略错误后标绿的流水线。

依赖固定在 [package.json](package.json) 和 [package-lock.json](package-lock.json)：`croner 10.0.1`、`zod 4.6.7` 与该 commit 一致；`yaml 2.9.0` 位于该 commit 的 `^2.9.0` 范围，固定为范围起点；开发转换器 `typescript 5.8.3` 固定在该 commit 的开发依赖范围内。没有全局安装或升级。

`prepare:upstream` 有 lock 时严格按 96 个锁定 blob 恢复，优先校验已有缓存和本机上一轮研究源码，缺失则用 `gh api repos/milind-soni/OpenMausBot/git/blobs/<blobSha>` 读取固定 blob，需要 `gh` 和可用网络。不会安装或执行上游 package 脚本。仅维护实验依赖图时可显式用 `--extend`；此轮从最初 61 文件扩展到完整调度器所需的 96 文件，旧清单保留在输出的 `upstream-lock-first-61.json`。

`npm test` 为每轮创建独立输出和 `OMB_DATA_DIR`，子进程只继承 PATH/TMPDIR、指定时区和实验路径，不继承供应商凭据。测试顶层拦截 `fetch`，模型只用内存替身；这不是操作系统级网络沙箱。源码准备和 npm 下载需要网络。

## 实际观察

| 场景 | 观察 | 能力归属／门槛 |
| --- | --- | --- |
| A 允许、B 排除、本人纠正 A | 只读 snapshot 拒绝 B；纠正后旧版本失效；撤权拒读，原文和修订历史仍在 SQLite | 应用 fixture 补齐，未接真实资料工具协议 |
| 捕获 A，排队／模型返回前／新进程重启后撤权 | 真实 upkeep 在提供 `mayCapture` 时拒绝持久化；排队和重启场景没有调用模型替身 | 上游控制有效，权限判定由应用提供 |
| 省略 `mayCapture` | 已排除来源仍可被捕获 | 可选端口缺省允许，不能当应用排除策略 |
| 捕获后纠正 | 新“自然声音”进入记忆，旧“轻音乐”仍存在 | 未自动按来源版本废止旧派生记忆；不能靠后续模型整理承诺闭合 |
| Dream 输入 | 即使 `mayCapture` 恒拒绝，未过滤的 `conversations` 仍将 B 送入替身，capture 检查调用数为零 | host 必须独立过滤 Dream 输入；该实验不证明 Dream 中途撤权安全 |
| notes forget | MEMORY/topic/archive 中对应内容被移除，`memory/log/` 仍实际可检索 | 历史存留与 AI 可参考范围需分离；不能只改主记忆文件 |
| journal undo | 恢复被遗忘内容，forgotten 标记仍为 true | undo 没有自动执行来源权限核对；fixture 只证明原资料读取被拒绝，没有修好所有派生消费者 |
| forget 无 AboutMe 端口 | 删除 notes 后返回，不写 forgotten 标记 | 本轮运行补充发现的具体分支；不能概括为每次 forget 都建立 tombstone |
| 同操作 ID／同内容与异内容 | 同内容回原 objectId；异内容冲突；effects 仅一条 | 应用接收方补齐；payload 只覆盖本实验 JSON 形状，非通用规范化协议 |
| 已写但未回执时 SIGKILL，换替身后重启 | naive 接收方同 operationId 实际两条 effects；保护接收方一条，顺序为 `query-original → write → query-original` | 上游恢复不保证业务恰好一次；接收方稳定 ID、fingerprint、收据和副作用同事务才挡住重复 |
| SendSequencer | 合并同进程在途发送，异 payload 拒绝 | 上游入口保护，不替代外部接收方持久防重 |
| Runtime 等待本人 | 重新打开持久库仍 `needs_input`，回答后完成 | 真实 Runtime；该等待用例是同进程关库重开，不夸称跨进程 |
| Runtime 排队取消、断连、执行中取消和晚到结果 | 排队取消不运行；host 校验拒绝断连调度；执行中取消触发 abort，晚到结果不覆盖 cancelled | 上游控制＋host 当前可用性判定；没有真实网络故障 |
| 批准 broker | Abort 和 timeout 都拒绝，回调各一次 | 真实上游 broker、内存批准卡，无手机或真实工具 |
| once／interval 实际到期 | 完整 RoutineManager 分别执行等待本人、取消与晚到事件拒绝；断连模拟保存 queued，同进程重开后调度一次 | 正常控制通过；断连由 host 的 busy/ready 端口注入 |
| once／interval 等待时新进程恢复 | 旧 waiting 变为 queued，标记 restarted，原问题被清除，15 秒后重跑一次 | 真实两个进程；与 Runtime 重新 park 的语义不同，生产事件桥必须明确唯一恢复 owner |
| 周期任务下一次到期 | 自动取消旧的未答等待，启动新轮次 | 上游实际策略差异，不替天籁决定是否接受；不能写成“永远保留原问题” |
| 注入时钟晚到 13 小时 | once／interval 均保存 missed 和超 12 小时原因，没有启动执行 | 真实调度逻辑通过；未实等跨天、未切换主机时区、未测试通知渠道 |

输入仅为明确标为虚构的中文资料；没有用模型准确性作为断言。真正执行的是控制、持久化和恢复路径。

## 首次失败与证据

所有轮次保留在 [`output/development/agent-runtime/`](../../output/development/agent-runtime/)：

| 记录 | 结果与处理 |
| --- | --- |
| `dependencies-first.log` | 默认实际选中 Node 22，安装 exit 0 但 EBADENGINE；随后显式用已有 Node 24。 |
| `first-failures.json` 的首次源码扫描 | 正则把 prompt 中的 from 当 import；改用 TypeScript AST，不改上游。首次错误正文已记录，没有另存当时完整堆栈。 |
| `runs/2026-11-11T12-25-11-091Z/test-output.tap` | 17 项，13 通过、4 失败；fixture 误把 `loadMemory` 的 object/null 当字符串。保留断言，按真实 API 读 `.text` 或断言 null。 |
| `runs/2026-11-11T12-28-58-086Z/test-output.tap` | 17 项，16 通过、1 失败；fixture 把日志目录写为 `logs`，上游是 `log`。改用真实 `writeMemoryLog`，保留检索断言。 |
| `third-test-command.log` | 扩展完整调度后 26/26；随后新增真实进程的等待恢复与周期替换用例，达 29/29。 |
| `acceptance-first-failure.log` | 验收脚本最初误用观察记录 ID；改为实际 `crash-*`，两次／一次落库断言均保留。 |
| `first-failures.json` 的交付空白检查 | 包装器误将新文件与 `/dev/null` 比较时 Git 返回的差异码 1 当作空白错误；修正为检查诊断内容及操作错误，源文件未因该检查改动。 |
| `latest-run.json`、`source-verification.json`、`acceptance.json` | 当前运行版本、96 文件双 hash 校验、能力未通过结论。最终轮以这三个机器记录为准。 |

每轮有完整 TAP、stderr、`run.json`、`observations.ndjson`、接收方/runtime 的 SQLite、worker 日志和已写丢回执的 JSON。`crash-protected.sqlite` 的 operations/effects/requests 是实际落库收据；`*-routines.json` 是真实 RoutineManager 持久化。输出总目录由现有根忽略规则排除，**本机存在不等于已经进入 Git**；主控集成时需明确选择必要证据。本线程不改根忽略规则。

## 接入判断与最小后续边界

建议保留为可复现实验，进入应用工具设计前由主控确定唯一目录和数据 owner。不能整套接入后再补授权：

1. **资料与派生记忆边界**：应用工具每次按记录／父对象／当前 AI 参考权限读取；记忆携带来源版本和依赖；capture、Dream、检索、prompt 组装、AboutMe、undo 共享有效性判定。撤权停用派生内容但保留原件与明确的历史审计。当前 fixture 没有实现这套生产链路。
2. **接收方动作边界**：在真实记录事务内维护稳定操作 ID、受绑定对象约束的 fingerprint 和收据，未知结果先查原请求，再决定是否提交。此实验已证明必要性，但 SQLite 示例不能原样代替 Supabase／实际记录库事务设计。
3. **任务恢复边界**：在 `Runtime` 和 `RoutineManager` 间选择唯一恢复责任，把原问题、动作收据和重试传递过去；不要各自重新启动同一工作。周期替换等待、暂停、部分完成和 missed 的产品展示由主控结合 PRD §9.6 决定。

状态映射仅是后续集成建议：`queued → 待执行`、`running → 执行中`、Runtime `needs_input`／Routine `waiting + asked → 等待本人`、`completed → 成功`、`failed → 失败`、`cancelled → 已取消`；Runtime `waiting` 是等待子任务，不能仅凭同名映射为等待本人。`missed` 应显示迟到／失败原因，`resume` 是内部恢复过程。暂停、部分完成没有在本轮建立完整应用契约，八状态尚未验收。

真实模型的中文记忆纠错、带引用成果、多步工具执行、跨天常驻、预算与费用、真实时区恢复、Android 后台和通知都还没有证据。本轮结论只支持在上述边界补齐后继续一个最小真实接入主线。
