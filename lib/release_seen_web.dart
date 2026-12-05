import 'dart:js_interop';

@JS('localStorage.getItem')
external JSString? _getItem(JSString key);
@JS('localStorage.setItem')
external void _setItem(JSString key, JSString value);

Future<bool> markReleaseSeen(String version) async {
  try {
    final key = 'dec-docx-last-seen-release'.toJS;
    if (_getItem(key)?.toDart == version) return false;
    _setItem(key, version.toJS);
    return true;
  } catch (_) {
    return false;
  }
}

/// Préférence d'affichage mémorisée dans le navigateur (style choisi, etc.).
Future<String?> readPreference(String key) async {
  try {
    return _getItem('dec-docx-$key'.toJS)?.toDart;
  } catch (_) {
    return null;
  }
}

Future<void> writePreference(String key, String value) async {
  try {
    _setItem('dec-docx-$key'.toJS, value.toJS);
  } catch (_) {}
}
