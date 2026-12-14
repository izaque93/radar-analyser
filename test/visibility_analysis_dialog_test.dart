import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:radar_vig/models/radar_sensor.dart';
import 'package:radar_vig/models/visibility_diagram.dart';
import 'package:radar_vig/views/widgets/radar_details_dialog.dart';
import 'package:radar_vig/views/widgets/visibility_analysis_dialog.dart';

RadarSensor _radar(String key) {
  final parts = key.split('/');
  return RadarSensor(
    key: key,
    sac: int.parse(parts[0]),
    sic: int.parse(parts[1]),
    position: const LatLng(0, 0),
    color: Colors.cyan,
  );
}

void main() {
  testWidgets('radar details offer the visibility diagram action', (
    tester,
  ) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showRadarDetailsDialog(
                context,
                _radar('1/1'),
                onOpenVisibility: () => opened = true,
              ),
              child: const Text('Detalhes'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Detalhes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Diagrama de visibilidade'));
    await tester.pumpAndSettle();

    expect(opened, isTrue);
  });

  testWidgets('combined visibility submits the selected radar set', (
    tester,
  ) async {
    final radars = [_radar('1/1'), _radar('1/2')];
    List<String>? generatedRadarKeys;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => VisibilityAnalysisDialog(
                  radars: radars,
                  allowMultipleRadars: true,
                  terrainTileCount: 2,
                  onImportTerrain: () async => 2,
                  onGenerate:
                      ({
                        required radars,
                        required antennaHeights,
                        required maximumRangeNm,
                        required mode,
                        required targetValue,
                        required onProgress,
                      }) async {
                        generatedRadarKeys = radars
                            .map((radar) => radar.key)
                            .toList();
                        return VisibilityDiagram(
                          bounds: LatLngBounds(
                            const LatLng(-1, -1),
                            const LatLng(1, 1),
                          ),
                          pngBytes: Uint8List(0),
                          radarKeys: generatedRadarKeys!,
                          mode: mode,
                          targetValue: targetValue,
                          maximumRangeNm: maximumRangeNm,
                        );
                      },
                ),
              ),
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).last);
    await tester.tap(find.text('Calcular'));
    await tester.pumpAndSettle();

    expect(generatedRadarKeys, ['1/1', '1/2']);
  });
}
