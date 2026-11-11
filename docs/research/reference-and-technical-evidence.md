# 产品参考与技术证据

整理：2026-11-11。本文件仅维护外部能力、源码观察与核验限制；产品规则、范围、优先级与验收以 [PRD](../../PRD.md) 为准。旧阶段草案和后端候选文档中仍有用的事实迁入此处，不再维护其需求副本。

## 1. 证据等级

本工作区已做公开资料阅读、部分源码观察和有限音乐元数据检索。2026-11-11 补充直接查看 Today、Mento 官网素材、网易云音乐商店图及 Mobbin 可见界面，详见下文与[视觉专项研究](visual-reference-study.md)；此前的 16 屏原型没有完成参考产品的逐屏视觉拆解。没有安装参考 App、进行逐屏操作体验、接入 Android 手机、运行真实模型或部署后端。公开产品介绍和商店开发者描述属于同源声明，不构成独立效果验证。许可证与维护状态是对应读取日期的观察，采用前需重查。

## 2. 音乐与内容参考

| 来源 | 读取到的能力或事实 | 证据与限制 |
| --- | --- | --- |
| [网易云音乐官方商店页](https://apps.apple.com/cn/app/id590338362) | 官方展示音乐曲库、歌单、推荐与声音内容等产品组织 | 2026-11-11 阅读文字并查看三张 iOS 宣传图；没有完成 Android 逐屏操作或性能实测。PRD 的播放器布局属于本产品设计 |
| [Mento](https://mentoapp.app/) | 日记、多媒体、本地先保存、单条日记交流、对话保存、语义检索、记忆查看、周期回顾与年册 | 2026-11-11 官方介绍；不推定套餐权益或实际中文效果 |
| [Day One](https://dayoneapp.com/features/)、[导出说明](https://dayoneapp.com/guides/tips-and-tutorials/exporting-entries/) | 多媒体日记与长期回看／导出参考 | 2026-11-10 文档读取，未验证平台差异及具体导出包 |
| [Memos 跟帖](https://usememos.com/docs/usage/reactions-comments)、[导出](https://usememos.com/docs/usage/export-import) | 补充可有独立关系和权限；账号导出包含作者评论关系与托管附件，但不包含外链原件或完整修订历史 | 2026-11-10 文档读取。标准分享页不能当作整张卡片补充树的完整导出证明 |
| [Symfonium](https://symfonium.app/)、[离线与下载](https://docs.symfonium.app/wiki/other/offline-media-cache-and-downloads/) | Android 个人音乐来源、离线与普通文件下载是不同操作 | 2026-11-10 官方文档；产品参考，不是可直接复用的内部代码 |
| [Gramophone](https://github.com/FoedusProgramme/Gramophone) | Android Media3／MediaStore、歌词与音频相关实现候选；GPL-3.0 | 2026-11-10 README 观察，系统编解码与版本差异需实机核对 |
| [Finamp](https://github.com/finamp-app/finamp) | Flutter、Jellyfin 音乐流播／离线方向；MPL-2.0 | 2026-11-10 README 观察，不能视为通用 NAS 或本地播放器全部能力 |

Mento 的富文本、多媒体、对话、回顾和年册可分别启发本产品；本文件不把它的所有功能、套餐或存储方式整体选为依赖。

### 2.1 公开界面的直接视觉观察（2026-11-11）

- **Today**：[官网](https://today.ai/)、[聊天界面素材](https://today.ai/_next/static/media/mobile-tab-chat.15k6m0aw5gyr4.png)、[今日简报素材](https://today.ai/_next/static/media/living-memory-phone-screen-top.1hl-6lpushglp.png)。直接查看了蓝至暖色的柔和背景、底部输入区、助手身份区、对话中的选择，以及按内容呈现的简报与待办。两张素材的导航版本不同，不能拼成已核验的同一版 App 流程；静态图片不能证明动画、手势和真实任务执行。
- **Mento**：[日记截图](https://mentoapp.app/_astro/journal.BGU3PitK_Z1EVy8v.webp)、[陪伴截图](https://mentoapp.app/_astro/companion.HIejXMdt_29OOax.webp)。直接查看了暗色日记列表、日期与辅助信息层级、周期回顾，以及助手回答下的原始记忆入口。可借鉴内容与来源的关联；其暗色视觉不自动成为本项目清透风格的依据。
- **补充视觉研究**：同日后续直接查看了 Mobbin 中 Spotify、Apple Music、MD Vinyl 的可见截图及网易云音乐官方商店宣传图，详见[视觉研究与逐图来源](visual-reference-study.md)。未完成参考 App 的实际操作、动效或声音核验；功能清单、源码和许可证研究不等于设计研究。

以上仅补充参考证据，不修改 PRD 或宣布新的界面方案已获确认。

## 3. 原小桐信箱源码观察

2026-11-10 读取了 `weitongxucc-dev/xiaotong-journal` 的 [README](https://github.com/weitongxucc-dev/xiaotong-journal/blob/main/README.md)、[Entry](https://github.com/weitongxucc-dev/xiaotong-journal/blob/main/lib/models/entry.dart) 和 [EntryStore](https://github.com/weitongxucc-dev/xiaotong-journal/blob/main/lib/services/entry_store.dart)。

- 所读 Entry 有正文、日期、照片数组、单个 audioUrl、投递对象、标签和 AI 字段；没有在该模型中看到独立补充关系、通用附件、视频、链接元数据、修订或音乐关联。
- 所读 EntryStore 包含新增／更新、逻辑删除、收藏、偏好与后台 AI 增强流程。
- 这不是全仓库功能审计，也不证明已有跨设备同步或十年归档。上述路径可随远端变化，实施前核对当前代码、存储、媒体及导出恢复；不得据本次观察直接重写或清空真实资料。

## 4. Android 访问与运行边界

依据：[运行时权限](https://developer.android.com/training/permissions/requesting)、[READ_SMS](https://developer.android.com/reference/android/Manifest.permission#READ_SMS)、[通知监听](https://developer.android.com/reference/android/service/notification/NotificationListenerService)、[照片选择器](https://developer.android.com/training/data-storage/shared/photo-picker)、[接收分享](https://developer.android.com/training/sharing/receive)、[使用统计](https://developer.android.com/reference/android/app/usage/UsageStatsManager)、[后台任务](https://developer.android.com/develop/background-work/background-tasks/persistent)。2026-11-10 已读取相关官方说明，没有小米 15 实测。

短信读取是危险且硬限制权限，还受安装器许可名单等条件限制；通知访问提供系统给出的事件和字段，不等于历史短信或微信完整会话库；使用统计不是其他应用私有内容。系统照片／文件选择器可限制在选定资料。WorkManager 可用于持久后台任务，但不保证无限常驻或精确每分钟执行。

[Mobilerun](https://github.com/droidrun/mobilerun) 的 README／LICENSE 曾作为设备工具方向观察，MIT；没有安装或验证，不是自动取得短信权限、长期记忆或私人数据库访问的证明。实际是否采用尚未决定。

未来公开发布需重查[Google Play 短信与通话权限政策](https://support.google.com/googleplay/android-developer/answer/10208820)及目标商店要求；个人 APK 可用不保证能上架。

## 5. Supabase Free

2026-11-11 重新读取[价格](https://supabase.com/pricing)、[函数上限](https://supabase.com/docs/guides/functions/limits)、[备份](https://supabase.com/docs/guides/platform/backups)及[变更索引](https://supabase.com/changelog.md)。价格页列出 Free 为 $0、500 MB 数据库、1 GB 文件储存，闲置一周可暂停；免费额度不等于多年媒体保管与全天任务执行免费。

函数执行存在时长与 CPU 上限；实际开发按当时计划与文档设置任务方式，不把单函数设计成无限长录音或歌声处理器。数据库备份不包含 Storage 实际文件。Realtime 也不自动完成离线双向写入、冲突合并、原件上传与换机恢复。

变更索引显示客户端版本和 Data API 暴露方式存在更新；实施前按实际 SDK、表授权与 RLS 核实，不能照旧文章假定新表自动可用。没有创建任何项目、迁移或服务配置；境内外连接质量尚未验证。

## 6. AI 与声音

2026-11-11 读取 MiniMax [ASR](https://platform.minimax.io/docs/guides/speech-to-text.md)、[M Plan](https://platform.minimax.io/docs/m-plan/intro.md)、[声音克隆](https://platform.minimax.io/docs/guides/speech-voice-clone.md)及[克隆接口](https://platform.minimax.io/docs/api-reference/voice-cloning-clone.md)。

- ASR 文档列出 `asr-1.0`、单次 500 秒／50 MB，超限报错，且不支持音频流式输入；输出流式不等于输入流式。文档提到 M Plan，尚未核实用户具体 Token Plan／地区／密钥与权益。
- 克隆以参考音频创建可供语音合成使用的音色，不足以证明可进行整首歌音色转换。克隆创建与实际使用费用、未成年人素材适用条件及效果均未实测。
- [DeepSeek 官方文档](https://api-docs.deepseek.com/)是文本备用接入依据，不把文本接口当作音频识别备用。
- [Seed-VC](https://github.com/Plachtaa/seed-vc)公开有歌声转换方向；2026-11-11 观察仓库已归档、GPL-3.0。模型权重许可、依赖、算力与实际效果另核对，没有选定或运行。

没有接触用户声音、生成女儿音色、进行歌曲处理或调用付费接口。转写接口已找到，不能继续沿用“未找到接口”的旧结论；但文档存在仍不代表当前账号和真实长录音验收通过。

## 7. 研究使用边界

2026-11-11 新增[开源复用专项调研](open-source-reuse.md)，记录十五个仓库及许可、维护和接入证据；其中 Namida 的 EULA、nanobot SDK 的记忆隔离与 Brick 媒体同步限制影响候选判断。本文的旧候选观察不能覆盖该轮新证据。

以上证据支持可行性判断与实现验证设计，不能直接生成“已支持”功能清单。新发现先修正证据；影响范围或行为时同步修改 PRD 对应规则。没有来源可支持的能力保留为待验证，不补造实测记录。
