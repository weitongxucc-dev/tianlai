import 'package:flutter/material.dart';

import 'app_theme.dart';

/// 页面级空状态：一个安静的图标、一句标题、可选一句说明和一个主动作。
///
/// 图标不套白底方块或抬升卡片。空状态里没有可点的东西，容器一旦长得像
/// 按钮或卡片，用户会去点它；Material 的空状态指引同样要求配图「看起来
/// 不可交互」。需要二级说明时只保留一句，不写操作指导。
///
/// 整体可滚动：系统字体放大到 200% 时按钮仍能到达，不会被居中布局挤出屏幕。
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.detail,
    this.action,
    this.secondary,
  });

  final IconData icon;
  final String title;

  /// 标题下的一句说明。状态本身说得清时不要填。
  final String? message;

  /// 标题与主动作之间的附加信息，例如相册的年龄来源日期。
  final Widget? detail;
  final Widget? action;
  final Widget? secondary;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(32, 24, 32, 56),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (constraints.maxHeight - 80).clamp(0, double.infinity),
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 40, color: context.tianlai.muted),
                const SizedBox(height: 18),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: text.titleLarge,
                ),
                if (message != null) ...[
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 300),
                    child: Text(
                      message!,
                      textAlign: TextAlign.center,
                      style: text.bodyMedium?.copyWith(
                        color: context.tianlai.muted,
                      ),
                    ),
                  ),
                ],
                if (detail != null) ...[
                  const SizedBox(height: 12),
                  detail!,
                ],
                if (action != null) ...[const SizedBox(height: 24), action!],
                if (secondary != null) ...[
                  const SizedBox(height: 4),
                  secondary!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
