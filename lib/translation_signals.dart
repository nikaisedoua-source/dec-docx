/// Deterministic signals point to concrete text that a person can verify.
/// They flag differences for review and never certify translation fidelity.
class TranslationSignal {
  const TranslationSignal(this.code, this.message, {this.severity = 'review'});
  final String code;
  final String message;
  final String severity;

  Map<String, String> toJson() => {
    'code': code,
    'severity': severity,
    'message': message,
  };
}

String _meaningfulTranslation(String translation) =>
    translation.split(RegExp(r'\n\s*Pinyin:', caseSensitive: false)).first;

List<String> _explicitNumbers(String text) {
  final normalized = text
      .replaceAll('\u066b', '.')
      .replaceAll('\u066c', ',')
      .replaceAll(RegExp(r'[,，](?=\d{3}(?:\D|$))'), '');
  return RegExp(r'\d+(?:\.\d+)?')
      .allMatches(normalized)
      .map((m) => m[0]!.replaceFirst(RegExp(r'^0+(?=\d)'), ''))
      .toList()
    ..sort();
}

List<String> _chineseWrittenNumbers(
  String text, {
  required bool includeOrdinals,
}) {
  const digits = {
    '零': 0,
    '〇': 0,
    '一': 1,
    '二': 2,
    '两': 2,
    '三': 3,
    '四': 4,
    '五': 5,
    '六': 6,
    '七': 7,
    '八': 8,
    '九': 9,
  };
  int parse(String value) {
    var total = 0;
    var section = 0;
    var digit = 0;
    for (final char in value.runes.map(String.fromCharCode)) {
      final d = digits[char];
      if (d != null) {
        digit = d;
      } else if (char == '十' || char == '百' || char == '千') {
        final unit = char == '十'
            ? 10
            : char == '百'
            ? 100
            : 1000;
        section += (digit == 0 && char == '十' ? 1 : digit) * unit;
        digit = 0;
      } else if (char == '万' || char == '亿') {
        section += digit;
        total +=
            (section == 0 ? 1 : section) * (char == '万' ? 10000 : 100000000);
        section = 0;
        digit = 0;
      }
    }
    return total + section + digit;
  }

  final result = <String>[];
  final pattern = RegExp(r'([零〇一二两三四五六七八九十百千万亿]+)(?=[年月日章节岁个名位次回本只条天])');
  for (final match in pattern.allMatches(text)) {
    final isOrdinal = match.start > 0 && text[match.start - 1] == '第';
    if (isOrdinal && !includeOrdinals) continue;
    result.add('${parse(match[1]!)}');
  }
  return result;
}

