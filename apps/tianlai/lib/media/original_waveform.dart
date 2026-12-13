import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../ui/app_theme.dart';
import 'recording_store.dart';

/// RecordingStore writes mono PCM16 at 16 kHz. Sample a bounded window per
/// visible column, so revisiting a long recording never decodes the whole file.
List<double> readOriginalPeaks(List<AudioOriginal> segments) {
  const count = 96;
  final total = segments.fold(0, (sum, s) => sum + s.durationMs);
  if (total <= 0) return const [];
  final peaks = List<double>.filled(count, 0);
  var start = 0;
  var column = 0;
  try {
    for (final part in segments) {
      final end = start + part.durationMs;
      if (part.durationMs <= 0) continue;
      final file = File(part.path).openSync();
      try {
        final header = file.readSync(44);
        if (header.length != 44 ||
            file.lengthSync() != part.bytes ||
            String.fromCharCodes(header, 0, 4) != 'RIFF' ||
            String.fromCharCodes(header, 8, 16) != 'WAVEfmt ' ||
            String.fromCharCodes(header, 36, 40) != 'data') {
          return const [];
        }
        final fields = ByteData.sublistView(header);
        if (fields.getUint16(20, Endian.little) != 1 ||
            fields.getUint16(22, Endian.little) != 1 ||
            fields.getUint32(24, Endian.little) != 16000 ||
            fields.getUint16(34, Endian.little) != 16 ||
            fields.getUint32(40, Endian.little) != part.bytes - 44) {
          return const [];
        }
        while (column < count) {
          final sample = total * 16 * (2 * column + 1) ~/ (2 * count);
          if (sample >= end * 16) break;
          final window = math.min(1024, math.max(1, total * 16 ~/ count));
          final first = math.max(0, sample - start * 16 - window ~/ 2);
          file.setPositionSync(44 + first * 2);
          final buffer = ByteData.sublistView(file.readSync(window * 2));
          var peak = 0;
          for (var i = 0; i + 1 < buffer.lengthInBytes; i += 2) {
            peak = math.max(peak, buffer.getInt16(i, Endian.little).abs());
          }
          peaks[column++] = math.sqrt(peak / 32768);
        }
      } finally {
        file.closeSync();
      }
      start = end;
    }
  } on FileSystemException {
    return const [];
  }
  return peaks;
}

class OriginalWaveform extends StatelessWidget {
  const OriginalWaveform({
    super.key,
    required this.peaks,
    required this.position,
    required this.boundaries,
    required this.label,
    required this.onPreview,
    required this.onSeek,
  });
  final List<double> peaks;
  final double position;
  final List<double> boundaries;
  final String label;
  final ValueChanged<double?> onPreview;
  final ValueChanged<double>? onSeek;

  @override
  Widget build(BuildContext context) {
    final colors = context.tianlai;
    return SizedBox(
      height: 86,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            child: CustomPaint(
              painter: _WavePainter(
                peaks,
                position,
                boundaries,
                colors.accentText,
                colors.muted,
              ),
            ),
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackShape: const RectangularSliderTrackShape(),
              trackHeight: 0,
              thumbShape: SliderComponentShape.noThumb,
              overlayShape: SliderComponentShape.noOverlay,
              activeTrackColor: Colors.transparent,
              inactiveTrackColor: Colors.transparent,
            ),
            child: Semantics(
              label: '原音进度',
              child: Slider(
                key: const Key('original-wave-seek'),
                padding: EdgeInsets.zero,
                value: position,
                semanticFormatterCallback: (_) => label,
                onChanged: onSeek == null ? null : onPreview,
                onChangeEnd: onSeek,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WavePainter extends CustomPainter {
  const _WavePainter(
    this.peaks,
    this.position,
    this.boundaries,
    this.played,
    this.remaining,
  );
  final List<double> peaks, boundaries;
  final double position;
  final Color played, remaining;
  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    final cursor = size.width * position;
    final pen = Paint()..strokeCap = StrokeCap.round;
    if (peaks.isEmpty) {
      pen
        ..strokeWidth = 2
        ..color = remaining.withValues(alpha: .35);
      canvas.drawLine(Offset(0, mid), Offset(size.width, mid), pen);
      pen.color = played;
      canvas.drawLine(Offset(0, mid), Offset(cursor, mid), pen);
    } else {
      final step = size.width / peaks.length;
      pen.strokeWidth = step * .60;
      for (var i = 0; i < peaks.length; i++) {
        final x = (i + .5) * step;
        final h = 1 + peaks[i] * (mid - 9);
        pen.color = x <= cursor ? played : remaining.withValues(alpha: .55);
        canvas.drawLine(Offset(x, mid - h), Offset(x, mid + h), pen);
      }
    }
    pen
      ..strokeWidth = 1
      ..color = remaining;
    for (final boundary in boundaries) {
      final x = size.width * boundary;
      canvas.drawLine(Offset(x, 3), Offset(x, 10), pen);
      canvas.drawLine(
        Offset(x, size.height - 10),
        Offset(x, size.height - 3),
        pen,
      );
    }
    pen
      ..color = played
      ..strokeWidth = 1.5;
    canvas.drawLine(Offset(cursor, 5), Offset(cursor, size.height - 5), pen);
    canvas.drawCircle(Offset(cursor, 5), 3.5, pen);
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.peaks != peaks ||
      old.position != position ||
      old.played != played ||
      old.remaining != remaining ||
      old.boundaries != boundaries;
}
