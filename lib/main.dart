import 'package:material_ui/material_ui.dart';

import 'views/radar_dashboard.dart';

/// Inicializa o aplicativo de visualização ASTERIX.
void main() {
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF12151A),
        canvasColor: const Color(0xFF1E2229),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF51C9FF),
          secondary: Color(0xFF51C9FF),
          surface: Color(0xFF1E2229),
          onSurface: Colors.white,
          onPrimary: Color(0xFF10212A),
        ),
        textTheme: ThemeData.dark().textTheme.apply(
          bodyColor: Colors.white,
          displayColor: Colors.white,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: Color(0xFF30363D),
          labelStyle: TextStyle(color: Color(0xFFD0D7DE)),
          floatingLabelStyle: TextStyle(
            color: Color(0xFF51C9FF),
            fontWeight: FontWeight.w600,
          ),
          hintStyle: TextStyle(color: Color(0xFFAAB4BE)),
          helperStyle: TextStyle(color: Color(0xFFAAB4BE)),
          border: OutlineInputBorder(),
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(color: Color(0xFF697680)),
          ),
          focusedBorder: OutlineInputBorder(
            borderSide: BorderSide(color: Color(0xFF51C9FF), width: 2),
          ),
        ),
        textSelectionTheme: const TextSelectionThemeData(
          cursorColor: Color(0xFF51C9FF),
          selectionColor: Color(0x9951C9FF),
          selectionHandleColor: Color(0xFF51C9FF),
        ),
      ),
      home: AsterixRadarWindowsApp(),
    ),
  );
}
