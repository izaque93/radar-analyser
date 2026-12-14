import 'package:material_ui/material_ui.dart';

import '../../models/radar_sensor.dart';
import '../../models/visibility_diagram.dart';

typedef ImportSrtmTerrain = Future<int> Function();
typedef GenerateVisibilityDiagram = Future<VisibilityDiagram> Function({
  required List<RadarSensor> radars,
  required Map<String, double> antennaHeights,
  required double maximumRangeNm,
  required VisibilityTargetMode mode,
  required double targetValue,
  required void Function(double progress) onProgress,
});

class VisibilityAnalysisDialog extends StatefulWidget {
  final List<RadarSensor> radars;
  final String? initialRadarKey;
  final bool allowMultipleRadars;
  final int terrainTileCount;
  final ImportSrtmTerrain onImportTerrain;
  final GenerateVisibilityDiagram onGenerate;

  const VisibilityAnalysisDialog({
    required this.radars,
    required this.allowMultipleRadars,
    required this.terrainTileCount,
    required this.onImportTerrain,
    required this.onGenerate,
    this.initialRadarKey,
    super.key,
  });

  @override
  State<VisibilityAnalysisDialog> createState() =>
      _VisibilityAnalysisDialogState();
}

class _VisibilityAnalysisDialogState extends State<VisibilityAnalysisDialog> {
  late final Map<String, TextEditingController> _antennaHeightControllers;
  final _rangeController = TextEditingController(text: '250');
  final _targetController = TextEditingController(text: '100');
  final Set<String> _selectedRadarKeys = {};
  VisibilityTargetMode _mode = VisibilityTargetMode.flightLevel;
  String? _message;
  bool _isWorking = false;
  double _progress = 0;
  int _terrainTileCount = 0;

  @override
  void initState() {
    super.initState();
    _terrainTileCount = widget.terrainTileCount;
    _antennaHeightControllers = {
      for (final radar in widget.radars)
        radar.key: TextEditingController(
          text: radar.antennaHeightAboveGroundMeters.toStringAsFixed(1),
        ),
    };
    if (widget.initialRadarKey != null) {
      _selectedRadarKeys.add(widget.initialRadarKey!);
    } else if (widget.radars.isNotEmpty) {
      _selectedRadarKeys.add(widget.radars.first.key);
    }
  }

  @override
  void dispose() {
    for (final controller in _antennaHeightControllers.values) {
      controller.dispose();
    }
    _rangeController.dispose();
    _targetController.dispose();
    super.dispose();
  }

  void _toggleRadar(RadarSensor radar, bool selected) {
    setState(() {
      if (!widget.allowMultipleRadars) _selectedRadarKeys.clear();
      if (selected) {
        _selectedRadarKeys.add(radar.key);
      } else {
        _selectedRadarKeys.remove(radar.key);
      }
    });
  }

