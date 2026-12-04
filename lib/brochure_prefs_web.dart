import 'dart:convert';
import 'dart:js_interop';

@JS('localStorage.getItem')
external JSString? _getItem(JSString key);
@JS('localStorage.setItem')
external void _setItem(JSString key, JSString value);

const _key = 'dec-docx-brochure-impression';

/// Contacts et liste des titres mémorisés d'une brochure à l'autre.
Future<Map<String, String>> loadBrochurePrefs() async {
  try {
    final raw = _getItem(_key.toJS)?.toDart;
    if (raw == null) return const {};
    final data = jsonDecode(raw);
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
    _setItem(_key.toJS, jsonEncode(values).toJS);
  } catch (_) {
    // Mémorisation facultative.
  }
}
