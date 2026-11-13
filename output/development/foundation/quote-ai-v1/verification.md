# 金句卡与 AI 转写润色候选 0.2.5+7

日期：2026-11-13。范围为 `apps/tianlai/` 与本证据目录；保留根目录、DESIGN.md、音乐包及其他协作者改动，未提交或推送。

## 金句卡

- 照片详情增加“制作金句卡”，填写金句、可选署名，选择清透／深墨／胶片纸感三种模板。
- Android `Canvas` 使用照片原件生成真实 PNG 到 support `album-shares/`；原件生成前后 SHA256 必须一致，输出验证 PNG 签名和非空。
- 通过现有 `BackupBridge` 的 `ACTION_CREATE_DOCUMENT` 扩展保存到手机；生成失败状态显示在详情页，取消保存仍保留本地 PNG。
- 模板使用系统字体和 Material 主题入口，不加载网络图片、不覆盖原图、不伪造高清提升。

## AI 链路

- schema 6 新增 `ai_texts` 和 `ai_jobs`。状态保留初始转写原文、用户修正原文、待确认润色版、已确认润色版及每次 operation 的 provider/status/error。
- `AiTranscriptionService`／`AiPolishService` 支持 fake provider；MiniMax 主用、DeepSeek 备用 HTTP adapter 需要显式 API key 和 endpoint 配置，没有凭据时写入 `not_configured`，不调用模型。
- AI 参考权限关闭时在请求入口拒绝；原音和正文保持不变。润色只写入待确认字段，点击确认后才写入已确认字段。
- operation ID 按记录和源文本稳定生成，成功重试不创建重复 job；HTTP 失败保留可回听原音和可编辑原文。
- 备份升级到 schema 6，旧 schema 4／5 包的缺失新表按空表导入；AI 表随新导出包保存。

## 验证

- `flutter test --no-pub --reporter expanded`：46 项通过，见 `app-tests-final.log`。
- `dart analyze --format=machine`：无诊断，见 `analyze-final.log`。
- `flutter build apk --debug --no-pub`：成功；本次修正 HTTP 请求格式后重新构建了 APK。原生桥接编译和前一候选的 Android 15/API 35 隔离验证通过，本次重建包未再次安装。
- 金句卡主机测试覆盖三模板、PNG 非空、原图不变；AI 主机测试覆盖权限拒绝、无凭据、fake 转写、修正、润色确认和重复 operation。
- 相册 Android 隔离验证仍见 `../album-v1/integration-album-final.log`；最终 APK 的原生桥接编译通过。未调用真实模型或真实私人资料。

## 限制

- 未用真实照片／真实模型凭据、未验证真实 AI HTTP 返回、模型限流、断网重试和供应商响应格式；HTTP adapter 已有配置入口但默认不会请求。
- PNG Canvas 尚未在真实设备人工点选三个模板并逐张视觉验收；未验证 API 24/25、米 15、字体缺失、超长中文、多页金句和原图低分辨率提示。
- 未实现模板分享渠道、云同步、AI 自动写入正文、导出包外发策略；原图、原音、正文和权限仍由现有本地 owner 管理。
