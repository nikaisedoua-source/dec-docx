import 'dart:convert';

import 'site_catalog.dart';
import 'translation_review.dart';
import 'translation_signals.dart';

/// The saved French text is the evidence for changes between two audits.
class ChapterAudit {
  ChapterAudit({
    required this.number,
    required this.french,
    required this.target,
    required this.frenchTitle,
    required this.targetTitle,
    required this.checked,
    required this.findings,
    required this.changed,
    required this.hasBaseline,
    this.hasTranslation = true,
    this.error,
    this.duplicateFrench = const {},
    this.duplicateTarget = const {},
    this.embeddedFrench = const {},
    this.embeddedTarget = const {},
    this.signals = const {},
  });

  final int number;
  final Map<int, String> french;
  final Map<int, String> target;
  final String? frenchTitle;
  final String? targetTitle;
  final int checked;
  final Map<int, TranslationFinding> findings;
  final List<int> changed;
  final bool hasBaseline;

  /// False when the selected language has no chapter text to compare.
  final bool hasTranslation;
  final String? error;
  final Map<int, List<String>> duplicateFrench;
  final Map<int, List<String>> duplicateTarget;
  final Map<int, List<TranslationSignal>> signals;
  final Map<int, int> embeddedFrench;
  final Map<int, int> embeddedTarget;
  bool get hasEmbedded =>
      embeddedFrench.isNotEmpty || embeddedTarget.isNotEmpty;
  bool get hasDuplicates =>
      duplicateFrench.isNotEmpty || duplicateTarget.isNotEmpty;

  List<int> get missing => hasTranslation
      ? (french.keys.where((n) => !target.containsKey(n)).toList()..sort())
      : const [];
  List<int> get extra =>
      target.keys.where((n) => !french.containsKey(n)).toList()..sort();
  List<int> get flagged =>
      findings.values.where((f) => f.issue).map((f) => f.number).toList()
        ..sort();
  int get common => french.keys.where(target.containsKey).length;

  /// A matching URL alone does not establish the identity of an article.
  static int? titleNumber(String? title) {
    if (title == null) return null;
    return int.tryParse(
      RegExp(
            r'\bKacou\s*(?:N[°º.]?\s*)?(\d{1,3})\b',
            caseSensitive: false,
          ).firstMatch(title)?.group(1) ??
          '',
    );
  }

  bool get titleMismatch {
    final fr = titleNumber(frenchTitle);
    final tr = titleNumber(targetTitle);
    return (fr != null && fr != number) || (tr != null && tr != number);
  }

  bool get titleVerified =>
      titleNumber(frenchTitle) == number && titleNumber(targetTitle) == number;

  bool get reviewComplete =>
      error == null && !hasDuplicates && common > 0 && checked == common;

  Map<String, dynamic> toJson() => {
    'number': number,
    'french': french.map((k, v) => MapEntry('$k', v)),
    'target': target.map((k, v) => MapEntry('$k', v)),
    'frenchTitle': frenchTitle,
    'targetTitle': targetTitle,
    'checked': checked,
    'changed': changed,
    'duplicateFrench': duplicateFrench.map((k, v) => MapEntry('$k', v)),
    'duplicateTarget': duplicateTarget.map((k, v) => MapEntry('$k', v)),
    'embeddedFrench': embeddedFrench.map((k, v) => MapEntry('$k', v)),
    'embeddedTarget': embeddedTarget.map((k, v) => MapEntry('$k', v)),
    'signals': signals.map(
      (k, v) => MapEntry('$k', v.map((s) => s.toJson()).toList()),
    ),
    'hasBaseline': hasBaseline,
    'hasTranslation': hasTranslation,
    'error': error,
    'findings': findings.map(
      (k, v) => MapEntry('$k', {
        'issue': v.issue,
        'explanation': v.explanation,
        'proposal': v.proposal,
        'excerpt': v.excerpt,
      }),
    ),
  };
}

String auditNormalize(String text) =>
    text.replaceAll(RegExp(r'\s+'), ' ').trim();

List<int> changedFrenchVerses(
  Map<int, String> previous,
  Map<int, String> current,
) {
  final numbers = {...previous.keys, ...current.keys};
  return numbers
      .where(
        (n) =>
            auditNormalize(previous[n] ?? '') !=
            auditNormalize(current[n] ?? ''),
      )
      .toList()
    ..sort();
}

/// Accept explicit ranges and lists such as 1-181, 190, 195-200.
List<int> parseChapterRange(String input) {
  final result = <int>{};
  for (final part in input.split(RegExp(r'[,;]'))) {
    final m = RegExp(
      r'^\s*(\d{1,3})(?:\s*[-–]\s*(\d{1,3}))?\s*$',
    ).firstMatch(part);
    if (m == null) {
      throw const FormatException('Plage invalide. Exemple 1-181, 190.');
    }
    final first = int.parse(m[1]!);
    final last = int.parse(m[2] ?? m[1]!);
    if (first < 1 || last > 999 || last < first) {
      throw const FormatException(
        'Les numéros doivent être compris entre 1 et 999.',
      );
    }
    for (var n = first; n <= last; n++) {
      result.add(n);
    }
  }
  return result.toList()..sort();
}

