import 'package:latlong2/latlong.dart';

class WeatherVector {
  final List<LatLng> points;
  final int intensity;
  final bool shadingNorth90;
  final bool isContour;
  final DateTime? createdAt;
  final String radarKey;
  final int createdRotation;

  WeatherVector(
    this.points,
    this.intensity,
    this.createdAt, {
    this.shadingNorth90 = false,
    this.isContour = false,
    required this.radarKey,
    required this.createdRotation,
  });
}
