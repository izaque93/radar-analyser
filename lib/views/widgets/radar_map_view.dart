import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../controllers/radar_controller.dart';
import '../../models/aircraft_track.dart';
import '../../models/aircraft_track_filters.dart';
import '../../models/radar_sensor.dart';
import '../../models/visibility_diagram.dart';
import '../../models/weather_vector.dart';
import '../../utils/helicopter_icon_orientation.dart';
import 'aircraft_details_card.dart';
import 'radar_details_dialog.dart';

class RadarMapView extends StatelessWidget {
  final RadarController controller;
  final MapController mapController;
  final bool showTracks;
  final bool showPlots;
  final bool showWeather;
  final String? offlineTilesDirectory;
  final AircraftTrackFilters aircraftTrackFilters;
  final String? selectedTrackId;
  final String? hoveredTrackId;
  final VoidCallback onBackgroundTap;
  final ValueChanged<String?> onSelectedTrackChanged;
  final ValueChanged<String?> onHoveredTrackChanged;
  final VoidCallback onOpenAircraftFilters;
  final ValueChanged<RadarSensor> onOpenRadarVisibility;
  final VoidCallback onOpenSingleVisibility;
  final VoidCallback onOpenCombinedVisibility;
  final VoidCallback onHideVisibility;
  final VisibilityDiagram? visibilityDiagram;

