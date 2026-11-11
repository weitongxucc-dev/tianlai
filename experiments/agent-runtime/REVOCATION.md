# 第三轮：来源纠正与撤回适配

2026-11-11。执行范围为 `docs/development.md`「当前派发：录音集成与 Agent 撤回适配」第 3、4 项，需求来自 PRD §9.2、§9.5。只改本实验及对应输出，不改变共享契约。

**本轮隔离适配的 14 个测试通过，原 29 项基线回归通过；原始能力门槛仍为 blocked。** 它证明列出的真实上游消费者可以接入统一来源检查，不证明完整 Agent、真实模型、中文质量、跨天服务或手机验收。原来的 9 个缺口复现和原始收据完整保留，没有将它们改成产品验收通过。

## 来源、改动与恢复

继续固定 OpenMausBot commit `7776162947298b73a9390fc2b75fdd24cb9087c4`。原 [96 文件锁](upstream-lock.json) 不变；新增原样 `server/about-me.ts`，独立记录于 [额外原件锁](revocation-upstream-lock.json)，Git blob `a4adfb2229cf424ab48ff5f025d5a01ab28fde02`，2929 字节。它实际调用上游 `planLearned`/`commitLearned`，避免用自写 profile 冒充上游。总计核验 97 原件的 Git blob SHA1 和 SHA256。

- 原件 `.cache/upstream/` 与 `.cache/additional-upstream/`；基线 `.cache/runnable/`；适配 `.cache/guarded/`。缓存继续忽略，不依赖把缓存纳入提交来复现。
- [显式补丁](adapters/revocation/source-authority.patch) 只改 9 个上游文件。另保留基线的隔离 config 和运行 package 适配，合计 11 个运行文件与原件不同，其余 86 个相同。
- [准备及校验脚本](scripts/prepare-revocation.mjs) 从已核验基线加额外原件重建、应用零上下文补丁，再逐文件比较；未申报文件或差异导致失败。`--verify` 用独立临时树核对，不信任现有 guarded 缓存。临时树只清理本脚本新建的路径。
- 本轮没有增加 npm 依赖；沿用基线锁定版本。Apache-2.0、NOTICE、LICENSING 原件继续在 [licenses](licenses/) 保留；未复制 `enterprise/` 或使用企业许可。

| 上游文件 | 适配职责 |
| --- | --- |
| `atomic.ts` | 受保护派生文件写入先验证当前来源，记录内容摘要与来源集合 |
| `workspace.ts` | MEMORY、topic、log、目录展示、检索和 prompt 的实际读取过滤 |
| `memory-store.ts` | 补齐绕过 workspace 门面的直接 readMemoryDoc / overview |
| `profile-learned.ts` | 读取 learned profile 时校验真实文件与当前来源 |
| `message-db.ts` | 建索引绑定来源；直接 recallMemory 按索引内容版本重新校验 |
| `memory-journal.ts` | 保存每条 journal 的历史来源快照；undo 校验该条历史，不能被同文新派生洗白 |
| `memory-upkeep.ts` | capture、Dream 入口筛选和依赖传播；模型端口调用前与返回后重新校验 |
| `memory-capture.ts`、`memory-dream.ts` | 实验来源引用字段，未绑定输入默认拒绝 |

## 来源权威与失效规则

[SourceAuthority](src/source-authority.mjs) 是实验适配，自有 SQLite 只含虚构资料。每个来源有 ID、递增版本和当前许可；每份派生文件以资源路径及完整内容 SHA256 绑定来源集合。读取要求内容摘要匹配、所有来源存在、仍许可且版本一致。未知旧派生与外部改写内容均不进入新的上下文。原始文字、修订、磁盘旧文件和审计仍保留。

一次 capture / Dream 通过 AsyncLocalStorage 携带来源集合；读取已有有效记忆时将其来源加入，模型返回和实际写入再次验证全部依赖。一个来源失效即可使该次派生失效，不能只校验当前新输入。模型调用使用 SQLite 写锁衔接“校验 → 调用模型端口”；不持锁等待异步响应。另一进程撤回后，后续端口调用被拒绝，已开始的调用结果被拒收。

