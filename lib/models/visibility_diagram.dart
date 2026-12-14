import 'dart:typed_data';

import 'package:flutter_map/flutter_map.dart';

enum VisibilityTargetMode { flightLevel, elevationAngle }

class VisibilityDiagram {
  static const coverageColors = <(int, int, int, int)>[
    (0, 0, 0, 0),
    (128, 222, 234, 180),
    (21, 101, 192, 190),
    (253, 216, 53, 200),
    (251, 140, 0, 205),
    (171, 71, 188, 210),
    (229, 57, 53, 215),
  ];

  final LatLngBounds bounds;
  final Uint8List pngBytes;
  final List<String> radarKeys;
  final VisibilityTargetMode mode;
  final double targetValue;
  final double maximumRangeNm;

  const VisibilityDiagram({
    required this.bounds,
    required this.pngBytes,
    required this.radarKeys,
    required this.mode,
    required this.targetValue,
    required this.maximumRangeNm,
  });

  String get description => switch (mode) {
    VisibilityTargetMode.flightLevel =>
      'Cobertura a FL ${targetValue.toStringAsFixed(0)}',
    VisibilityTargetMode.elevationAngle =>
      'Cobertura a ${targetValue.toStringAsFixed(1)}°',
  };
}
