# 第二轮音乐录音协调交付证据

日期：2026-11-11，Asia/Singapore。工作区 Git 为 `main`，读取基线 `f62a3e3eb1886fa14a9fe680d6ae2103d4d5590a`；其父级首轮实现与合同基线见根 `docs/development.md`。本轮按该文件「第二轮执行合同：长录音与 Agent 小样」的共享接口与音乐范围实施，接口语义未调整。主控维护共享合同，底座负责录音与 Android 接入。

本线程仅写入 `packages/tianlai_music/` 和本证据目录；没有修改 App、Android 配置、原型、PRD、根文档、忽略规则或依赖，也没有 commit/push、新建线程、启动 subagent、付费或操作用户曲库。工作区可见底座与 Agent 执行线的并行改动，均保留。首轮 `VALIDATION.md`、日志、截图与指纹清单保留，不能用本轮结果覆盖首轮或底座的实际集成结论。

## 交付文件与入口

| 文件（相对 `packages/tianlai_music/`） | 本轮变化 |
| --- | --- |
| `lib/tianlai_music.dart` | 增加两个共享入口的导出，保留原有导出 |
| `lib/src/recording_pause.dart` | `MusicRecordingPause` 公共契约 |
| `lib/src/playback.dart` | 单次暂停对象、不可变歌曲快照、命令串行与版本核对、统一播放抑制、中断处理和有条件恢复 |
| `lib/src/music_audio_focus.dart` | 对实际 audio_session 的配置、激活、释放与事件适配 |
| `test/recording_pause_test.dart` | 本轮 39 项行为与竞争测试 |
| `test/support/controlled_audio.dart` | 可控 MethodChannel 与焦点响应；不替换 just_audio Dart 实现 |
| `README.md` | 接入顺序、状态语义、失败处理、验证边界与 Android 协作责任 |

公开签名与共享合同一致：

```dart
Future<MusicRecordingPause> pauseMusicForRecording();

abstract interface class MusicRecordingPause {
  SongReference? get song;
  Future<void> release({bool resumeIfUnchanged = true});
}
```

宿主授权与目标确认完成后先等待暂停成功，再启动录音；正常结束先停止输入，再释放；开始失败可释放并尝试恢复；系统打断／退出用 `resumeIfUnchanged: false`。录音暂停／继续期间持有同一对象。新草稿绑定暂停调用时的歌曲快照，追加沿用父卡片关联，音乐包不写记录库。

无播放器可返回空快照无操作对象；公共入口仍拒绝重叠请求。录音期间的页面、通知、耳机播放命令在调用时记录占用状态并被抑制，现有播放器消息与媒体状态给出原因，不留延迟播放意图。用户的暂停、切歌、seek、队列／模式变化、停止与系统中断取消自动恢复；切走再切回仍不恢复。重复 release 复用首次结果，旧对象无法影响新录音或关闭后创建的新处理器。

仅在开始前确实播放、处理器仍存活、曲目与队列及控制版本未变、没有新系统打断、文件重新校验成功、焦点重新授予时尝试恢复。暂停或焦点释放错误／超时直接使获取请求失败，不能继续录音；焦点拒绝或文件缺失使恢复保持暂停并给出原因。不持久化录音暂停对象，不改变队列重启不自启的规则。

## 环境与最终命令

本地 macOS，Flutter 3.41.6 / Dart 3.11.4，与首轮环境相同。依赖版本与 lock 未变。以下命令在 `packages/tianlai_music/` 真实执行，退出码均为 0：

```sh
flutter analyze
flutter test --reporter expanded
dart format --output=none --set-exit-if-changed lib test
git diff --check -- .
```

结果：分析 `No issues found!`；完整包 **68 项通过，无跳过**，包括原 29 项和本轮 39 项；格式检查 **20 个 Dart 文件、0 changed**；差异空白检查通过。最终日志为 `round-02-analyze.log`、`round-02-tests.log`、`round-02-format-check.log`。指纹见 `round-02-source-sha256.txt`，路径相对包目录。

## 实际验证的层级

