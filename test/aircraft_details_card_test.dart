import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:radar_vig/models/aircraft_track.dart';
import 'package:radar_vig/models/radar_power_sample.dart';
import 'package:radar_vig/views/widgets/aircraft_details_card.dart';

void main() {
  testWidgets('shows Mode-3/A status and renders the power history', (
    tester,
  ) async {
    final track = AircraftTrack(
      id: 'TEST',
      label: 'TEST',
      trackNumber: 42,
      radarKey: '1/2',
      radarColor: Colors.redAccent,
      position: const LatLng(0, 0),
      rhoNm: 0,
      thetaDeg: 0,
      heading: 0,
      flightLevel: 0,
      powerHistory: const [
        RadarPowerSample(ssrAmplitudeDbm: -48, psrAmplitudeDbm: -60),
        RadarPowerSample(ssrAmplitudeDbm: -50, psrAmplitudeDbm: -58),
      ],
      mode3ACodeValidated: true,
      mode3ACodeGarbled: true,
      mode3ACodeDetectionCount: 2,
      mode3AGarbledDetectionCount: 1,
      lastSeen: null,
      lastUpdateRotation: 0,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AircraftDetailsCard(track: track, onClose: () {}),
        ),
      ),
    );

    expect(find.text('Código Mode-3/A validado'), findsOneWidget);
    expect(find.text('Garbling atual'), findsOneWidget);
    expect(find.text('Taxa de garbling'), findsOneWidget);
    expect(find.text('50.0% (1/2)'), findsOneWidget);
    expect(find.text('SSR'), findsOneWidget);
    expect(find.text('PSR'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
