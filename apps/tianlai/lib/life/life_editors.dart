import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../media/attachment_device.dart';
import '../media/attachment_store.dart';
import '../records/record.dart';
import '../ui/app_theme.dart';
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
}) => showModalBottomSheet<BloodPressureEdit>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => _BloodPressureSheet(day: day, initial: initial),
);

/// 饮食录入面板返回的内容；照片已在本机原件目录登记完成。
class DietInput {
  const DietInput({
    required this.eatenAt,
    required this.meal,
    required this.name,
    required this.portion,
    required this.mediaId,
    this.calories,
  });

  final DateTime eatenAt;
  final DietMeal meal;
  final String name;
  final String portion;
  final int? calories;
  final String? mediaId;
}

Future<DietInput?> showDietComposer(
  BuildContext context, {
  required AttachmentStore attachments,
  required DateTime eatenAt,
  LifeDietEntry? editing,
}) => showModalBottomSheet<DietInput>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) =>
      _DietSheet(attachments: attachments, eatenAt: eatenAt, editing: editing),
);

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({
    required this.title,
    required this.subtitle,
    required this.fields,
    required this.actions,
  });

  final String title;
  final String subtitle;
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
            const SizedBox(height: 4),
            Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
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
        setState(() => _error = '请填写体重，或点「清除今天」。');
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
    subtitle: '${lifeDayLabel(widget.day)} · ${LifeRules.weightRangeText}',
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
    actions: Row(
      children: [
        if (widget.initial != null)
          TextButton(
            onPressed: () => Navigator.pop(context, const WeightEdit(null)),
            child: const Text('清除今天'),
          ),
        const Spacer(),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        const SizedBox(width: 8),
        FilledButton(onPressed: _save, child: const Text('保存')),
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
        setState(() => _error = '请填写步数，或点「清除今天」。');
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
    subtitle: '${lifeDayLabel(widget.day)} · ${LifeRules.stepsRangeText}',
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
    actions: Row(
      children: [
        if (widget.initial != null)
          TextButton(
            onPressed: () => Navigator.pop(context, const StepsEdit(null)),
            child: const Text('清除今天'),
          ),
        const Spacer(),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        const SizedBox(width: 8),
        FilledButton(onPressed: _save, child: const Text('保存')),
      ],
    ),
  );
}

class _BloodPressureSheet extends StatefulWidget {
  const _BloodPressureSheet({required this.day, this.initial});
  final DateTime day;
  final LifeBloodPressure? initial;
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

  @override
  Widget build(BuildContext context) => _SheetFrame(
    title: '记录血压',
    subtitle:
        '${lifeDayLabel(widget.day)} · 收缩压 60–250、舒张压 40–160 mmHg，'
        '收缩压须大于舒张压；心率可选 30–220。',
    fields: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              key: const Key('life-systolic-input'),
              controller: _systolic,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: '收缩压',
                suffixText: 'mmHg',
              ),
              onSubmitted: (_) => _save(),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              key: const Key('life-diastolic-input'),
              controller: _diastolic,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: '舒张压',
                suffixText: 'mmHg',
              ),
              onSubmitted: (_) => _save(),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      TextField(
        key: const Key('life-pulse-input'),
        controller: _pulse,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: '心率（可选）',
          suffixText: '次/分',
          errorText: _error,
        ),
        onSubmitted: (_) => _save(),
      ),
    ],
    actions: Row(
      children: [
        if (widget.initial != null)
          TextButton(
            onPressed: () => Navigator.pop(context, const BloodPressureEdit()),
            child: const Text('清除今天'),
          ),
        const Spacer(),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        const SizedBox(width: 8),
        FilledButton(onPressed: _save, child: const Text('保存')),
      ],
    ),
  );
}

class _DietSheet extends StatefulWidget {
  const _DietSheet({
    required this.attachments,
    required this.eatenAt,
    this.editing,
  });

  final AttachmentStore attachments;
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
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    _meal = widget.editing?.meal ?? DietMeal.guess(widget.eatenAt);
    _mediaId = widget.editing?.media?.id;
    _photoPath = widget.editing?.media?.path;
  }

  @override
  void dispose() {
    _name.dispose();
    _portion.dispose();
    _calories.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    setState(() => _picking = true);
    try {
      final picked = await AttachmentDevice.pick(AttachmentKind.image);
      if (picked == null) return;
      final media = await widget.attachments.registerCopied(
        id: picked.id,
        filePath: picked.path,
        kind: picked.kind,
        mime: picked.mime,
        displayName: picked.displayName,
        width: picked.width,
        height: picked.height,
        durationMs: picked.durationMs,
      );
      if (!mounted) return;
      setState(() {
        _mediaId = media.id;
        _photoPath = media.path;
      });
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '先写一个菜名，照片和份量可以之后再补。');
      return;
    }
    try {
      final calories = LifeRules.parseCalories(_calories.text);
      Navigator.pop(
        context,
        DietInput(
          eatenAt: widget.editing?.eatenAt ?? widget.eatenAt,
          meal: _meal,
          name: name,
          portion: _portion.text.trim(),
          calories: calories,
          mediaId: _mediaId,
        ),
      );
    } on RecordConflict catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) => _SheetFrame(
    title: widget.editing == null ? '记一顿饭' : '修改饮食记录',
    subtitle: '照片留在本机；AI 识别尚未接入，先记下菜名和份量。',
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
                    ? '正在选择照片…'
                    : _photoPath == null
                    ? '拍照或选一张照片'
                    : '更换照片',
              ),
            ),
          ),
        ],
      ),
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
    ],
    actions: Row(
      children: [
        const Spacer(),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        const SizedBox(width: 8),
        FilledButton(onPressed: _save, child: const Text('保存')),
      ],
    ),
  );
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
}) async {
  final result = await showBloodPressureEditor(
    context,
    day: day,
    initial: initial,
  );
  if (result == null || !context.mounted) return null;
  return _write(
    context,
    () => store.saveBloodPressure(
      day,
      systolic: result.systolic,
      diastolic: result.diastolic,
      pulse: result.pulse,
    ),
  );
}

/// 新增一条饮食记录，照片已在面板内落到本机原件目录。
Future<LifeDietEntry?> lifeAddDiet(
  BuildContext context,
  LifeStore store, {
  required DateTime eatenAt,
}) async {
  final input = await showDietComposer(
    context,
    attachments: store.attachments,
    eatenAt: eatenAt,
  );
  if (input == null) return null;
  try {
    return await store.addDiet(
      eatenAt: input.eatenAt,
      name: input.name,
      portion: input.portion,
      calories: input.calories,
      meal: input.meal,
      mediaId: input.mediaId,
    );
  } catch (error) {
    if (context.mounted) showFailure(context, error);
    return null;
  }
}

/// 修改一条饮食记录；照片保留原样，只改菜名、份量、热量和餐次。
Future<LifeDietEntry?> lifeEditDiet(
  BuildContext context,
  LifeStore store,
  LifeDietEntry entry,
) async {
  final input = await showDietComposer(
    context,
    attachments: store.attachments,
    eatenAt: entry.eatenAt,
    editing: entry,
  );
  if (input == null) return null;
  try {
    return await store.updateDiet(
      entry.id,
      name: input.name,
      portion: input.portion,
      calories: input.calories,
      clearCalories: input.calories == null,
      meal: input.meal,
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
