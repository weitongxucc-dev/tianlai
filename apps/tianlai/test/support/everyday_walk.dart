import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:tianlai/agent/phone_sources_screen.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/life/life_store.dart';
import 'package:tianlai/main.dart';
import 'package:tianlai/records/record.dart';
import 'package:tianlai/records/record_repository.dart';
import 'package:tianlai/ui/app_theme.dart';

/// Ordinary text selects a visible label, @ refers to a tooltip and # to a key.
/// Checks use the live route and hit test, never a direct call to the callback.
void everydayWalk({
  required Future<Directory> Function() sandbox,
  required Future<RecordRepository> Function(String) openDatabase,
  required Future<Directory> Function() evidence,
  required bool device,
}) {
  void route(String name, List<String> steps) {
    testWidgets('V4 walk $name', (tester) async {
      final root = await sandbox();
      final output = await evidence();
      final repo = await openDatabase('${root.path}/walk.sqlite');
      final boundary = GlobalKey();
      final log = File('${output.path}/$name.txt');
      Future<void> mark(String step) async {
        log.writeAsStringSync('$step\n', mode: FileMode.append, flush: true);
        debugPrint('WALK $name $step');
      }

      log.writeAsStringSync('START\n');
      addTearDown(() async {
        tianlaiReduceMotionOverride.value = false;
        await repo.close();
        root.deleteSync(recursive: true);
      });
      if (!device) {
        const share = MethodChannel('app.yanzhen.tianlai/share');
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(share, (call) async => []);
        messenger.setMockMethodCallHandler(phoneChannel, (call) async {
          if (call.method == 'agendaStatus') return false;
          expect(call.method, 'status');
          return {'sms': false, 'notices': false};
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(share, null);
          messenger.setMockMethodCallHandler(phoneChannel, null);
        });
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
      }
      final now = DateTime.now();
      if (name != 'extra-fragment') {
        await repo.save(
          RecordDraft(
            id: 'walk',
            scope: 'walk',
            entryId: 'walk',
            kind: DraftKind.create,
            targetId: null,
            baseRevision: null,
            occurredAt: now,
            title: '桥边散步',
            body: '散步回家时，天刚刚暗下来。',
            allowAi: true,
            forXiaotong: true,
          ),
        );
        await CompanionMemoryStore(repo.database).confirm(
          await CompanionMemoryStore.sourceOn(repo.database, 'walk'),
          '我喜欢傍晚去散步。',
        );
      }
      final life = LifeStore.of(repo);
      await life.saveSteps(now, 5276);
      await life.saveWeight(now, 65.4);
      await life.saveBloodPressure(
        now,
        systolic: 118,
        diastolic: 76,
        pulse: 66,
      );
      final observer = NavigatorObserver();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            navigatorObservers: [observer],
            debugShowCheckedModeBanner: false,
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [Locale('zh', 'CN')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: buildTheme(),
            builder: (context, child) => ValueListenableBuilder(
              valueListenable: tianlaiReduceMotionOverride,
              builder: (context, reduced, _) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  disableAnimations:
                      reduced || MediaQuery.disableAnimationsOf(context),
                ),
                child: child!,
              ),
            ),
            home: TianlaiHome(
              repository: repo,
              storageDirectory: root,
              initializePlayback: () async {},
            ),
          ),
        ),
      );
      Future<void> settle() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 180));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 60));
      }

      Future<void> wait(Finder item) async {
        for (var i = 0; i < 30 && item.evaluate().isEmpty; i++) {
          if (!device) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)),
            );
          }
          await tester.pump(const Duration(milliseconds: 80));
        }
        expect(item, findsWidgets, reason: '$name 缺少 $item');
      }

      Finder locate(String label) {
        if (label == '仅看手札') {
          return find.ancestor(
            of: find.text(label),
            matching: find.byWidgetPredicate((w) => w is CheckedPopupMenuItem),
          );
        }
        if (label == '继续对话' && find.byTooltip(label).evaluate().isNotEmpty) {
          return find.byTooltip(label);
        }
        if (label.startsWith('@')) return find.byTooltip(label.substring(1));
        if (label.startsWith('#')) {
          return find.byKey(ValueKey(label.substring(1)));
        }
        if (label.startsWith('~')) {
          return find.textContaining(label.substring(1));
        }
        return find.text(label);
      }

      await settle();
      await wait(find.text('每日简报'));
      for (final step in steps) {
        if (step == '<') {
          expect(observer.navigator!.canPop(), isTrue, reason: '$name 已到首页');
          await tester.binding.handlePopRoute();
        } else if (step.startsWith('?')) {
          await wait(locate(step.substring(1)));
        } else if (step.startsWith('!')) {
          if (device) {
            final render =
                boundary.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final image = await render.toImage(pixelRatio: 1.5);
            try {
              final data = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File(
                '${output.path}/${step.substring(1)}.png',
              ).writeAsBytes(data!.buffer.asUint8List(), flush: true);
            } finally {
              image.dispose();
            }
          }
        } else {
          final input = step.split('=');
          final target = locate(input.first);
          await wait(target);
          if (target.hitTestable().evaluate().isEmpty) {
            await tester.ensureVisible(target.last);
            await settle();
          }
          await wait(target.hitTestable());
          final visible = target.hitTestable();
          expect(visible, findsWidgets, reason: '$name $step 无法点按');
          if (input.length == 2) {
            await tester.enterText(visible.last, input.last);
          } else {
            await tester.tap(visible.last);
          }
        }
        await settle();
        expect(tester.takeException(), isNull, reason: '$name $step');
        await mark(step.trimRight() == step ? step : step.replaceAll(' ', '␣'));
      }
      if (name == 'extra-fragment') {
        expect(await repo.list(), hasLength(1));
      }
      if (name == 'metrics') {
        expect((await life.dietFor(now)).single.name, '蔬菜面');
        expect((await life.day(now))!.bloodPressure!.value.systolic, 119);
      }
      expect(observer.navigator!.canPop(), isFalse, reason: '$name 应回到主栏');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 500));
      await mark('PASS');
    });
  }

  route('extra-fragment', [
    '写下今天',
    '保存',
    '?先写下一句话，再保存。',
    '#growth-body=  ',
    '保存',
    '?先写下一句话，再保存。',
    '#growth-body=在桥边听风。',
    '发生时间',
    '取消',
    '@返回',
    '写下今天',
    '?在桥边听风。',
    '保存',
    '?在桥边听风。',
    '<',
    '?每日简报',
  ]);
  route('extra-scenes', [
    '附近天气',
    '取消',
    '整理声音手札',
    '?录一段原音',
    '<',
    '查看近期身体变化',
    '打开生活记录',
    '?记录一餐',
    '<',
    '<',
    '成长相册',
    '设置出生日期',
    '<',
    '@成长故事',
    '<',
    '<',
    '?每日简报',
  ]);
  route('extra-voices', [
    '我的',
    '熟悉的声音与音色',
    '@设为默认音色',
    '?@当前默认音色',
    '@试听合成声音',
    '我很好，别担心。',
    '晚安。',
    '今天也想和你说说话。',
    '#voice-trial-reset',
    '#voice-pronunciation',
    '#voice-pronunciation-example',
    '#voice-pronunciation-remove-今天',
    '#voice-pronunciation-original=小桐',
    '#voice-pronunciation-pinyin=xiao3 tong2',
    '#voice-pronunciation-add',
    '#voice-pronunciation-save',
    '取消',
    '<',
  ]);
  route('extra-records', [
    '我的',
    '全部手札记录',
    '本月手札日历',
    '<',
    '有原音',
    '关联歌曲',
    '留给未来',
    '全部',
    '#record-search=桥边',
    '桥边散步',
    '@修订记录',
    '<',
    '@录音与转写对照',
    '<',
    '@编辑',
    '#record-body=走到桥边。',
    '保存',
    '?走到桥边。',
    '<',
    '<',
  ]);
  route('extra-draft', [
    '我的',
    '全部手札记录',
    '#new-record',
    '日历回溯',
    '选择日期',
    '<',
    '已标记',
    '桥边散步',
    '<',
    '新记录',
    '链接',
    '取消',
    '#future-policy',
    '#ai-policy',
    '丢弃这份草稿',
    '继续写',
    '丢弃这份草稿',
    '丢弃草稿',
    '<',
  ]);
  route('extra-memories', [
    '记忆',
    '@从记录添加记忆',
    '桥边散步',
    '?确认记忆',
    '取消',
    '管理已保存的记忆',
    '查看来源',
    '?散步回家时，天刚刚暗下来。',
    '<',
    '修正',
    '确认使用',
    '停止使用',
    '?已停止使用',
    '核对并恢复',
    '确认使用',
    '删除',
    '取消',
    '删除',
    '删除',
    '?还没有保存的记忆',
    '<',
    '?我还没有记住你的偏好。',
  ]);
  route('extra-sources', [
    '生活',
    '#life-metric-weight',
    '<',
    '#life-metric-pressure',
    '<',
    '#life-metric-pulse',
    '<',
    '@指标录入',
    '健康数据',
    '?查看权限说明',
    '<',
    '<',
    '?记录一餐',
  ]);
  route('companion', [
    '!home',
    '@陪伴设置',
    '声音管理',
    '?真实原音与 AI 朗读',
    '陪伴记忆',
    '?我对你的了解',
    '<',
    '<',
    '@陪伴设置',
    '查找与备份',
    '?保存一份副本',
    '<',
    '@记忆与待确认提议',
    '?我对你的了解',
    '陪伴',
    '?每日简报',
  ]);
  route('conversation', [
    '继续对话',
    '@连续朗读',
    '取消',
    '@引用手机资料',
    '当前通知',
    '暂不允许',
    '短信',
    '?继续授权',
    '暂不允许',
    '<',
    '@每日简报与待办',
    '?新建待办',
    '<',
    '@刷新对话',
    '?@引用手机资料',
    '<',
  ]);
  route('todo', [
    '每日简报',
    '新建待办',
    '确认保存',
    '?~请填写 1 到 80',
    '#follow-up-title=取回相框',
    '#due-time',
    '取消',
    '#due-time',
    '#due-time-done',
    '@清除日期和时间',
    '!todo',
    '确认保存',
    '?取回相框',
    '<',
  ]);
  route('metrics', [
    '生活',
    '?记录一餐',
    '!life',
    '#life-metric-steps',
    '?步数历史',
    '<',
    '@指标录入',
    '#metric-tab-steps',
    '精确输入',
    '取消',
    '#metric-tab-bloodPressure',
    '精确输入',
    '#life-entry-systolic=119',
    '完成',
    '!metrics',
    '保存',
    '?记录一餐',
    '记录一餐',
    '#life-diet-name=蔬菜面',
    '保存',
    '?记录一餐',
  ]);
  route('calendar', [
    '生活',
    '@日历',
    '<',
    '@生活选项',
    '仅看手札',
    '显示全部',
    '@生活选项',
    '全部手札',
    '@按日期浏览',
    '@上个月',
    '@下个月',
    '全部日期',
    '<',
    '@生活选项',
    '健康数据',
    '?查看权限说明',
    '<',
    '@生活选项',
    '当天详情',
    '<',
    '@生活选项',
    '成长相册',
    '@成长故事',
    '<',
    '<',
  ]);
  route('memory', [
    '记忆',
    '我喜欢傍晚去散步。',
    '!memory',
    '回到记录  ↗',
    '?散步回家时，天刚刚暗下来。',
    '<',
    '纠正',
    '取消纠正',
    '@定时回顾计划',
    '新建回顾计划',
    '取消',
    '<',
    '?我对你的了解',
  ]);
  route('journal', [
    '我的',
    '全部手札记录',
    '#new-record',
    '#record-title=傍晚的风',
    '#record-body=在桥边听了会儿风。',
    '#journal-date',
    '<',
    '草稿箱',
    '新记录',
    '!paper',
    '@返回并保留草稿',
    '@草稿与更多操作',
    '保存一份副本',
    '取消',
    '<',
  ]);
  route('service', [
    '我的',
    '!personal',
    '账号与同步',
    '?记录保存在本机',
    '<',
    '对话与语音',
    '语音转写与对话',
    '?MiniMax 密钥',
    '语音转写与对话',
    '文字对话与润色',
    '?DeepSeek 密钥',
    '文字对话与润色',
    '高级设置',
    '?MiniMax 服务地址',
    '高级设置',
    '清除本机服务设置',
    '取消',
    '<',
    '熟悉的声音与音色',
    '?默认回复音色',
    '<',
  ]);
  route('access', [
    '我的',
    '连接应用',
    '当前通知',
    '暂不允许',
    '短信',
    '?继续授权',
    '!permission',
    '暂不允许',
    '健康数据',
    '?查看权限说明',
    '<',
    '其他应用',
    '连接飞书',
    '保存授权',
    '?请填写显示名和访问令牌。',
    '取消',
    '<',
    '<',
    '关于天籁',
    '字体与第三方许可',
    'MiSans 字体知识产权许可协议',
    'MiSans 字体知识产权许可协议',
    'Noto Sans SC',
    'Noto Sans SC',
    'Noto Serif SC',
    'Noto Serif SC',
    'JetBrains Mono',
    'JetBrains Mono',
    '其他第三方许可',
    '<',
    '<',
    '<',
    '减少动态效果',
    '生活',
    '我的',
    '减少动态效果',
  ]);
  route('archive', [
    '我的',
    '备份与找回记录',
    '保存一份副本',
    '包含原曲文件',
    '包含音色与试听文件',
    '包含对话、待办和任务',
    '包含陪伴记忆',
    '!copy',
    '取消',
    '留给未来预览',
    '?桥边散步',
    '退出预览',
    '本机查找',
    '?#companion-search',
    '<',
    '<',
    '@本机查找',
    '?#companion-search',
    '<',
    '?账号与同步',
  ]);
}
