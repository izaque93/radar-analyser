import 'package:material_ui/material_ui.dart';

import 'views/radar_dashboard.dart';

/// Inicializa o aplicativo de visualização ASTERIX.
void main() {
  runApp(
    const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: AsterixRadarWindowsApp(),
    ),
  );
}
