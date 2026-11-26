import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

class RadarPlot {
  LatLng position;
  double thetaDeg;
  double rhoNm;
  String info;
  final Color radarColor;
  final String radarKey;
  DateTime? createdAt;
  int lastUpdateRotation;

  RadarPlot({
    required this.position,
    required this.thetaDeg,
    required this.rhoNm,
    required this.info,
    required this.radarColor,
    required this.radarKey,
    required this.createdAt,
    required this.lastUpdateRotation,
  });
}
