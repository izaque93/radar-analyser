import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/aircraft_track_filters.dart';

class AircraftFiltersDialog extends StatefulWidget {
  final AircraftTrackFilters initialFilters;

  const AircraftFiltersDialog({required this.initialFilters, super.key});

  @override
  State<AircraftFiltersDialog> createState() => _AircraftFiltersDialogState();
}

class _AircraftFiltersDialogState extends State<AircraftFiltersDialog> {
  late final TextEditingController _codeAController;
  late final TextEditingController _minimumFlightLevelController;
  late final TextEditingController _maximumFlightLevelController;
  late bool _codeAEnabled;
  late bool _altitudeEnabled;
  late bool _psrEnabled;
  late bool _ssrEnabled;
  late bool _combinedEnabled;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    final filters = widget.initialFilters;
    _codeAController = TextEditingController(text: filters.codeA);
    _minimumFlightLevelController = TextEditingController(
      text: filters.minimumFlightLevel?.toString() ?? '',
    );
    _maximumFlightLevelController = TextEditingController(
      text: filters.maximumFlightLevel?.toString() ?? '',
    );
    _codeAEnabled = filters.codeAEnabled;
    _altitudeEnabled = filters.altitudeEnabled;
    _psrEnabled = filters.psrEnabled;
    _ssrEnabled = filters.ssrEnabled;
    _combinedEnabled = filters.combinedEnabled;
  }

  @override
  void dispose() {
    _codeAController.dispose();
    _minimumFlightLevelController.dispose();
    _maximumFlightLevelController.dispose();
    super.dispose();
  }

  double? _parseFlightLevel(TextEditingController controller) {
    final text = controller.text.trim().replaceAll(',', '.');
    return text.isEmpty ? null : double.tryParse(text);
  }

  void _applyFilters() {
    if (_codeAEnabled &&
        !RegExp(r'^[0-7]{4}$').hasMatch(_codeAController.text.trim())) {
      setState(() {
        _validationError = 'Código A deve ter quatro dígitos octais (0–7).';
      });
      return;
    }

    final minimumText = _minimumFlightLevelController.text.trim();
    final maximumText = _maximumFlightLevelController.text.trim();
    final minimum = _parseFlightLevel(_minimumFlightLevelController);
    final maximum = _parseFlightLevel(_maximumFlightLevelController);
    if (_altitudeEnabled &&
        ((minimumText.isEmpty && maximumText.isEmpty) ||
            (minimumText.isNotEmpty && minimum == null) ||
            (maximumText.isNotEmpty && maximum == null) ||
            (minimum != null && maximum != null && minimum > maximum))) {
      setState(() {
        _validationError =
            'Informe uma faixa FL válida; o mínimo não pode superar o máximo.';
      });
      return;
    }

    Navigator.of(context).pop(
      AircraftTrackFilters(
        codeAEnabled: _codeAEnabled,
        codeA: _codeAController.text.trim(),
        altitudeEnabled: _altitudeEnabled,
        minimumFlightLevel: minimum,
        maximumFlightLevel: maximum,
        psrEnabled: _psrEnabled,
        ssrEnabled: _ssrEnabled,
        combinedEnabled: _combinedEnabled,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF1E2229),
      title: const Text(
        'Filtros de aeronaves',
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
      ),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Código A exato (Mode 3/A)'),
                value: _codeAEnabled,
                onChanged: (value) => setState(() {
                  _codeAEnabled = value;
                  _validationError = null;
                }),
              ),
              if (_codeAEnabled)
                TextField(
                  controller: _codeAController,
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp('[0-7]')),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Código octal (0000–7777)',
                    isDense: true,
                  ),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Altitude (faixa de FL)'),
                value: _altitudeEnabled,
                onChanged: (value) => setState(() {
                  _altitudeEnabled = value;
                  _validationError = null;
                }),
              ),
              if (_altitudeEnabled)
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _minimumFlightLevelController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Mín. FL',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _maximumFlightLevelController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Máx. FL',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
              const Divider(),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('PSR'),
                subtitle: const Text('I048/020'),
                value: _psrEnabled,
                onChanged: (value) => setState(() => _psrEnabled = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('SSR'),
                subtitle: const Text('I048/020'),
                value: _ssrEnabled,
                onChanged: (value) => setState(() => _ssrEnabled = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Combinado PSR + SSR'),
                subtitle: const Text('I048/020'),
                value: _combinedEnabled,
                onChanged: (value) => setState(() => _combinedEnabled = value),
              ),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Todos os filtros ativos devem corresponder (E).',
                  style: TextStyle(fontSize: 12),
                ),
              ),
              if (_validationError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _validationError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () =>
              Navigator.of(context).pop(const AircraftTrackFilters()),
          child: const Text('Limpar filtros'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(onPressed: _applyFilters, child: const Text('Aplicar')),
      ],
    );
  }
}