List<String> _frenchWrittenNumbers(String text, {required bool allowArticle}) {
  var normalized = text.toLowerCase().replaceAll('’', "'");
  const simple = {
    'zéro': 0,
    'zero': 0,
    'deux': 2,
    'trois': 3,
    'quatre': 4,
    'cinq': 5,
    'six': 6,
    'sept': 7,
    'huit': 8,
    'neuf': 9,
    'dix': 10,
    'onze': 11,
    'douze': 12,
    'treize': 13,
    'quatorze': 14,
    'quinze': 15,
    'seize': 16,
  };
  final result = <String>[];
  final smallUnits = {
    'un': 1,
    'une': 1,
    'deux': 2,
    'trois': 3,
    'quatre': 4,
    'cinq': 5,
    'six': 6,
    'sept': 7,
    'huit': 8,
    'neuf': 9,
  };
  final tens = {
    'vingt': 20,
    'trente': 30,
    'quarante': 40,
    'cinquante': 50,
    'soixante': 60,
  };
  void replaceNumber(RegExp pattern, int Function(Match) value) {
    normalized = normalized.replaceAllMapped(pattern, (match) {
      result.add('${value(match)}');
      return ' ';
    });
  }

  replaceNumber(
    RegExp(r'\bquatre[- ]vingt(?:s)?[- ]dix(?:[- ]neuf)?\b'),
    (m) => m[0]!.contains('neuf') ? 99 : 90,
  );
  replaceNumber(
    RegExp(
      r'\bquatre[- ]vingt(?:s)?[- ](?:un|une|deux|trois|quatre|cinq|six|sept|huit)\b',
    ),
    (m) {
      final unit = m[0]!.trim().split(RegExp(r'[- ]+')).last;
      return 80 + (smallUnits[unit] ?? 0);
    },
  );
  replaceNumber(RegExp(r'\bquatre[- ]vingt(?:s)?\b'), (_) => 80);
  replaceNumber(
    RegExp(
      r'\bsoixante[- ]dix(?:[- ](?:un|une|deux|trois|quatre|cinq|six|sept|huit|neuf))?\b',
    ),
    (m) {
      final parts = m[0]!.trim().split(RegExp(r'[- ]+'));
      if (parts.length == 2) return 70;
      final unit = parts.last;
      final teen =
          {
            'un': 11,
            'une': 11,
            'deux': 12,
            'trois': 13,
            'quatre': 14,
            'cinq': 15,
            'six': 16,
            'sept': 17,
            'huit': 18,
            'neuf': 19,
          }[unit] ??
          10;
      return 60 + teen;
    },
  );
  replaceNumber(
    RegExp(r'\bdix[- ](?:sept|huit|neuf)\b'),
    (m) => {
      'sept': 17,
      'huit': 18,
      'neuf': 19,
    }[m[0]!.split(RegExp(r'[- ]+')).last]!,
  );
  replaceNumber(
    RegExp(
      r'\b(?:vingt|trente|quarante|cinquante|soixante)[- ](?:et[- ]un|deux|trois|quatre|cinq|six|sept|huit|neuf)\b',
    ),
    (m) {
      final parts = m[0]!.split(RegExp(r'[- ]+'));
      final base = tens[parts.first] ?? 0;
      final unit = parts.last;
      return base + (smallUnits[unit] ?? 0);
    },
  );
  for (final entry in simple.entries) {
    if (RegExp('\\b${entry.key}\\b', unicode: true).hasMatch(normalized)) {
      result.add('${entry.value}');
    }
  }
  const ordinals = {
    'premier': 1,
    'première': 1,
    'second': 2,
    'seconde': 2,
    'deuxième': 2,
    'troisième': 3,
    'quatrième': 4,
    'cinquième': 5,
    'sixième': 6,
    'septième': 7,
    'huitième': 8,
    'neuvième': 9,
    'dixième': 10,
  };
  for (final entry in ordinals.entries) {
    if (RegExp('\\b${entry.key}\\b', unicode: true).hasMatch(normalized)) {
      result.add('${entry.value}');
    }
  }
  if (RegExp(r'\bvingt\b', unicode: true).hasMatch(normalized)) {
    result.add('20');
  }
  if (RegExp(r'\btrente\b', unicode: true).hasMatch(normalized)) {
    result.add('30');
  }
  if (RegExp(r'\bquarante\b', unicode: true).hasMatch(normalized)) {
    result.add('40');
  }
  if (RegExp(r'\bcinquante\b', unicode: true).hasMatch(normalized)) {
    result.add('50');
  }
  if (RegExp(r'\bsoixante\b', unicode: true).hasMatch(normalized)) {
    result.add('60');
  }
  if (RegExp(r'\bcent\b', unicode: true).hasMatch(normalized)) {
    result.add('100');
  }
  if (allowArticle &&
      RegExp(r'\b(?:un|une)\b', unicode: true).hasMatch(normalized)) {
    result.add('1');
  }
  return result;
}

List<String> _frenchMonthNumbers(String text) {
  const months = {
    1: ['janvier', 'janv'],
    2: ['février', 'fevrier', 'févr'],
    3: ['mars'],
    4: ['avril', 'avr'],
    5: ['mai'],
    6: ['juin'],
    7: ['juillet', 'juil'],
    8: ['août', 'aout'],
    9: ['septembre'],
    10: ['octobre', 'oct'],
    11: ['novembre', 'nov'],
    12: ['décembre', 'decembre', 'déc'],
  };
  final lower = text.toLowerCase();
  return [
    for (final entry in months.entries)
      if (entry.value.any((month) => RegExp('\\b$month\\b').hasMatch(lower)))
        '${entry.key}',
  ];
}

bool _frenchHasOrdinal(String text) => RegExp(
  r'\b(?:premier|première|second|seconde|deuxième|troisième|quatrième|cinquième|sixième|septième|huitième|neuvième|dixième)\b',
  caseSensitive: false,
  unicode: true,
).hasMatch(text);

List<String> _references(String text, {required bool chinese}) {
  final pattern = chinese
      ? RegExp(r'(\d{1,3})\s*章\s*(\d{1,3})(?:\s*[-–至到]\s*(\d{1,3}))?\s*节')
      : RegExp(
          r'(?<!\d)(\d{1,3})\s*:\s*(\d{1,3})(?:\s*[-–至到]\s*(\d{1,3}))?(?!\d)',
        );
  return pattern.allMatches(text).map((m) {
    final end = m[3] == null ? '' : '-${m[3]}';
    return '${m[1]}:${m[2]}$end';
  }).toList()..sort();
}

