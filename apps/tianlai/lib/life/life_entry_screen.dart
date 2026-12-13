import 'package:flutter/material.dart';

import '../records/record.dart';
import '../ui/app_theme.dart';
import '../ui/editor_scaffold.dart';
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
  bool _confirming = false;
  String? _error;

  bool get _changed =>
      _weight.text != (widget.initial.weight?.value.toStringAsFixed(1) ?? '') ||
      _steps.text != (widget.initial.steps?.value.toString() ?? '') ||
      _systolic.text !=
          (widget.initial.bloodPressure?.value.systolic.toString() ?? '') ||
      _diastolic.text !=
          (widget.initial.bloodPressure?.value.diastolic.toString() ?? '') ||
      _meal.text.trim().isNotEmpty;

  Future<bool> _confirmClear(List<String> fields) async {
    _confirming = true;
    try {
      final clear = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: const Text('清除已有指标？'),
          content: Text('保存后将清除当天的${fields.join('、')}。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('清除并保存'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('继续编辑'),
            ),
          ],
        ),
      );
      return clear == true;
    } finally {
      _confirming = false;
    }
  }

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
    if (_saving || _confirming) return;
    FocusScope.of(context).unfocus();
    final invalid = _form.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      final field = invalid.first;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (field.mounted) {
          Scrollable.ensureVisible(field.context, alignment: .3);
        }
      });
      return;
    }
    final weight = LifeRules.parseWeight(_weight.text);
    final steps = LifeRules.parseSteps(_steps.text);
    final pressure = _pressure();
    final removed = [
      if (weight == null && widget.initial.weight != null) '体重',
      if (steps == null && widget.initial.steps != null) '步数',
      if (pressure == null && widget.initial.bloodPressure != null) '血压',
    ];
    if (removed.isNotEmpty && (!await _confirmClear(removed) || !mounted)) {
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      final now = DateTime.now();
      await widget.store.saveDailyEntry(
        initial: widget.initial,
        weight: weight,
        steps: steps,
        pressure: pressure,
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
      if (mounted) {
        _error = error is RecordConflict ? error.message : '未能保存，输入已保留，请重试。';
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 21;
    return TianlaiEditorScaffold(
      title: '今日生活录入',
      changed: _changed,
      errorText: _error,
      saving: _saving,
      onSave: _save,
      body: Form(
        key: _form,
        onChanged: () => setState(() => _error = null),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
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
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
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
              const SizedBox(height: 20),
              Text('今日饮食', style: text.titleMedium),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: TextFormField(
                    key: const ValueKey('life-entry-meal'),
                    controller: _meal,
                    readOnly: _saving,
                    keyboardType: TextInputType.multiline,
                    minLines: 2,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      hintText: '记下这一餐吃了什么',
                      border: InputBorder.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _sourceCard(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sourceCard(BuildContext context) {
    final authorized = _readings
        .where(
          (reading) =>
              reading.source == LifeMetricSource.healthConnect &&
              reading.state.isConnected,
        )
        .map((reading) => reading.kind.label)
        .toSet();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.health_and_safety_outlined),
      title: const Text('Health Connect 同步'),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(authorized.isEmpty ? '手动模式' : '已连接'),
          if (authorized.isNotEmpty) Text('已授权读取${authorized.join('、')}'),
          Text('查看授权与来源', style: TextStyle(color: context.tianlai.signal)),
        ],
      ),
      trailing: const Icon(Icons.chevron_right),
      enabled: !_saving,
      onTap: _openSources,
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
