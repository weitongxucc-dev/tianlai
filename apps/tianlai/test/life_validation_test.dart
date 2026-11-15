import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/life/life_models.dart';
import 'package:tianlai/life/life_validation.dart';
import 'package:tianlai/records/record.dart';

void main() {
  group('体重', () {
    test('20–300 kg 之间、最多一位小数', () {
      expect(LifeRules.weight(68.4), 68.4);
      expect(LifeRules.weight(20), 20);
      expect(LifeRules.weight(300), 300);
    });

    test('越界或缺一位小数都拒绝并说明范围', () {
      expect(
        () => LifeRules.weight(19.9),
        throwsA(
          isA<RecordConflict>().having(
            (error) => error.message,
            'message',
            contains('20–300'),
          ),
        ),
      );
      expect(() => LifeRules.weight(300.1), throwsA(isA<RecordConflict>()));
      expect(
        () => LifeRules.weight(68.45),
        throwsA(
          isA<RecordConflict>().having(
            (error) => error.message,
            'message',
            contains('一位小数'),
          ),
        ),
      );
      expect(
        () => LifeRules.weight(double.nan),
        throwsA(isA<RecordConflict>()),
      );
    });

    test('输入解析区分留空与非法内容', () {
      expect(LifeRules.parseWeight(''), isNull);
      expect(LifeRules.parseWeight(' 68.4 '), 68.4);
      expect(
        () => LifeRules.parseWeight('六十八'),
        throwsA(isA<RecordConflict>()),
      );
      expect(
        () => LifeRules.parseWeight('abc'),
        throwsA(isA<RecordConflict>()),
      );
    });
  });

  group('步数', () {
    test('0–100000 的整数', () {
      expect(LifeRules.steps(0), 0);
      expect(LifeRules.steps(7200), 7200);
      expect(LifeRules.steps(100000), 100000);
    });

    test('越界与非整数拒绝', () {
      expect(
        () => LifeRules.steps(-1),
        throwsA(
          isA<RecordConflict>().having(
            (error) => error.message,
            'message',
            contains('0–100000'),
          ),
        ),
      );
      expect(() => LifeRules.steps(100001), throwsA(isA<RecordConflict>()));
      expect(
        () => LifeRules.parseSteps('7200.5'),
        throwsA(isA<RecordConflict>()),
      );
      expect(LifeRules.parseSteps(''), isNull);
    });
  });

  group('血压', () {
    test('收缩压 60–250、舒张压 40–160，心率可选 30–220', () {
      expect(LifeRules.bloodPressure(systolic: 120, diastolic: 80), (
        systolic: 120,
        diastolic: 80,
        pulse: null,
      ));
      expect(LifeRules.bloodPressure(systolic: 60, diastolic: 40, pulse: 30), (
        systolic: 60,
        diastolic: 40,
        pulse: 30,
      ));
      expect(
        LifeRules.bloodPressure(systolic: 250, diastolic: 160, pulse: 220),
        (systolic: 250, diastolic: 160, pulse: 220),
      );
    });

    test('收缩压必须大于舒张压', () {
      expect(
        () => LifeRules.bloodPressure(systolic: 80, diastolic: 80),
        throwsA(
          isA<RecordConflict>().having(
            (error) => error.message,
            'message',
            contains('收缩压必须大于舒张压'),
          ),
        ),
      );
      expect(
        () => LifeRules.bloodPressure(systolic: 70, diastolic: 90),
        throwsA(isA<RecordConflict>()),
      );
    });

    test('越界拒绝并说明各项范围', () {
      expect(
        () => LifeRules.bloodPressure(systolic: 59, diastolic: 40),
        throwsA(
          isA<RecordConflict>().having(
            (error) => error.message,
            'message',
            contains('60–250'),
          ),
        ),
      );
      expect(
        () => LifeRules.bloodPressure(systolic: 251, diastolic: 40),
        throwsA(isA<RecordConflict>()),
      );
      expect(
        () => LifeRules.bloodPressure(systolic: 120, diastolic: 39),
        throwsA(
          isA<RecordConflict>().having(
            (error) => error.message,
            'message',
            contains('40–160'),
          ),
        ),
      );
      expect(
        () => LifeRules.bloodPressure(systolic: 120, diastolic: 161),
        throwsA(isA<RecordConflict>()),
      );
      expect(
        () => LifeRules.bloodPressure(systolic: 120, diastolic: 80, pulse: 29),
        throwsA(
          isA<RecordConflict>().having(
            (error) => error.message,
            'message',
            contains('30–220'),
          ),
        ),
      );
      expect(
        () => LifeRules.bloodPressure(systolic: 120, diastolic: 80, pulse: 221),
        throwsA(isA<RecordConflict>()),
      );
    });
  });

  group('可选热量', () {
    test('0–10000 千卡，留空允许', () {
      expect(LifeRules.calories(null), isNull);
      expect(LifeRules.calories(0), 0);
      expect(LifeRules.calories(520), 520);
      expect(LifeRules.calories(10000), 10000);
      expect(() => LifeRules.calories(-1), throwsA(isA<RecordConflict>()));
      expect(() => LifeRules.calories(10001), throwsA(isA<RecordConflict>()));
    });
  });

  group('来源标记', () {
    test('四种来源都有中文标注，自动来源可识别', () {
      expect(LifeMetricSource.manual.label, '手动');
      expect(LifeMetricSource.healthConnect.label, '自动（Health Connect）');
      expect(LifeMetricSource.bluetoothScale.label, '自动（蓝牙秤）');
      expect(LifeMetricSource.aiRecognition.label, 'AI 识别');
      expect(LifeMetricSource.healthConnect.isAutomatic, isTrue);
      expect(LifeMetricSource.manual.isAutomatic, isFalse);
      expect(
        LifeMetricSource.tryParse('bluetoothScale'),
        LifeMetricSource.bluetoothScale,
      );
      expect(LifeMetricSource.tryParse('unknown'), isNull);
    });
  });
}
