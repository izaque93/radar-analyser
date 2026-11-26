import 'dart:convert';
import 'dart:io';

import 'package:latlong2/latlong.dart';

/// Preferências locais de posição dos sensores e do mapa offline.
class RadarPreferences {
  // Mapa indexado pela chave "SAC/SIC" (ex: "10/1") -> Coordenada LatLng
  final Map<String, LatLng> radarPositions;
  String? offlineTilesDirectory;
  bool useOfflineMap;

  RadarPreferences({
    Map<String, LatLng>? radarPositions,
    this.offlineTilesDirectory,
    this.useOfflineMap = false,
  }) : radarPositions = radarPositions ?? {};

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> serializedRadars = {};
    radarPositions.forEach((key, latLng) {
      serializedRadars[key] = {'lat': latLng.latitude, 'lon': latLng.longitude};
    });

    return {
      'radars': serializedRadars,
      'offlineTilesDirectory': offlineTilesDirectory,
      'useOfflineMap': useOfflineMap,
    };
  }

  factory RadarPreferences.fromJson(Map<String, dynamic> json) {
    final Map<String, LatLng> loadedRadars = {};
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
    return RadarPreferences(
      radarPositions: loadedRadars,
      offlineTilesDirectory: json['offlineTilesDirectory'] is String
          ? json['offlineTilesDirectory'] as String
          : null,
      useOfflineMap: json['useOfflineMap'] == true,
    );
  }
}

/// Carrega e salva preferências no arquivo local `radar_preferences.json`.
class PreferencesService {
  static const String _fileName = 'radar_preferences.json';

  /// Retorna o arquivo na pasta atual de execução do Windows
  static File get _prefsFile => File('${Directory.current.path}\\$_fileName');

  /// Carrega as preferências do disco; se não existir, cria um arquivo modelo
  static Future<RadarPreferences> load() async {
    try {
      final file = _prefsFile;
      if (!await file.exists()) {
        final defaultPrefs = RadarPreferences(
          radarPositions: {
            '0/0': const LatLng(-23.4356, -46.4731), // Exemplo inicial
          },
        );
        await save(defaultPrefs);
        return defaultPrefs;
      }

      final String content = await file.readAsString();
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
      await _prefsFile.writeAsString(prettyJson);
    } catch (_) {
      // Falha silenciosa caso a pasta esteja sem permissão de escrita
    }
  }
}
