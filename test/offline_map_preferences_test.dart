import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:radar_vig/services/preferences_service.dart';

void main() {
  test('persists offline XYZ map preferences', () {
    final preferences = RadarPreferences(
      radarPositions: {'1/2': const LatLng(-23.4, -46.4)},
      offlineTilesDirectory: r'C:\maps\xyz',
      useOfflineMap: true,
    );

    final restored = RadarPreferences.fromJson(preferences.toJson());

    expect(restored.offlineTilesDirectory, r'C:\maps\xyz');
    expect(restored.useOfflineMap, isTrue);
    expect(restored.radarPositions['1/2'], const LatLng(-23.4, -46.4));
  });

  test('defaults old preferences to online maps', () {
    final restored = RadarPreferences.fromJson({'radars': <String, Object>{}});

    expect(restored.offlineTilesDirectory, isNull);
    expect(restored.useOfflineMap, isFalse);
  });
}
