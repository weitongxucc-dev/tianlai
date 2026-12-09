import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tianlai/agent/agent_companion_controls.dart';
import 'package:tianlai/ui/app_theme.dart';

const _first = ValueKey('first orb');
const _control = ValueKey('control orb');

Widget _scene({
  AgentOrbPhase phase = AgentOrbPhase.idle,
  double size = 160,
  bool reduce = false,
  VoidCallback? outerTap,
}) => MediaQuery(
  data: MediaQueryData(disableAnimations: reduce),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final key in [_first, _control])
            GestureDetector(
              onTap: outerTap,
              child: RepaintBoundary(
                key: key,
                child: AgentOrb(size: size, phase: phase),
              ),
            ),
        ],
      ),
    ),
  ),
);

Future<Uint8List> _pixels(WidgetTester tester, [Key key = _first]) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    } finally {
      image.dispose();
    }
  }))!;
}

void main() {
  testWidgets('五态均有可见的独立静帧，开启动态后各自流动', (tester) async {
    final frames = <Uint8List>[];
    for (final phase in AgentOrbPhase.values) {
      await tester.pumpWidget(_scene(phase: phase, reduce: true));
      final still = await _pixels(tester);
      final center = (80 * 160 + 80) * 4;
      expect(still[center + 3], 255);
      expect(still[center + 2], greaterThan(still[center]));
      for (final other in frames) {
        expect(still, isNot(orderedEquals(other)), reason: phase.name);
      }
      frames.add(still);
      await tester.pumpWidget(_scene(phase: phase));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      expect(
        await _pixels(tester),
        isNot(orderedEquals(still)),
        reason: phase.name,
      );
    }
  });

  testWidgets('24dp 头像保留透明边缘和有层次的实心球面，待机时定格', (tester) async {
    await tester.pumpWidget(_scene(size: 24));
    expect(tester.getSize(find.byKey(_first)), const Size.square(24));
    final still = await _pixels(tester);
    expect(still[3], 0);
    final center = (12 * 24 + 12) * 4;
    expect(still[center + 3], 255);
    expect(still[center + 2], greaterThan(still[center]));
    final tones = <int>{
      for (int i = 0; i < still.length; i += 4)
        if (still[i + 3] == 255) still[i + 2],
    };
    expect(tones.length, greaterThan(12));
    await tester.tap(find.byKey(_first));
    await tester.pump(const Duration(seconds: 2));
    expect(await _pixels(tester), orderedEquals(still));
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('轻触产生单次脉冲，外层仍收到点击，拖动不触发', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_scene(outerTap: () => taps++));
    await tester.pump();
    expect(
      await _pixels(tester),
      orderedEquals(await _pixels(tester, _control)),
    );
    await tester.drag(find.byKey(_first), const Offset(32, 0));
    await tester.pump(const Duration(milliseconds: 120));
    expect(
      await _pixels(tester),
      orderedEquals(await _pixels(tester, _control)),
    );
    expect(taps, 0);
    await tester.tap(find.byKey(_first));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    expect(taps, 1);
    expect(
      await _pixels(tester),
      isNot(orderedEquals(await _pixels(tester, _control))),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(
      await _pixels(tester),
      orderedEquals(await _pixels(tester, _control)),
    );
  });

  testWidgets('系统或应用减少动态效果都停止循环和触摸脉冲', (tester) async {
    addTearDown(() => tianlaiReduceMotionOverride.value = false);
    for (final system in [true, false]) {
      await tester.pumpWidget(_scene(phase: AgentOrbPhase.listening));
      await tester.tap(find.byKey(_first));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      if (system) {
        await tester.pumpWidget(
          _scene(phase: AgentOrbPhase.listening, reduce: true),
        );
      } else {
        tianlaiReduceMotionOverride.value = true;
        await tester.pump();
      }
      final still = await _pixels(tester);
      await tester.tap(find.byKey(_first));
      await tester.pump(const Duration(milliseconds: 180));
      expect(await _pixels(tester), orderedEquals(still));
      await tester.pump(const Duration(seconds: 4));
      expect(await _pixels(tester), orderedEquals(still));
      expect(tester.binding.transientCallbackCount, 0);
    }
  });
}
