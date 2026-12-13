import 'package:flutter/material.dart';
import '../ui/app_theme.dart';

/// Move the reading head with the drag. The photo list changes only once
/// paging comes to rest, even when a fling crosses several years.
class GrowthRuler extends StatefulWidget {
  const GrowthRuler({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelect,
  });
  final List<String> labels;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  State<GrowthRuler> createState() => _GrowthRulerState();
}

class _GrowthRulerState extends State<GrowthRuler> {
  late int _preview = widget.labels.indexOf(widget.selected);
  PageController? _pages;

  @override
  void didUpdateWidget(GrowthRuler oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.labels.indexOf(widget.selected) != _preview &&
        (widget.selected != oldWidget.selected ||
            widget.labels.indexOf(widget.selected) !=
                oldWidget.labels.indexOf(oldWidget.selected))) {
      _preview = widget.labels.indexOf(widget.selected);
      if (_pages?.hasClients == true) _pages!.jumpToPage(_preview);
    }
  }

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  void _move(int index) {
    if (index < 0 || index >= widget.labels.length) return;
    if (tianlaiReduceMotionOf(context)) {
      _pages!.jumpToPage(index);
    } else {
      _pages!.animateToPage(
        index,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final ink = context.tianlai;
    final scale = MediaQuery.textScalerOf(context);
    final large = scale.scale(16) > 22;
    final fraction = large ? .80 : .33;
    if (_pages?.viewportFraction != fraction) {
      _pages?.dispose();
      _pages = PageController(
        initialPage: _preview,
        viewportFraction: fraction,
        keepPage: false,
      );
    }
    return Row(
      children: [
        IconButton(
          tooltip: '上一组照片',
          onPressed: _preview > 0 ? () => _move(_preview - 1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(
          child: SizedBox(
            height: scale.scale(28) + 32,
            child: NotificationListener<ScrollEndNotification>(
              onNotification: (notification) {
                if (notification.depth == 0) {
                  final label = widget.labels[_preview];
                  if (label != widget.selected) widget.onSelect(label);
                }
                return false;
              },
              child: PageView.builder(
                key: const Key('album-age-ruler'),
                allowImplicitScrolling: true,
                controller: _pages,
                itemCount: widget.labels.length,
                onPageChanged: (index) => setState(() => _preview = index),
                itemBuilder: (context, index) {
                  final current = index == _preview;
                  final label = widget.labels[index];
                  return Semantics(
                    selected: current,
                    button: true,
                    child: InkWell(
                      onTap: () => _move(index),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            label,
                            style:
                                numerals(
                                  current ? text.titleLarge! : text.bodyMedium!,
                                ).copyWith(
                                  color: current ? ink.accentText : ink.muted,
                                ),
                            maxLines: 1,
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              for (var i = -2; i <= 2; i++)
                                Container(
                                  width: i == 0 && current ? 3 : 1,
                                  height: i == 0 ? (current ? 14 : 9) : 4,
                                  decoration: BoxDecoration(
                                    color: current && i == 0
                                        ? ink.accent
                                        : ink.muted.withValues(
                                            alpha: i == 0 ? .68 : .28,
                                          ),
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: '下一组照片',
          onPressed: _preview < widget.labels.length - 1
              ? () => _move(_preview + 1)
              : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}
