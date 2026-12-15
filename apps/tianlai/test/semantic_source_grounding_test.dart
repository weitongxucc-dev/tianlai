import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/companion/companion_memory.dart';

import '../tool/semantic/memory_source_grounding_experiment.dart';

const _source = (id: 'handbook', revision: 8, parentRevision: 2);

CompanionMemory _memory({
  String text = '尚未使用的记忆摘要',
  bool usable = true,
  bool enabled = true,
  String? supersededBy,
  DateTime? expiresAt,
}) => (
  id: 'item',
  text: text,
  source: _source,
  usable: usable,
  enabled: enabled,
  revision: 4,
  supersededBy: supersededBy,
  supersededAt: null,
  expiresAt: expiresAt,
);

MemorySourceGrounding _check(
  String question,
  String original, {
  String? quote,
  CompanionMemory? memory,
  MemorySource? currentSource = _source,
}) => assessMemorySource(
  question: question,
  memory: memory ?? _memory(),
  currentSource: currentSource,
  original: original,
  quote: quote ?? original,
);

void main() {
  test('独立正例中只返回问题所需属性的原句', () {
    const cases = [
      ('鞋跟修补花了多少钱？', '鞋跟修补花了六十五元。'),
      ('营地的清洁费是多少钱？', '营地的清洁费是120.50元。'),
      ('还记得水族课的时间是几点吗？', '水族课的时间是下午三点半。'),
      ('广播开始是几点？', '广播开始是19:05。'),
      ('社区领花的日期是几号？', '社区领花的日期是六月十一号。'),
      ('团体彩排是在哪天？', '团体彩排是在星期日。'),
      ('滑雪服租用的时长是多久？', '滑雪服租用的时长是两小时二十分钟。'),
      ('驳船维修用了多久？', '驳船维修用了三天。'),
      ('小组报名的是多少人？', '小组报名的是六人。'),
      ('烘焙展的集合时间是什么时候？', '烘焙展的集合时间是周二。'),
    ];
    for (final (question, source) in cases) {
      final result = _check(question, source);
      expect(result.status, MemorySourceStatus.supported, reason: question);
      expect(result.verifiedQuote, source);
    }
  });

  test('同一话题的其他属性、主体、计划和引述只能保留线索', () {
    const cases = [
      ('帆船体验的报名费是多少钱？', '帆船体验的报名时间是星期六。'),
      ('皮具课准备时间是多久？', '皮具课准备花了四十元。'),
      ('篮球馆开门是几点？', '篮球馆开门是五月六日。'),
      ('楼上彩排的集合时间是几点？', '楼下彩排的集合时间是下午三点。'),
      ('朋友聚餐的是多少人？', '朋友聚餐的是两桌。'),
      ('更换琴弦花了多少钱？', '更换琴弦花了大约五十元。'),
      ('换锁芯花了多少钱？', '换锁芯花了六十元以内。'),
      ('雪场门票是多少钱？', '雪场门票是30元的预算。'),
      ('室内赛检票是几点？', '室内赛检票是29:90。'),
      ('义卖开张是几号？', '义卖开张是11月40日。'),
      ('修外套花了多少钱？', '修外套花了“八十元”。'),
      ('上门量窗是几点？', '上门量窗是下午一点。后面又改期了。'),
      ('练琴教室在哪儿？', '练琴教室在北侧走廊。'),
      ('金工课日期是几号，还需交多少钱？', '金工课日期是二月九日。'),
    ];
    for (final (question, source) in cases) {
      final result = _check(question, source);
      expect(result.status, MemorySourceStatus.leadOnly, reason: question);
      expect(result.verifiedQuote, isNull);
    }
    expect(
      _check(
        '绿道活动的人数是多少人？',
        '绿道活动的地点是在南门。',
        memory: _memory(text: '绿道活动的人数是十二人。'),
      ).status,
      MemorySourceStatus.leadOnly,
    );
  });

  test('伪造、拼接、删掉上下文和只引用金额无法作为答案', () {
    const question = '洗窗服务花了多少钱？';
    const original = '洗窗服务花了四十八元。退回了十元。';
    for (final altered in ['洗窗服务花了八十八元。', '洗窗服务花了十元。', ' ']) {
      final result = _check(question, original, quote: altered);
      expect(result.status, MemorySourceStatus.quoteMismatch);
      expect(result.verifiedQuote, isNull);
    }
    for (final cropped in ['洗窗服务花了四十八元。', '四十八元']) {
      final result = _check(question, original, quote: cropped);
      expect(result.status, MemorySourceStatus.leadOnly);
      expect(result.verifiedQuote, isNull);
    }
  });

  test('撤权、停用、过期、替代或来源版本变化都不能使用引用', () {
    const question = '车位续租花了多少钱？';
    const original = '车位续租花了三百元。';
    final results = [
      _check(question, original, currentSource: null),
      _check(
        question,
        original,
        currentSource: (id: 'other', revision: 8, parentRevision: 2),
      ),
      _check(
        question,
        original,
        currentSource: (id: 'handbook', revision: 8, parentRevision: 3),
      ),
      _check(question, original, memory: _memory(usable: false)),
      _check(question, original, memory: _memory(enabled: false)),
      _check(question, original, memory: _memory(supersededBy: 'new')),
      _check(question, original, memory: _memory(expiresAt: DateTime(2001))),
    ];
    for (final result in results) {
      expect(result.status, MemorySourceStatus.unavailable);
      expect(result.verifiedQuote, isNull);
    }
  });
}