  const RadarMapView({
    required this.controller,
    required this.mapController,
    required this.showTracks,
    required this.showPlots,
    required this.showWeather,
    this.offlineTilesDirectory,
    required this.aircraftTrackFilters,
    required this.selectedTrackId,
    required this.hoveredTrackId,
    required this.onBackgroundTap,
    required this.onSelectedTrackChanged,
    required this.onHoveredTrackChanged,
    required this.onOpenAircraftFilters,
    required this.onOpenRadarVisibility,
    required this.onOpenSingleVisibility,
    required this.onOpenCombinedVisibility,
    required this.onHideVisibility,
    required this.visibilityDiagram,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final radars = controller.radars;
    final tracks = controller.tracks;
    final plots = controller.plots;
    final weatherVectors = controller.weatherVectors;

    return Stack(
      children: [
        FlutterMap(
          mapController: mapController,
          options: MapOptions(
            initialCenter: controller.radarCenter,
            initialZoom: 8.5,
            onTap: (_, _) => onBackgroundTap(),
          ),
          children: [
            TileLayer(
              urlTemplate: offlineTilesDirectory == null
                  ? 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'
                  : '$offlineTilesDirectory${Platform.pathSeparator}{z}'
                        '${Platform.pathSeparator}{x}${Platform.pathSeparator}{y}.png',
              tileProvider: offlineTilesDirectory == null
                  ? null
                  : FileTileProvider(),
              userAgentPackageName: 'com.radar.asterix_viewer',
            ),
            if (showWeather)
              PolygonLayer(
                polygons: weatherVectors
                    .where(
                      (vector) =>
                          vector.isContour &&
                          vector.points.length >= 3 &&
                          (radars[vector.radarKey]?.isVisible ?? false),
                    )
                    .map(
                      (vector) => Polygon(
                        points: vector.points,
                        color: _weatherColor(vector.intensity)
                            .withValues(alpha: 0.20),
                        borderColor: _weatherColor(vector.intensity),
                        borderStrokeWidth: 2.0,
                      ),
                    )
                    .toList(),
              ),
            if (showWeather)
              PolylineLayer(
                polylines: [
                  ...weatherVectors
                      .where(
                        (vector) =>
                            vector.points.length >= 2 &&
                            (radars[vector.radarKey]?.isVisible ?? false),
                      )
                      .map(
                        (vector) => Polyline(
                          points: vector.points,
                          strokeWidth: vector.isContour ? 2.5 : 4.0,
                          color: _weatherColor(vector.intensity),
                        ),
                      ),
                  ...weatherVectors
                      .where(
                        (vector) =>
                            vector.isContour &&
                            vector.points.length >= 3 &&
                            (radars[vector.radarKey]?.isVisible ?? false),
                      )
                      .expand(
                        (vector) => _buildWeatherHatching(
                          vector,
                          _weatherColor(vector.intensity),
                        ),
                      ),
                ],
              ),
            if (showWeather) const CircleLayer(circles: <CircleMarker>[]),
            PolylineLayer(
              polylines: radars.values
                  .where((radar) => radar.isVisible)
                  .map(
                    (radar) => Polyline(
                      points: [
                        radar.position,
                        radar.converter.polarToLatLng(250.0, radar.azimuthDeg),
                      ],
                      strokeWidth: 1.5,
                      color: radar.color.withValues(alpha: 0.65),
                    ),
                  )
                  .toList(),
            ),
            if (visibilityDiagram != null)
              OverlayImageLayer(
                overlayImages: [
                  OverlayImage(
                    imageProvider: MemoryImage(visibilityDiagram!.pngBytes),
                    bounds: visibilityDiagram!.bounds,
                    opacity: 0.8,
                  ),
                ],
              ),
            MarkerLayer(
              markers: [
                ...radars.values
                    .where((radar) => radar.isVisible)
                    .map((radar) => _buildRadarMarker(context, radar)),
                if (showPlots)
                  ...plots.map(
                    (plot) => Marker(
                      point: plot.position,
                      width: 10,
                      height: 10,
                      child: Container(
                        decoration: BoxDecoration(
                          color: plot.radarColor.withValues(alpha: 0.85),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.black, width: 1),
                        ),
                      ),
                    ),
                  ),
                if (showTracks)
                  ...tracks.values
                      .where(
                        (track) =>
                            (radars[track.radarKey]?.isVisible ?? false) &&
                            aircraftTrackFilters.matches(track),
                      )
                      .map(_buildTrackMarker),
              ],
            ),
          ],
        ),
        Positioned(
          top: 16,
          left: 16,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FloatingActionButton.small(
                tooltip: 'Filtros de aeronaves',
                onPressed: onOpenAircraftFilters,
                child: const Icon(Icons.filter_alt),
              ),
              const SizedBox(width: 8),
              PopupMenuButton<String>(
                tooltip: 'Diagramas de visibilidade',
                enabled: radars.isNotEmpty,
                onSelected: (selection) {
                  switch (selection) {
                    case 'single':
                      onOpenSingleVisibility();
                      break;
                    case 'combined':
                      onOpenCombinedVisibility();
                      break;
                    case 'hide':
                      onHideVisibility();
                      break;
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'single',
                    child: ListTile(
                      leading: Icon(Icons.radar),
                      title: Text('Analisar um radar'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'combined',
                    child: ListTile(
                      leading: Icon(Icons.hub),
                      title: Text('Combinar radares'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  if (visibilityDiagram != null)
                    const PopupMenuItem(
                      value: 'hide',
                      child: ListTile(
                        leading: Icon(Icons.visibility_off),
                        title: Text('Ocultar diagrama'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                ],
                child: IgnorePointer(
                  child: Material(
                    elevation: 6,
                    color: Theme.of(context).colorScheme.primaryContainer,
                    shape: const CircleBorder(),
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: Icon(
                        Icons.visibility,
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (visibilityDiagram != null)
          Positioned(
            top: 72,
            left: 16,
            child: _buildVisibilityLegend(visibilityDiagram!),
          ),
        if (selectedTrackId != null && tracks.containsKey(selectedTrackId))
          Positioned(
            top: 16,
            right: 16,
            child: AircraftDetailsCard(
              track: tracks[selectedTrackId]!,
              onClose: () => onSelectedTrackChanged(null),
            ),
          ),
      ],
    );
  }

  Marker _buildRadarMarker(BuildContext context, RadarSensor radar) {
    return Marker(
      point: radar.position,
      width: 70,
      height: 42,
      child: GestureDetector(
        onTap: () => showRadarDetailsDialog(
          context,
          radar,
          onOpenVisibility: () => onOpenRadarVisibility(radar),
        ),
        child: Column(
          children: [
            Icon(Icons.radar, color: radar.color, size: 22),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              color: Colors.black87,
              child: Text(
                radar.key,
                style: TextStyle(
                  color: radar.color,
                  fontSize: 9,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVisibilityLegend(VisibilityDiagram diagram) {
    final visibleColorCount = diagram.radarKeys.length.clamp(
      1,
      VisibilityDiagram.coverageColors.length - 1,
    );
    return Card(
      color: const Color(0xE61E2229),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              diagram.description,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
            Text(
              'Radares ${diagram.radarKeys.join(', ')} · '
              '${diagram.maximumRangeNm.toStringAsFixed(0)} NM',
              style: const TextStyle(color: Color(0xFFD0D7DE), fontSize: 11),
            ),
            const SizedBox(height: 6),
            for (var count = 1; count <= visibleColorCount; count++)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    color: _visibilityColor(count),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    count == 6 && diagram.radarKeys.length > 6
                        ? '6+ radares'
                        : '$count ${count == 1 ? 'radar' : 'radares'}',
                    style: const TextStyle(color: Colors.white, fontSize: 10),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Color _visibilityColor(int count) {
    final color = VisibilityDiagram.coverageColors[count];
    return Color.fromARGB(color.$4, color.$1, color.$2, color.$3);
  }

  Marker _buildTrackMarker(AircraftTrack track) {
    final isSelected = track.id == selectedTrackId;
    final showLabel = track.id == hoveredTrackId;
    final iconSize = isSelected ? 26.0 : 22.0;
    final isPsrOnly = track.isPsrOnly == true;
    final isHelicopter = (track.squawk ?? '').trim() == '0100';
    final helicopterOrientation = isHelicopter
        ? helicopterIconOrientationForHeading(track.heading)
        : null;
    final iconRotationDegrees =
        helicopterOrientation?.rotationDegrees ??
        (track.heading - (isPsrOnly ? 45 : 0));
    final isSms = [
      '7777',
      '7776',
      '7775',
    ].contains((track.squawk ?? '').trim());

    return Marker(
      point: track.position,
      width: 44,
      height: 44,
      alignment: Alignment.center,
      child: MouseRegion(
        onEnter: (_) => onHoveredTrackChanged(track.id),
        onExit: (_) {
          if (hoveredTrackId == track.id) onHoveredTrackChanged(null);
        },
        child: GestureDetector(
          onTap: () => onSelectedTrackChanged(isSelected ? null : track.id),
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              if (isSelected)
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: track.radarColor, width: 2),
                  ),
                ),
              Transform.rotate(
                angle: iconRotationDegrees * (math.pi / 180),
                child: isHelicopter
                    ? Transform.flip(
                        flipX: helicopterOrientation!.flipHorizontally,
                        child: Text(
                          '🚁',
                          style: TextStyle(fontSize: iconSize, height: 1),
                        ),
                      )
                    : isPsrOnly
                    ? Icon(
                        Icons.rocket_launch,
                        color: track.radarColor,
                        size: iconSize,
                      )
                    : isSms
                    ? Icon(
                        Icons.cell_tower,
                        color: track.radarColor,
                        size: iconSize,
                      )
                    : Icon(
                        Icons.airplanemode_active,
                        color: track.radarColor,
                        size: iconSize,
                      ),
              ),
              if (showLabel)
                Positioned(
                  top: 30,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        border: Border.all(
                          color: track.radarColor.withValues(alpha: 0.7),
                          width: 0.8,
                        ),
                      ),
                      constraints: const BoxConstraints(maxWidth: 180),
                      child: Text(
                        '${track.label}\n'
                        'FL${track.flightLevel.round()}\n'
                        'SSR: ${_formatAmplitude(track.ssrAmplitudeDbm)} | '
                        'PSR: ${_formatAmplitude(track.psrAmplitudeDbm)}\n'
                        'Respostas SSR: ${track.ssrReplyCount ?? 'N/D'}',
                        style: TextStyle(
                          color: track.radarColor,
                          fontSize: 9,
                          fontWeight: FontWeight.w500,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatAmplitude(int? amplitudeDbm) =>
      amplitudeDbm == null ? 'N/D' : '$amplitudeDbm dBm';

  Color _weatherColor(int intensity) {
    switch (intensity.clamp(0, 7)) {
      case 0:
        return Colors.lightBlueAccent.withValues(alpha: 0.55);
      case 1:
        return Colors.cyanAccent.withValues(alpha: 0.65);
      case 2:
        return Colors.greenAccent.withValues(alpha: 0.7);
      case 3:
        return Colors.limeAccent.withValues(alpha: 0.75);
      case 4:
        return Colors.yellowAccent.withValues(alpha: 0.78);
      case 5:
        return Colors.orangeAccent.withValues(alpha: 0.82);
      case 6:
        return Colors.deepOrangeAccent.withValues(alpha: 0.85);
      case 7:
      default:
        return Colors.redAccent.withValues(alpha: 0.9);
    }
  }

  List<Polyline> _buildWeatherHatching(WeatherVector vector, Color color) {
    if (!vector.isContour || vector.points.length < 3) return const [];
    final points = vector.points;
    var minLat = points.first.latitude;
    var maxLat = minLat;
    var minLon = points.first.longitude;
    var maxLon = minLon;
    for (final point in points) {
      if (point.latitude < minLat) minLat = point.latitude;
      if (point.latitude > maxLat) maxLat = point.latitude;
      if (point.longitude < minLon) minLon = point.longitude;
      if (point.longitude > maxLon) maxLon = point.longitude;
    }
    final latSpan = maxLat - minLat;
    final lonSpan = maxLon - minLon;
    if (latSpan <= 0 && lonSpan <= 0) return const [];

    const lines = 6;
    final hatchColor = color.withValues(
      alpha: (color.a * 0.55).clamp(0.0, 1.0),
    );
    final result = <Polyline>[];

    List<double> intersectionsAtLatitude(double latitude) {
      final longitudes = <double>[];
      for (int i = 0, j = points.length - 1; i < points.length; j = i++) {
        final yi = points[i].latitude;
        final xi = points[i].longitude;
        final yj = points[j].latitude;
        final xj = points[j].longitude;
        final dy = yj - yi;
        if (dy.abs() < 1e-12) continue;
        final t = (latitude - yi) / dy;
        if (t > 0 && t <= 1) longitudes.add(xi + t * (xj - xi));
      }
      longitudes.sort();
      return longitudes;
    }

    List<double> intersectionsAtLongitude(double longitude) {
      final latitudes = <double>[];
      for (int i = 0, j = points.length - 1; i < points.length; j = i++) {
        final yi = points[i].latitude;
        final xi = points[i].longitude;
        final yj = points[j].latitude;
        final xj = points[j].longitude;
        final dx = xj - xi;
        if (dx.abs() < 1e-12) continue;
        final t = (longitude - xi) / dx;
        if (t > 0 && t <= 1) latitudes.add(yi + t * (yj - yi));
      }
      latitudes.sort();
      return latitudes;
    }

    if (vector.shadingNorth90) {
      final step = latSpan > 0 ? latSpan / (lines + 1) : 0.0;
      for (int k = 1; k <= lines; k++) {
        final latitude = minLat + step * k;
        final intersections = intersectionsAtLatitude(latitude);
        for (int i = 0; i + 1 < intersections.length; i += 2) {
          result.add(
            Polyline(
              points: [
                LatLng(latitude, intersections[i]),
                LatLng(latitude, intersections[i + 1]),
              ],
              strokeWidth: 1.2,
              color: hatchColor,
            ),
          );
        }
      }
    } else {
      final step = lonSpan > 0 ? lonSpan / (lines + 1) : 0.0;
      for (int k = 1; k <= lines; k++) {
        final longitude = minLon + step * k;
        final intersections = intersectionsAtLongitude(longitude);
        for (int i = 0; i + 1 < intersections.length; i += 2) {
          result.add(
            Polyline(
              points: [
                LatLng(intersections[i], longitude),
                LatLng(intersections[i + 1], longitude),
              ],
              strokeWidth: 1.2,
              color: hatchColor,
            ),
          );
        }
      }
    }
    return result;
  }
}
