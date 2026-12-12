# 个人连接器的使用范围与接入顺序

## 当前可用

在「我的 → 外部连接器」选择飞书或 GitHub。先选择自己想用的范围。应用只读，不在后台定期取数。对话中调用已启用的连接器时，返回的资料可能交给已配置的在线模型。暂停可以阻止后续查询。撤销本机授权会清除设备凭据，服务端令牌可在提供方另行撤销，已经确认保存的本机待办会保留。

### 在手机上查 GitHub 事项

1. 在 GitHub 创建只选一个仓库、只授予 Issues 读取权限的细粒度令牌。在「添加 GitHub Issues」填写同一个仓库的 owner/repo 和令牌。不要将令牌放进对话或文件。
2. 保存后点「查看开放事项」。保存只代表本机授权信息已写入。实际可用性由 GitHub 返回结果确定。
3. 选中一条，核对标题和时间后保存为本机待办。也可以在对话中按标题关键词检索。超过 80 字的标题需手动缩短。
4. 在连接器列表查看脱敏审计或暂停、撤销。已有对话引用和独立保存的待办不会因此自动删除。

手机使用 [GitHub 官方只读 Issues 服务](https://github.com/github/github-mcp-server/blob/main/docs/remote-server.md)，按 [MCP Streamable HTTP](https://modelcontextprotocol.io/specification/2025-06-18/basic/transports) 握手。只调用 list_issues，按更新时间倒序取前 20 条开放事项的编号、标题和状态。搜索词在本机过滤。请求不跟随重定向，结果不接受服务端指定的来源链接。手机不执行第三方提供的命令。当前实现限定 GitHub 这一个 MCP 服务。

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
