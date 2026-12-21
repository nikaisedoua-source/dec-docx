import 'package:dec_docx/site_catalog.dart';
import 'package:dec_docx/translation_signals.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('recovers a plain numbered verse inside a site record', () {
    final parsed = parseSiteVerses([
      {
        'number': 94,
        'content':
            'Premier texte\nPinyin: 94 texte\n95 Texte suivant\nPinyin: 95 texte',
      },
      {'number': 96, 'content': 'Suite'},
    ]);
    expect(parsed.verses.keys, containsAll([94, 95, 96]));
    expect(parsed.embeddedNumbers[95], 94);
    expect(parsed.verses[94], isNot(contains('95 Texte suivant')));
    expect(parsed.verses[95], 'Texte suivant\nPinyin: 95 texte');
  });

  test('does not split a number already provided as a separate record', () {
    final parsed = parseSiteVerses([
      {'number': 1, 'content': 'Texte\n2 Exemple intégré'},
      {'number': 2, 'content': 'Texte officiel'},
      {'number': 3, 'content': 'Suite'},
    ]);
    expect(parsed.embeddedNumbers, isEmpty);
    expect(parsed.verses[2], 'Texte officiel');
  });

  test('matches French and Chinese biblical reference numbers', () {
    final signals = checkTranslationSignals(
      french: 'Luc 11:27-28',
      translation: '路加福音11章27-28节\nPinyin: 11:99',
      locale: 'cn-zh',
    );
    expect(signals, isEmpty);
  });

  test(
    'does not claim a reference mismatch when Chinese format is unknown',
    () {
      final signals = checkTranslationSignals(
        french: 'Matthieu 25:6 et Apocalypse 12:14',
        translation: '这是马太福音25:6和启示录12:14。',
        locale: 'cn-zh',
      );
      expect(signals, isEmpty);
    },
  );

  test(
    'flags different references and missing explicit negation for review',
    () {
      final signals = checkTranslationSignals(
        french: 'Il ne vient pas. Luc 11:27-28',
        translation: '路加福音12章27节',
        locale: 'cn-zh',
      );
      expect(
        signals.map((s) => s.code),
        containsAll(['reference', 'negation_missing']),
      );
    },
  );

  test('flags an added Chinese negation and written-number mismatch', () {
    final signals = checkTranslationSignals(
      french: 'Il viendra avec 12 personnes.',
      translation: '他不会来，有十三个人。',
      locale: 'cn-zh',
    );
    expect(signals.map((s) => s.code), contains('negation_added'));
    expect(signals.map((s) => s.code), contains('number'));
  });

  test('accepts equivalent Arabic and Chinese written numbers', () {
    final signals = checkTranslationSignals(
      french: 'Il viendra avec 12 personnes.',
      translation: '他会带十二个人来。',
      locale: 'cn-zh',
    );
    expect(signals.map((s) => s.code), isNot(contains('number')));
  });

  test('normalizes dates, spelled French quantities and Chinese counters', () {
    final signals = checkTranslationSignals(
      french: 'Dix vierges, le 14 septembre 2025, Matthieu 25.',
      translation: '2025年9月14日，十个童女，马太福音25章。\nPinyin: 10 Shí gè tóngnǚ.',
      locale: 'cn-zh',
    );
    expect(signals.map((s) => s.code), isNot(contains('number')));
  });

  test('normalizes French ordinals against Chinese ordinal numbers', () {
    final signals = checkTranslationSignals(
      french: 'Quatre matchs; le quatrième, le troisième puis le deuxième.',
      translation: '四场比赛；第四场、第三场、第二场。',
      locale: 'cn-zh',
    );
    expect(signals.map((s) => s.code), isNot(contains('number')));
  });

  test(
    'does not mistake an unnumbered French date phrase for a Chinese ordinal',
    () {
      final signals = checkTranslationSignals(
        french: 'Il arrive le lendemain.',
        translation: '第二天他到达。',
        locale: 'cn-zh',
      );
      expect(signals.map((s) => s.code), isNot(contains('number')));
    },
  );

  test('compares explicit numerals in supported Latin-script languages', () {
    final signals = checkTranslationSignals(
      french: 'Il viendra avec 12 personnes.',
      translation: 'He will come with 13 people.',
      locale: 'en-en',
    );
    expect(signals.map((s) => s.code), contains('number'));
  });

  test('accepts equivalent French and Chinese reference ranges', () {
    final signals = checkTranslationSignals(
      french: 'Luc 11:27-28',
      translation: '路加福音11章27至28节',
      locale: 'cn-zh',
    );
    expect(signals, isEmpty);
  });

  test(
    'uses English negation markers without treating Chinese markers as English',
    () {
      expect(
        checkTranslationSignals(
          french: 'Il ne vient pas.',
          translation: 'He does not come.',
          locale: 'en-en',
        ),
        isEmpty,
      );
      expect(
        checkTranslationSignals(
          french: 'Il vient.',
          translation: '不',
          locale: 'en-en',
        ),
        isEmpty,
      );
    },
  );

  test(
    'does not flag common Chinese non-negative idioms as added negation',
    () {
      final signals = checkTranslationSignals(
        french: 'Cela doit arriver en Afrique.',
        translation: '这不得不发生在非洲。',
        locale: 'cn-zh',
      );
      expect(signals.map((s) => s.code), isNot(contains('negation_added')));
    },
  );
}
