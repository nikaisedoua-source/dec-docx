import 'dart:io';
import 'package:path_provider/path_provider.dart';

Future<bool> markReleaseSeen(String version) async {
  try {
    final directory = await getApplicationSupportDirectory();
    final file = File('${directory.path}/last_seen_release.txt');
    if (await file.exists() && await file.readAsString() == version) return false;
    await directory.create(recursive: true);
    await file.writeAsString(version, flush: true);
    return true;
  } catch (_) {
    return false;
  }
}

/// Préférence d'affichage mémorisée dans le dossier de l'application.
Future<String?> readPreference(String key) async {
  try {
    final directory = await getApplicationSupportDirectory();
    final file = File('${directory.path}/pref_$key.txt');
    if (!await file.exists()) return null;
    return (await file.readAsString()).trim();
  } catch (_) {
    return null;
  }
}

Future<void> writePreference(String key, String value) async {
  try {
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    await File(
      '${directory.path}/pref_$key.txt',
    ).writeAsString(value, flush: true);
  } catch (_) {}
}
