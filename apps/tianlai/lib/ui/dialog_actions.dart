import 'package:flutter/material.dart';

import 'app_theme.dart';

/// 对话框里的取消动作：降为次要文本色，不跟红色主操作抢注意力。
class DialogCancelButton extends StatelessWidget {
  const DialogCancelButton({
    super.key,
    required this.onPressed,
    this.label = '取消',
  });

  final VoidCallback onPressed;
  final String label;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(foregroundColor: context.tianlai.muted),
    child: Text(label),
  );
}

/// 提交前只说明这一次动作的范围与后果，长内容可独立滚动。
class ToolConfirmation extends StatelessWidget {
  const ToolConfirmation({
    super.key,
    required this.title,
    required this.body,
    required this.confirm,
    required this.icon,
    this.destructive = false,
  });
  final String title, confirm;
  final Widget body;
  final IconData icon;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final colors = context.tianlai;
    return AlertDialog(
      scrollable: true,
      title: Row(
        children: [
          Icon(icon, color: destructive ? colors.error : colors.accentText),
          const SizedBox(width: 10),
          Expanded(child: Text(title)),
        ],
      ),
      contentPadding: const EdgeInsets.fromLTRB(24, 14, 24, 12),
      content: body,
      actions: [
        DialogCancelButton(onPressed: () => Navigator.pop(context, false)),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(
                  backgroundColor: colors.error,
                  foregroundColor: Theme.of(context).colorScheme.onError,
                )
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirm),
        ),
      ],
    );
  }
}