**发送边界是模型端口调用。** 已交给端口或外部服务的内容不能追溯收回。如果未来真实驱动器先排队或延迟联网，驱动器必须在实际发送点再次核验，不能声称当前替身已证明真实网络时序。

capture 的原话与 sourceRef 必须匹配当前原文，并匹配持久绑定的 turnId、本人/助手双方文字与 owner；不能只套一个有效 ID 给无关文字。队列恢复读取原始绑定，不把旧话换成新版本标签。同一 turnId 不能被重新绑定。重新允许来源也递增版本，旧 turn 和旧派生不会仅因开关重新打开而复活；新的输入可以重新派生相同文字，但旧 journal 的来源快照仍失效。

## 实际验证

环境：macOS arm64、Node `v24.16.0`、原生 node:test / node:sqlite / TypeScript transform。输入全为显式虚构文字，模型为确定性替身，时钟固定。实际使用上游 createMemoryUpkeep、createAboutMe、workspace/search/message-db、memory-store、memory-journal；没有启动整套服务。

本轮最终测试 run：`2026-11-11T13-08-15-355Z`；基线回归：`2026-11-11T13-04-41-779Z`。

| 检查 | 可观察结果 |
| --- | --- |
| capture、profile、topic、log、直接 search / recall / readMemoryDoc、prompt | 撤回后不再读出；原始资料、磁盘旧文本及 journal 审计存在，另进程读取也被拒绝 |
| 原文纠正 | 旧 turn 不再发送，新 turn 仅带当前原话；原修订保留，旧 turnId 重绑拒绝 |
| 排队及缺少/伪造绑定 | 排队后撤回、有效 ID 套无关原话或篡改助手话语，模型端口调用数为 0 |
| 调用中另一进程撤回 | 已调用的 1 次无法收回；结果不落入记忆，后续发送为 0 |
| 真进程恢复 | 保存真实上游 pending ID 后退出；新进程撤回/纠正并恢复，不重新给旧话贴新标签，调用为 0 |
| Dream | 排除 B 不进入 prompt；有效来源之一调用中被纠正，整次派生拒收；后续可用会话不足不再调用 |
| prompt 组装与调用间撤回 | 另进程改变许可，调用前重新校验，发送为 0 |
| 已有记忆依赖 | 新来源仍许可时，旧记忆依赖被另一进程撤回，结果仍拒绝 |
| 再次允许与 undo | 旧来源版本不复活；相同文字被新版本重新派生后，旧 journal 依然返回 403；未知旧 journal 同样拒绝 |
| 文件写后、来源提交前 SIGKILL | 仅杀死自己新建的 worker；原文磁盘字节保留，新进程按缺失来源拒读，不宣称跨文件/数据库原子事务 |
| 基线回归 | 原 29 项继续通过，原始 9 个缺口复现完整保留 |

首跑 9/9；增加反例后首次 12/14：一个断言误将拒绝时的 null 当对象读取；另一个把合法的无关全局 profile 命中误判为崩溃资料泄漏。修正为验证实际 API 拒绝值和特定崩溃资料标记，未跳过断言。完整记录见 [first-failures.json](../../output/development/agent-runtime/revocation/first-failures.json) 和保留的失败 TAP。额外加固 journal 快照和 turn 绑定后全 14 项通过。

原始五份已提交收据与 `fdbe379` 逐字节比对一致，摘要见 [baseline-preservation.json](../../output/development/agent-runtime/revocation/baseline-preservation.json)。独立 [acceptance.json](../../output/development/agent-runtime/revocation/acceptance.json) 绑定运行输入、补丁和证据摘要；原 [acceptance.json](../../output/development/agent-runtime/acceptance.json) 仍保持 `blocked`。

## 复现命令

```sh
cd '/Volumes/Dujiangyan-VM/雁阵音乐播放器/experiments/agent-runtime'
export PATH="/Users/Zhuanz/.nvm/versions/node/v24.16.0/bin:$PATH"
npm ci --ignore-scripts --no-audit --no-fund
npm run prepare:upstream
npm run prepare:revocation
npm run verify:revocation
npm run test:revocation
npm run test:baseline-regression
npm run acceptance:revocation
```

