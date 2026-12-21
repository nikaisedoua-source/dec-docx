import 'dart:convert';

import 'package:http/http.dart' as http;

class SiteLanguage {
  const SiteLanguage(this.code, this.name);
  final String code;
  final String name;
}

class SiteChapterLink {
  const SiteChapterLink(this.number, this.title);
  final int number;
  final String title;
}

class SiteChapter {
  const SiteChapter({
    required this.number,
    required this.chapter,
    required this.title,
    required this.verses,
    this.audioUrl,
    this.duplicates = const {},
    this.embeddedNumbers = const {},
  });
  final int number;
  final String chapter;
  final String title;
  final Map<int, String> verses;
  final String? audioUrl;
  final Map<int, List<String>> duplicates;

  /// Number found at the start of a line inside another site verse.
  final Map<int, int> embeddedNumbers;
}

/// Read-only endpoints used by the site's language menu and chapter pages.
class SiteCatalog {
  const SiteCatalog({this.client});
  final http.Client? client;
  static final Map<String, Map<int, int>> _ids = {};
  static const _host = 'api.philippekacou.org';

  Future<Map<String, dynamic>> _get(
    String path, {
    Map<String, String>? query,
  }) async {
    final url = Uri.https(_host, '/api/$path', query);
    http.Response? response;
    Object? failure;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        response = await (client?.get(url) ?? http.get(url)).timeout(
          const Duration(seconds: 30),
        );
        if (response.statusCode != 429 && response.statusCode < 500) break;
        failure = FormatException(
          'Site indisponible (HTTP ${response.statusCode}).',
        );
      } on Exception catch (e) {
        failure = e;
        response = null;
      }
      if (attempt < 2) {
        await Future<void>.delayed(Duration(milliseconds: 500 * (attempt + 1)));
      }
    }
    if (response == null || response.statusCode != 200) {
      throw FormatException(
        'Site indisponible : ${failure ?? 'HTTP ${response?.statusCode}'}.',
      );
    }
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Réponse du site invalide.');
    }
    return data;
  }

  Future<List<Map<String, dynamic>>> _pages(
    String path,
    Map<String, String> query,
  ) async {
    final result = <Map<String, dynamic>>[];
    var page = 1;
    while (true) {
      final data = await _get(
        path,
        query: {...query, 'per_page': '1000', 'page': '$page'},
      );
      final items = data['data'];
      final meta = data['meta'];
      if (items is! List || meta is! Map || meta['last_page'] is! int) {
        throw const FormatException('Liste du site incomplète.');
      }
      result.addAll(items.cast<Map<String, dynamic>>());
      final last = meta['last_page'] as int;
      if (page >= last) break;
      if (++page > 100) {
        throw const FormatException('Trop de pages dans le catalogue.');
      }
    }
    return result;
  }

  Future<List<SiteLanguage>> languages() async {
    final data = await _pages('fr-fr/langues', {
      'is_active': 'true',
      'web_translation': 'true',
    });
    final found = <String, SiteLanguage>{};
    for (final item in data) {
      final code = item['initial'];
      final name = item['libelle'];
      if (code is String &&
          name is String &&
          _validCode(code) &&
          code != 'fr-fr') {
        found[code] = SiteLanguage(code, name);
      }
    }
    return found.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  }

  bool _validCode(String code) =>
      RegExp(r'^[a-z]{2,3}-[a-z]{2,4}$').hasMatch(code);

  Future<List<SiteChapterLink>> chapters(String locale) async {
    if (!_validCode(locale)) throw const FormatException('Langue invalide.');
    final data = await _pages('$locale/sermons', {});
    final found = <int, SiteChapterLink>{};
    final ids = <int, int>{};
    for (final item in data) {
      final number = item['number'];
      final id = item['id'];
      if (number is int && number > 0 && id is int && id > 0) {
        if (found.containsKey(number)) {
          throw FormatException('Chapitre répété sur le site : $number.');
        }
        ids[number] = id;
        found[number] = SiteChapterLink(
          number,
          item['title']?.toString() ?? '',
        );
      }
    }
    _ids[locale] = ids;
    return found.values.toList()..sort((a, b) => a.number.compareTo(b.number));
  }

  Future<SiteChapter> chapter(String locale, int number) async {
    if (!_validCode(locale) || number < 1) {
      throw const FormatException('Chapitre invalide.');
    }
    // The site's URL uses its internal ID, which can differ from the
    // displayed chapter number and differs between language catalogs.
    if (!_ids.containsKey(locale)) await chapters(locale);
    final id = _ids[locale]?[number];
    if (id == null) {
      throw FormatException('Chapitre $number absent du catalogue.');
    }
    final data = await _get('$locale/sermons/$id');
    if (data['number'] != number || data['verses'] is! List) {
      throw const FormatException(
        'Le chapitre reçu ne correspond pas au chapitre demandé.',
      );
    }
    final parsed = parseSiteVerses(data['verses'] as List);
    if (parsed.verses.isEmpty) {
      throw const FormatException('Chapitre sans versets.');
    }
    return SiteChapter(
      number: number,
      chapter: data['chapter']?.toString() ?? '',
      title: data['title']?.toString() ?? '',
      verses: parsed.verses,
      duplicates: parsed.duplicates,
      embeddedNumbers: parsed.embeddedNumbers,
      audioUrl: data['audio'] is String ? data['audio'] as String : null,
    );
  }
}

class SiteVerseData {
  const SiteVerseData(this.verses, this.duplicates, this.embeddedNumbers);
  final Map<int, String> verses;
  final Map<int, List<String>> duplicates;
  final Map<int, int> embeddedNumbers;
}

/// Some site records contain a following verse as a plain numbered line.
/// Recover only a missing sequential number between two explicit records.
/// Keep its provenance so the report can ask for a visual check.
SiteVerseData parseSiteVerses(List<dynamic> rows) {
  final explicit = <int>{};
  for (final row in rows) {
    if (row is! Map ||
        row['number'] is! int ||
        row['content'] is! String ||
        (row['number'] as int) < 1) {
      throw const FormatException('Verset du site invalide.');
    }
    explicit.add(row['number'] as int);
  }
  final verses = <int, String>{};
  final duplicates = <int, List<String>>{};
  final embedded = <int, int>{};
  final marker = RegExp(r'^\s*(\d{1,3})\s+(.+)$');
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i] as Map;
    final original = row['number'] as int;
    final next = i + 1 < rows.length
        ? (rows[i + 1] as Map)['number'] as int
        : null;
    var current = original;
    var buffer = <String>[];
    void finish() {
      final content = buffer.join('\n').trim();
      if (verses.containsKey(current)) {
        duplicates.putIfAbsent(current, () => [verses[current]!]).add(content);
      } else {
        verses[current] = content;
      }
      buffer = <String>[];
    }

    for (final line in (row['content'] as String).split(
      RegExp(r'\r\n|\r|\n'),
    )) {
      final match = marker.firstMatch(line);
      final n = match == null ? null : int.tryParse(match[1]!);
      if (n != null &&
          n == current + 1 &&
          next != null &&
          n < next &&
          !explicit.contains(n) &&
          buffer.any((s) => s.trim().isNotEmpty)) {
        finish();
        current = n;
        embedded[n] = original;
        buffer.add(match![2]!);
      } else {
        buffer.add(line);
      }
    }
    finish();
  }
  return SiteVerseData(verses, duplicates, embedded);
}