| 输入与执行 | 已验证 | 未证明 |
| --- | --- | --- |
| 真实 MusicAudioHandler / BaseAudioHandler、实际 just_audio 0.10.6 Dart 状态机，原生 MethodChannel 由测试接收；音频路径为虚构 `/isolated-test/` | play/pause/load/seek/stop 调用、插件乐观状态、数据与索引回调、通知／耳机 click 路由、异步 pause 应答与超时 | Android 解码、实际发声、物理无混响、真正通知与蓝牙按键 |
| ControlledMusicFocus 的授予／拒绝／释放失败、可延迟 Future、同步中断／耳机事件 | 焦点授予前不恢复，新控制或系统事件抵达后不晚到播放，永久失焦可由新的手动请求重新申请 | Android AudioManager 实际授予时机、来电、录音 Service 焦点策略、HyperOS 行为 |
| 实际 AudioSession 0.2.4 配置对象与适配器 | speech 配置在恢复激活时改回 music | macOS 测试中的 setActive 返回不构成 Android 音频焦点验收 |
| 原 29 项磁盘、LRC、会话、Widget 与 idle 适配用例完整回归 | 原入口、复制／持久化、歌词、记录回调、页面生命周期无已检出回归 | 新录音 UI、草稿／原件保存、实际进程重启、第二轮正式 APK |

本轮 39 项包含：无播放器与空队列、原本暂停、歌曲快照不可变、正常／开始失败后的恢复、重叠获取、pause 错误与真实 5 秒超时、焦点释放失败、首次释放参数与幂等、10 类控制路径、切歌后切回、焦点拒绝、瞬时／永久中断、耳机拔出、文件校验或焦点等待中的竞争、晚到播放控制、原生 playing/index 回调、旧对象、处理器关闭／重建、恢复时副本缺失、实际会话配置和普通 stop 释放焦点。关闭／重建测试是同进程对象生命周期验证，不能写成目标设备进程重启验收。

## 发现与修正

- 初次分析发现实现和后续测试各一处多行 if 缺花括号，已按现有 lint 修正；首次分析输出保留于 `round-02-analyze-first.log`，最终分析无问题。
- 对实际 just_audio 源码和受控暂停失败的检查确认：Dart 在 native pause 回执前先把 playing 设为 false；失败后的下一次 pause 可能因本地 false 直接返回。处理器现在记录暂停结果不确定状态，后续先 stop／释放旧 native player，再允许获取或播放。测试注入 pause 拒绝，验证下一次录音不自启、后续播放使用新的 player ID；注入 5 秒未应答，验证请求显式抛错。
- 统一处理中断时，若把永久失焦标志直接作为所有播放请求的永久屏障，用户后续手动播放将无法重新申请焦点。现已区分旧自动恢复与新手动意图：新手动请求仍需系统授予；等待期间再收到新中断则版本失效，不发 play。对应拒绝→授予与新中断竞争测试通过。
- 显式接管焦点后，普通 stop／处理器关闭需释放属于音乐的焦点；录音持有期间不再次放弃共享焦点。已增加 ownership 状态，普通 stop 和全部录音控制路径的释放计数测试通过。
- 新增行为用例没有出现需要删断言或弱化预期的失败；前述故障来自主动注入与代码审查。保留早期针对性运行日志，最终证据以完整 68 项日志为准。

## 接入与尚未完成

底座可直接从 `package:tianlai_music/tianlai_music.dart` 接入两个新增入口，无需变更包依赖或共享签名。Android 音乐 service/activity 继续使用原配置；录音器负责自己的权限、采集、焦点策略与结束顺序。

音乐焦点放弃后，不保证还能收到录音器阶段全部系统中断。宿主必须监听录音器中断，先结束采集，再以 `resumeIfUnchanged: false` 释放；该责任与共享合同一致。原生开始或停止失败时，宿主须确认输入是否真的停止，不能在可能仍采集时提前解除抑制。

本线程未构建或安装第二轮 APK，没有操作运行中的底座模拟器；录音真实接入与同一 APK 验收由底座完成。小米 15 未验证：真实麦克风、两小时录音／播放、锁屏／后台、通知／蓝牙、来电／耳机、焦点时序、进程终止与耗电均不能由本轮测试宣称通过。本轮不展开歌单、元数据、线上来源或新视觉。
