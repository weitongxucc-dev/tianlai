import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../records/record.dart';
import '../ui/app_theme.dart';
import '../ui/dialog_actions.dart';
import 'diet_photo_picker.dart';
import 'diet_recognition.dart';
import 'life_models.dart';
import 'life_store.dart';
import 'life_validation.dart';

/// 数值录入面板。
///
/// 校验在面板内完成：越界时留在面板里显示范围说明，用户改完再保存。
/// 返回 null 表示取消；返回的值为 null 的字段表示清除当天那一项。

class WeightEdit {
  const WeightEdit(this.weightKg);
  final double? weightKg;
}

class StepsEdit {
  const StepsEdit(this.steps);
  final int? steps;
}

class BloodPressureEdit {
  const BloodPressureEdit({this.systolic, this.diastolic, this.pulse});
  final int? systolic;
  final int? diastolic;
  final int? pulse;
}

Future<WeightEdit?> showWeightEditor(
  BuildContext context, {
  required DateTime day,
  double? initial,
}) => showModalBottomSheet<WeightEdit>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => _WeightSheet(day: day, initial: initial),
);

Future<StepsEdit?> showStepsEditor(
  BuildContext context, {
  required DateTime day,
  int? initial,
}) => showModalBottomSheet<StepsEdit>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => _StepsSheet(day: day, initial: initial),
);

Future<BloodPressureEdit?> showBloodPressureEditor(
  BuildContext context, {
  required DateTime day,
  LifeBloodPressure? initial,
  bool pulseOnly = false,
}) => showModalBottomSheet<BloodPressureEdit>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => _BloodPressureSheet(
    day: day,
    initial: initial,
    pulseOnly: pulseOnly && initial != null,
  ),
);

/// 饮食录入面板返回的内容；照片已在本机原件目录登记完成。
///
/// [status] 由面板决定：没有菜名是「未识别」，有识别候选是「待确认」，
/// 用户自己写并核对过的是「已确认」。
class DietInput {
  const DietInput({
    required this.eatenAt,
    required this.meal,
    required this.name,
    required this.portion,
    required this.mediaId,
    required this.status,
    this.calories,
  });

  final DateTime eatenAt;
  final DietMeal meal;
  final String name;
  final String portion;
  final int? calories;
  final String? mediaId;
  final DietRecognitionStatus status;
}

Future<DietInput?> showDietComposer(
  BuildContext context, {
  required LifeStore store,
  required DateTime eatenAt,
  LifeDietEntry? editing,
}) => showModalBottomSheet<DietInput>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) =>
      _DietSheet(store: store, eatenAt: eatenAt, editing: editing),
);

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({
    required this.title,
    required this.fields,
    required this.actions,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final List<Widget> fields;
  final Widget actions;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
            ],
            const SizedBox(height: 18),
            ...fields,
            const SizedBox(height: 8),
            actions,
          ],
        ),
      ),
    ),
  );
}

Widget _sheetCancel(BuildContext context) =>
    DialogCancelButton(onPressed: () => Navigator.pop(context));

Widget _metricActions(
  BuildContext context,
  VoidCallback onSave, {
  List<Widget> leading = const [],
}) => OverflowBar(
  alignment: leading.isEmpty
      ? MainAxisAlignment.end
      : MainAxisAlignment.spaceBetween,
  overflowAlignment: OverflowBarAlignment.end,
  spacing: 8,
  overflowSpacing: 8,
  children: [
    ...leading,
    OverflowBar(
      alignment: MainAxisAlignment.end,
      overflowAlignment: OverflowBarAlignment.end,
      spacing: 8,
      overflowSpacing: 8,
      children: [
        _sheetCancel(context),
        FilledButton(onPressed: onSave, child: const Text('保存')),
      ],
    ),
  ],
);

Widget _clearMetric<T>(
  BuildContext context,
  DateTime day,
  String label,
  String detail,
  T cleared,
) => TextButton(
  onPressed: () async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ToolConfirmation(
        title: '清除$label？',
        body: Text('将清除${dateLabel(day)}的$detail。'),
        confirm: '确认清除',
        icon: Icons.delete_outline,
        destructive: true,
      ),
    );
    if (confirmed == true && context.mounted) Navigator.pop(context, cleared);
  },
  child: Text('清除$label'),
);

