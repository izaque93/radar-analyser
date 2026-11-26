import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Converte coordenadas polares/cartesianas do radar em coordenadas geográficas.
class RadarGeoConverter {
  final LatLng radarPosition;
  final Distance _distance = const Distance();

  RadarGeoConverter(this.radarPosition);

  /// Converte Rho (Milhas Náuticas) e Theta (Graus) para LatLng
  LatLng polarToLatLng(double rhoNm, double thetaDeg) {
    double distanceInMeters = rhoNm * 1852.0;
    double normalizedTheta = thetaDeg % 360.0;
    if (normalizedTheta < 0) normalizedTheta += 360.0;
    return _distance.offset(radarPosition, distanceInMeters, normalizedTheta);
  }

  /// Converte X (Leste/Oeste) e Y (Norte/Sul) em Milhas Náuticas para LatLng (útil para CAT 008 Cartesiana)
  LatLng cartesianToLatLng(double xNm, double yNm) {
    double rhoNm = math.sqrt(xNm * xNm + yNm * yNm);
    double thetaRad = math.atan2(
      xNm,
      yNm,
    ); // atan2(x, y) dá o ângulo a partir do Norte
    double thetaDeg = thetaRad * (180.0 / math.pi);
    return polarToLatLng(rhoNm, thetaDeg);
  }
}