bool _frenchHasNegation(String text) {
  final standalone = RegExp(
    r"\b(?:jamais|aucun(?:e)?|sans|ni|nul(?:le)?)\b",
    caseSensitive: false,
    unicode: true,
  ).hasMatch(text);
  final paired = RegExp(
    r"(?:\bne\b|n['’]).{0,100}\b(?:pas|plus|jamais|rien|personne|guère|aucun(?:e)?)\b",
    caseSensitive: false,
    unicode: true,
  ).hasMatch(text);
  return standalone || paired;
}

bool _targetHasNegation(String target, String locale) {
  switch (locale) {
    case 'cn-zh':
      final withoutCommonNonNegativePhrases = target.replaceAll(
        RegExp(r'不得不|不能不|不但|不仅|不論|不论|无论|無論|不免|非洲'),
        '',
      );
      return RegExp(r'[不没沒未无無非莫勿毋]').hasMatch(withoutCommonNonNegativePhrases);
    case 'en-en':
      return RegExp(
        r"\b(?:not|never|no|neither|without|none|nobody|nothing)\b",
        caseSensitive: false,
      ).hasMatch(target);
    case 'es-es':
      return RegExp(
        r'\b(?:no|nunca|jamás|ningún|ninguna|sin|nadie|nada)\b',
        caseSensitive: false,
      ).hasMatch(target);
    case 'pt-br':
      return RegExp(
        r'\b(?:não|nunca|jamais|nenhum|nenhuma|sem|ninguém|nada)\b',
        caseSensitive: false,
      ).hasMatch(target);
    case 'de-de':
      return RegExp(
        r'\b(?:nicht|nie|niemals|kein|keine|ohne|niemand|nichts)\b',
        caseSensitive: false,
      ).hasMatch(target);
    case 'it-it':
      return RegExp(
        r'\b(?:non|mai|nessun|nessuna|senza|nessuno|niente)\b',
        caseSensitive: false,
      ).hasMatch(target);
    case 'nl-nl':
      return RegExp(
        r'\b(?:niet|nooit|geen|zonder|niemand|niets)\b',
        caseSensitive: false,
      ).hasMatch(target);
    default:
      return false;
  }
}

/// Compare explicit, language-independent structures without a hosted model.
/// These checks can discover review candidates; they cannot certify meaning.
List<TranslationSignal> checkTranslationSignals({
  required String french,
  required String translation,
  required String locale,
}) {
  final target = _meaningfulTranslation(translation);
  final signals = <TranslationSignal>[];

  final frReferences = _references(french, chinese: false);
  final targetReferences = _references(target, chinese: locale == 'cn-zh');
  if (frReferences.isNotEmpty &&
      targetReferences.isNotEmpty &&
      !_sameItems(frReferences, targetReferences)) {
    signals.add(
      TranslationSignal(
        'reference',
        'Références explicites différentes : français ${frReferences.join(', ')} · traduction ${targetReferences.join(', ')}. Vérifier chaque référence.',
        severity: 'high',
      ),
    );
  }

  final targetWrittenNumbers = locale == 'cn-zh'
      ? _chineseWrittenNumbers(
          target,
          includeOrdinals: _frenchHasOrdinal(french),
        )
      : const <String>[];
  final targetHasOne = targetWrittenNumbers.contains('1');
  final frNumbers = [
    ..._explicitNumbers(french),
    ..._frenchWrittenNumbers(french, allowArticle: targetHasOne),
    ..._frenchMonthNumbers(french),
  ]..sort();
  final targetNumbers = [..._explicitNumbers(target), ...targetWrittenNumbers]
    ..sort();
  if (frNumbers.isNotEmpty &&
      targetNumbers.isNotEmpty &&
      !_sameItems(frNumbers, targetNumbers)) {
    signals.add(
      TranslationSignal(
        'number',
        'Nombres écrits en chiffres différents : français ${frNumbers.join(', ')} · traduction ${targetNumbers.join(', ')}. Vérifier valeurs, dates et quantités.',
        severity: 'high',
      ),
    );
  }

  final frenchNegative = _frenchHasNegation(french);
  final targetNegative = _targetHasNegation(target, locale);
  if (frenchNegative && !targetNegative) {
    signals.add(
      TranslationSignal(
        'negation_missing',
        'Une forme négative française explicite est repérée, mais aucun marqueur négatif connu de cette langue n’a été trouvé dans la traduction.',
        severity: 'high',
      ),
    );
  } else if (!frenchNegative && targetNegative) {
    signals.add(
      TranslationSignal(
        'negation_added',
        'Un marqueur négatif connu est repéré dans la traduction sans forme négative française détectée. Vérifier si le sens est inversé.',
        severity: 'high',
      ),
    );
  }
  return signals;
}

bool _sameItems(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