其他机器选本机 Node 24+。缺失原件按锁定 blob 下载，需要 gh 与可用网络。`acceptance:revocation` 仅对已覆盖隔离路径返回 0；与基线 `acceptance` 的预期 2 含义不同。基线回归的输出放在 `revocation/baseline-regression/`，不覆盖旧收据。每次输出独立 run，失败记录保留。

## 仍然受限

- 文件级来源是保守实现：混合文件任一来源失效，整文件隐藏，可能连带隐藏有效内容；没有完成逐条记忆迁移或可用性优化。
- Dream 只接受单条本人原话的合成会话；其他多轮/助手行因缺少完整来源映射拒绝。这是小样能力限制，不能直接接入通用聊天。
- 真实服务器资料排除入口未接入本适配。原 `memory-forget.ts` 的无 AboutMe 早退问题仍保留在基线；本轮 `SourceAuthority.revoke` 不依赖 profile，但不能因此宣称原端点已修好。
- capture 内整理继承来源 scope；独立 tidy/organize 没有来源 scope 时禁止调用或写入，上游可能返回空报告，拒绝事件保留。未实现生产调度与用户提示。
- 原件和派生审计保留不等于所有备份/文件系统故障可恢复；SIGKILL 仅证明该注入点会保守拒读。模型结果、文件与 SQLite 不是一个跨介质事务。
- 内部索引端口信任真实上游传入的文本转换，没有实现抵御任意受信代码伪造来源数据库的安全边界。global fetch 拦截仅为测试保护，不是 OS 网络沙箱。
- 完整 HTTP/driver 组装、真实模型质量与权益、云端跨天执行、Android 后台和小米 15 仍未验证；本轮没有私人资料、生产库、部署、付费、提交或推送。

## 待主控与底座确认的最小接口建议

下列是接入建议，**未冻结、未实现**；不为实验另建共享数据库或改变 App 当前接口。

### 正式记录接收方

由当前 RecordRepository / 记录数据 owner 持有唯一归档事务。最小操作输入建议：`operationId`、`taskId`、`recordId` 或明确 `create`、`parentRevision`、`sourceRefs[]`、已确认预览的 `payloadFingerprint` 与内容、本人原话/Agent 产出标识，以及现有授权绑定。追加到哪张卡片必须属于指纹，不能恢复时换目标。

提供 `applyConfirmedOperation(input)` 与 `queryOperation(operationId)`：同 ID 同指纹返回原收据；同 ID 异内容/目标/父版本返回冲突。接收方在自己的事务内检查父记录、来源当前版本和授权，再原子保存内容关系与操作收据。查询区分 `committed`、`not_found`、`in_progress`、`unknown`，不能把超时或 404 一律理解为未写。

断连、超时或“已写丢回执”时，先查**原 operationId**；未知结果保持待确认，不换新 ID 盲目重写。只有接收方明确未提交且相同请求仍许可时才重试原操作。已提交收据即使随后取消也不能假装未写；撤回/撤销须走独立可审计操作。上一轮持久 fixture 已证明丢回执恢复只写一次，但真实接收方尚未实现该保证。

### 唯一任务恢复 owner

建议优先延用上游 Runtime 的持久任务思路，只由一个 TaskCoordinator 持有任务状态与恢复权；RoutineManager 仅计算到期触发并向它投递，不再自行重开同一等待任务。不能同时运行两个各自决定恢复的循环。

最小持久字段：`taskId`、`runEpoch`、`stateRevision`、当前状态、触发 ID、`sourceRefs[]`、`operationId`、等待的 `questionId`、提问内容及已接受 `answerId`。提供按 `stateRevision` CAS 的事件写入/领取接口，和 `answer(taskId, questionId, expectedRevision, answerId, value)`；回答先持久化、去重并绑定原问题，再恢复同一任务。重启先恢复未回答问题与未知操作收据，不清空问题后 15 秒重跑。

到期与等待同时发生时，保留原问题；新触发合并/排队/丢弃的规则由主控确认，不能默认采纳上游覆盖等待策略。取消与迟到回执按 runEpoch 和 CAS 判定，迟到结果不能重新激活已取消任务。该建议仍需底座确认存储事务与接口归属，再做真实服务器事件桥和 APK 联调。
