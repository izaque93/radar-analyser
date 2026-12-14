import 'dart:convert';

import 'package:latlong2/latlong.dart';

import 'preferences_storage_stub.dart'
    if (dart.library.io) 'preferences_storage_io.dart'
    if (dart.library.js_interop) 'preferences_storage_web.dart'
    as storage;

/// Preferências locais de posição dos sensores e do mapa offline.
class RadarPreferences {
  // Mapa indexado pela chave "SAC/SIC" (ex: "10/1") -> Coordenada LatLng
  final Map<String, LatLng> radarPositions;
  final Map<String, double> radarAntennaHeightsAboveGroundMeters;
  String? offlineTilesDirectory;
  bool useOfflineMap;

  RadarPreferences({
    Map<String, LatLng>? radarPositions,
    Map<String, double>? radarAntennaHeightsAboveGroundMeters,
    this.offlineTilesDirectory,
    this.useOfflineMap = false,
  }) : radarPositions = radarPositions ?? {},
       radarAntennaHeightsAboveGroundMeters =
           radarAntennaHeightsAboveGroundMeters ?? {};

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> serializedRadars = {};
    radarPositions.forEach((key, latLng) {
      serializedRadars[key] = {'lat': latLng.latitude, 'lon': latLng.longitude};
    });

    return {
      'radars': serializedRadars,
      'radarAntennaHeightsAboveGroundMeters':
          radarAntennaHeightsAboveGroundMeters,
      'offlineTilesDirectory': offlineTilesDirectory,
      'useOfflineMap': useOfflineMap,
    };
  }

  factory RadarPreferences.fromJson(Map<String, dynamic> json) {
    final Map<String, LatLng> loadedRadars = {};
    final Map<String, double> antennaHeights = {};
    if (json['radars'] is Map) {
      (json['radars'] as Map).forEach((key, value) {
        if (value is Map && value['lat'] != null && value['lon'] != null) {
          loadedRadars[key.toString()] = LatLng(
            (value['lat'] as num).toDouble(),
            (value['lon'] as num).toDouble(),
          );
        }
      });
    }
    if (json['radarAntennaHeightsAboveGroundMeters'] is Map) {
      (json['radarAntennaHeightsAboveGroundMeters'] as Map).forEach((
        key,
        value,
      ) {
        if (value is num && value.isFinite && value >= 0) {
          antennaHeights[key.toString()] = value.toDouble();
        }
      });
    }
    return RadarPreferences(
      radarPositions: loadedRadars,
      radarAntennaHeightsAboveGroundMeters: antennaHeights,
      offlineTilesDirectory: json['offlineTilesDirectory'] is String
          ? json['offlineTilesDirectory'] as String
          : null,
      useOfflineMap: json['useOfflineMap'] == true,
    );
  }
}

/// Carrega e salva preferências no armazenamento disponível na plataforma.
class PreferencesService {
  static const String _fileName = 'radar_preferences.json';

  /// Carrega as preferências do disco; se não existir, cria um arquivo modelo
  static Future<RadarPreferences> load() async {
    try {
      final content = await storage.read(_fileName);
      if (content == null) {
        final defaultPrefs = RadarPreferences(
          radarPositions: {
            '0/0': const LatLng(-23.4356, -46.4731), // Exemplo inicial
          },
        );
        await save(defaultPrefs);
        return defaultPrefs;
      }

      final Map<String, dynamic> jsonMap = jsonDecode(content);
      return RadarPreferences.fromJson(jsonMap);
    } catch (_) {
      return RadarPreferences();
    }
  }

  /// Salva as preferências formatadas (indentadas) no disco
  static Future<void> save(RadarPreferences prefs) async {
    try {
      const encoder = JsonEncoder.withIndent('  ');
      final String prettyJson = encoder.convert(prefs.toJson());
      await storage.write(_fileName, prettyJson);
    } catch (_) {
      // Falha silenciosa caso a pasta esteja sem permissão de escrita
    }
  }
}