class ChapterAuditService {
  const ChapterAuditService({
    this.catalog = const SiteCatalog(),
    this.reviewer = const TranslationReviewService(),
  });
  final SiteCatalog catalog;
  final TranslationReviewService reviewer;

  Future<ChapterAudit> audit({
    required int number,
    required String locale,
    required String language,
    required bool semantic,
    bool targetAvailable = true,
    Map<int, String>? previousFrench,
    required bool Function() cancelled,
    required void Function(int done, int total) progress,
  }) async {
    final fr = await catalog.chapter('fr-fr', number);
    if (cancelled()) throw const FormatException('Contrôle arrêté.');
    final tr = targetAvailable ? await catalog.chapter(locale, number) : null;
    final french = fr.verses;
    final target = tr?.verses ?? <int, String>{};
    final common =
        french.keys
            .where(
              (n) =>
                  target.containsKey(n) &&
                  !fr.duplicates.containsKey(n) &&
                  !(tr?.duplicates.containsKey(n) ?? false),
            )
            .toList()
          ..sort();
    final signals = <int, List<TranslationSignal>>{};
    for (final n in common) {
      final checks = checkTranslationSignals(
        french: french[n]!,
        translation: target[n]!,
        locale: locale,
      );
      if (checks.isNotEmpty) signals[n] = checks;
    }
    final findings = <int, TranslationFinding>{};
    String? error;
    if (semantic) {
      const batchSize = 12;
      for (var start = 0; start < common.length; start += batchSize) {
        if (cancelled()) {
          error = 'Contrôle arrêté.';
          break;
        }
        final batch = common.skip(start).take(batchSize).toList();
        try {
          final checked = await reviewer.reviewBatch(
            french: {for (final n in batch) n: french[n]!},
            translation: {for (final n in batch) n: target[n]!},
            language: language,
          );
          findings.addAll(checked);
        } catch (e) {
          error =
              'Analyse du sens interrompue au groupe de versets ${batch.first}–${batch.last} : $e';
          break;
        }
        progress(findings.length, common.length);
      }
    }
    return ChapterAudit(
      number: number,
      french: french,
      target: target,
      frenchTitle: '${fr.chapter} · ${fr.title}',
      targetTitle: tr == null ? null : '${tr.chapter} · ${tr.title}',
      checked: findings.length,
      findings: findings,
      signals: signals,
      duplicateFrench: fr.duplicates,
      duplicateTarget: tr?.duplicates ?? const {},
      embeddedFrench: fr.embeddedNumbers,
      embeddedTarget: tr?.embeddedNumbers ?? const {},
      changed: previousFrench == null
          ? []
          : changedFrenchVerses(previousFrench, french),
      hasBaseline: previousFrench != null,
      hasTranslation: tr != null && target.isNotEmpty,
      error: error,
    );
  }
}

/// Read only the French snapshots from an exported report.
Map<int, Map<int, String>> readAuditBaseline(String json) {
  final data = jsonDecode(json);
  if (data is! Map || data['schema'] != 1 || data['chapters'] is! List) {
    throw const FormatException('Rapport de référence invalide.');
  }
  final result = <int, Map<int, String>>{};
  for (final chapter in data['chapters'] as List) {
    if (chapter is! Map ||
        chapter['number'] is! int ||
        chapter['french'] is! Map) {
      throw const FormatException('Chapitre de référence invalide.');
    }
    final verses = <int, String>{};
    for (final entry in (chapter['french'] as Map).entries) {
      final n = int.tryParse(entry.key.toString());
      if (n == null || n < 1 || entry.value is! String) {
        throw const FormatException('Verset de référence invalide.');
      }
      verses[n] = entry.value as String;
    }
    if (verses.isNotEmpty) result[chapter['number'] as int] = verses;
  }
  return result;
}

/// Indicative overlap of adjacent characters, including Chinese text.
/// This measures transcription similarity and cannot certify pronunciation.
double audioTextSimilarity(String expected, String transcript) {
  List<String> pairs(String text) {
    final chars = text
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '')
        .runes
        .toList();
    if (chars.length < 2) return chars.map(String.fromCharCode).toList();
    return [
      for (var i = 0; i < chars.length - 1; i++)
        String.fromCharCodes([chars[i], chars[i + 1]]),
    ];
  }

  final a = pairs(expected);
  final b = pairs(transcript);
  if (a.isEmpty || b.isEmpty) return 0;
  final counts = <String, int>{};
  for (final pair in a) {
    counts.update(pair, (n) => n + 1, ifAbsent: () => 1);
  }
  var common = 0;
  for (final pair in b) {
    final available = counts[pair] ?? 0;
    if (available > 0) {
      common++;
      counts[pair] = available - 1;
    }
  }
  return 2 * common / (a.length + b.length);
}
