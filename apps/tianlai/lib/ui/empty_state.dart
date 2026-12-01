import 'package:flutter/material.dart';

import 'app_theme.dart';

/// 页面级空状态：一页空白纸，左上角起排。
///
/// 旧版是居中大图标 + 标题 + 说明，任何模板应用都长那样。现在只用一行
/// 宋体标题、一句说明、一条细线和最多一个动作，位置靠左，像书的扉页。
/// 图标只在标题前留一个小号字形，不做主视觉，也不套容器。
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
    final tokens = context.tianlai;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          TianlaiSpacing.page,
          40,
          TianlaiSpacing.page,
          56,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (constraints.maxHeight - 96).clamp(0, double.infinity),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 15, color: tokens.muted),
                  const SizedBox(width: 8),
                  Text('空白页', style: text.labelSmall),
                ],
              ),
              const SizedBox(height: 12),
              Container(height: 1, color: tokens.line),
              const SizedBox(height: 22),
              Text(title, style: text.headlineSmall),
              if (message != null) ...[
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Text(
                    message!,
                    style: text.bodyMedium?.copyWith(color: tokens.muted),
                  ),
                ),
              ],
              if (detail != null) ...[const SizedBox(height: 14), detail!],
              if (action != null) ...[const SizedBox(height: 22), action!],
              if (secondary != null) ...[
                const SizedBox(height: 4),
                secondary!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