  Future<void> _importTerrain() async {
    setState(() {
      _isWorking = true;
      _message = 'Importando tiles de relevo...';
    });
    try {
      final count = await widget.onImportTerrain();
      if (!mounted) return;
      setState(() {
        _terrainTileCount = count;
        _message = count > 0
            ? '$count tiles SRTM HGT carregados.'
            : 'Importação cancelada.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _message = 'Falha ao importar o relevo: $error');
    } finally {
      if (mounted) setState(() => _isWorking = false);
    }
  }

  Future<void> _generateDiagram() async {
    final selectedRadars = widget.radars
        .where((radar) => _selectedRadarKeys.contains(radar.key))
        .toList(growable: false);
    final range = double.tryParse(_rangeController.text.replaceAll(',', '.'));
    final target = double.tryParse(_targetController.text.replaceAll(',', '.'));
    if (selectedRadars.isEmpty) {
      setState(() => _message = 'Selecione ao menos um radar.');
      return;
    }
    if (range == null || !range.isFinite || range <= 0 || range > 250) {
      setState(() => _message = 'O alcance deve estar entre 0 e 250 NM.');
      return;
    }
    if (target == null ||
        !target.isFinite ||
        (_mode == VisibilityTargetMode.flightLevel &&
            (target < 0 || target > 600)) ||
        (_mode == VisibilityTargetMode.elevationAngle &&
            (target < -5 || target > 45))) {
      setState(
        () => _message = _mode == VisibilityTargetMode.flightLevel
            ? 'Informe um FL entre 0 e 600.'
            : 'O ângulo deve estar entre -5° e 45°.',
      );
      return;
    }
    final heights = <String, double>{};
    for (final radar in selectedRadars) {
      final height = double.tryParse(
        _antennaHeightControllers[radar.key]!.text.replaceAll(',', '.'),
      );
      if (height == null || !height.isFinite || height < 0) {
        setState(
          () => _message =
              'Informe uma altura de antena válida para o radar ${radar.key}.',
        );
        return;
      }
      heights[radar.key] = height;
    }
    if (_terrainTileCount == 0) {
      setState(() => _message = 'Importe primeiro os tiles SRTM HGT.');
      return;
    }

    setState(() {
      _isWorking = true;
      _progress = 0;
      _message = 'Calculando visibilidade...';
    });
    try {
      await widget.onGenerate(
        radars: selectedRadars,
        antennaHeights: heights,
        maximumRangeNm: range,
        mode: _mode,
        targetValue: target,
        onProgress: (progress) {
          if (mounted) setState(() => _progress = progress);
        },
      );
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _message = 'Falha no cálculo: $error');
    } finally {
      if (mounted) setState(() => _isWorking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF1E2229),
      title: const Text(
        'Diagrama de visibilidade',
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: 20,
        ),
      ),
      content: SizedBox(
        width: 620,
        height: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.allowMultipleRadars
                    ? 'Selecione os radares a combinar. A cor indicará quantos '
                          'radares têm visada sobre cada área.'
                    : 'Selecione o radar para calcular a cobertura.',
                style: const TextStyle(color: Color(0xFFD0D7DE), fontSize: 14),
              ),
              const SizedBox(height: 8),
              ...widget.radars.map((radar) {
                final selected = _selectedRadarKeys.contains(radar.key);
                return Row(
                  children: [
                    widget.allowMultipleRadars
                        ? Checkbox(
                            value: selected,
                            onChanged: _isWorking
                                ? null
                                : (value) =>
                                      _toggleRadar(radar, value ?? false),
                          )
                        : IconButton(
                            tooltip: 'Selecionar radar ${radar.key}',
                            onPressed: _isWorking
                                ? null
                                : () => _toggleRadar(radar, true),
                            icon: Icon(
                              selected
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_unchecked,
                              color: selected
                                  ? radar.color
                                  : const Color(0xFFD0D7DE),
                            ),
                          ),
                    Expanded(
                      child: Text(
                        'Radar ${radar.key}',
                        style: TextStyle(
                          color: radar.color.computeLuminance() > 0.45
                              ? radar.color
                              : const Color(0xFF51C9FF),
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 128,
                      child: TextField(
                        controller: _antennaHeightControllers[radar.key],
                        enabled: !_isWorking,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Antena AGL (m)',
                          isDense: true,
                          labelStyle: TextStyle(
                            color: Color(0xFFD0D7DE),
                            fontSize: 12,
                          ),
                          floatingLabelStyle: TextStyle(
                            color: Color(0xFF51C9FF),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              }),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _isWorking ? null : _importTerrain,
                icon: const Icon(Icons.terrain),
                label: Text(
                  _terrainTileCount == 0
                      ? 'Importar relevo SRTM HGT'
                      : 'Relevo importado ($_terrainTileCount tiles)',
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'Selecione tiles .hgt de 1° × 1° baixados da NASA. '
                  'O conjunto precisa cobrir os radares e as áreas analisadas.',
                  style: TextStyle(color: Color(0xFFCDD6DF), fontSize: 12),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<VisibilityTargetMode>(
                initialValue: _mode,
                decoration: const InputDecoration(
                  labelText: 'Parâmetro de visibilidade',
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(
                    value: VisibilityTargetMode.flightLevel,
                    child: Text('Por nível de voo (FL)'),
                  ),
                  DropdownMenuItem(
                    value: VisibilityTargetMode.elevationAngle,
                    child: Text('Por ângulo de elevação'),
                  ),
                ],
                onChanged: _isWorking
                    ? null
                    : (mode) {
                        if (mode == null) return;
                        setState(() {
                          _mode = mode;
                          _targetController.text =
                              mode == VisibilityTargetMode.flightLevel
                              ? '100'
                              : '0';
                        });
                      },
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _targetController,
                      enabled: !_isWorking,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: InputDecoration(
                        labelText: _mode == VisibilityTargetMode.flightLevel
                            ? 'Nível de voo (FL)'
                            : 'Elevação da linha de visada (°)',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _rangeController,
                      enabled: !_isWorking,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Alcance máximo (NM)',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Azimute: 0,25° · amostragem do terreno: até 90 m · '
                  'curvatura terrestre com raio efetivo 4/3. FL é tratado '
                  'como altitude padrão em relação ao nível médio do mar.',
                  style: TextStyle(color: Color(0xFFCDD6DF), fontSize: 12),
                ),
              ),
              if (_isWorking) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(value: _progress),
              ],
              if (_message != null) ...[
                const SizedBox(height: 8),
                Text(
                  _message!,
                  style: const TextStyle(
                    color: Color(0xFFF0F3F6),
                    fontSize: 13,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isWorking ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: _isWorking ? null : _generateDiagram,
          icon: const Icon(Icons.visibility),
          label: const Text('Calcular'),
        ),
      ],
    );
  }
}
