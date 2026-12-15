import 'companion_memory.dart';

/// A pointer to one fact for verification, one follow-up, or no intervention.
/// The caller owns conversational state, including the one-question limit.
class MemoryEvidence {
  const MemoryEvidence._({this.match, this.clarification});

  final CompanionMemory? match;
  final String? clarification;
}

const _pass = MemoryEvidence._();
const _missing = MemoryEvidence._(clarification: '还没找到能确认这件事的记录。还记得一个相关的词吗？');
const _ambiguous = MemoryEvidence._(clarification: '有几条相近的记录。还记得什么特别的细节吗？');

final _recall = RegExp(
  r'^(?:你还记得|还记得|你记不记得|我想不起来|我记不清|我不记得|我忘了|帮我回忆|帮我想想)'
  r'(?:一下|了)?[，,：:\s]*',
);
final _leaveAlone = RegExp(
  r'^(?:算了|取消|暂时不找|不找了|不用找|别找|停止|继续|然后呢)|'
  r'以前|过去和现在|曾经|之前的|回顾|帮我(?:记住|保存|删除|提醒|设置|修改|发送)|'
  r'提醒我|写一|翻译|总结|为什么|如何|怎么办|应该|建议',
);
final _uncertain = RegExp(
  r'不确定|可能|大概|也许|好像|不清楚|不知道|忘了|似乎|记不清|待定|尚未|计划|打算|据说|'
  r'并非|不是|不再|没有|没放|不在|未知|或者|还是|[?？]|哪里|哪儿|什么时候|什么|多少|谁',
);
final _trimEnd = RegExp(r'[吗呢呀啊了。？?！!\s]+$');
final _self = RegExp(r'^我(?:的|把)?');
const _put = r'(?:存放|放|搁|收)';
final _putQuestion = RegExp(
  r'^把?(.+?)(?:被我|让我|我)?' + _put + r'(?:在|到|进)?了?(?:哪儿?|哪里|什么地方)去?$',
);
final _storedAt = RegExp(_put + r'(?:在|到|进)了?');
final _number = RegExp(r'[0-9零一二三四五六七八九十百千万两半]+');
final _day = RegExp(
  r'(?:周|星期|礼拜)[一二三四五六日天]|[0-9零一二三四五六七八九十两]+[日号]|今天|昨天|明天|前天|后天',
);
final _money = RegExp(r'元|块|人民币|￥|¥');
final _place = RegExp(r'^(?:放在|收在|存放在|藏在|寄存在|放到|放|住在|位于|在)$');
final _clock = RegExp(r'点|时[零一二三四五六七八九十0-9]|[0-9]:[0-9]');

// Match a question's subject AND relation. A shared noun, high retrieval
// score or near-synonym alone cannot demonstrate the requested property.
final _slot = RegExp(
  r'^(.{2,}?)(放在|收在|存放在|藏在|寄存在|放到|放|住在|位于|在|是|叫|花了|用了|喜欢喝|喜欢吃|喜欢|爱吃|带了|买了|送了)'
  r'(什么地方|哪里|哪儿|几号|哪天|几点|什么时候|多少钱|多少人|多久|谁|什么名字|什么)$',
);

const memoryCluePrefix = '线索是：';

bool cancelsMemoryLookup(String input) =>
    const {'不找了', '算了', '取消查找', '不用找了'}.contains(input.trim());

bool isMemoryQuestion(String input) {
  final value = input.trim();
  if (value.startsWith(memoryCluePrefix) || cancelsMemoryLookup(value)) {
    return true;
  }
  return _questionCheck(value) != null;
}

typedef _Check = bool Function(String text);

// Keep the owner until after parsing. Stripping 我 first would let a family
// member or a shared subject look like a personal preference.
const _habit = r'(?:平时|平常|通常|一般|一向|日常|一直|经常)';
final _preference = RegExp(
  '^$_habit?(?:我|本人|用户)$_habit?'
  r'(?:都|总是)?(?:最|更|比较|特别|很|挺)?(?:喜欢|偏爱|爱(?!人)|偏好)(吃|喝)?(.+)$',
);
final _category = RegExp(r'^的(饮品|饮料|食物|食品)是(.+)$');
final _what = RegExp(r'^(?:什么|啥|哪种|哪一种|哪个)(饮料|饮品|食物|食品)?$');
final _flavor = RegExp(r'^(.+?)(?:口味|味道|味)的?(.*)$');
final _flavorOf = RegExp(r'^的(.*?)(?:口味|味道)是(.+)$');
final _productFirst = RegExp(r'^的(.+?)是(.+?(?:口味|味道|味))的?$');
final _notCurrent = RegExp(
  r'不|没|从前|曾经|以前|过去|原来|之前|后来|但|如今|现在|改成|戒了|据说|听说|'
  r'啥|哪|的人|的时候|[吗呢]$|[，,。；;！!\n]',
);

