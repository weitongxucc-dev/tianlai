import 'package:flutter_test/flutter_test.dart';

import '../tool/semantic/followup_evidence.dart';

void main() {
  test('补充线索不能替代对原问题的支持', () {
    expect(supportsFollowupLead(original: -0.1, withClue: 4), isFalse);
    expect(supportsFollowupLead(original: 4, withClue: -0.1), isFalse);
    expect(supportsFollowupLead(original: 0.1, withClue: 4), isTrue);
  });

  test('缺少模型分数时，线索无法通过筛选', () {
    expect(supportsFollowupLead(original: null, withClue: 4), isFalse);
    expect(supportsFollowupLead(original: 4, withClue: double.nan), isFalse);
  });
}
