import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../models/radar_power_sample.dart';

class RadarPowerHistoryChart extends StatelessWidget {
  final List<RadarPowerSample> samples;

  const RadarPowerHistoryChart({required this.samples, super.key});

  @override
  Widget build(BuildContext context) {
    if (samples.isEmpty) {
      return const SizedBox(
        height: 100,
        child: Center(
          child: Text(
            'Aguardando amostras de potência',
            style: TextStyle(color: Color(0xFFD0D7DE), fontSize: 12),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            _LegendItem(color: Colors.cyanAccent, label: 'SSR'),
            SizedBox(width: 14),
            _LegendItem(color: Colors.orangeAccent, label: 'PSR'),
          ],
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 112,
          width: double.infinity,
          child: CustomPaint(
            painter: _RadarPowerHistoryPainter(samples),
            child: const SizedBox.expand(),
          ),
        ),
        const Align(
          alignment: Alignment.centerRight,
          child: Text(
            'Detecções: mais antiga → recente',
            style: TextStyle(color: Color(0xFFD0D7DE), fontSize: 11),
          ),
        ),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendItem({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 2, color: color),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFFF0F3F6),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _RadarPowerHistoryPainter extends CustomPainter {
  final List<RadarPowerSample> samples;

  _RadarPowerHistoryPainter(this.samples);

  @override
  void paint(Canvas canvas, Size size) {
    const leftPadding = 32.0;
    const rightPadding = 4.0;
    const verticalPadding = 8.0;
    final plot = Rect.fromLTRB(
      leftPadding,
      verticalPadding,
      size.width - rightPadding,
      size.height - verticalPadding,
    );
    if (plot.width <= 0 || plot.height <= 0) return;

    final values = samples
        .expand((sample) => [sample.ssrAmplitudeDbm, sample.psrAmplitudeDbm])
        .whereType<int>()
        .toList();
    if (values.isEmpty) return;

    var minimum = (values.reduce(math.min) / 10).floor() * 10.0;
    var maximum = (values.reduce(math.max) / 10).ceil() * 10.0;
    if (minimum == maximum) {
      minimum -= 5;
      maximum += 5;
    }

    final gridPaint = Paint()
      ..color = Colors.white24
      ..strokeWidth = 0.7;
    for (var index = 0; index <= 2; index++) {
      final fraction = index / 2;
      final y = plot.top + plot.height * fraction;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
      final value = maximum - (maximum - minimum) * fraction;
      final label = TextPainter(
        text: TextSpan(
          text: value.round().toString(),
          style: const TextStyle(color: Color(0xFFE0E6EB), fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, Offset(0, y - label.height / 2));
    }

    _drawSeries(
      canvas,
      plot,
      samples.map((sample) => sample.ssrAmplitudeDbm).toList(),
      minimum,
      maximum,
      Colors.cyanAccent,
    );
    _drawSeries(
      canvas,
      plot,
      samples.map((sample) => sample.psrAmplitudeDbm).toList(),
      minimum,
      maximum,
      Colors.orangeAccent,
    );
  }

  void _drawSeries(
    Canvas canvas,
    Rect plot,
    List<int?> values,
    double minimum,
    double maximum,
    Color color,
  ) {
    final linePaint = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke;
    final pointPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    Offset? previous;

    for (var index = 0; index < values.length; index++) {
      final value = values[index];
      if (value == null) {
        previous = null;
        continue;
      }

      final x = values.length == 1
          ? plot.center.dx
          : plot.left + plot.width * index / (values.length - 1);
      final y =
          plot.bottom - plot.height * (value - minimum) / (maximum - minimum);
      final point = Offset(x, y);
      if (previous != null) canvas.drawLine(previous, point, linePaint);
      canvas.drawCircle(point, 2.2, pointPaint);
      previous = point;
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPowerHistoryPainter oldDelegate) =>
      !identical(oldDelegate.samples, samples);
}
