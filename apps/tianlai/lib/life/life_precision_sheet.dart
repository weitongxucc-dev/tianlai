import 'package:flutter/material.dart';
import '../records/record.dart';
import '../ui/app_theme.dart';
import 'life_models.dart';
import 'life_validation.dart';

typedef LifeInput = ({String first, String second});

LifeBloodPressure? parseLifePressure(String high, String low) {
  final systolic = LifeRules.parsePressure(high, label: '收缩压');
  final diastolic = LifeRules.parsePressure(low, label: '舒张压');
  if (systolic == null && diastolic == null) return null;
  if (systolic == null || diastolic == null) {
    throw const RecordConflict('收缩压和舒张压需要一起填写。');
  }
  LifeRules.bloodPressure(systolic: systolic, diastolic: diastolic);
  return LifeBloodPressure(systolic: systolic, diastolic: diastolic);
}

class LifePrecisionSheet extends StatefulWidget {
  const LifePrecisionSheet({
    super.key,
    required this.kind,
    required this.initial,
  });
  final LifeMetricKind kind;
  final LifeInput initial;
  @override
  State<LifePrecisionSheet> createState() => _LifePrecisionSheetState();
}

class _LifePrecisionSheetState extends State<LifePrecisionSheet> {
  late final first = TextEditingController(text: widget.initial.first);
  late final second = TextEditingController(text: widget.initial.second);
  String? error;

  @override
  void dispose() {
    first.dispose();
    second.dispose();
    super.dispose();
  }

  void _accept() {
    try {
      final LifeInput input = switch (widget.kind) {
        LifeMetricKind.weight => (
          first: LifeRules.parseWeight(first.text)?.toStringAsFixed(1) ?? '',
          second: '',
        ),
        LifeMetricKind.steps => (
          first: LifeRules.parseSteps(first.text)?.toString() ?? '',
          second: '',
        ),
        LifeMetricKind.bloodPressure => _pressure(),
      };
      Navigator.pop(context, input);
    } on RecordConflict catch (conflict) {
      setState(() => error = conflict.message);
    }
  }

  LifeInput _pressure() {
    final p = parseLifePressure(first.text, second.text);
    return (
      first: p?.systolic.toString() ?? '',
      second: p?.diastolic.toString() ?? '',
    );
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final pressure = kind == LifeMetricKind.bloodPressure;
    final text = Theme.of(context).textTheme;
    Widget field(String id, String label, TextEditingController controller) =>
        TextField(
          key: ValueKey('life-entry-$id'),
          controller: controller,
          autofocus: controller == first,
          keyboardType: TextInputType.numberWithOptions(
            decimal: kind == LifeMetricKind.weight,
          ),
          textInputAction: pressure && controller == first
              ? TextInputAction.next
              : TextInputAction.done,
          onSubmitted: pressure && controller == first
              ? null
              : (_) => _accept(),
          style: numerals(text.headlineLarge!),
          decoration: InputDecoration(
            labelText: label,
            labelStyle: text.bodyMedium,
            suffixText: kind.unit,
            suffixIcon: IconButton(
              tooltip: '清空$label',
              icon: const Icon(Icons.close),
              onPressed: () {
                controller.clear();
                setState(() => error = null);
              },
            ),
          ),
          onChanged: (_) {
            if (error != null) setState(() => error = null);
          },
        );
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  Expanded(
                    child: Text(
                      kind.label,
                      style: text.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  TextButton(onPressed: _accept, child: const Text('完成')),
                ],
              ),
              if (pressure) ...[
                field('systolic', '收缩压', first),
                field('diastolic', '舒张压', second),
              ] else
                field(kind.name, kind.label, first),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error!,
                    style: text.bodyMedium?.copyWith(
                      color: context.tianlai.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
