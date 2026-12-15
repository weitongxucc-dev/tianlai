import 'package:tianlai/companion/companion_memory.dart';
import 'package:tianlai/companion/memory_evidence.dart';

enum MemorySourceStatus { unavailable, quoteMismatch, leadOnly, supported }

typedef MemorySourceGrounding = ({
  MemorySourceStatus status,
  String? verifiedQuote,
});

const _unavailable = (
  status: MemorySourceStatus.unavailable,
  verifiedQuote: null,
);
const _quoteMismatch = (
  status: MemorySourceStatus.quoteMismatch,
  verifiedQuote: null,
);
const _leadOnly = (status: MemorySourceStatus.leadOnly, verifiedQuote: null);

const _amount = r'(?:[0-9]+(?:[.．][0-9]+)?|[零〇一二三四五六七八九十百千万两]+)';
const _weekday = r'(?:周|星期|礼拜)[一二三四五六日天]';
const _calendar =
    r'(?:(?:0?[1-9]|1[0-2]|[一二三四五六七八九]|十[一二]?)月)?'
    r'(?:0?[1-9]|[12][0-9]|3[01]|[一二三四五六七八九]|[二三]?十[一二三四五六七八九]?)[日号]';
const _time =
    r'(?:(?:凌晨|早上|上午|中午|下午|傍晚|晚上)?'
    r'(?:(?:[01]?[0-9]|2[0-3]|[零一二三四五六七八九两]|二?十[一二三四五六七八九]?)点'
    r'(?:半|[0-5]?[0-9]分|[零一二三四五六七八九]分|[二三四五]?十[一二三四五六七八九]?分)?'
    r'|(?:[01]?[0-9]|2[0-3])[:：][0-5][0-9]))';
const _durationUnit = r'(?:小时|分钟|秒钟?|天|个?月|年)';
const _endPunctuation = r'[。！!\s]*$';
const _subject = r'^[^，,。；;？！!?\n]+?';

final _askedAttribute = RegExp(r'(多少钱|多久|多少人|几号|哪天|几点|什么时候)[吗呢呀啊了。？?!！\s]*$');
final _statement = {
  '多少钱': RegExp(
    '$_subject(?:花了|是)(?:人民币|[¥￥])?'
    '$_amount(?:元|块)$_endPunctuation',
  ),
  '多久': RegExp(
    '$_subject(?:用了|是)'
    '(?:(?:$_amount|半)$_durationUnit)+$_endPunctuation',
  ),
  '多少人': RegExp(
    '$_subject'
    '是$_amount'
    '人$_endPunctuation',
  ),
  '几号': RegExp('$_subject(?:是|在)$_calendar$_endPunctuation'),
  '哪天': RegExp('$_subject(?:是|在)(?:$_calendar|$_weekday)$_endPunctuation'),
  '几点': RegExp('$_subject(?:是|在)$_time$_endPunctuation'),
  '什么时候': RegExp(
    '$_subject(?:是|在)(?:'
    '$_calendar|$_weekday|$_time)$_endPunctuation',
  ),
};
final _notAnAssertion = RegExp(
  r'估计|预计|估价|预估|预算|打算|暂定|拟定|候选|待定|恐怕|大约|大概|'
  r'可能|据说|听说|没有|不曾|并非|并不是|未到|不到|不足|至少|至多|'
  r'超过|本来|原本|原先|此前|以前|曾经|取消|旧价|原价|报价|上限|下限|'
  r'问了|提到|我猜|我以为|[“”「」]',
);

/// Check a literal quotation against the authorized original at the supplied
/// revision. The currentSource must come from the live record and permission
/// lookup. The caller revalidates it before using a result after an await.
///
/// Supported quotes cover one typed attribute in a complete, standalone
/// original. An intact quote from more complex text remains a reviewable lead.
/// The result authorizes only its literal quote. The caller resolves conflicts
/// among different sources before using any verified quote as an answer.
MemorySourceGrounding assessMemorySource({
  required String question,
  required CompanionMemory memory,
  required MemorySource? currentSource,
  required String original,
  required String quote,
}) {
  if (!memory.isCurrent ||
      currentSource == null ||
      currentSource != memory.source) {
    return _unavailable;
  }
  if (quote.trim().isEmpty || !original.contains(quote)) return _quoteMismatch;
  final attribute = _askedAttribute.firstMatch(question)?[1];
  final statement = original.trim();
  if (attribute == null ||
      quote.trim() != statement ||
      _notAnAssertion.hasMatch(statement) ||
      !_statement[attribute]!.hasMatch(statement)) {
    return _leadOnly;
  }

  // Use the shared subject-and-relation matcher against the original wording,
  // while retaining the current memory's authorization and revision snapshot.
  final evidence = (
    id: memory.id,
    text: statement,
    source: memory.source,
    usable: memory.usable,
    enabled: memory.enabled,
    revision: memory.revision,
    supersededBy: memory.supersededBy,
    supersededAt: memory.supersededAt,
    expiresAt: memory.expiresAt,
  );
  final verdict = assessMemoryEvidence(question, [
    evidence,
  ], recallRequested: true);
  return verdict.match == null
      ? _leadOnly
      : (status: MemorySourceStatus.supported, verifiedQuote: quote);
}