String _actionFor(String category) =>
    category == '饮料' || category == '饮品' ? '喝' : '吃';

({String action, String value})? _preferenceParts(String text) {
  final match = _preference.firstMatch(text);
  if (match == null) return null;
  final tail = match[2]!;
  final category = _category.firstMatch(tail);
  if (category != null) {
    return (action: _actionFor(category[1]!), value: category[2]!);
  }
  final product = _flavorOf.hasMatch(tail)
      ? null
      : _productFirst.firstMatch(tail);
  final value = product == null
      ? tail.replaceFirst(RegExp(r'^的是'), '')
      : '${product[2]}的${product[1]}';
  return (action: match[1] ?? '', value: value);
}

_Check? _preferenceCheck(String query) {
  final ask = _preferenceParts(query);
  if (ask == null) return null;
  final what = _what.firstMatch(
    ask.value.replaceFirst(RegExp(r'^(?:点|些)'), ''),
  );
  final flavor = _flavor.firstMatch(ask.value);
  final of = _flavorOf.firstMatch(ask.value);
  final category = what?[1];
  final action = ask.action.isEmpty && category != null
      ? _actionFor(category)
      : ask.action;
  final String? food;
  if (flavor != null && _what.hasMatch(flavor[1]!)) {
    food = flavor[2]!;
  } else if (of != null && _what.hasMatch(of[2]!)) {
    food = of[1]!;
  } else if (what != null &&
      action.isNotEmpty &&
      (category == null || _actionFor(category) == action)) {
    food = null;
  } else {
    return null;
  }
  return (text) {
    final statement = text.trim().toLowerCase().replaceFirst(
      RegExp(r'[。！!]+$'),
      '',
    );
    if (_uncertain.hasMatch(statement) || _notCurrent.hasMatch(statement)) {
      return false;
    }
    final fact = _preferenceParts(statement);
    if (fact == null ||
        fact.value.isEmpty ||
        RegExp(r'喜欢|偏爱|爱吃|爱喝|偏好').hasMatch(fact.value)) {
      return false;
    }
    if (food == null) return fact.action == action;
    if (ask.action.isNotEmpty &&
        fact.action.isNotEmpty &&
        ask.action != fact.action) {
      return false;
    }
    final named = _flavorOf.firstMatch(fact.value);
    if (named != null) return named[1] == food;
    return _flavor.firstMatch(fact.value)?[2] == food;
  };
}

// Compare the day, time and caller before accepting a contact. A regular call
// cannot stand in for a particular week, or a conversation prove who dialled.
final _callTime = RegExp(
  r'^我?(每逢|每到|每个|每|上上|上|本|这)?(?:周|星期|礼拜)([一二三四五六日天1-7])'
  r'(凌晨|清晨|早晨|早上|上午|中午|午后|下午|傍晚|晚上|晚间|夜里)?[，,]?'
  r'我?(一般|平时|通常|总是|都)?(?:会)?(.+)$',
);
const _dial = r'打(?:了|过)?(?:个|一通|一个)?电话';
final _callWith = RegExp(
  r'^(给|跟|和|与)(.{1,12}?)(?:一起)?(?:' + _dial + r'|通(?:了|过)?(?:电)?话)$',
);
final _callTo = RegExp(
  '^$_dial'
  r'给(.{1,12})$',
);
typedef _Call = ({
  String week,
  int day,
  String? time,
  bool outgoing,
  String contact,
});

_Call? _call(String text) {
  final when = _callTime.firstMatch(text);
  if (when == null) return null;
  final action = when[5]!;
  final withPerson = _callWith.firstMatch(action);
  final contact = withPerson?[2] ?? _callTo.firstMatch(action)?[1];
  if (contact == null) return null;
  final day = when[2]!.replaceFirst('天', '日');
  return (
    week: switch (when[1]) {
      '本' => '这',
      '每逢' || '每到' || '每个' => '每',
      null when when[4] != null => '每',
      null => RegExp(r'(?:打|通)[了过]').hasMatch(action) ? '单次' : '',
      _ => when[1]!,
    },
    day: int.tryParse(day) ?? '一二三四五六日'.indexOf(day) + 1,
    time: switch (when[3]) {
      '午后' => '下午',
      '早晨' => '早上',
      '晚间' => '晚上',
      _ => when[3],
    },
    outgoing: withPerson == null || withPerson[1] == '给',
    contact: contact,
  );
}

