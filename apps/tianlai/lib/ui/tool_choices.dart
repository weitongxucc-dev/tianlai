import 'package:flutter/material.dart';

import 'app_theme.dart';

/// 两个互斥的视图共用一条基线。带状态的标题也能在大字下折行。
class ToolChoices extends StatelessWidget {
  const ToolChoices({
    super.key,
    required this.first,
    required this.second,
    required this.secondSelected,
    required this.onSelect,
    this.firstHint,
    this.secondHint,
  });
  final String first, second;
  final String? firstHint, secondHint;
  final bool secondSelected;
  final ValueChanged<bool>? onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.tianlai;
    final text = Theme.of(context).textTheme;
    Widget choice(bool secondItem, String title, String? hint) {
      final selected = secondItem == secondSelected;
      return Expanded(
        child: Semantics(
          selected: selected,
          button: true,
          child: InkWell(
            onTap: onSelect == null
                ? null
                : () {
                    if (!selected) onSelect!(secondItem);
                  },
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(vertical: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: selected ? colors.accentText : colors.line,
                    width: selected ? 2 : 1,
                  ),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: text.titleMedium?.copyWith(
                      color: selected ? colors.accentText : colors.muted,
                    ),
                  ),
                  if (hint != null)
                    Text(
                      hint,
                      style: text.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          choice(false, first, firstHint),
          choice(true, second, secondHint),
        ],
      ),
    );
  }
}
