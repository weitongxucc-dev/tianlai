import 'package:flutter/material.dart';

import '../records/record.dart';
import '../ui/app_theme.dart';
import '../ui/editor_scaffold.dart';
import 'life_models.dart';
import 'life_number_wheel.dart';
import 'life_precision_sheet.dart';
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
  late List<LifeSourceReading> _readings = widget.readings;
  late String _weight = widget.initial.weight?.value.toStringAsFixed(1) ?? '';
  late String _steps = widget.initial.steps?.value.toString() ?? '';
  late String _systolic =
      widget.initial.bloodPressure?.value.systolic.toString() ?? '';
  late String _diastolic =
      widget.initial.bloodPressure?.value.diastolic.toString() ?? '';
  final _meal = TextEditingController();
  DateTime get _day => widget.initial.day;
  bool _saving = false;
  bool _confirming = false;
  String? _error;

  bool get _changed =>
      _weight != (widget.initial.weight?.value.toStringAsFixed(1) ?? '') ||
      _steps != (widget.initial.steps?.value.toString() ?? '') ||
      _systolic !=
          (widget.initial.bloodPressure?.value.systolic.toString() ?? '') ||
      _diastolic !=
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
          content: Text('保存后将清除${dateLabel(_day)}的${fields.join('、')}。'),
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
    _meal.dispose();
    super.dispose();
  }

  Future<void> _openSources() async {
    _group.stop();
    await widget.onOpenSources();
    if (!mounted) return;
    try {
      final readings = await widget.store.readings(_day);
      if (mounted) setState(() => _readings = readings);
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _save() async {
    if (_saving || _confirming) return;
    _group.stop();
    FocusScope.of(context).unfocus();
    double? weight;
    int? steps;
    LifeBloodPressure? pressure;
    var field = LifeMetricKind.weight;
    try {
      weight = LifeRules.parseWeight(_weight);
      field = LifeMetricKind.steps;
      steps = LifeRules.parseSteps(_steps);
      field = LifeMetricKind.bloodPressure;
      pressure = parseLifePressure(_systolic, _diastolic);
    } on RecordConflict catch (error) {
      setState(() {
        _kind = field;
        _error = error.message;
      });
      return;
    }
    final removed = [
      if (weight == null && widget.initial.weight != null) '体重',
      if (steps == null && widget.initial.steps != null) '步数',
      if (pressure == null && widget.initial.bloodPressure != null) '血压',
      if (pressure == null && widget.initial.bloodPressure?.value.pulse != null)
        '心率',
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

  final _group = LifeWheelGroup();
  LifeMetricKind _kind = LifeMetricKind.weight;
  int _revision = 0;

  LifeInput _input(LifeMetricKind kind) => switch (kind) {
    LifeMetricKind.weight => (first: _weight, second: ''),
    LifeMetricKind.steps => (first: _steps, second: ''),
    LifeMetricKind.bloodPressure => (first: _systolic, second: _diastolic),
  };

  void _select(LifeMetricKind kind) {
    _group.stop();
    FocusScope.of(context).unfocus();
    setState(() => _kind = kind);
  }

  Future<void> _edit() async {
    _group.stop();
    FocusScope.of(context).unfocus();
    final result = await showModalBottomSheet<LifeInput>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => LifePrecisionSheet(kind: _kind, initial: _input(_kind)),
    );
    if (result == null || !mounted) return;
    setState(() {
      switch (_kind) {
        case LifeMetricKind.weight:
          _weight = result.first;
        case LifeMetricKind.steps:
          _steps = result.first;
        case LifeMetricKind.bloodPressure:
          _systolic = result.first;
          _diastolic = result.second;
      }
      _revision++;
      _error = null;
    });
  }

  String _summary(LifeMetricKind kind) {
    final value = _input(kind);
    if (value.first.isEmpty && value.second.isEmpty) return '待记录';
    return switch (kind) {
      LifeMetricKind.weight => '${value.first} kg',
      LifeMetricKind.steps => lifeStepsLabel(int.parse(value.first)),
      LifeMetricKind.bloodPressure =>
        '${value.first.isEmpty ? '—' : value.first} / ${value.second.isEmpty ? '—' : value.second}',
    };
  }

  String? get _source {
    final initial = widget.initial;
    final current = _input(_kind);
    if (current.first.isEmpty && current.second.isEmpty) return null;
    final source = switch (_kind) {
      LifeMetricKind.weight
          when initial.weight?.value.toStringAsFixed(1) == current.first =>
        initial.weight?.source,
      LifeMetricKind.steps
          when initial.steps?.value.toString() == current.first =>
        initial.steps?.source,
      LifeMetricKind.bloodPressure
          when initial.bloodPressure?.value.systolic.toString() ==
                  current.first &&
              initial.bloodPressure?.value.diastolic.toString() ==
                  current.second =>
        initial.bloodPressure?.source,
      _ => LifeMetricSource.manual,
    };
    return source?.label;
  }

  Widget _tabs(bool large, Color accent) {
    final text = Theme.of(context).textTheme;
    Widget tab(LifeMetricKind kind) {
      final selected = _kind == kind;
      final color = selected ? accent : context.tianlai.muted;
      final icon = switch (kind) {
        LifeMetricKind.weight => Icons.monitor_weight_outlined,
        LifeMetricKind.steps => Icons.directions_walk_rounded,
        LifeMetricKind.bloodPressure => Icons.monitor_heart_outlined,
      };
      final title = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 4),
          Text(kind.label, style: text.bodyMedium?.copyWith(color: color)),
        ],
      );
      final value = Text(
        _summary(kind),
        style: text.labelLarge?.copyWith(color: color),
        textAlign: TextAlign.center,
      );
      return Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          key: ValueKey('metric-tab-${kind.name}'),
          onTap: () => _select(kind),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: large
                ? Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    children: [
                      title,
                      value,
                      if (selected) Icon(Icons.check, size: 20, color: accent),
                    ],
                  )
                : Column(
                    children: [
                      title,
                      const SizedBox(height: 4),
                      value,
                      const SizedBox(height: 7),
                      Container(
                        width: 25,
                        height: 2,
                        color: selected ? accent : Colors.transparent,
                      ),
                    ],
                  ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: LifeMetricKind.values.map(tab).toList(),
            )
          : Row(
              children: [
                for (final kind in LifeMetricKind.values)
                  Expanded(child: tab(kind)),
              ],
            ),
    );
  }

  Widget _rollers(Color accent) {
    final steps = int.tryParse(_steps) ?? 0;
    final weight = double.tryParse(_weight);
    final upper = int.tryParse(_systolic);
    final lower = int.tryParse(_diastolic);
    final pressure = _kind == LifeMetricKind.bloodPressure;
    Widget dial(
      String id,
      String label,
      int value,
      int min,
      int max,
      ValueChanged<int> change, {
      bool cyclic = false,
      bool tenths = false,
      bool leadingZero = false,
      bool placeholder = false,
    }) => LifeNumberWheel(
      key: ValueKey('wheel-$id'),
      group: _group,
      label: label,
      value: value,
      min: min,
      max: max,
      unit: _kind.unit,
      cyclic: cyclic,
      tenths: tenths,
      leadingZero: leadingZero,
      placeholder: placeholder,
      onEdit: _edit,
      onChanged: (n) {
        if (_saving || _confirming) return;
        setState(() {
          change(n);
          _error = null;
        });
      },
    );
    Widget digit(String name, int factor) {
      final thousands = factor == 1000;
      final current = thousands ? steps ~/ 1000 : (steps ~/ factor) % 10;
      return Expanded(
        flex: thousands ? 3 : 2,
        child: dial(
          'steps-$factor',
          name,
          current,
          0,
          thousands ? LifeRules.stepsMax ~/ 1000 : 9,
          (value) {
            // Another column may have moved during this frame.
            final total = int.tryParse(_steps) ?? 0;
            final old = thousands ? total ~/ 1000 : (total ~/ factor) % 10;
            _steps = (total + (value - old) * factor).toString();
          },
          cyclic: !thousands,
          leadingZero: factor > 1 && steps < factor,
          placeholder: _steps.isEmpty,
        ),
      );
    }

    final text = Theme.of(context).textTheme;
    final columns = switch (_kind) {
      LifeMetricKind.weight => [
        Expanded(
          child: dial(
            'weight',
            '体重',
            ((weight ?? 65) * 10).round(),
            (LifeRules.weightMin * 10).round(),
            (LifeRules.weightMax * 10).round(),
            (v) => _weight = (v / 10).toStringAsFixed(1),
            tenths: true,
            placeholder: weight == null,
          ),
        ),
      ],
      LifeMetricKind.steps => [
        digit('千步组', 1000),
        SizedBox(
          width: 12,
          child: Text(steps >= 1000 ? ',' : '', style: text.headlineLarge),
        ),
        digit('百位', 100),
        digit('十位', 10),
        digit('个位', 1),
      ],
      LifeMetricKind.bloodPressure => [
        Expanded(
          child: dial(
            'systolic',
            '收缩压',
            upper ?? 120,
            LifeRules.systolicMin,
            LifeRules.systolicMax,
            (v) => _systolic = '$v',
            placeholder: upper == null,
          ),
        ),
        SizedBox(
          width: 24,
          child: Center(child: Text('/', style: text.headlineLarge)),
        ),
        Expanded(
          child: dial(
            'diastolic',
            '舒张压',
            lower ?? 80,
            LifeRules.diastolicMin,
            LifeRules.diastolicMax,
            (v) => _diastolic = '$v',
            placeholder: lower == null,
          ),
        ),
      ],
    };
    return Column(
      children: [
        if (pressure)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 38),
            child: Row(
              children: [
                for (final name in ['收缩压', '舒张压'])
                  Expanded(
                    child: Text(
                      name,
                      style: text.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ),
              ],
            ),
          ),
        SizedBox(
          height: 216,
          child: Row(
            children: [
              _Ticks(accent),
              Expanded(
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (rect) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.transparent,
                      Colors.white,
                      Colors.white,
                      Colors.transparent,
                      Colors.transparent,
                    ],
                    stops: [0, .07, .24, .76, .93, 1],
                  ).createShader(rect),
                  child: KeyedSubtree(
                    key: ValueKey((_kind, _revision)),
                    child: Row(children: columns),
                  ),
                ),
              ),
              _Ticks(accent, reverse: true),
            ],
          ),
        ),
        Text(_kind.unit, style: text.bodyMedium?.copyWith(color: accent)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final large =
        MediaQuery.textScalerOf(context).scale(16) > 21 ||
        MediaQuery.sizeOf(context).width < 310;
    final (scene, accent) = switch (_kind) {
      LifeMetricKind.weight => ('lake', TianlaiLifeColors.lake),
      LifeMetricKind.steps => ('path', TianlaiLifeColors.path),
      LifeMetricKind.bloodPressure => ('dusk', TianlaiLifeColors.dusk),
    };
    final pending =
        _source == null ||
        (_kind == LifeMetricKind.bloodPressure &&
            (_systolic.isEmpty || _diastolic.isEmpty));
    final hint = pending ? '起始刻度 · 滑动后才记录' : '${_source!} · 上下滑动';
    return TianlaiEditorScaffold(
      title: '今日生活录入',
      changed: _changed,
      errorText: _error,
      saving: _saving,
      onSave: _save,
      body: IgnorePointer(
        ignoring: _saving,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Stack(
                children: [
                  if (!large)
                    Positioned.fill(
                      child: ShaderMask(
                        blendMode: BlendMode.dstIn,
                        shaderCallback: (rect) => const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Colors.white,
                            Colors.white,
                            Colors.transparent,
                          ],
                          stops: [0, .16, .76, 1],
                        ).createShader(rect),
                        child: Image.asset(
                          'assets/visuals/life-$scene.webp',
                          fit: BoxFit.cover,
                          excludeFromSemantics: true,
                          gaplessPlayback: true,
                        ),
                      ),
                    ),
                  Container(
                    constraints: BoxConstraints(minHeight: large ? 0 : 190),
                    padding: const EdgeInsets.fromLTRB(24, 8, 20, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_day.month} 月 ${_day.day} 日',
                          style: text.headlineLarge,
                        ),
                        Text(
                          '星期${"一二三四五六日"[_day.weekday - 1]} · ${_day.year}',
                          style: text.labelLarge,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              _tabs(large, accent),
              _rollers(accent),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(hint, style: text.bodySmall),
                  TextButton.icon(
                    key: const ValueKey('precise-input'),
                    onPressed: _edit,
                    icon: const Icon(Icons.keyboard_alt_outlined, size: 18),
                    label: const Text('精确输入'),
                    style: TextButton.styleFrom(foregroundColor: accent),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Divider(),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        children: [
                          Image.asset(
                            TianlaiVisualAssets.objectHealthDiet,
                            width: 50,
                            height: 50,
                            excludeFromSemantics: true,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              key: const ValueKey('life-entry-meal'),
                              controller: _meal,
                              keyboardType: TextInputType.multiline,
                              maxLines: 5,
                              minLines: 1,
                              onChanged: (_) => setState(() => _error = null),
                              decoration: const InputDecoration(
                                labelText: '今日饮食',
                                floatingLabelBehavior:
                                    FloatingLabelBehavior.always,
                                hintText: '记下这一餐吃了什么',
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                suffixIcon: Icon(Icons.edit_outlined, size: 18),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(),
                    _sourceCard(context),
                  ],
                ),
              ),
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
      title: const Text('健康数据'),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(authorized.isEmpty ? '手动模式' : '已连接'),
          if (authorized.isNotEmpty) Text('已授权读取${authorized.join('、')}'),
          Text('查看读取范围', style: TextStyle(color: context.tianlai.signal)),
        ],
      ),
      trailing: const Icon(Icons.chevron_right),
      enabled: !_saving,
      onTap: _openSources,
    );
  }
}

class _Ticks extends StatelessWidget {
  const _Ticks(this.color, {this.reverse = false});
  final Color color;
  final bool reverse;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 38,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        crossAxisAlignment: reverse
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          for (int i = -7; i <= 7; i++)
            Container(
              height: i == 0 ? 2 : 1,
              width: i == 0
                  ? 22
                  : i % 3 == 0
                  ? 14
                  : 7,
              color: i == 0
                  ? color
                  : color.withValues(alpha: i % 3 == 0 ? .42 : .20),
            ),
        ],
      ),
    ),
  );
}
