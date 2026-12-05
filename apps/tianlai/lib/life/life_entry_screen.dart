import 'package:flutter/material.dart';

import '../records/record.dart';
import '../ui/app_theme.dart';
import 'blue_hour.dart';
import 'life_models.dart';
import 'life_sources.dart';
import 'life_store.dart';
import 'life_validation.dart';

class LifeEntryScreen extends StatefulWidget {
  const LifeEntryScreen({
    super.key,
    required this.store,
    required this.initial,
    required this.readings,
    required this.onOpenSources,
  });

  final LifeStore store;
  final LifeDailyMetrics initial;
  final List<LifeSourceReading> readings;
  final Future<void> Function() onOpenSources;

  @override
  State<LifeEntryScreen> createState() => _LifeEntryScreenState();
}

class _LifeEntryScreenState extends State<LifeEntryScreen> {
  final _form = GlobalKey<FormState>();
  late List<LifeSourceReading> _readings = widget.readings;
  late final _weight = TextEditingController(
    text: widget.initial.weight?.value.toStringAsFixed(1),
  );
  late final _steps = TextEditingController(
    text: widget.initial.steps?.value.toString(),
  );
  late final _systolic = TextEditingController(
    text: widget.initial.bloodPressure?.value.systolic.toString(),
  );
  late final _diastolic = TextEditingController(
    text: widget.initial.bloodPressure?.value.diastolic.toString(),
  );
  final _meal = TextEditingController();
  DateTime get _day => widget.initial.day;
  bool _saving = false;

  @override
  void dispose() {
    for (final controller in [_weight, _steps, _systolic, _diastolic, _meal]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _openSources() async {
    await widget.onOpenSources();
    if (!mounted) return;
    try {
      final readings = await widget.store.readings(_day);
      if (mounted) setState(() => _readings = readings);
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  LifeBloodPressure? _pressure() {
    final systolic = LifeRules.parsePressure(_systolic.text, label: '收缩压');
    final diastolic = LifeRules.parsePressure(_diastolic.text, label: '舒张压');
    if (systolic == null && diastolic == null) return null;
    if (systolic == null || diastolic == null) {
      throw const RecordConflict('收缩压和舒张压需要一起填写。');
    }
    LifeRules.bloodPressure(systolic: systolic, diastolic: diastolic);
    return LifeBloodPressure(systolic: systolic, diastolic: diastolic);
  }

  String? _validate(Object? Function() parse) {
    try {
      parse();
      return null;
    } on RecordConflict catch (error) {
      return error.message;
    }
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      final now = DateTime.now();
      await widget.store.saveDailyEntry(
        initial: widget.initial,
        weight: LifeRules.parseWeight(_weight.text),
        steps: LifeRules.parseSteps(_steps.text),
        pressure: _pressure(),
        meal: _meal.text,
        eatenAt: DateTime(
          _day.year,
          _day.month,
          _day.day,
          now.hour,
          now.minute,
          now.second,
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 21;
    return lifeBlueHourPage(
      context,
      PopScope(
        canPop: !_saving,
        child: Scaffold(
          appBar: AppBar(
            toolbarHeight: largeText ? 96 : 64,
            titleSpacing: 4,
            title: Text('今日生活录入', style: text.titleLarge, maxLines: 2),
            actions: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 16),
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? '保存中' : '保存'),
                ),
              ),
            ],
          ),
          body: Form(
            key: _form,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _sourceCard(context),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              Text('身体指标', style: text.titleMedium),
                              Text(
                                '${_day.year}.${_day.month.toString().padLeft(2, '0')}.${_day.day.toString().padLeft(2, '0')}',
                                style: numerals(text.bodySmall!),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          _numberField(
                            'weight',
                            '体重 (kg)',
                            _weight,
                            decimal: true,
                            validate: () => LifeRules.parseWeight(_weight.text),
                          ),
                          const SizedBox(height: 12),
                          _numberField(
                            'steps',
                            '今日步数 (步)',
                            _steps,
                            validate: () => LifeRules.parseSteps(_steps.text),
                          ),
                          const SizedBox(height: 12),
                          Text('血压 (mmHg)', style: text.labelLarge),
                          const SizedBox(height: 4),
                          _pressureFields(largeText),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: TextFormField(
                        key: const ValueKey('life-entry-meal'),
                        controller: _meal,
                        readOnly: _saving,
                        keyboardType: TextInputType.multiline,
                        minLines: 3,
                        maxLines: 5,
                        decoration: _fieldDecoration('今日饮食').copyWith(
                          hintText: '记下这一餐吃了什么',
                          alignLabelWithHint: true,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sourceCard(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tokens = context.tianlai;
    final authorized = _readings
        .where(
          (reading) =>
              reading.source == LifeMetricSource.healthConnect &&
              reading.state.isConnected,
        )
        .map((reading) => reading.kind.label)
        .toSet();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text('Health Connect 同步', style: text.labelLarge),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: tokens.signalSoft,
                    borderRadius: TianlaiRadii.control,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Text(
                      authorized.isEmpty ? '手动模式' : '已连接',
                      style: text.bodySmall?.copyWith(color: tokens.signal),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              authorized.isEmpty
                  ? '可以手动录入体重、步数、血压和饮食。'
                  : '已授权读取${authorized.join('、')}，仍可手动录入。',
              style: text.bodySmall,
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _saving ? null : _openSources,
              child: const Text('查看授权与来源'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pressureFields(bool largeText) => LayoutBuilder(
    builder: (context, box) {
      final systolic = _numberField('systolic', '收缩压', _systolic);
      final diastolic = _numberField(
        'diastolic',
        '舒张压',
        _diastolic,
        validate: _pressure,
      );
      if (largeText || box.maxWidth < 240) {
        return Column(
          children: [systolic, const SizedBox(height: 8), diastolic],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: systolic),
          const SizedBox(width: 16),
          Expanded(child: diastolic),
        ],
      );
    },
  );

  Widget _numberField(
    String id,
    String label,
    TextEditingController controller, {
    bool decimal = false,
    Object? Function()? validate,
  }) {
    final text = Theme.of(context).textTheme;
    return TextFormField(
      key: ValueKey('life-entry-$id'),
      controller: controller,
      readOnly: _saving,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      textInputAction: TextInputAction.next,
      style: numerals(text.bodyMedium!),
      validator: validate == null ? null : (_) => _validate(validate),
      decoration: _fieldDecoration(label),
    );
  }

  InputDecoration _fieldDecoration(String label) {
    final tokens = context.tianlai;
    final error = Theme.of(context).colorScheme.error;
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: TianlaiRadii.small,
      borderSide: BorderSide(color: color),
    );
    return InputDecoration(
      labelText: label,
      filled: true,
      fillColor: tokens.surfaceSunken,
      errorMaxLines: 4,
      constraints: const BoxConstraints(minHeight: 48),
      contentPadding: const EdgeInsets.all(12),
      enabledBorder: border(tokens.line),
      focusedBorder: border(tokens.ink),
      errorBorder: border(error),
      focusedErrorBorder: border(error),
    );
  }
}
