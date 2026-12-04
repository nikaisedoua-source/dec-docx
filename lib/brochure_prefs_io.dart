import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<File> _file() async {
  final directory = await getApplicationSupportDirectory();
  return File('${directory.path}/brochure_impression.json');
}

/// Contacts et liste des titres mémorisés d'une brochure à l'autre.
Future<Map<String, String>> loadBrochurePrefs() async {
  try {
    final file = await _file();
    if (!await file.exists()) return const {};
    final data = jsonDecode(await file.readAsString());
    if (data is! Map) return const {};
    return {
      for (final entry in data.entries)
        if (entry.value is String) '${entry.key}': entry.value as String,
    };
  } catch (_) {
    return const {};
  }
}

Future<void> saveBrochurePrefs(Map<String, String> values) async {
  try {
    final file = await _file();
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(values), flush: true);
  } catch (_) {
    // Mémorisation facultative.
  }
}