class _WeightSheet extends StatefulWidget {
  const _WeightSheet({required this.day, this.initial});
  final DateTime day;
  final double? initial;
  @override
  State<_WeightSheet> createState() => _WeightSheetState();
}

class _WeightSheetState extends State<_WeightSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial == null ? '' : widget.initial!.toStringAsFixed(1),
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    try {
      final value = LifeRules.parseWeight(_controller.text);
      if (value == null) {
        setState(() => _error = '请填写体重。');
        return;
      }
      Navigator.pop(context, WeightEdit(value));
    } on RecordConflict catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) => _SheetFrame(
    title: '记录体重',
    subtitle: lifeDayLabel(widget.day),
    fields: [
      TextField(
        key: const Key('life-weight-input'),
        controller: _controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        decoration: InputDecoration(
          labelText: '体重',
          suffixText: 'kg',
          errorText: _error,
        ),
        onSubmitted: (_) => _save(),
      ),
    ],
    actions: _metricActions(
      context,
      _save,
      leading: [
        if (widget.initial case final weight?)
          _clearMetric(
            context,
            widget.day,
            '体重',
            '体重记录（${lifeWeightLabel(weight)}）',
            const WeightEdit(null),
          ),
      ],
    ),
  );
}

class _StepsSheet extends StatefulWidget {
  const _StepsSheet({required this.day, this.initial});
  final DateTime day;
  final int? initial;
  @override
  State<_StepsSheet> createState() => _StepsSheetState();
}

class _StepsSheetState extends State<_StepsSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial?.toString() ?? '',
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    try {
      final value = LifeRules.parseSteps(_controller.text);
      if (value == null) {
        setState(() => _error = '请填写步数。');
        return;
      }
      Navigator.pop(context, StepsEdit(value));
    } on RecordConflict catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) => _SheetFrame(
    title: '记录步数',
    subtitle: lifeDayLabel(widget.day),
    fields: [
      TextField(
        key: const Key('life-steps-input'),
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: '步数',
          suffixText: '步',
          errorText: _error,
        ),
        onSubmitted: (_) => _save(),
      ),
    ],
    actions: _metricActions(
      context,
      _save,
      leading: [
        if (widget.initial case final steps?)
          _clearMetric(
            context,
            widget.day,
            '步数',
            '步数记录（${lifeStepsLabel(steps)}）',
            const StepsEdit(null),
          ),
      ],
    ),
  );
}

class _BloodPressureSheet extends StatefulWidget {
  const _BloodPressureSheet({
    required this.day,
    this.initial,
    required this.pulseOnly,
  });
  final DateTime day;
  final LifeBloodPressure? initial;
  final bool pulseOnly;
  @override
  State<_BloodPressureSheet> createState() => _BloodPressureSheetState();
}

class _BloodPressureSheetState extends State<_BloodPressureSheet> {
  late final TextEditingController _systolic = TextEditingController(
    text: widget.initial?.systolic.toString() ?? '',
  );
  late final TextEditingController _diastolic = TextEditingController(
    text: widget.initial?.diastolic.toString() ?? '',
  );
  late final TextEditingController _pulse = TextEditingController(
    text: widget.initial?.pulse?.toString() ?? '',
  );
  String? _error;

  @override
  void dispose() {
    _systolic.dispose();
    _diastolic.dispose();
    _pulse.dispose();
    super.dispose();
  }

  void _save() {
    try {
      final systolic = LifeRules.parsePressure(_systolic.text, label: '收缩压');
      final diastolic = LifeRules.parsePressure(_diastolic.text, label: '舒张压');
      final pulse = LifeRules.parsePressure(_pulse.text, label: '心率');
      if (widget.pulseOnly && pulse == null) {
        setState(() => _error = '请填写心率。');
        return;
      }
      if (systolic == null || diastolic == null) {
        setState(() => _error = '收缩压和舒张压需要一起填写。');
        return;
      }
      LifeRules.bloodPressure(
        systolic: systolic,
        diastolic: diastolic,
        pulse: pulse,
      );
      Navigator.pop(
        context,
        BloodPressureEdit(
          systolic: systolic,
          diastolic: diastolic,
          pulse: pulse,
        ),
      );
    } on RecordConflict catch (error) {
      setState(() => _error = error.message);
    }
  }

