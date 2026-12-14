import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:radar_vig/services/preferences_service.dart';

import '../controllers/radar_controller.dart';
import '../models/aircraft_track.dart';
import '../models/aircraft_track_filters.dart';
import '../models/radar_plot.dart';
import '../models/radar_sensor.dart';
import '../models/srtm_terrain.dart';
import '../models/visibility_diagram.dart';
import '../models/weather_vector.dart';
import '../services/asterix_file_reader.dart';
import '../services/pcap_recorder.dart';
import '../services/asterix_udp_receiver.dart';
import '../services/visibility_calculator.dart';
import 'widgets/radar_details_dialog.dart';
import 'widgets/aircraft_filters_dialog.dart';
import 'widgets/radar_map_view.dart';
import 'widgets/visibility_analysis_dialog.dart';

class AsterixRadarWindowsApp extends StatefulWidget {
  const AsterixRadarWindowsApp({super.key});

  @override
  State<AsterixRadarWindowsApp> createState() => _AsterixRadarWindowsAppState();
}

class _AsterixRadarWindowsAppState extends State<AsterixRadarWindowsApp> {
  late final RadarController _controller;
  bool _isMulticastMode =
      false; // false = UDP Local (Unicast), true = Multicast
  List<NetworkInterface> _networkInterfaces = [];
  NetworkInterface? _selectedNetworkInterface;
  bool _useAllNetworkInterfaces = false;
  bool _hasChosenNetworkInterface = false;
  bool get _autoPositionRadar => _controller.autoPositionRadar;
  set _autoPositionRadar(bool value) => _controller.autoPositionRadar = value;
  Map<String, RadarSensor> get _radars => _controller.radars;
  Map<String, AircraftTrack> get _tracks => _controller.tracks;
  List<RadarPlot> get _plots => _controller.plots;
  List<WeatherVector> get _weatherVectors => _controller.weatherVectors;
  int get _cat008Records => _controller.cat008Records;
  set _cat008Records(int value) => _controller.cat008Records = value;
  int get _cat008Vectors => _controller.cat008Vectors;
  set _cat008Vectors(int value) => _controller.cat008Vectors = value;
  String? get _selectedRadarKeyForManualEdit =>
      _controller.selectedRadarKeyForManualEdit;
  set _selectedRadarKeyForManualEdit(String? value) =>
      _controller.selectedRadarKeyForManualEdit = value;
  Timer? _sweepTimer;

  String? _selectedTrackId;
  String? _hoveredTrackId;
  AircraftTrackFilters _aircraftTrackFilters = const AircraftTrackFilters();

  // Controles de visualização na interface
  bool _showTracks = true;
  bool _showPlots = false; // Começa desligado para manter a tela limpa
  bool _showWeather = true; // Vetores/contornos meteorológicos (CAT 008)
  String? _offlineTilesDirectory;
  bool _useOfflineMap = false;
  SrtmTerrain? _srtmTerrain;
  VisibilityDiagram? _visibilityDiagram;

  final MapController _mapController = MapController();
  double _playbackProgress = 0.0;
  int _currentPacket = 0;
  int _totalPackets = 0;
  bool _isDraggingSlider = false;

  // Controladores de Configuração na Tela
  final _latCtrl = TextEditingController(text: '-23.4356');
  final _lonCtrl = TextEditingController(text: '-46.4731');
  final _mcastIpCtrl = TextEditingController(text: '239.192.0.1');
  final _portCtrl = TextEditingController(text: '20110');

  static const LatLng _defaultRadarCenter = LatLng(-23.4356, -46.4731);

  // Conexões
  final AsterixUdpReceiver _udpReceiver = AsterixUdpReceiver();
  final PcapRecorder _pcapRecorder = PcapRecorder();
  final AsterixFilePlayer _filePlayer = AsterixFilePlayer();
  StreamSubscription? _fileSubscription;

  bool _isListeningNetwork = false;
  bool _isRecordingPcap = false;
  String? _pcapFilePath;
  String _statusMessage = kIsWeb
      ? 'Aguardando arquivo ASTERIX ou PCAP.'
      : 'Aguardando início (Rede Multicast ou Arquivo)';
  String? _loadedFileName;
  String? _loadedFilePath;
  Uint8List? _loadedFileBytes;
  @override
  void initState() {
    super.initState();

    _controller = RadarController(
      radarCenter: _defaultRadarCenter,
      isFilePaused: () => _filePlayer.isPaused,
      onRadarPositionChanged: _handleRadarPositionChanged,
    )..addListener(_handleControllerChanged);
    _loadNetworkInterfaces();
    _loadSavedPreferences();
  }

  Future<void> _loadNetworkInterfaces() async {
    if (kIsWeb) return;
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
      includeLinkLocal: false,
    );
    if (!mounted) return;

