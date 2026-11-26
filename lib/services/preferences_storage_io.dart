import 'dart:io';

Future<String?> read(String key) async {
  final file = _file(key);
  if (!await file.exists()) return null;
  return file.readAsString();
}

Future<void> write(String key, String value) => _file(key).writeAsString(value);

File _file(String key) => File('${Directory.current.path}\\$key');