_Check? _callCheck(String question) {
  final ask = _call(question);
  if (ask == null || !const {'谁', '哪位'}.contains(ask.contact)) return null;
  return (text) {
    final statement = text.trim().replaceFirst(RegExp(r'[。！!]+$'), '');
    if (_uncertain.hasMatch(statement)) return false;
    final fact = _call(statement);
    if (fact == null ||
        _notCurrent.hasMatch(fact.contact) ||
        RegExp(r'约好|准备|说要|让|提醒|打算|转告|等我|给|电话|通话').hasMatch(fact.contact)) {
      return false;
    }
    return fact.day == ask.day &&
        (ask.time == null || ask.time == fact.time) &&
        (ask.week == fact.week ||
            ask.week.isEmpty && (fact.week == '每' || fact.week == '单次')) &&
        (!ask.outgoing || fact.outgoing);
  };
}

// Routing and evidence checks must agree on exactly what the user asked.
_Check? _questionCheck(String input, {bool recallRequested = false}) {
  if (_leaveAlone.hasMatch(input)) return null;
  final question = input
      .replaceFirst(_recall, '')
      .replaceFirst(_trimEnd, '')
      .toLowerCase();
  final preference = _preferenceCheck(question);
  if (preference != null) return preference;
  final call = _callCheck(question);
  if (call != null) return call;
  final query = question.replaceFirst(_self, '');
  final put = _putQuestion.firstMatch(query);
  final String canonical;
  if (put != null) {
    final subject = put[1]!.trim();
    if (RegExp(r'(?:想|可以|适合|能不能|该|需要|打算)$|明天|[，,。？?]').hasMatch(subject)) {
      return null;
    }
    canonical = '$subject放在哪里';
  } else {
    if (!recallRequested && !_recall.hasMatch(input)) return null;
    canonical = query;
  }
  final slot = _slot.firstMatch(canonical);
  if (slot == null) return null;
  if (_uncertain.hasMatch(slot[1]!)) return (_) => false;
  return (text) => _supports(slot, text);
}

bool _supports(RegExpMatch slot, String text) {
  final statement = text.trim().toLowerCase().replaceFirst(_self, '');
  if (_uncertain.hasMatch(statement)) return false;
  final relation = slot[2]!;
  final subject = slot[1]!;
  if (!statement.startsWith(subject)) return false;
  final rest = statement.substring(subject.length);
  final verb = relation == '放在'
      ? _storedAt.matchAsPrefix(rest)?.group(0)
      : relation;
  if (verb == null || !rest.startsWith(verb)) return false;
  final value = rest.substring(verb.length).replaceFirst(_trimEnd, '');
  if (value.isEmpty || RegExp(r'[,，。;；\n]|^(?:没|不|哪|无|还没)').hasMatch(value)) {
    return false;
  }
  return switch (slot[3]) {
    '哪里' || '哪儿' || '什么地方' =>
      _place.hasMatch(relation) &&
          !RegExp(
            r'^(?:了|过|着|周[一二三四五六日末]|星期|今天|明天|昨天|早上|晚上|上午|下午)|的时候|之前|之后',
          ).hasMatch(value) &&
          !_clock.hasMatch(value),
    '几点' => _clock.hasMatch(value) && _number.hasMatch(value),
    '几号' => RegExp(r'日|号').hasMatch(value) && _number.hasMatch(value),
    '哪天' => _day.hasMatch(value),
    '什么时候' =>
      _day.hasMatch(value) ||
          (_clock.hasMatch(value) && _number.hasMatch(value)),
    '多少钱' => _money.hasMatch(value) && _number.hasMatch(value),
    '多少人' => value.endsWith('人') && _number.hasMatch(value),
    '多久' =>
      RegExp(r'小时|分钟|秒|天|个月|年').hasMatch(value) && _number.hasMatch(value),
    '谁' || '什么名字' =>
      (relation == '叫' || relation == '是') &&
          value.length <= 12 &&
          !_number.hasMatch(value),
    '什么' => !_place.hasMatch(relation),
    _ => false,
  };
}

/// Only pass the authorized, in-scope snapshot for this turn. Recheck
/// store.isCurrent(id, revision) before reusing the result after an await.
/// Set [recallRequested] when the user is already in the recall flow.
MemoryEvidence assessMemoryEvidence(
  String question,
  Iterable<CompanionMemory> candidates, {
  bool recallRequested = false,
}) {
  final input = question.trim();
  if (input.isEmpty || _leaveAlone.hasMatch(input)) return _pass;
  final supports = _questionCheck(input, recallRequested: recallRequested);
  if (supports == null && !recallRequested && !_recall.hasMatch(input)) {
    return _pass;
  }
  if (supports == null) return _missing;
  CompanionMemory? match;
  for (final item in candidates) {
    if (!item.isCurrent || !supports(item.text)) continue;
    if (match != null && match.id != item.id) return _ambiguous;
    match = item;
  }
  return match == null ? _missing : MemoryEvidence._(match: match);
}
