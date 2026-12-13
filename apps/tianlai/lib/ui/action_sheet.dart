import 'package:flutter/material.dart';

import 'app_theme.dart';

/// 顶部操作始终可见，只让正文随键盘和字号变化滚动。
class ActionSheet extends StatelessWidget {
  const ActionSheet({
    super.key,
    required this.title,
    required this.child,
    this.action,
    this.cancel = '取消',
    this.busy = false,
    this.inset = 20,
  });

  final String title, cancel;
  final Widget child;
  final Widget? action;
  final bool busy;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scaled =
        MediaQuery.textScalerOf(context).scale(16) > 19 ||
        MediaQuery.sizeOf(context).width < 340;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
              child: Row(
                children: [
                  SizedBox(
                    width: scaled ? null : 90,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      widthFactor: 1,
                      child: TextButton(
                        onPressed: busy
                            ? null
                            : () => Navigator.maybePop(context),
                        style: TextButton.styleFrom(
                          foregroundColor: context.tianlai.muted,
                        ),
                        child: Text(cancel),
                      ),
                    ),
                  ),
                  Expanded(
                    child: scaled
                        ? const SizedBox()
                        : Semantics(
                            header: true,
                            child: Text(
                              title,
                              style: text.titleMedium,
                              textAlign: TextAlign.center,
                            ),
                          ),
                  ),
                  SizedBox(
                    width: scaled ? null : 90,
                    child: Align(
                      alignment: Alignment.centerRight,
                      widthFactor: 1,
                      child: action,
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(inset, 8, inset, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (scaled)
                      Semantics(
                        header: true,
                        child: Text(title, style: text.titleLarge),
                      ),
                    child,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
