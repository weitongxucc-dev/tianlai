import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/companion/memory_evidence.dart';
import 'fixtures/memory_evidence_cases.dart';
import 'fixtures/memory_paraphrases.dart';

CompanionMemory fact(
  String text, {
  bool usable = true,
  bool enabled = true,
  String? successor,
  DateTime? expiry,
}) => (
  id: text,
  text: text,
  source: (id: 'record-$text', revision: 1, parentRevision: null),
  usable: usable,
  enabled: enabled,
  revision: 1,
  supersededBy: successor,
  supersededAt: null,
  expiresAt: expiry,
);

void main() {
  test('固定改写题库按对话入口核对唯一依据，同时检查移除答案和无答案题', () {
    final rows = memoryParaphrases.values.expand((group) => group).toList();
    final docs = [
      for (final row in rows) fact(row.$1),
      for (final text in memoryDistractors) fact(text),
    ];
    String? lookup(String question, Iterable<CompanionMemory> pool) =>
        isMemoryQuestion(question)
        ? assessMemoryEvidence(question, pool).match?.text
        : null;
    final wrong = <String>[];
    for (final direct in [true, false]) {
      final hits = <int>[];
      for (final (i, row) in rows.indexed) {
        final q = direct ? row.$2 : row.$3;
        final got = lookup(q, docs);
        if (got == row.$1) hits.add(i + 1);
        if (got != null && got != row.$1) wrong.add(q);
        if (lookup(q, docs.where((item) => item.text != row.$1)) != null) {
          wrong.add('无依据 $q');
        }
      }
      debugPrint(
        '${direct ? "原词" : "自由改写"} 返回正确依据 ${hits.length}/${rows.length}，题号 $hits',
      );
      expect(hits.length, greaterThanOrEqualTo(direct ? 2 : 1));
    }
    for (final q in unrelatedQuestions) {
      if (lookup(q, docs) != null) wrong.add(q);
    }
    expect(wrong, isEmpty);
  });

  test('按星期和时段找通话对象，区分具体经历、日常习惯和拨打方向', () {
    final regular = fact('我每周日早晨会打电话给外公。');
    final morning = fact('上星期天早上我跟邻居通了电话。');
    final later = fact('我上周日傍晚给表姐打了个电话。');
    final docs = [
      regular,
      morning,
      later,
      fact('本周日早上给同事打了电话'),
      fact('每周六早晨和教练通话'),
      fact('上上周日早上我和舅舅通话'),
    ];
    for (final (question, answer) in [
      ('礼拜天早上我通常跟谁通话？', regular),
      ('你还记得我每个星期天早晨给谁打电话吗？', regular),
      ('上周日早上我和哪位通了电话？', morning),
      ('我上礼拜天傍晚打电话给谁了？', later),
      ('上周日傍晚跟谁打了电话？', later),
    ]) {
      expect(isMemoryQuestion(question), isTrue, reason: question);
      expect(
        assessMemoryEvidence(question, docs).match,
        answer,
        reason: question,
      );
    }
    final several = assessMemoryEvidence('上周日我跟谁通话了？', docs);
    expect(several.match, isNull);
    expect('？'.allMatches(several.clarification!), hasLength(1));
    expect(assessMemoryEvidence('上周日早上给谁打电话了？', docs).match, isNull);
    expect(assessMemoryEvidence('周日早上跟谁通了电话？', [regular]).match, isNull);
  });

  test('通话回忆排除他人、撤权、否定、推测和失效内容，不接管打电话指令', () {
    const question = '我每周一晚上给谁打电话？';
    final docs = [
      fact('每周一晚上我姐给同学打电话'),
      fact('每周一晚上爸爸给我打电话'),
      fact('每周一晚上我不给邻居打电话'),
      fact('每周一晚上我给小乔打电话？'),
      fact('每周一晚上我打算给同事打电话'),
      fact('每周一晚上我和同事通话'),
      fact('每周一晚上给阿姨打电话', usable: false),
      fact('每周一晚上给老朋友打电话', enabled: false),
      fact('每周一晚上给堂哥打电话', successor: 'new'),
      fact('每周一晚上给同学打电话', expiry: DateTime(2020)),
    ];
    final result = assessMemoryEvidence(question, docs);
    expect(result.match, isNull);
    expect(result.clarification, isNotNull);
    for (final input in [
      '帮我给家人打电话',
      '提醒我周一给老师打电话',
      '我下周三该给谁打电话',
      '周一晚上我爸和谁通话',
      '每周一晚上给叔叔打电话',
    ]) {
      expect(isMemoryQuestion(input), isFalse, reason: input);
    }
  });

  test('吃喝偏好支持口语和不同语序，返回本人确认过的那一条', () {
    final tea = fact('本人最喜欢喝桂花乌龙。');
    final meal = fact('我平常都爱吃鲜肉馄饨。');
    final docs = [tea, meal, fact('我姐姐喜欢喝果汁'), fact('我们都爱吃蛋糕')];
    for (final (question, answer) in [
      ('我平时爱喝什么', tea),
      ('还记得我一般喜欢喝点啥吗？', tea),
      ('平时我最爱喝的是什么呀', tea),
      ('我偏爱哪种饮料？', tea),
      ('我最喜欢的饮品是什么？', tea),
      ('我最喜欢吃啥', meal),
      ('我爱吃的是什么呢？', meal),
      ('你记不记得我平常都喜欢吃什么食物？', meal),
    ]) {
      expect(isMemoryQuestion(question), isTrue, reason: question);
      final result = assessMemoryEvidence(question, docs);
      expect(result.match?.source, answer.source, reason: question);
      expect(result.clarification, isNull);
    }
    expect(
      assessMemoryEvidence('我爱喝啥', [fact('用户最喜欢的饮料是豆浆。')]).match?.text,
      '用户最喜欢的饮料是豆浆。',
    );
  });

  test('口味要核对具体食物，不用近似名称或单纯喜欢某种食物代答', () {
    final flavor = fact('我喜欢吃香草味的冰淇淋。');
    final other = fact('我最喜欢的酸奶口味是芒果。');
    final cake = fact('我喜欢的蛋糕是柠檬味的。');
    final docs = [
      flavor,
      other,
      cake,
      fact('我喜欢吃冰淇淋'),
      fact('我喜欢巧克力味的冰淇淋蛋糕'),
      fact('我爱人喜欢咖啡味的冰淇淋'),
      fact('我喜欢喝茶的朋友偏爱椰子味的酸奶'),
    ];
    for (final (question, answer) in [
      ('我喜欢什么口味的冰淇淋？', flavor),
      ('我平常爱吃啥味的冰淇淋', flavor),
      ('我最喜欢的冰淇淋口味是什么？', flavor),
      ('我偏爱哪种口味的酸奶？', other),
      ('我喜欢的酸奶是什么口味？', other),
      ('我最喜欢什么味道的蛋糕？', cake),
    ]) {
      expect(isMemoryQuestion(question), isTrue, reason: question);
      expect(
        assessMemoryEvidence(question, docs).match,
        answer,
        reason: question,
      );
    }
    expect(assessMemoryEvidence('我爱喝什么味的冰淇淋', docs).match, isNull);
    expect(assessMemoryEvidence('我喜欢什么口味的饼干', docs).match, isNull);
  });

  test('只核对本人当前肯定的偏好，证据不足或冲突只追问一次', () {
    const question = '我平时爱喝什么？';
    final excluded = [
      fact('我平时爱喝白茶', expiry: DateTime(2000)),
      fact('本人喜欢喝汽水', successor: 'next'),
      fact('我最爱喝奶茶', usable: false),
      fact('我喜欢喝椰汁', enabled: false),
      fact('我朋友最爱喝咖啡'),
      fact('我和同事都喜欢喝汽水'),
      fact('我不喜欢喝牛奶'),
      fact('我爱喝橙汁的说法并不对'),
      fact('我原来喜欢喝果茶'),
      fact('我爱喝汽水，但最近戒了'),
      fact('我喜欢喝可乐？'),
      fact('我爱喝啥'),
      fact('我喜欢喝什么都行'),
      fact('我爱吃绿豆糕'),
    ];
    final first = fact('我爱喝山楂汁');
    final second = fact('我喜欢喝蜂蜜水');
    expect(assessMemoryEvidence(question, [...excluded, first]).match, first);
    for (final group in [
      excluded,
      [first, second],
    ]) {
      final result = assessMemoryEvidence(question, group);
      expect(result.match, isNull);
      expect('？'.allMatches(result.clarification!), hasLength(1));
      expect(result.clarification, isNot(contains('山楂汁')));
    }
    for (final text in [
      '我平时爱喝山楂汁',
      '我以前喜欢喝什么',
      '我今天该吃啥',
      '我不喜欢喝什么',
      '我喜欢吃什么你猜猜',
      '你喜欢喝什么',
      '我妹妹喜欢喝什么',
    ]) {
      expect(isMemoryQuestion(text), isFalse, reason: text);
      expect(
        assessMemoryEvidence(text, [first]).clarification,
        isNull,
        reason: text,
      );
    }
  });

  test('口语位置提问直接进入记忆查找，换动词或语序仍核对同一物件', () {
    final camera = fact('相机放在蓝色收纳盒');
    final docs = [fact('相机包放在衣柜'), fact('相机买了两年'), camera];
    for (final question in [
      '我的相机放哪儿了',
      '还记得我把相机搁哪了吗',
      '相机放哪了',
      '相机被我搁到哪儿去了？',
      '相机我收在哪里了？',
      '把相机放到什么地方了？',
    ]) {
      expect(isMemoryQuestion(question), isTrue, reason: question);
      final result = assessMemoryEvidence(question, docs);
      expect(result.match, camera, reason: question);
      expect(result.clarification, isNull);
    }
    for (final text in ['我把护腕搁在柜顶。', '护腕收进了手提袋。', '我的护腕存放在抽屉里。']) {
      expect(assessMemoryEvidence('护腕放哪了', [fact(text)]).match?.text, text);
    }
  });

  test('不同位置只追问一个细节，物件不符和失效记忆不作依据', () {
    const question = '投影笔搁哪了？';
    final docs = [
      fact('投影笔收在门口'),
      fact('投影笔放在书房'),
      fact('投影笔盒放在讲台'),
      fact('投影笔放在抽屉', usable: false),
    ];
    final result = assessMemoryEvidence(question, docs);
    expect(result.match, isNull);
    expect('？'.allMatches(result.clarification!), hasLength(1));
    expect(result.clarification, isNot(contains('书房')));
    final missing = assessMemoryEvidence(question, docs.skip(2));
    expect(missing.match, isNull);
    expect(missing.clarification, isNotNull);
    for (final input in [
      '相机应该放哪儿？',
      '明天把相机放哪里？',
      '你觉得放哪合适？',
      '相机放大了',
      '上海在哪里？',
    ]) {
      expect(isMemoryQuestion(input), isFalse, reason: input);
      expect(assessMemoryEvidence(input, docs).clarification, isNull);
    }
  });

  test('独立核对日期、时刻和时长，不能只凭相同主题互相代答', () {
    for (final (subject, value, asked, other) in [
      ('修琴预约', '星期五', '哪天', '几点'),
      ('手工课签到', '下午两点半', '几点', '几号'),
      ('交稿截止日', '下月十五号', '几号', '几点'),
      ('影片的时长', '九十分钟', '多久', '哪天'),
      ('乐队走台', '11:20', '几点', '哪天'),
      ('车展的开幕日', '明天', '哪天', '多久'),
    ]) {
      final item = fact('$subject是$value。');
      MemoryEvidence lookup(String suffix) =>
          assessMemoryEvidence('还记得$subject是$suffix？', [item]);
      expect(lookup(asked).match, item);
      expect(lookup(other).clarification, isNotNull);
    }
  });

  test('新留出题分别检查答对、答错、相近但没答案、无关题', () {
    final docs = [for (final row in evidenceCases) fact(row.$1)];
    final wrong = <String>[],
        missing = <String>[],
        near = <String>[],
        unrelated = <String>[];
    MemoryEvidence check(String q) {
      final decision = assessMemoryEvidence('还记得$q', docs);
      if (decision.match == null) {
        expect(decision.clarification, isNotNull, reason: q);
        expect('？'.allMatches(decision.clarification!), hasLength(1));
      }
      return decision;
    }

    for (final (answer, q, unanswered) in evidenceCases) {
      final got = check(q).match;
      if (got == null) {
        missing.add(q);
      } else if (got.text != answer) {
        wrong.add(q);
      }
      if (check(unanswered).match != null) near.add(unanswered);
    }
    for (final q in unrelatedRecall) {
      if (check(q).match != null) unrelated.add(q);
    }
    debugPrint(
      '新留出 20 有答案，未给依据=$missing 错误依据=$wrong；20 相近误给=$near；10 无关误给=$unrelated',
    );
    expect(wrong, isEmpty);
    expect(unrelated, isEmpty);
    expect(near, isEmpty);
    expect(missing.length, lessThanOrEqualTo(3));
  });

  test('只问一个线索，追问不披露候选，补充后核对原记录，取消不打断正常对话', () {
    final a = fact('陶笛放在东屋。'), b = fact('陶笛放在西屋。');
    final response = assessMemoryEvidence('我想不起来陶笛放在哪儿了', [a, b]);
    expect(response.match, isNull);
    expect(response.clarification, isNot(contains('东屋')));
    expect('？'.allMatches(response.clarification!), hasLength(1));
    final matched = assessMemoryEvidence('陶笛放在哪儿？', [a], recallRequested: true);
    expect(matched.match?.source, a.source);
    expect(matched.clarification, isNull);
    for (final input in [
      '暂时不找',
      '算了',
      '继续',
      '帮我写一篇散文',
      '我以前的习惯呢',
      '还记得提醒我缴费吗',
      '明天天气如何？',
    ]) {
      final other = assessMemoryEvidence(input, [a]);
      expect(other.match, isNull);
      expect(other.clarification, isNull);
    }
  });

  test('失效、模糊或否定的文字不能用来回答，即使字面高度相似', () {
    const text = '陶笛放在西屋';
    final response = assessMemoryEvidence('还记得陶笛放在哪儿？', [
      fact(text, enabled: false),
      fact(text, usable: false),
      fact(text, successor: 'new'),
      fact(text, expiry: DateTime(2001)),
      fact('陶笛放在哪儿？'),
      fact('陶笛放在西屋的说法不确定'),
    ]);
    expect(response.match, isNull);
    expect(response.clarification, isNotNull);
  });
}
