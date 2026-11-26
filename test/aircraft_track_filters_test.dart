import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:radar_vig/controllers/radar_controller.dart';
import 'package:radar_vig/models/aircraft_track.dart';
import 'package:radar_vig/models/aircraft_track_filters.dart';

AircraftTrack _track({
  String? squawk = '1200',
  double flightLevel = 120,
  bool hasFlightLevel = true,
  bool? hasPsrDetection = true,
  bool? hasSsrDetection = true,
  bool? hasCombinedDetection = true,
}) {
  return AircraftTrack(
    id: 'target',
    label: 'target',
    squawk: squawk,
    radarKey: '1/2',
    radarColor: Colors.cyan,
    position: const LatLng(0, 0),
    rhoNm: 0,
    thetaDeg: 0,
    heading: 0,
    flightLevel: flightLevel,
    hasFlightLevel: hasFlightLevel,
    lastSeen: null,
    lastUpdateRotation: 0,
    hasPsrDetection: hasPsrDetection,
    hasSsrDetection: hasSsrDetection,
    hasCombinedDetection: hasCombinedDetection,
  );
}

void main() {
  test('combines enabled criteria with AND semantics', () {
    const filters = AircraftTrackFilters(
      codeAEnabled: true,
      codeA: '1200',
      altitudeEnabled: true,
      minimumFlightLevel: 100,
      maximumFlightLevel: 140,
      psrEnabled: true,
      ssrEnabled: true,
      combinedEnabled: true,
    );

    expect(filters.matches(_track()), isTrue);
    expect(filters.matches(_track(squawk: '1201')), isFalse);
    expect(filters.matches(_track(hasCombinedDetection: false)), isFalse);
  });

  test('altitude bounds are inclusive and require reported altitude', () {
    const filters = AircraftTrackFilters(
      altitudeEnabled: true,
      minimumFlightLevel: 100,
      maximumFlightLevel: 120,
    );

    expect(filters.matches(_track(flightLevel: 100)), isTrue);
    expect(filters.matches(_track(flightLevel: 120)), isTrue);
    expect(filters.matches(_track(flightLevel: 121)), isFalse);
    expect(filters.matches(_track(hasFlightLevel: false)), isFalse);
  });

  test('retains Code A and altitude across reports that omit those fields', () {
    final controller = RadarController(
      radarCenter: const LatLng(0, 0),
      isFilePaused: () => false,
    );
    const filter = AircraftTrackFilters(
      codeAEnabled: true,
      codeA: '1200',
      altitudeEnabled: true,
      minimumFlightLevel: 110,
      maximumFlightLevel: 130,
    );
    final baseRecord = <String, dynamic>{
      'category': 48,
      'sac': 1,
      'sic': 2,
      'rhoNm': 10.0,
      'thetaDeg': 20.0,
      'trackNumber': 42,
    };

    try {
      controller.processRecord({
        ...baseRecord,
        'squawk': '1200',
        'flightLevel': 120.0,
      });
      controller.processRecord(baseRecord);

      expect(filter.matches(controller.tracks['TRK_1/2_42']!), isTrue);
    } finally {
      controller.dispose();
    }
  });
}
