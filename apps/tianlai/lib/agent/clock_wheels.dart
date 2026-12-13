import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/action_sheet.dart';

import '../ui/app_theme.dart';

/// 同一条读数线上的两列。待办和回顾选时分，静默区间选两个整点。
class ClockWheels extends StatelessWidget {
  const ClockWheels({
    super.key,
    required this.first,
    required this.second,
    this.range = false,
    this.prefix = 'due-clock',
    this.onChanged,
  });

  final FixedExtentScrollController first, second;
  final String prefix;
  final bool range;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.tianlai;
    final text = Theme.of(context).textTheme;
    Widget wheel(
      String label,
      FixedExtentScrollController controller,
      int count,
      String id,
    ) => Expanded(
      child: Semantics(
        label: label,
        child: CupertinoPicker.builder(
          key: ValueKey('$prefix-$id'),
          scrollController: controller,
          itemExtent: 62,
          diameterRatio: 2.6,
          squeeze: 1,
          selectionOverlay: null,
          onSelectedItemChanged: (_) => onChanged?.call(),
          childCount: count,
          itemBuilder: (context, i) => Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${i.toString().padLeft(2, '0')}${range ? ':00' : ''}',
                style: numerals(
                  text.headlineLarge!,
                ).copyWith(fontSize: range ? 28 : 36, height: 1),
              ),
            ),
          ),
        ),
      ),
    );
    return Column(
      children: [
        if (range)
          Row(
            children: [
              for (final label in ['开始时间', '结束时间'])
                Expanded(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: text.bodySmall,
                  ),
                ),
            ],
          ),
        SizedBox(
          height: 186,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                height: 62,
                decoration: BoxDecoration(
                  border: Border.symmetric(
                    horizontal: BorderSide(color: colors.accentSoft),
                  ),
                ),
              ),
              Row(
                children: [
                  wheel(
                    range ? '开始时间' : '小时',
                    first,
                    24,
                    range ? 'start' : '24',
                  ),
                  Text(
                    range ? '–' : ':',
                    style: text.titleLarge?.copyWith(color: colors.accentText),
                  ),
                  wheel(
                    range ? '结束时间' : '分钟',
                    second,
                    range ? 24 : 60,
                    range ? 'end' : '60',
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

Future<TimeOfDay?> inputClock(BuildContext context, TimeOfDay selected) =>
    showModalBottomSheet<TimeOfDay>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      builder: (_) => _ClockInput(initial: selected),
    );

class _ClockInput extends StatefulWidget {
  const _ClockInput({required this.initial});
  final TimeOfDay initial;
  @override
  State<_ClockInput> createState() => _ClockInputState();
}

class _ClockInputState extends State<_ClockInput> {
  late final hour = TextEditingController(
    text: widget.initial.hour.toString().padLeft(2, '0'),
  );
  late final minute = TextEditingController(
    text: widget.initial.minute.toString().padLeft(2, '0'),
  );
  final form = GlobalKey<FormState>();

  @override
  void dispose() {
    hour.dispose();
    minute.dispose();
    super.dispose();
  }

  void submit() {
    if (form.currentState!.validate()) {
      Navigator.pop(
        context,
        TimeOfDay(hour: int.parse(hour.text), minute: int.parse(minute.text)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget digits(bool isHour) {
      final controller = isHour ? hour : minute;
      final limit = isHour ? 23 : 59;
      return Expanded(
        child: TextFormField(
          key: Key(isHour ? 'input-hour' : 'input-minute'),
          controller: controller,
          autofocus: isHour,
          selectAllOnFocus: true,
          style: numerals(text.headlineSmall!),
          textAlign: TextAlign.center,
          textInputAction: isHour ? TextInputAction.next : TextInputAction.done,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(2),
          ],
          decoration: InputDecoration(
            labelText: isHour ? '小时' : '分钟',
            errorMaxLines: 2,
          ),
          validator: (value) =>
              (int.tryParse(value ?? '') ?? 99) > limit ? '0–$limit' : null,
          onFieldSubmitted: isHour ? null : (_) => submit(),
        ),
      );
    }

    return ActionSheet(
      title: '输入时间',
      action: TextButton(onPressed: submit, child: const Text('完成')),
      child: Form(
        key: form,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [digits(true), const SizedBox(width: 20), digits(false)],
        ),
      ),
    );
  }
}
