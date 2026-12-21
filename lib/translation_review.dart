import 'dart:convert';

import 'package:http/http.dart' as http;

import 'sermon_rules.dart';

/// A copy of a numbered passage. Review never writes back to the source.
Map<int, String> parseReviewVerses(String text) {
  final verses = <int, String>{};
  int? current;
  for (final raw in text.split(RegExp(r'\r\n|\r|\n'))) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final match = RegExp(
      r'^(\d{1,3})(?:[.)、．]\s*|\s+|(?=[\u3400-\u9fff]))(.+)$',
    ).firstMatch(line);
    if (match != null) {
      final number = int.parse(match[1]!);
      if (number < 1 || verses.containsKey(number)) {
        throw FormatException('Numéro de verset répété ou invalide : $number');
      }
      current = number;
      verses[number] = match[2]!;
    } else if (current != null && !SermonRules.isDateHeading(line)) {
      verses[current] = '${verses[current]}\n$line';
    }
  }
  return verses;
}

class TranslationFinding {
  const TranslationFinding({
    required this.number,
    required this.issue,
    required this.explanation,
    required this.proposal,
    this.excerpt,
  });
  final int number;
  final bool issue;
  final String explanation;
  final String proposal;
  final String? excerpt;

  /// Only underline a literal passage from the translator's text.
  String? underlineIn(String original) =>
      issue &&
          excerpt != null &&
          excerpt!.isNotEmpty &&
          original.contains(excerpt!)
      ? excerpt
      : null;
}

/// Hosted review gateway. Provider credentials stay on the server.
class TranslationReviewService {
  const TranslationReviewService({
    this.endpoint = const String.fromEnvironment('DEC_REVIEW_URL'),
    this.token = '',
  });
  final String endpoint;
  final String token;

  Uri _route(String path) {
    final base = Uri.tryParse(endpoint.trim());
    if (base == null ||
        base.scheme != 'https' ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        token.trim().isEmpty) {
      throw const FormatException(
        'Configure l’adresse HTTPS et le jeton du service de relecture.',
      );
    }
    return base.replace(
      path: '${base.path.replaceFirst(RegExp(r'/+$'), '')}/$path',
    );
  }

  Future<TranslationFinding> review({
    required int number,
    required String french,
    required String translation,
    required String language,
    http.Client? client,
  }) async {
    if (french.trim().isEmpty ||
        translation.trim().isEmpty ||
        language.trim().isEmpty) {
      throw const FormatException(
        'Les deux versets et la langue sont nécessaires.',
      );
    }
    final url = _route('review');
    final owned = client == null;
    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${token.trim()}',
            },
            body: jsonEncode({
              'number': number,
              'french': french,
              'translation': translation,
              'language': language,
            }),
          )
          .timeout(const Duration(minutes: 4));
      if (response.statusCode != 200) {
        throw http.ClientException(
          'Service de relecture : HTTP ${response.statusCode}.',
        );
      }
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map ||
          data['issue'] is! bool ||
          data['explanation'] is! String ||
          (data['explanation'] as String).trim().isEmpty ||
          (data['issue'] == true &&
              (data['proposal'] is! String ||
                  (data['proposal'] as String).trim().isEmpty))) {
        throw const FormatException('Proposition de relecture incomplète.');
      }
      return TranslationFinding(
        number: number,
        issue: data['issue'] as bool,
        explanation: data['explanation'] as String,
        proposal: data['proposal'] is String ? data['proposal'] as String : '',
        excerpt: data['excerpt'] is String ? data['excerpt'] as String : null,
      );
    } finally {
      if (owned) httpClient.close();
    }
  }

  /// Checks up to sixteen numbered verses in each provider request.
  Future<Map<int, TranslationFinding>> reviewBatch({
    required Map<int, String> french,
    required Map<int, String> translation,
    required String language,
    http.Client? client,
  }) async {
    if (french.isEmpty ||
        french.length > 16 ||
        french.keys.toSet().difference(translation.keys.toSet()).isNotEmpty ||
        language.trim().isEmpty) {
      throw const FormatException('Groupe de versets invalide.');
    }
    final verses = french.keys.toList()..sort();
    if (verses.any(
      (n) =>
          n < 1 || french[n]!.trim().isEmpty || translation[n]!.trim().isEmpty,
    )) {
      throw const FormatException(
        'Les deux textes sont nécessaires pour chaque verset.',
      );
    }
    final url = _route('review-batch');
    final owned = client == null;
    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${token.trim()}',
            },
            body: jsonEncode({
              'language': language,
              'verses': [
                for (final n in verses)
                  {
                    'number': n,
                    'french': french[n],
                    'translation': translation[n],
                  },
              ],
            }),
          )
          .timeout(const Duration(minutes: 4));
      if (response.statusCode != 200) {
        throw http.ClientException(
          'Service de relecture : HTTP ${response.statusCode}.',
        );
      }
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map ||
          data['findings'] is! List ||
          (data['findings'] as List).length != verses.length) {
        throw const FormatException('Résultat groupé incomplet.');
      }
      final result = <int, TranslationFinding>{};
      for (final item in data['findings'] as List) {
        if (item is! Map ||
            item['number'] is! int ||
            !verses.contains(item['number']) ||
            result.containsKey(item['number']) ||
            item['issue'] is! bool ||
            item['explanation'] is! String ||
            (item['explanation'] as String).trim().isEmpty ||
            item['proposal'] is! String ||
            item['excerpt'] is! String ||
            (item['issue'] == true &&
                (item['proposal'] as String).trim().isEmpty)) {
          throw const FormatException('Résultat de relecture invalide.');
        }
        result[item['number'] as int] = TranslationFinding(
          number: item['number'] as int,
          issue: item['issue'] as bool,
          explanation: item['explanation'] as String,
          proposal: item['proposal'] as String,
          excerpt: (item['excerpt'] as String).isEmpty
              ? null
              : item['excerpt'] as String,
        );
      }
      if (result.length != verses.length) {
        throw const FormatException('Versets manquants dans le résultat.');
      }
      return result;
    } finally {
      if (owned) httpClient.close();
    }
  }

  Future<String> transcribe(List<int> bytes, String languageCode) async {
    final url = _route('audio');
    final response = await http
        .post(
          url,
          headers: {
            'Content-Type': 'audio/wav',
            'Authorization': 'Bearer ${token.trim()}',
            'X-Audio-Language': languageCode,
          },
          body: bytes,
        )
        .timeout(const Duration(minutes: 5));
    if (response.statusCode != 200) {
      throw http.ClientException(
        'Service audio : HTTP ${response.statusCode}.',
      );
    }
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! Map ||
        data['text'] is! String ||
        (data['text'] as String).trim().isEmpty) {
      throw const FormatException('Transcription vide ou invalide.');
    }
    return data['text'] as String;
  }
}