  Widget _pressureFields(BuildContext context) {
    TextField input(
      String key,
      String label,
      TextEditingController controller, {
      bool autofocus = false,
    }) => TextField(
      key: Key(key),
      controller: controller,
      autofocus: autofocus,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(labelText: label, suffixText: 'mmHg'),
      onSubmitted: (_) => _save(),
    );

    final systolic = input(
      'life-systolic-input',
      '收缩压',
      _systolic,
      autofocus: true,
    );
    final diastolic = input('life-diastolic-input', '舒张压', _diastolic);
    final large = MediaQuery.textScalerOf(context).scale(16) > 22;
    return LayoutBuilder(
      builder: (context, constraints) =>
          constraints.maxWidth < (large ? 380 : 260)
          ? Column(children: [systolic, const SizedBox(height: 12), diastolic])
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: systolic),
                const SizedBox(width: 12),
                Expanded(child: diastolic),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) => _SheetFrame(
    title: widget.pulseOnly ? '记录心率' : '记录血压',
    subtitle: lifeDayLabel(widget.day),
    fields: [
      if (widget.pulseOnly)
        Text('同次血压 ${widget.initial!.valueLabel} mmHg')
      else ...[
        _pressureFields(context),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ),
      ],
      const SizedBox(height: 12),
      TextField(
        key: const Key('life-pulse-input'),
        controller: _pulse,
        autofocus: widget.pulseOnly,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: widget.pulseOnly ? '心率' : '心率（可选）',
          suffixText: '次/分',
          errorText: widget.pulseOnly ? _error : null,
        ),
        onSubmitted: (_) => _save(),
      ),
    ],
    actions: _metricActions(
      context,
      _save,
      leading: [
        if (widget.initial case final initial?)
          if (widget.pulseOnly) ...[
            if (initial.pulse case final pulse?)
              _clearMetric(
                context,
                widget.day,
                '心率',
                '心率记录（$pulse 次/分），保留血压',
                BloodPressureEdit(
                  systolic: initial.systolic,
                  diastolic: initial.diastolic,
                ),
              ),
          ] else
            _clearMetric(
              context,
              widget.day,
              '血压',
              '血压记录（${initial.valueLabel} mmHg）${initial.pulse == null ? '' : '和心率（${initial.pulse} 次/分）'}',
              const BloodPressureEdit(),
            ),
      ],
    ),
  );
}

class _DietSheet extends StatefulWidget {
  const _DietSheet({required this.store, required this.eatenAt, this.editing});

  final LifeStore store;
  final DateTime eatenAt;
  final LifeDietEntry? editing;

  @override
  State<_DietSheet> createState() => _DietSheetState();
}

class _DietSheetState extends State<_DietSheet> {
  late final TextEditingController _name = TextEditingController(
    text: widget.editing?.name ?? '',
  );
  late final TextEditingController _portion = TextEditingController(
    text: widget.editing?.portion ?? '',
  );
  late final TextEditingController _calories = TextEditingController(
    text: widget.editing?.calories?.toString() ?? '',
  );
  late DietMeal _meal;
  String? _mediaId;
  String? _photoPath;
  String? _error;
  String? _photoError;
  String? _photoNote;
  String? _recognitionHint;
  DietRecognitionStatus _status = DietRecognitionStatus.unrecognized;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    _meal = widget.editing?.meal ?? DietMeal.guess(widget.eatenAt);
    _mediaId = widget.editing?.media?.id;
    _photoPath = widget.editing?.media?.path;
    _status = widget.editing?.status ?? DietRecognitionStatus.unrecognized;
    if (widget.store.recognition is NotConfiguredDietRecognition) {
      _recognitionHint = NotConfiguredDietRecognition.message;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _portion.dispose();
    _calories.dispose();
    super.dispose();
  }

