import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/app_theme.dart';

/// Snap every visible column before a save, tab change or keyboard edit.
class LifeWheelGroup {
  final _wheels = <FixedExtentScrollController>{};
  void stop() {
    for (final wheel in _wheels) {
      if (wheel.hasClients) wheel.jumpToItem(wheel.selectedItem);
    }
  }
}

class LifeNumberWheel extends StatefulWidget {
  const LifeNumberWheel({
    required super.key,
    required this.group,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    required this.onEdit,
    this.cyclic = false,
    this.tenths = false,
    this.placeholder = false,
    this.leadingZero = false,
    this.unit = '',
  });
  final LifeWheelGroup group;
  final String label;
  final int value, min, max;
  final bool cyclic, tenths, placeholder, leadingZero;
  final String unit;
  final ValueChanged<int> onChanged;
  final VoidCallback onEdit;

  @override
  State<LifeNumberWheel> createState() => _LifeNumberWheelState();
}

class _LifeNumberWheelState extends State<LifeNumberWheel> {
  static const _extent = 60.0;
  int get _count => widget.max - widget.min + 1;
  int get _index => widget.value - widget.min;
  late final _controller = FixedExtentScrollController(
    initialItem: _index + (widget.cyclic ? _count * 1000 : 0),
  );

  @override
  void initState() {
    super.initState();
    widget.group._wheels.add(_controller);
  }

  @override
  void dispose() {
    widget.group._wheels.remove(_controller);
    _controller.dispose();
    super.dispose();
  }

  String _format(int n) => widget.tenths ? (n / 10).toStringAsFixed(1) : '$n';

  int? _near(int offset) {
    final index = _index + offset;
    if (!widget.cyclic && (index < 0 || index >= _count)) return null;
    return widget.min + index % _count;
  }

  void _step(int delta) {
    if (_near(delta) == null) return;
    _controller.jumpToItem(_controller.selectedItem + delta);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tianlai;
    final up = _near(1);
    final down = _near(-1);
    final reduced = tianlaiReduceMotionOf(context);
    return Semantics(
      label: widget.label,
      value: widget.placeholder
          ? '待记录'
          : '${_format(widget.value)} ${widget.unit}',
      increasedValue: up == null ? null : '${_format(up)} ${widget.unit}',
      decreasedValue: down == null ? null : '${_format(down)} ${widget.unit}',
      onIncrease: up == null ? null : () => _step(1),
      onDecrease: down == null ? null : () => _step(-1),
      onTap: widget.onEdit,
      excludeSemantics: true,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowUp): () => _step(1),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () => _step(-1),
          const SingleActivator(LogicalKeyboardKey.enter): widget.onEdit,
        },
        child: Focus(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              final dy = details.localPosition.dy - context.size!.height / 2;
              if (dy.abs() < _extent / 2) {
                widget.onEdit();
              } else {
                _step(dy.sign.toInt());
              }
            },
            child: ListWheelScrollView.useDelegate(
              controller: _controller,
              physics: reduced
                  ? const _NoFlingPhysics()
                  : const FixedExtentScrollPhysics(
                      parent: ClampingScrollPhysics(),
                    ),
              itemExtent: _extent,
              diameterRatio: 1.65,
              onSelectedItemChanged: (index) {
                final value = widget.min + index % _count;
                widget.onChanged(value);
              },
              childDelegate: ListWheelChildBuilderDelegate(
                childCount: widget.cyclic ? null : _count,
                builder: (context, index) {
                  final n = index % _count;
                  final selected = n == _index;
                  final dim = selected && widget.leadingZero;
                  final style = Theme.of(context).textTheme.bodyLarge!.copyWith(
                    color: selected && !dim && !widget.placeholder
                        ? tokens.ink
                        : tokens.muted,
                    fontSize: selected && !dim ? (widget.tenths ? 60 : 48) : 23,
                    fontWeight: selected && !dim
                        ? TianlaiType.digits
                        : TianlaiType.body,
                    height: 1,
                  );
                  return Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        dim ? '·' : _format(widget.min + n),
                        style: numerals(style),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keep snapping, discard velocity when reduced motion is requested.
class _NoFlingPhysics extends FixedExtentScrollPhysics {
  const _NoFlingPhysics({super.parent});

  @override
  _NoFlingPhysics applyTo(ScrollPhysics? ancestor) =>
      _NoFlingPhysics(parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) => super.createBallisticSimulation(position, 0);
}