    NetworkInterface? preferredInterface;
    for (final networkInterface in interfaces) {
      if (networkInterface.name == 'Ethernet 3') {
        preferredInterface = networkInterface;
        break;
      }
    }

    setState(() {
      _networkInterfaces = interfaces;
      if (!_hasChosenNetworkInterface) {
        _selectedNetworkInterface = preferredInterface;
      }
    });
  }

  void _handleControllerChanged() {
    if (!mounted) return;
    _followSelectedAircraft();
    setState(() {});
  }

  void _followSelectedAircraft() {
    final selectedTrackId = _selectedTrackId;
    if (selectedTrackId == null) return;
    final track = _tracks[selectedTrackId];
    if (track == null) return;

    final camera = _mapController.camera;
    final latitudeDelta = (camera.center.latitude - track.position.latitude)
        .abs();
    final longitudeDelta = (camera.center.longitude - track.position.longitude)
        .abs();
    if (latitudeDelta > 0.000001 || longitudeDelta > 0.000001) {
      _mapController.move(track.position, camera.zoom);
    }
  }

  void _handleSelectedTrackChanged(String? trackId) {
    setState(() => _selectedTrackId = trackId);
    if (trackId != null) _followSelectedAircraft();
  }

  Future<void> _openAircraftFilters() async {
    final filters = await showDialog<AircraftTrackFilters>(
      context: context,
      builder: (context) =>
          AircraftFiltersDialog(initialFilters: _aircraftTrackFilters),
    );
    if (filters == null || !mounted) return;
    setState(() => _aircraftTrackFilters = filters);
  }

  Future<int> _importSrtmTerrain() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Selecione os tiles SRTM HGT',
      type: FileType.custom,
      allowedExtensions: ['hgt'],
      allowMultiple: true,
      withData: kIsWeb,
    );
    if (result == null) return _srtmTerrain?.tileCount ?? 0;

    final tiles = <SrtmHgtTile>[];
    for (final file in result.files) {
      final bytes = file.bytes;
      if (bytes != null) {
        tiles.add(SrtmHgtTile.fromBytes(file.name, bytes));
      } else if (!kIsWeb && file.path != null) {
        tiles.add(
          SrtmHgtTile.fromBytes(
            file.name,
            await File(file.path!).readAsBytes(),
          ),
        );
      } else {
        throw StateError('Não foi possível ler o arquivo ${file.name}.');
      }
    }

    final terrain = SrtmTerrain(tiles);
    if (mounted) setState(() => _srtmTerrain = terrain);
    return terrain.tileCount;
  }

  Future<void> _openVisibilityAnalysis({
    RadarSensor? radar,
    bool allowMultipleRadars = false,
  }) async {
    if (_radars.isEmpty) {
      setState(() => _statusMessage = 'Nenhum radar disponível para análise.');
      return;
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => VisibilityAnalysisDialog(
        radars: _radars.values.toList(growable: false),
        initialRadarKey: radar?.key,
        allowMultipleRadars: allowMultipleRadars,
        terrainTileCount: _srtmTerrain?.tileCount ?? 0,
        onImportTerrain: _importSrtmTerrain,
        onGenerate:
            ({
              required radars,
              required antennaHeights,
              required maximumRangeNm,
              required mode,
              required targetValue,
              required onProgress,
            }) async {
              final terrain = _srtmTerrain;
              if (terrain == null) {
                throw StateError(
                  'Importe os tiles SRTM HGT antes de calcular.',
                );
              }
              for (final selectedRadar in radars) {
                final height = antennaHeights[selectedRadar.key]!;
                selectedRadar.antennaHeightAboveGroundMeters = height;
                _controller
                        .preferences
                        .radarAntennaHeightsAboveGroundMeters[selectedRadar
                        .key] =
                    height;
              }
              await _controller.savePreferences();
              final diagram = await VisibilityCalculator.calculate(
                radars: radars,
                terrain: terrain,
                maximumRangeNm: maximumRangeNm,
                mode: mode,
                targetValue: targetValue,
                onProgress: onProgress,
              );
              if (mounted) {
                setState(() {
                  _visibilityDiagram = diagram;
                  _statusMessage = diagram.description;
                });
              }
              return diagram;
            },
      ),
    );
  }

  void _hideVisibilityDiagram() {
    setState(() => _visibilityDiagram = null);
  }

  void _handleRadarPositionChanged(RadarSensor sensor, bool isFirstRadar) {
    if (_selectedRadarKeyForManualEdit == sensor.key) {
      _latCtrl.text = sensor.position.latitude.toStringAsFixed(6);
      _lonCtrl.text = sensor.position.longitude.toStringAsFixed(6);
    }
    if (isFirstRadar) {
      _mapController.move(sensor.position, _mapController.camera.zoom);
    }
  }

  Future<void> _loadSavedPreferences() async {
    final loaded = await PreferencesService.load();
    _controller.loadPreferences(loaded);
    final offlineTilesDirectory = kIsWeb ? null : loaded.offlineTilesDirectory;
    final offlineDirectoryExists =
        !kIsWeb &&
        offlineTilesDirectory != null &&
        await Directory(offlineTilesDirectory).exists();
    if (!mounted) return;
    setState(() {
      if (_radars.isNotEmpty) {
        final first = _radars.values.first;
        _selectedRadarKeyForManualEdit = first.key;
        _latCtrl.text = first.position.latitude.toStringAsFixed(6);
        _lonCtrl.text = first.position.longitude.toStringAsFixed(6);
      }
      _offlineTilesDirectory = offlineTilesDirectory;
      _useOfflineMap = loaded.useOfflineMap && offlineTilesDirectory != null;
      if (_useOfflineMap && !offlineDirectoryExists) {
        _statusMessage =
            'Pasta de mapas offline indisponível: $offlineTilesDirectory';
      } else if (loaded.useOfflineMap && offlineTilesDirectory == null) {
        _statusMessage = 'Pasta offline não configurada; usando mapa online.';
      }
    });
  }

  Future<void> _selectOfflineTilesDirectory() async {
    try {
      final path = await FilePicker.platform.getDirectoryPath(
        dialogTitle: 'Selecione a pasta de tiles XYZ offline',
        initialDirectory: _offlineTilesDirectory,
      );
      if (path == null) return;
      if (!await Directory(path).exists()) {
        if (!mounted) return;
        setState(
          () => _statusMessage = 'A pasta selecionada não está disponível.',
        );
        return;
      }

      if (!mounted) return;
      setState(() {
        _offlineTilesDirectory = path;
        _useOfflineMap = true;
        _statusMessage = 'Mapa offline XYZ ativado.';
      });
      _controller.preferences
        ..offlineTilesDirectory = path
        ..useOfflineMap = true;
      await _controller.savePreferences();
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _statusMessage = 'Falha ao selecionar a pasta de mapas: $error',
      );
    }
  }

  Future<void> _setOfflineMapEnabled(bool enabled) async {
    if (enabled && _offlineTilesDirectory == null) {
      setState(
        () => _statusMessage = 'Selecione primeiro a pasta de tiles XYZ.',
      );
      return;
    }

    setState(() {
      _useOfflineMap = enabled;
      _statusMessage = enabled
          ? 'Mapa offline XYZ ativado.'
          : 'Mapa online ativado.';
    });
    _controller.preferences.useOfflineMap = enabled;
    await _controller.savePreferences();
  }

  Future<void> _updateRadarCoordinates() async {
    final lat = double.tryParse(_latCtrl.text.replaceAll(',', '.'));
    final lon = double.tryParse(_lonCtrl.text.replaceAll(',', '.'));
    if (lat == null || lon == null) return;

    final newPos = LatLng(lat, lon);

    _controller.setRadarPosition(newPos);
    setState(() {
      _statusMessage = kIsWeb
          ? 'Coordenada salva nas preferências do navegador.'
          : 'Coordenada salva em radar_preferences.json';
    });

    await _controller.savePreferences();
    _mapController.move(newPos, _mapController.camera.zoom);
  }

  /// Inicia ou para recepção UDP (Local Unicast ou Multicast)
  Future<void> _toggleNetworkSocket() async {
    if (_isListeningNetwork) {
      await _stopPcapRecording();
      await _udpReceiver.stop();
      if (!mounted) return;
      setState(() {
        _isListeningNetwork = false;
        _statusMessage = 'Rede desconectada';
      });
      return;
    }

    _stopFilePlayback();

    try {
      final int port = int.parse(_portCtrl.text.trim());
      var selectedInterface = _selectedNetworkInterface;
      if (selectedInterface == null && !_useAllNetworkInterfaces) {
        final availableInterfaces = _networkInterfaces.isNotEmpty
            ? _networkInterfaces
            : await NetworkInterface.list(
                type: InternetAddressType.IPv4,
                includeLoopback: false,
                includeLinkLocal: false,
              );
        for (final networkInterface in availableInterfaces) {
          if (networkInterface.name == 'Ethernet 3') {
            selectedInterface = networkInterface;
            break;
          }
        }
        if (selectedInterface == null) {
          throw StateError('A interface Ethernet 3 não foi encontrada.');
        }
        if (mounted) {
          setState(() {
            _networkInterfaces = availableInterfaces;
            _selectedNetworkInterface = selectedInterface;
          });
        }
      }

      final multicastAddress = _isMulticastMode
          ? InternetAddress(_mcastIpCtrl.text.trim())
          : null;

      await _udpReceiver.start(
        port: port,
        multicastAddress: multicastAddress,
        networkInterface: selectedInterface,
        onDatagram: (datagram, localAddress, localPort) {
          if (!_isRecordingPcap) return;
          _pcapRecorder.recordDatagram(
            datagram: datagram,
            localAddress: localAddress,
            localPort: localPort,
          );
        },
        onRecords: (records) {
          for (final record in records) {
            _processDecodedRecord(record);
          }
        },
        onError: (error, _) {
          unawaited(_stopPcapRecording());
          unawaited(_udpReceiver.stop());
          if (!mounted) return;
          setState(() {
            _isListeningNetwork = false;
            _statusMessage = 'Erro de recepção UDP: $error';
          });
        },
      );
      final statusText = multicastAddress != null
          ? 'Escutando Multicast ${multicastAddress.address}:$port'
          : 'Escutando UDP Local na porta $port';
      final interfaceStatus = selectedInterface == null
          ? ' todas as interfaces'
          : ' ${selectedInterface.name} '
                '(${selectedInterface.addresses.first.address})';

      setState(() {
        _isListeningNetwork = true;
        _statusMessage = '$statusText via$interfaceStatus';
      });
    } catch (e) {
      await _udpReceiver.stop();
      if (mounted) {
        setState(() => _statusMessage = 'Erro de Rede UDP: $e');
      }
    }
  }

  Future<void> _togglePcapRecording() async {
    if (_isRecordingPcap) {
      await _stopPcapRecording();
      return;
    }
    if (!_isListeningNetwork) return;

    String? selectedPath;
    try {
      selectedPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Salvar captura de rede',
        fileName: 'radar_capture.pcap',
        type: FileType.custom,
        allowedExtensions: ['pcap'],
      );
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() => _statusMessage = 'Erro ao selecionar o arquivo: $error');
      }
      return;
    }
    if (selectedPath == null || !mounted) return;

    final filePath = selectedPath.toLowerCase().endsWith('.pcap')
        ? selectedPath
        : '$selectedPath.pcap';
    try {
      await _pcapRecorder.start(
        filePath: filePath,
        onError: _handlePcapRecordingError,
      );
      if (!mounted) {
        await _pcapRecorder.stop();
        return;
      }

      setState(() {
        _isRecordingPcap = true;
        _pcapFilePath = filePath;
        _statusMessage = 'Gravando PCAP: $filePath';
      });
    } on FileSystemException catch (error) {
      if (mounted) {
        setState(() => _statusMessage = 'Erro ao criar PCAP: $error');
      }
    }
  }

  Future<void> _stopPcapRecording() async {
    if (!_isRecordingPcap) return;

    final filePath = _pcapFilePath;
    final packetCount = _pcapRecorder.packetCount;
    _isRecordingPcap = false;
    _pcapFilePath = null;
    if (mounted) setState(() {});

    try {
      await _pcapRecorder.stop();
      if (mounted) {
        setState(() {
          _statusMessage = 'Captura salva: $filePath ($packetCount datagramas)';
        });
      }
    } on FileSystemException catch (error) {
      if (mounted) {
        setState(() => _statusMessage = 'Erro ao finalizar PCAP: $error');
      }
    }
  }

  void _handlePcapRecordingError(Object error, StackTrace stackTrace) {
    if (!mounted) return;
    setState(() {
      _isRecordingPcap = false;
      _statusMessage = 'Erro na gravação PCAP: $error';
    });
  }

  /// Seleciona e reproduz arquivo binário ASTERIX
  Future<void> _pickAndPlayFile() async {
    if (_isListeningNetwork) await _toggleNetworkSocket();

    FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Selecione o arquivo de gravação ASTERIX',
        withData: kIsWeb,
      );
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Erro ao abrir arquivo: $error');
      return;
    }

    if (result == null) return;
    final file = result.files.single;
    _loadedFilePath = kIsWeb ? null : file.path;
    _loadedFileBytes = file.bytes;
    _loadedFileName = file.name;
    if (_loadedFileBytes == null && _loadedFilePath == null) {
      if (mounted) {
        setState(
          () => _statusMessage = 'Não foi possível ler o arquivo selecionado.',
        );
      }
      return;
    }
    _startFileFromPath();
  }

  void _startFileFromPath() {
    _controller.resetDataTimes();

    if (_loadedFileBytes == null && _loadedFilePath == null) return;
    _stopFilePlayback();

    setState(() {
      _statusMessage = 'Reproduzindo: $_loadedFileName';
      _playbackProgress = 0.0;
      _currentPacket = 0;
      _cat008Records = 0;
      _cat008Vectors = 0;
      _tracks.clear();
      _plots.clear();
      _weatherVectors.clear();
    });

    final playback = _loadedFileBytes == null
        ? _filePlayer.playFile(_loadedFilePath!)
        : _filePlayer.playBytes(_loadedFileBytes!);
    _fileSubscription = playback.listen(
      (rec) => _processDecodedRecord(rec),
      onDone: () {
        if (!mounted) return;
        setState(() {
          _statusMessage = 'Fim da leitura do arquivo.';
          _playbackProgress = 1.0;
        });
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!mounted) return;
        setState(() => _statusMessage = 'Erro ao reproduzir arquivo: $error');
      },
    );
  }

  void _stopFilePlayback() {
    _filePlayer.stop();
    _fileSubscription?.cancel();
    _fileSubscription = null;
  }

  void _processDecodedRecord(Map<String, dynamic> rec) {
    if (rec.containsKey('_progress') && !_isDraggingSlider) {
      setState(() {
        _playbackProgress = rec['_progress'];
        _currentPacket = rec['_packetIndex'] ?? 0;
        _totalPackets = rec['_totalPackets'] ?? 0;
      });
    }
    _controller.processRecord(rec);
  }

  @override
  void dispose() {
    unawaited(_udpReceiver.stop());
    unawaited(_pcapRecorder.stop());
    _stopFilePlayback();
    _controller
      ..removeListener(_handleControllerChanged)
      ..dispose();
    _latCtrl.dispose();
    _lonCtrl.dispose();
    _mcastIpCtrl.dispose();
    _portCtrl.dispose();
    _sweepTimer?.cancel();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 760;
          final controlPanel = Material(
            color: const Color(0xFF1E2229),
            child: SizedBox(
              width: isCompact ? constraints.maxWidth : 310,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Cabeçalho fixo no topo
                    const Text(
                      'RADAR ANALYSER (008/034/048)',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    const Divider(color: Colors.white24, height: 20),

                    // Área central com rolagem automática (evita overflow em qualquer altura de janela)
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.only(right: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // 1. Configuração da Antena
                            const Text(
                              '1. Coordenada da Antena Radar',
                              style: TextStyle(
                                color: Colors.cyanAccent,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: _buildTextField(_latCtrl, 'Latitude'),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _buildTextField(_lonCtrl, 'Longitude'),
                                ),
                              ],
                            ),
                            SwitchListTile(
                              dense: true,
                              visualDensity: VisualDensity.compact,
                              contentPadding: EdgeInsets.zero,
                              activeThumbColor: Colors.cyanAccent,
                              title: const Text(
                                'Auto-corrigir via CAT 034',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11,
                                ),
                              ),
                              value: _autoPositionRadar,
                              onChanged: (val) =>
                                  setState(() => _autoPositionRadar = val),
                            ),

                            const SizedBox(height: 8),
                            ElevatedButton.icon(
                              onPressed: _updateRadarCoordinates,
                              icon: const Icon(Icons.my_location, size: 16),
                              label: const Text('Aplicar Coordenada'),
                            ),
                            if (_radars.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              const Text(
                                'Radares Detectados (SAC/SIC):',
                                style: TextStyle(
                                  color: Colors.white60,
                                  fontSize: 11,
                                ),
                              ),
                              ..._radars.values.map(
                                (r) => Row(
                                  children: [
                                    Icon(
                                      Icons.circle,
                                      color: r.color,
                                      size: 10,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: InkWell(
                                        onTap: () {
                                          setState(() {
                                            _selectedRadarKeyForManualEdit =
                                                r.key;
                                            _latCtrl.text = r.position.latitude
                                                .toStringAsFixed(6);
                                            _lonCtrl.text = r.position.longitude
                                                .toStringAsFixed(6);
                                          });
                                          _mapController.move(
                                            r.position,
                                            _mapController.camera.zoom,
                                          );
                                        },
                                        child: Text(
                                          'Radar ${r.key}',
                                          style: TextStyle(
                                            color:
                                                _selectedRadarKeyForManualEdit ==
                                                    r.key
                                                ? Colors.cyanAccent
                                                : Colors.white,
                                            fontSize: 11,
                                            fontWeight:
                                                _selectedRadarKeyForManualEdit ==
                                                    r.key
                                                ? FontWeight.bold
                                                : FontWeight.normal,
                                          ),
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Informações CAT 034',
                                      icon: const Icon(
                                        Icons.info_outline,
                                        size: 18,
                                      ),
                                      onPressed: () => _showRadarDetails(r),
                                    ),
                                    Switch(
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      activeThumbColor: r.color,
                                      value: r.isVisible,
                                      onChanged: (val) =>
                                          setState(() => r.isVisible = val),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            if (kIsWeb) ...[
                              const Card(
                                color: Color(0xFF2C313A),
                                child: Padding(
                                  padding: EdgeInsets.all(12),
                                  child: Text(
                                    'Na versão web, abra um arquivo ASTERIX ou '
                                    'PCAP para reproduzir os dados. Navegadores '
                                    'não permitem escuta UDP direta; use a '
                                    'versão desktop para fluxo ao vivo.',
                                    style: TextStyle(
                                      color: Colors.white70,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ),
                              const Divider(color: Colors.white24, height: 22),
                            ],
                            if (!kIsWeb) ...[
                              const Divider(color: Colors.white24, height: 22),

                              // 2. Conexão de Rede UDP (Local ou Multicast)
                              const Text(
                                '2. Fluxo de Rede (UDP)',
                                style: TextStyle(
                                  color: Colors.cyanAccent,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Expanded(
                                    child: ChoiceChip(
                                      label: const Center(
                                        child: Text(
                                          'UDP Local',
                                          style: TextStyle(fontSize: 11),
                                        ),
                                      ),
                                      selected: !_isMulticastMode,
                                      selectedColor: Colors.cyanAccent
                                          .withValues(alpha: 0.3),
                                      backgroundColor: Colors.black26,
                                      labelStyle: TextStyle(
                                        color: !_isMulticastMode
                                            ? Colors.cyanAccent
                                            : Colors.white70,
                                      ),
                                      onSelected: _isListeningNetwork
                                          ? null
                                          : (selected) {
                                              if (selected) {
                                                setState(
                                                  () =>
                                                      _isMulticastMode = false,
                                                );
                                              }
                                            },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: ChoiceChip(
                                      label: const Center(
                                        child: Text(
                                          'Multicast',
                                          style: TextStyle(fontSize: 11),
                                        ),
                                      ),
                                      selected: _isMulticastMode,
                                      selectedColor: Colors.cyanAccent
                                          .withValues(alpha: 0.3),
                                      backgroundColor: Colors.black26,
                                      labelStyle: TextStyle(
                                        color: _isMulticastMode
                                            ? Colors.cyanAccent
                                            : Colors.white70,
                                      ),
                                      onSelected: _isListeningNetwork
                                          ? null
                                          : (selected) {
                                              if (selected) {
                                                setState(
                                                  () => _isMulticastMode = true,
                                                );
                                              }
                                            },
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              InputDecorator(
                                decoration: const InputDecoration(
                                  labelText: 'Interface de rede',
                                  isDense: true,
                                ),
                                child: DropdownButtonHideUnderline(
                                  child: DropdownButton<NetworkInterface?>(
                                    value: _selectedNetworkInterface,
                                    isExpanded: true,
                                    dropdownColor: const Color(0xFF2C313A),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                    ),
                                    items: [
                                      const DropdownMenuItem<NetworkInterface?>(
                                        value: null,
                                        child: Text('Todas as interfaces'),
                                      ),
                                      ..._networkInterfaces.map(
                                        (networkInterface) => DropdownMenuItem(
                                          value: networkInterface,
                                          child: Text(
                                            '${networkInterface.name} '
                                            '(índice ${networkInterface.index}) - '
                                            '${networkInterface.addresses.first.address}',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ),
                                    ],
                                    onChanged: _isListeningNetwork
                                        ? null
                                        : (networkInterface) => setState(() {
                                            _hasChosenNetworkInterface = true;
                                            _selectedNetworkInterface =
                                                networkInterface;
                                            _useAllNetworkInterfaces =
                                                networkInterface == null;
                                          }),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  if (_isMulticastMode) ...[
                                    Expanded(
                                      flex: 2,
                                      child: _buildTextField(
                                        _mcastIpCtrl,
                                        'IP Multicast',
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  Expanded(
                                    child: _buildTextField(
                                      _portCtrl,
                                      'Porta Local',
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _isListeningNetwork
                                      ? Colors.redAccent
                                      : Colors.green,
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: _toggleNetworkSocket,
                                icon: Icon(
                                  _isListeningNetwork
                                      ? Icons.stop
                                      : Icons.wifi_tethering,
                                  size: 18,
                                ),
                                label: Text(
                                  _isListeningNetwork
                                      ? 'Parar Escuta UDP'
                                      : (_isMulticastMode
                                            ? 'Conectar Multicast'
                                            : 'Escutar Porta Local'),
                                ),
                              ),
                              const SizedBox(height: 6),
                              ElevatedButton.icon(
                                onPressed: _isListeningNetwork
                                    ? _togglePcapRecording
                                    : null,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _isRecordingPcap
                                      ? Colors.redAccent
                                      : Colors.blueAccent,
                                  foregroundColor: Colors.white,
                                ),
                                icon: Icon(
                                  _isRecordingPcap
                                      ? Icons.stop
                                      : Icons.fiber_manual_record,
                                  size: 16,
                                ),
                                label: Text(
                                  _isRecordingPcap
                                      ? 'Parar gravação PCAP'
                                      : 'Gravar dados recebidos',
                                ),
                              ),
                              if (_isRecordingPcap)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    'PCAP: ${_pcapRecorder.packetCount} datagramas',
                                    style: const TextStyle(
                                      color: Colors.white60,
                                      fontSize: 10,
                                    ),
                                  ),
                                ),

                              const Divider(color: Colors.white24, height: 22),
                            ],

                            // 3. Leitura de Arquivo Gravado
                            const Text(
                              '3. Leitura de Arquivo Gravado',
                              style: TextStyle(
                                color: Colors.cyanAccent,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 8),
                            ElevatedButton.icon(
                              onPressed: _pickAndPlayFile,
                              icon: const Icon(Icons.folder_open, size: 18),
                              label: const Text('Abrir Arquivo ASTERIX'),
                            ),
                            if (_loadedFileName != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                _loadedFileName!,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 3.0,
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 6.0,
                                  ),
                                  overlayShape: const RoundSliderOverlayShape(
                                    overlayRadius: 12.0,
                                  ),
                                  activeTrackColor: Colors.cyanAccent,
                                  inactiveTrackColor: Colors.white24,
                                  thumbColor: Colors.cyanAccent,
                                ),
                                child: Slider(
                                  value: _playbackProgress.clamp(0.0, 1.0),
                                  onChangeStart: (_) =>
                                      setState(() => _isDraggingSlider = true),
                                  onChanged: (val) =>
                                      setState(() => _playbackProgress = val),
                                  onChangeEnd: (val) {
                                    setState(() {
                                      _isDraggingSlider = false;
                                      _tracks.clear();
                                      _plots.clear();
                                      _weatherVectors.clear();
                                      _cat008Records = 0;
                                      _cat008Vectors = 0;
                                      for (final sensor in _radars.values) {
                                        sensor.lastServiceTodSeconds = null;
                                        sensor.lastSectorTime = null;
                                        sensor.resetDataTime();
                                      }
                                    });
                                    _filePlayer.seekTo(val);
                                    if (!_filePlayer.isPlaying) {
                                      _startFileFromPath();
                                      Future.delayed(
                                        const Duration(milliseconds: 50),
                                        () {
                                          _filePlayer.seekTo(val);
                                        },
                                      );
                                    }
                                  },
                                ),
                              ),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Pacote $_currentPacket / $_totalPackets',
                                    style: const TextStyle(
                                      color: Colors.white54,
                                      fontSize: 10,
                                    ),
                                  ),
                                  Text(
                                    '${(_playbackProgress * 100).toStringAsFixed(0)}%',
                                    style: const TextStyle(
                                      color: Colors.cyanAccent,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  DropdownButton(
                                    dropdownColor: const Color(0xFF2C313A),
                                    value: _filePlayer.speedMultiplier,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                    ),
                                    items: [0.5, 1.0, 2.0, 5.0, 10.0]
                                        .map(
                                          (s) => DropdownMenuItem(
                                            value: s,
                                            child: Text('${s}x'),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: (val) {
                                      if (val != null) {
                                        setState(
                                          () =>
                                              _filePlayer.speedMultiplier = val,
                                        );
                                      }
                                    },
                                  ),
                                  IconButton(
                                    tooltip: _filePlayer.isPaused
                                        ? 'Retomar'
                                        : 'Pausar',
                                    icon: Icon(
                                      _filePlayer.isPaused
                                          ? Icons.play_arrow
                                          : Icons.pause,
                                      color: Colors.greenAccent,
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        if (_filePlayer.isPaused) {
                                          _filePlayer.resume();
                                          _statusMessage =
                                              'Reproduzindo: $_loadedFileName';
                                        } else if (_filePlayer.isPlaying) {
                                          _filePlayer.pause();
                                          _statusMessage =
                                              'Pausado: $_loadedFileName';
                                        } else {
                                          _startFileFromPath();
                                        }
                                      });
                                    },
                                  ),
                                  IconButton(
                                    tooltip: 'Reiniciar do início',
                                    icon: const Icon(
                                      Icons.replay,
                                      color: Colors.orangeAccent,
                                    ),
                                    onPressed: _startFileFromPath,
                                  ),
                                ],
                              ),
                            ],
                            const Divider(color: Colors.white24, height: 22),
                            // 4. Filtro de Camadas
                            const Text(
                              '4. Camadas de Visualização',
                              style: TextStyle(
                                color: Colors.cyanAccent,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 8),
                            if (!kIsWeb) ...[
                              OutlinedButton.icon(
                                onPressed: _selectOfflineTilesDirectory,
                                icon: const Icon(Icons.folder_open, size: 18),
                                label: const Text('Selecionar tiles XYZ'),
                              ),
                              if (_offlineTilesDirectory != null)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    left: 8,
                                    right: 8,
                                    bottom: 4,
                                  ),
                                  child: Text(
                                    _offlineTilesDirectory!,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white54,
                                      fontSize: 10,
                                    ),
                                  ),
                                ),
                              SwitchListTile(
                                dense: true,
                                visualDensity: VisualDensity.compact,
                                contentPadding: EdgeInsets.zero,
                                activeThumbColor: Colors.cyanAccent,
                                title: const Text(
                                  'Usar mapa offline',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                  ),
                                ),
                                subtitle: const Text(
                                  'Pasta no formato zoom/x/y.png',
                                  style: TextStyle(
                                    color: Colors.white54,
                                    fontSize: 10,
                                  ),
                                ),
                                value: _useOfflineMap,
                                onChanged: _offlineTilesDirectory == null
                                    ? null
                                    : _setOfflineMapEnabled,
                              ),
                            ],
                            SwitchListTile(
                              dense: true,
                              visualDensity: VisualDensity.compact,
                              contentPadding: EdgeInsets.zero,
                              activeThumbColor: Colors.greenAccent,
                              title: Text(
                                'Pistas / Tracks (${_tracks.length})',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                              ),
                              value: _showTracks,
                              onChanged: (val) =>
                                  setState(() => _showTracks = val),
                            ),
                            SwitchListTile(
                              dense: true,
                              visualDensity: VisualDensity.compact,
                              contentPadding: EdgeInsets.zero,
                              activeThumbColor: Colors.amberAccent,
                              title: Text(
                                'Plots Brutos (${_plots.length})',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                              ),
                              value: _showPlots,
                              onChanged: (val) =>
                                  setState(() => _showPlots = val),
                            ),
                            SwitchListTile(
                              dense: true,
                              visualDensity: VisualDensity.compact,
                              contentPadding: EdgeInsets.zero,
                              activeThumbColor: Colors.cyanAccent,
                              title: Text(
                                'Nuvens CAT 008 (${_weatherVectors.length})',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                              ),
                              subtitle: Text(
                                'Reg.: $_cat008Records  Vet.: $_cat008Vectors',
                                style: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 10,
                                ),
                              ),
                              value: _showWeather,
                              onChanged: (val) =>
                                  setState(() => _showWeather = val),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Rodapé de Status sempre visível na parte inferior
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.black45,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Alvos ativos: ${_tracks.length + _plots.length}',
                            style: const TextStyle(
                              color: Colors.greenAccent,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'CAT008: $_cat008Records reg. / $_cat008Vectors vet. (${_weatherVectors.length} visíveis)',
                            style: const TextStyle(
                              color: Colors.cyanAccent,
                              fontSize: 11,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _statusMessage,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );

          return Flex(
            direction: isCompact ? Axis.vertical : Axis.horizontal,
            children: [
              if (isCompact)
                SizedBox(
                  height: constraints.maxHeight * 0.52,
                  child: controlPanel,
                )
              else
                controlPanel,
              Expanded(
                child: RadarMapView(
                  controller: _controller,
                  mapController: _mapController,
                  showTracks: _showTracks,
                  showPlots: _showPlots,
                  showWeather: _showWeather,
                  offlineTilesDirectory: _useOfflineMap
                      ? _offlineTilesDirectory
                      : null,
                  aircraftTrackFilters: _aircraftTrackFilters,
                  selectedTrackId: _selectedTrackId,
                  hoveredTrackId: _hoveredTrackId,
                  onOpenAircraftFilters: _openAircraftFilters,
                  onBackgroundTap: () {
                    if (_selectedTrackId != null) {
                      setState(() => _selectedTrackId = null);
                    }
                  },
                  onSelectedTrackChanged: _handleSelectedTrackChanged,
                  onHoveredTrackChanged: (trackId) {
                    setState(() => _hoveredTrackId = trackId);
                  },
                  onOpenRadarVisibility: (radar) =>
                      _openVisibilityAnalysis(radar: radar),
                  onOpenSingleVisibility: () => _openVisibilityAnalysis(),
                  onOpenCombinedVisibility: () =>
                      _openVisibilityAnalysis(allowMultipleRadars: true),
                  onHideVisibility: _hideVisibilityDiagram,
                  visibilityDiagram: _visibilityDiagram,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTextField(TextEditingController ctrl, String label) {
    return TextField(
      controller: ctrl,
      style: const TextStyle(color: Colors.white, fontSize: 12),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white54, fontSize: 11),
        isDense: true,
        enabledBorder: const OutlineInputBorder(
          borderSide: BorderSide(color: Colors.white24),
        ),
        focusedBorder: const OutlineInputBorder(
          borderSide: BorderSide(color: Colors.cyanAccent),
        ),
      ),
    );
  }

  void _showRadarDetails(RadarSensor sensor) {
    showRadarDetailsDialog(
      context,
      sensor,
      onOpenVisibility: () => _openVisibilityAnalysis(radar: sensor),
    );
  }
}
