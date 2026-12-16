# 个人连接器的使用范围与接入顺序

## 当前可用

从「我的 → 连接应用」进入，飞书按页面提示连接，其余服务进入「其他应用」。是否可用以实际配置、授权及读取结果为准。先选择自己想用的范围。应用只读，不在后台定期取数。对话中调用已启用的连接器时，返回的资料可能交给已配置的在线模型。暂停可以阻止后续查询。撤销本机授权会清除设备凭据，服务端令牌可在提供方另行撤销，已经确认保存的本机待办会保留。

### 在手机上查 GitHub 事项

本节记录既有路径。产品内 GitHub 连接工作仍暂停，见 [#42](https://github.com/weitongxucc-dev/tianlai/issues/42)，不列入当前试用验收。

1. 在 GitHub 创建只选一个仓库、只授予 Issues 读取权限的细粒度令牌。在「添加 GitHub Issues」填写同一个仓库的 owner/repo 和令牌。不要将令牌放进对话或文件。
2. 保存后点「查看开放事项」。保存只代表本机授权信息已写入。实际可用性由 GitHub 返回结果确定。
3. 选中一条，核对标题和时间后保存为本机待办。也可以在对话中按标题关键词检索。超过 80 字的标题需手动缩短。
4. 在连接器列表查看脱敏审计或暂停、撤销。已有对话引用和独立保存的待办不会因此自动删除。

从 0.2.22 起，进入「每日简报 → 管理待办 → 查看出处与修改」，可以看到新导入事项的仓库、编号与核对时间，点「查看原项」交给系统浏览器或 GitHub 应用打开。打开时需要该本机连接仍启用，GitHub 另行检查访问权限。暂停、撤销或本机数据库绑定的账号变化后，原项入口会停用，本机待办仍可修改。

同一账号范围、同一连接、同一仓库和编号的有效待办只建一份。再次选中会打开已有待办，已完成或已取消的事项会先询问是否另建。新建连接、不同仓库及早期只保存标题的待办不会按名称自动合并。旧数据不猜测出处。外部变化仍需本人核对。

手机使用 [GitHub 官方只读 Issues 服务](https://github.com/github/github-mcp-server/blob/main/docs/remote-server.md)，按 [MCP Streamable HTTP](https://modelcontextprotocol.io/specification/2025-06-18/basic/transports) 握手。只调用 [list_issues](https://github.com/github/github-mcp-server/blob/main/pkg/github/issues.go)，按更新时间倒序取前 20 条的编号、标题和状态。连接器列表和对话限定开放事项，简报核对同时包含已关闭事项。搜索词在本机过滤。请求不跟随重定向，结果不接受服务端指定的来源链接。手机不执行第三方提供的命令。

### 每日简报核对外部变化

0.2.23 起，只要有仍在跟进的 GitHub 关联待办，就可以在「陪伴 → 每日简报」点仓库旁的「核对外部事项」。只有明确返回状态才能判断已关闭，未出现在最近 20 条的事项保留原状。GitHub 暂不核对日期。0.2.22 已关联的待办没有旧标题摘要，能核对开放状态，不能判断首次改名。

简报列出变化、来源、上次读取成功时间及本机信息。选择「保留本机」会记住核对过的版本，标题、时间和提醒不变。更新或完成需再次确认。若外部只改日期，本机自定的标题不变。更新为仅日期或未定时间时取消原来的定时提醒。未处理的变化仅在本次运行中保留，重开后需手动核对。无后台查询、模型调用或外部写入。

### Microsoft To Do 试验接入

个人版默认标为「暂未开放」。专用测试构建需要自有 Microsoft Entra 公共客户端应用，启用个人 Microsoft 账号和[设备代码登录](https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-device-code)，构建时传入公开标识 `--dart-define=TIANLAI_TODO_CLIENT_ID=<应用 ID>`。无需客户端密钥。登录测试不可使用第三方应用 ID。

1. 「我的 → 连接应用 → 其他应用 → Microsoft To Do」在服务配置可用时获取一次性登录码，在 Microsoft 官方页登录并返回。使用 openid、profile 展示身份，offline_access 用于手动查询时续期。[Tasks.Read](https://learn.microsoft.com/en-us/graph/api/todo-list-lists?view=graph-rest-1.0) 是账号级只读权限。选择前只显示清单名。选择后才会将凭据交给设备安全存储。
2. 「每日简报 → 核对外部事项」只读[所选清单的任务](https://learn.microsoft.com/en-us/graph/api/todotasklist-list-tasks?view=graph-rest-1.0)，按今天、逾期、未定时间和之后到期分组。点选预览，核对后决定是否保存。已完成项只用于核对关联待办。仅在简报里使用，助手工具不能主动调取此清单。
3. 每次最多 40 页、2000 项。零点值按日历日期处理，不自动安排午夜提醒。带非零时刻的值支持 UTC 和中国标准时间，其他时区提示返回原应用核对。手机端暂停会中断读取，撤销会删除本机凭据。若要取消服务端同意，请在 Microsoft 账号中撤销。真实登录、续期、清单读取及撤权仍待专用账号实测。

### 从邮件、文档或浏览器分享一段文字

从来源应用选择一段纯文字，通过 Android 分享给天籁。在「系统分享」核对或截取文字，选择建待办、追加到对话草稿、保存为手札草稿或取消。来源应用无法可靠核实时只显示「系统分享」。不会自动读取邮箱、访问分享链接或执行文字中的要求。

文字上限 64 KiB，核对后最多 500 字（部分表情占多个字符）。疑似验证码、长号码和密钥会提示删减，仍需本人核对隐私。预览中的纯文字只留在内存中，切到后台或进程退出可能需要重新分享。只有明确选手札才存手札草稿。对话草稿须另行发送，建待办可手填或单独确认交给 DeepSeek 提取。分享文字不会自动与外部事项关联。

### 电脑端按次导出

已登录 [GitHub CLI](https://cli.github.com/manual/gh_issue_list) 的电脑可以在项目根目录执行以下命令。脚本需要 Python 3，不安装其他包。

```powershell
python tools/export_github_issues.py owner/repo issues.txt
```

导出最近创建的最多 20 条未关闭事项，包含编号、标题、更新时间和链接。只新建 UTF-8 文本文件，已有文件不会覆盖。文件可能包含项目内部信息，请自行保管。将清单放到自己手机后，在「陪伴对话 → 引用手机资料 → 文本文件」中选择、截取、核对，再决定是否发送或新建待办。按次导出不持续同步，来源显示为文件。

## 后续接入建议

| 顺序 | 使用场景 | 最小范围与待验证事项 |
| --- | --- | --- |
| 1 | 在陪伴首页看到其他平台上今天到期的待办 | [Microsoft To Do](https://learn.microsoft.com/en-us/graph/api/todotasklist-list-tasks?view=graph-rest-1.0) 可用委托 Tasks.Read，[Google Tasks](https://developers.google.com/workspace/tasks/reference/rest/v1/tasks/list) 可用 tasks.readonly。先做本人选择的清单和只读预览，确认重复事项、时区和撤权，再考虑自动刷新。 |
| 2 | 找回会议依据和项目决定 | 已有飞书只读来源。评估 [Notion MCP](https://developers.notion.com/guides/mcp/get-started-with-mcp) 的用户授权、页面范围和只读工具限制。避免把全部工作区带入模型。 |
| 3 | 从邮件提取预约和出行安排 | [Gmail 读取范围](https://developers.google.com/workspace/gmail/api/auth/scopes) 涉及大量私人内容。先考虑本人主动选取单封邮件或摘录。避免默认扫描整个邮箱。 |

这些候选来源尚未接入。每项都需独立授权。外部事项不会自动变成长期记忆、系统通知或写操作。
