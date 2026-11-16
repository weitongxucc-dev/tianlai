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
