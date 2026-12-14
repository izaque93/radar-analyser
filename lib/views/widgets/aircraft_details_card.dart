import 'package:material_ui/material_ui.dart';

import '../../models/aircraft_track.dart';
import 'radar_power_history_chart.dart';

class AircraftDetailsCard extends StatelessWidget {
  final AircraftTrack track;
  final VoidCallback onClose;

  const AircraftDetailsCard({
    required this.track,
    required this.onClose,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final altitudeFeet = (track.flightLevel * 100).round();
    final speedText = track.speedKt != null
        ? '${track.speedKt!.round()} kt'
        : 'N/D';
    final garblingRate = track.mode3ACodeDetectionCount == 0
        ? 'N/D'
        : '${(track.mode3AGarbledDetectionCount * 100 / track.mode3ACodeDetectionCount).toStringAsFixed(1)}% '
              '(${track.mode3AGarbledDetectionCount}/${track.mode3ACodeDetectionCount})';
    final plotCharacteristicRows = <Widget>[
      if (track.ssrPlotRunlengthKm != null)
        _detailRow(
          'Comprimento plot SSR (I048/130)',
          '${track.ssrPlotRunlengthKm!.toStringAsFixed(2)} km',
        ),
      if (track.ssrReplyCount != null)
        _detailRow(
          'Respostas SSR recebidas (I048/130)',
          track.ssrReplyCount.toString(),
        ),
      if (track.ssrAmplitudeDbm != null)
        _detailRow('Potência SSR (I048/130)', '${track.ssrAmplitudeDbm} dBm'),
      if (track.psrPlotRunlengthKm != null)
        _detailRow(
          'Comprimento plot PSR (I048/130)',
          '${track.psrPlotRunlengthKm!.toStringAsFixed(2)} km',
        ),
      if (track.psrAmplitudeDbm != null)
        _detailRow('Potência PSR (I048/130)', '${track.psrAmplitudeDbm} dBm'),
      if (track.psrSsrRangeDifferenceNm != null)
        _detailRow(
          'Diferença de alcance PSR/SSR',
          '${track.psrSsrRangeDifferenceNm!.toStringAsFixed(3)} NM',
        ),
      if (track.psrSsrAzimuthDifferenceDeg != null)
        _detailRow(
          'Diferença azimutal PSR/SSR',
          '${track.psrSsrAzimuthDifferenceDeg!.toStringAsFixed(3)}°',
        ),
    ];

    return Container(
      width: 320,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1E2229).withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: track.radarColor.withValues(alpha: 0.8),
          width: 1.5,
        ),
        boxShadow: const [
          BoxShadow(
            color: Colors.black54,
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(Icons.flight, color: track.radarColor, size: 18),
                    const SizedBox(width: 6),
                    Text(
                      track.label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: const Icon(
                    Icons.close,
                    color: Colors.white70,
                    size: 18,
                  ),
                  onPressed: onClose,
                ),
              ],
            ),
            const Divider(color: Colors.white24, height: 16),
            _detailRow(
              'Callsign (I048/240)',
              track.callsign?.isNotEmpty == true ? track.callsign! : '---',
            ),
            _detailRow('Endereço ICAO (24-bit)', track.icao ?? '---'),
            _detailRow('Squawk Mode-3/A', track.squawk ?? '---'),
            _detailRow(
              'Track Number (I048/161)',
              track.trackNumber?.toString() ?? '---',
            ),
            const Divider(color: Colors.white12, height: 14),
            _detailRow(
              'Nível / Altitude',
              'FL${track.flightLevel.round()} ($altitudeFeet ft)',
            ),
            _detailRow('Velocidade Solo (GS)', speedText),
            _detailRow('Proa / Rumo', '${track.heading.toStringAsFixed(1)}°'),
            const Divider(color: Colors.white12, height: 14),
            const Text(
              'Validação e garbling (I048/070)',
              style: TextStyle(
                color: Color(0xFFD0D7DE),
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            _detailRow(
              'Código Mode-3/A validado',
              _formatStatus(track.mode3ACodeValidated),
            ),
            _detailRow(
              'Garbling atual',
              _formatStatus(track.mode3ACodeGarbled),
            ),
            _detailRow('Taxa de garbling', garblingRate),
            const Divider(color: Colors.white12, height: 14),
            const Text(
              'Histórico de potência (dBm)',
              style: TextStyle(
                color: Color(0xFFD0D7DE),
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            RadarPowerHistoryChart(samples: track.powerHistory),
            if (plotCharacteristicRows.isNotEmpty) ...[
              const Divider(color: Colors.white12, height: 14),
              const Text(
                'Características do Plot (I048/130)',
                style: TextStyle(
                  color: Color(0xFFD0D7DE),
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              ...plotCharacteristicRows,
            ],
            const Divider(color: Colors.white12, height: 14),
            _detailRow(
              'Coordenadas',
              '${track.position.latitude.toStringAsFixed(4)}, '
                  '${track.position.longitude.toStringAsFixed(4)}',
            ),
            _detailRow(
              'Polar Radar (ρ / θ)',
              '${track.rhoNm.toStringAsFixed(1)} NM / '
                  '${track.thetaDeg.toStringAsFixed(1)}°',
            ),
            _detailRow(
              'Sensor (SAC / SIC)',
              '${track.sac ?? '-'} / ${track.sic ?? '-'}',
            ),
          ],
        ),
      ),
    );
  }
}

String _formatStatus(bool? value) {
  if (value == null) return 'N/D';
  return value ? 'Sim' : 'Não';
}

Widget _detailRow(String title, String value) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 2.5),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              color: Color(0xFFD0D7DE),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w500,
              fontSize: 11,
            ),
          ),
        ),
      ],
    ),
  );
}