  /// 系统选择器拒绝、格式不支持、空间不足等都换成一句可操作的说明。
  Future<void> _pickPhoto() async {
    setState(() {
      _picking = true;
      _photoError = null;
      _photoNote = null;
    });
    try {
      final pick = await pickDietPhoto();
      if (!mounted) return;
      setState(() {
        _photoError = pick.error;
        if (pick.note != null) _photoNote = pick.note;
      });
      final picked = pick.photo;
      if (picked == null) return;
      final kept = await widget.store.keepPhoto(picked);
      if (!mounted) return;
      setState(() {
        _mediaId = kept.media.id;
        _photoPath = kept.media.path;
        _photoNote = kept.reused ? '这张照片已经在原件里，直接用了原来那一份。' : null;
      });
      if (_name.text.trim().isNotEmpty) return;
      final outcome = await widget.store.suggestPhoto(
        kept.media.path,
        eatenAt: widget.editing?.eatenAt ?? widget.eatenAt,
      );
      if (!mounted) return;
      final suggestion = outcome.suggestion;
      setState(() {
        _recognitionHint = outcome.message;
        if (suggestion != null) {
          if (_name.text.trim().isEmpty) _name.text = suggestion.name;
          if (_portion.text.trim().isEmpty) _portion.text = suggestion.portion;
          if (_calories.text.trim().isEmpty && suggestion.calories != null) {
            _calories.text = '${suggestion.calories}';
          }
          _status = DietRecognitionStatus.pending;
        }
      });
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _save() {
    if (_picking) return;
    final name = _name.text.trim();
    if (name.isEmpty && _mediaId == null) {
      setState(() => _error = '先写一个菜名，或者放一张照片。');
      return;
    }
    try {
      final calories = LifeRules.parseCalories(_calories.text);
      final status = name.isEmpty
          ? DietRecognitionStatus.unrecognized
          : _status == DietRecognitionStatus.pending
          ? DietRecognitionStatus.pending
          : DietRecognitionStatus.confirmed;
      Navigator.pop(
        context,
        DietInput(
          eatenAt: widget.editing?.eatenAt ?? widget.eatenAt,
          meal: _meal,
          name: name,
          portion: _portion.text.trim(),
          calories: calories,
          mediaId: _mediaId,
          status: status,
        ),
      );
    } on RecordConflict catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).extension<TianlaiThemeTokens>()?.muted;
    return _SheetFrame(
      title: widget.editing == null ? '记录一餐' : '修改饮食记录',
      fields: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_photoPath != null)
              ClipRRect(
                borderRadius: TianlaiRadii.small,
                child: Image.file(
                  File(_photoPath!),
                  width: 72,
                  height: 72,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox(
                    width: 72,
                    height: 72,
                    child: Center(child: Text('照片读取失败')),
                  ),
                ),
              ),
            if (_photoPath != null) const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _picking ? null : _pickPhoto,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: Text(
                  _picking
                      ? '正在打开相机…'
                      : _photoPath == null
                      ? '拍一张或选一张照片'
                      : '更换照片',
                ),
              ),
            ),
          ],
        ),
        if (_photoError != null) ...[
          const SizedBox(height: 8),
          Text(
            _photoError!,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        ],
        if (_photoNote != null) ...[
          const SizedBox(height: 8),
          Text(_photoNote!, style: Theme.of(context).textTheme.bodySmall),
        ],
        const SizedBox(height: 14),
        TextField(
          key: const Key('life-diet-name'),
          controller: _name,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(labelText: '菜名', errorText: _error),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('life-diet-portion'),
          controller: _portion,
          decoration: const InputDecoration(
            labelText: '份量（可选）',
            hintText: '例如一小碗、两片',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('life-diet-calories'),
          controller: _calories,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
            labelText: '估算热量（可选）',
            suffixText: '千卡',
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          children: [
            for (final meal in DietMeal.values)
              ChoiceChip(
                label: Text(meal.label),
                selected: _meal == meal,
                onSelected: (_) => setState(() => _meal = meal),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Text(
              '识别状态：${_status.label}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const Spacer(),
            if (_status == DietRecognitionStatus.pending)
              OutlinedButton.icon(
                onPressed: () => setState(() {
                  _status = DietRecognitionStatus.confirmed;
                }),
                icon: const Icon(Icons.check),
                label: const Text('确认这条'),
              ),
          ],
        ),
        if (_recognitionHint != null) ...[
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, size: 14, color: muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _recognitionHint!,
                  key: const Key('life-diet-recognition-hint'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ],
      ],
      actions: Row(
        children: [
          const Spacer(),
          _sheetCancel(context),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _picking ? null : _save,
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }
}

/// 打开体重面板并写入。返回 null 表示用户取消或写入失败（失败已就地提示）。
Future<LifeMetricWriteResult?> lifeEditWeight(
  BuildContext context,
  LifeStore store,
  DateTime day, {
  double? initial,
}) async {
  final result = await showWeightEditor(context, day: day, initial: initial);
  if (result == null || !context.mounted) return null;
  return _write(context, () => store.saveWeight(day, result.weightKg));
}

/// 打开步数面板并写入。
Future<LifeMetricWriteResult?> lifeEditSteps(
  BuildContext context,
  LifeStore store,
  DateTime day, {
  int? initial,
}) async {
  final result = await showStepsEditor(context, day: day, initial: initial);
  if (result == null || !context.mounted) return null;
  return _write(context, () => store.saveSteps(day, result.steps));
}

/// 打开血压面板并写入。
Future<LifeMetricWriteResult?> lifeEditBloodPressure(
  BuildContext context,
  LifeStore store,
  DateTime day, {
  LifeBloodPressure? initial,
  bool pulseOnly = false,
}) async {
  final result = await showBloodPressureEditor(
    context,
    day: day,
    initial: initial,
    pulseOnly: pulseOnly,
  );
  if (result == null || !context.mounted) return null;
  return _write(
    context,
    () => store.saveBloodPressure(
      day,
      systolic: result.systolic,
      diastolic: result.diastolic,
      pulse: result.pulse,
      expected: initial,
    ),
  );
}

Future<LifeMetricWriteResult?> lifeEditHealthMetric(
  BuildContext context,
  LifeStore store,
  LifeHealthMetric metric,
  LifeDailyMetrics initial,
) => switch (metric) {
  LifeHealthMetric.weight => lifeEditWeight(
    context,
    store,
    initial.day,
    initial: initial.weight?.value,
  ),
  LifeHealthMetric.steps => lifeEditSteps(
    context,
    store,
    initial.day,
    initial: initial.steps?.value,
  ),
  LifeHealthMetric.pressure || LifeHealthMetric.pulse => lifeEditBloodPressure(
    context,
    store,
    initial.day,
    initial: initial.bloodPressure?.value,
    pulseOnly: metric == LifeHealthMetric.pulse,
  ),
};

/// 新增一条饮食记录，照片已在面板内落到本机原件目录。
Future<LifeDietEntry?> lifeAddDiet(
  BuildContext context,
  LifeStore store, {
  required DateTime eatenAt,
}) async {
  final input = await showDietComposer(context, store: store, eatenAt: eatenAt);
  if (input == null) return null;
  try {
    return await store.addDiet(
      eatenAt: input.eatenAt,
      name: input.name,
      portion: input.portion,
      calories: input.calories,
      meal: input.meal,
      mediaId: input.mediaId,
      status: input.status,
    );
  } catch (error) {
    if (context.mounted) showFailure(context, error);
    return null;
  }
}

/// 修改一条饮食记录，只有这次选了不同的照片才更新原件引用。
Future<LifeDietEntry?> lifeEditDiet(
  BuildContext context,
  LifeStore store,
  LifeDietEntry entry,
) async {
  final input = await showDietComposer(
    context,
    store: store,
    eatenAt: entry.eatenAt,
    editing: entry,
  );
  if (input == null) return null;
  try {
    return await store.updateDiet(
      entry.id,
      name: input.name.isEmpty && entry.name.isEmpty ? null : input.name,
      portion: input.portion,
      calories: input.calories,
      clearCalories: input.calories == null,
      meal: input.meal,
      status: input.status,
      replacementMediaId: input.mediaId == entry.media?.id
          ? null
          : input.mediaId,
    );
  } catch (error) {
    if (context.mounted) showFailure(context, error);
    return null;
  }
}

Future<LifeMetricWriteResult?> _write(
  BuildContext context,
  Future<LifeMetricWriteResult> Function() run,
) async {
  try {
    final outcome = await run();
    if (context.mounted && outcome.notice != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(outcome.notice!)));
    }
    return outcome;
  } catch (error) {
    if (context.mounted) showFailure(context, error);
    return null;
  }
}
