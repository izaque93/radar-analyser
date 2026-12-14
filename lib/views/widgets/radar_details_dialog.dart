import 'package:material_ui/material_ui.dart';

import '../../models/radar_sensor.dart';

void showRadarDetailsDialog(
  BuildContext context,
  RadarSensor sensor, {
  VoidCallback? onOpenVisibility,
}) {
  final snapshot = sensor.lastNorthMessage;
  const statusLabels = <String, String>{
    'releasedForOperationalUse': 'Liberado para operação',
    'rdpChain': 'Cadeia RDP',
    'rdpChainResetOrRestart': 'Reset/reinício da cadeia RDP',
    'rdpOverload': 'Sobrecarga RDP',
    'transmissionOverload': 'Sobrecarga de transmissão',
    'monitoringSystemDisconnected': 'Sistema de monitoração desconectado',
    'timeSourceValid': 'Fonte de tempo válida',
    'psrSelectedAntenna': 'Antena PSR selecionada',
    'psrChannelSelection': 'Seleção de canal PSR',
    'psrOverload': 'Sobrecarga PSR',
    'psrMonitoringSystemDisconnected': 'Monitoração PSR desconectada',
    'ssrSelectedAntenna': 'Antena SSR selecionada',
    'ssrChannelSelection': 'Seleção de canal SSR',
    'ssrOverload': 'Sobrecarga SSR',
    'ssrMonitoringSystemDisconnected': 'Monitoração SSR desconectada',
    'mdsSelectedAntenna': 'Antena MDS selecionada',
    'mdsChannelSelection': 'Seleção de canal MDS',
    'mdsOverload': 'Sobrecarga MDS',
    'mdsMonitoringSystemDisconnected': 'Monitoração MDS desconectada',
    'surveillanceCoordinateChannel': 'Canal de coordenadas de vigilância',
    'dataLinkChannel': 'Canal de enlace de dados',
    'surveillanceCoordinateOverload':
        'Sobrecarga das coordenadas de vigilância',
    'dataLinkOverload': 'Sobrecarga do enlace de dados',
  };

  showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: const Color(0xFF1E2229),
      title: Row(
        children: [
          Icon(Icons.radar, color: sensor.color, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Radar ${sensor.key}',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Última mensagem CAT 034 de norte',
                style: TextStyle(
                  color: Colors.cyanAccent,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              if (snapshot == null)
                const Text(
                  'Nenhuma mensagem de norte CAT 034 recebida.',
                  style: TextStyle(color: Color(0xFFD0D7DE), fontSize: 13),
                )
              else ...[
                if (snapshot.timeOfDaySeconds != null)
                  _infoItem(
                    'I034/030 — Hora do dia',
                    _formatTimeOfDay(snapshot.timeOfDaySeconds!),
                  ),
                if (snapshot.antennaRotationPeriodSeconds != null)
                  _infoItem(
                    'I034/041 — Período de rotação',
                    '${snapshot.antennaRotationPeriodSeconds!.toStringAsFixed(3)} s',
                  ),
                if (snapshot.systemConfigurationAndStatus.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'I034/050 — Configuração e estado do sistema',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  ...snapshot.systemConfigurationAndStatus.entries.map(
                    (entry) => _infoItem(
                      statusLabels[entry.key] ?? _humanize(entry.key),
                      _formatValue(entry.value),
                    ),
                  ),
                ],
                if (snapshot.messageCounts.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'I034/070 — Contagem de mensagens',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  ...snapshot.messageCounts.map(
                    (item) =>
                        _infoItem(_humanize(item.type), item.count.toString()),
                  ),
                ],
                if (snapshot.timeOfDaySeconds == null &&
                    snapshot.antennaRotationPeriodSeconds == null &&
                    snapshot.systemConfigurationAndStatus.isEmpty &&
                    snapshot.messageCounts.isEmpty)
                  const Text(
                    'Os campos 030, 041, 050 e 070 não vieram nessa mensagem.',
                    style: TextStyle(color: Colors.white70),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (onOpenVisibility != null)
          TextButton.icon(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                onOpenVisibility();
              });
            },
            icon: const Icon(Icons.visibility),
            label: const Text('Diagrama de visibilidade'),
          ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Fechar'),
        ),
      ],
    ),
  );
}

Widget _infoItem(String label, String value) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFFD0D7DE),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(value, style: const TextStyle(color: Colors.white, fontSize: 12)),
      ],
    ),
  );
}

String _formatTimeOfDay(double seconds) {
  final totalMilliseconds = (seconds * 1000).round();
  final hours = totalMilliseconds ~/ Duration.millisecondsPerHour;
  final minutes = (totalMilliseconds ~/ Duration.millisecondsPerMinute) % 60;
  final wholeSeconds =
      (totalMilliseconds ~/ Duration.millisecondsPerSecond) % 60;
  final milliseconds = totalMilliseconds % 1000;

  return '${hours.toString().padLeft(2, '0')}:'
      '${minutes.toString().padLeft(2, '0')}:'
      '${wholeSeconds.toString().padLeft(2, '0')}.'
      '${milliseconds.toString().padLeft(3, '0')} UTC';
}

String _formatValue(Object? value) {
  if (value is bool) return value ? 'Sim' : 'Não';
  if (value is String) return _humanize(value);
  return value?.toString() ?? 'Não recebido';
}

String _humanize(String value) {
  return value
      .replaceAllMapped(
        RegExp(r'([a-z])([A-Z])'),
        (match) => '${match[1]} ${match[2]}',
      )
      .replaceAll('_', ' ');
}
