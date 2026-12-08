# Agent Gateway

所有动作都用 Supabase Auth `/auth/v1/user` 验证用户身份，拒绝匿名会话。移动端传送 Auth access token。网关转发时使用独立的服务凭据与已验证的 `owner_id`。

| 动作 | 请求 |
| --- | --- |
| `health` | `GET /functions/v1/agent-gateway/health` 或 `POST` 的 `{"action":"health"}` |
| `chat_proxy` | `POST`，字段为 `action`、`prompt` |
| `connector_proxy` | `POST`，字段为 `action`、`connector_id`、`query`，上游动作固定为 `search` |

- `SUPABASE_URL` 和 `SUPABASE_PUBLISHABLE_KEY`（或内置的 `SUPABASE_ANON_KEY`）用于验证用户。
- `AGENT_CHAT_PROXY_URL` 和 `AGENT_CHAT_PROXY_TOKEN` 用于受信模型适配器。
- `AGENT_CONNECTOR_PROXY_URL` 和 `AGENT_CONNECTOR_PROXY_TOKEN` 用于受信的只读连接器适配器。适配器验证服务凭据，并用 `owner_id` 和 `connector_id` 核验当前授权及选定的读取范围。连接器凭据由适配器安全保存。

代理 URL 需使用 HTTPS。适配器接收 JSON 并返回 `{"result": ...}`。未配置的代理动作返回 503。网关每个运行实例对每个账号限制每分钟 30 个 POST 请求，并限制请求、响应体大小和上游等待时间。多实例共用配额由上游适配器负责。

客户端通过 `CloudSync.agentLife.enqueue` 或业务事务中的 `AgentCloudSync.enqueueOn` 登记实体。远端变更经共享 outbox 游标写入同步快照，可通过 `snapshot` 读取。会话、记忆、任务、日程和连接器的消费仍由领域层决定。`MediaCloudSync` 的原件上传要求 `selected: true`。上传重试遇到同名对象时，会校验云端摘要；下载在目标目录验证完整副本后原子发布，目标文件系统需支持同卷硬链接。
