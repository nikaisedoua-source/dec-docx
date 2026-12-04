// Brochure d'impression : mise en page A5 en livret (pliage livre) à partir
// de trois entrées séparées — le texte brut de la prédication, les numéros de
// contact et la liste des titres des prédications.
//
// Le moteur calcule lui-même la pagination (métriques exactes de Times New
// Roman via Liberation Serif, Garamond via EB Garamond) afin de choisir les
// tailles qui donnent le minimum de feuilles, puis produit :
//   * un PDF « livret » A4 paysage déjà imposé (recto-verso, bord court) ;
//   * un PDF page à page en A5 ;
//   * un DOCX A5 réglé en « pliage livre » comme les brochures Word d'origine.
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect, Size;

import 'package:archive/archive.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'docx_builder.dart';

/// Polices utilisées pour mesurer et dessiner le PDF.
class BrochureFonts {
  const BrochureFonts({
    required this.serifRegular,
    required this.serifBold,
    required this.serifItalic,
    required this.serifBoldItalic,
    required this.garamondRegular,
    required this.garamondItalic,
    required this.ornament,
  });

  final List<int> serifRegular;
  final List<int> serifBold;
  final List<int> serifItalic;
  final List<int> serifBoldItalic;
  final List<int> garamondRegular;
  final List<int> garamondItalic;

  /// Fleuron PNG placé avant le bloc des contacts (peut être vide).
  final List<int> ornament;

  static const assetPaths = <String>[
    'assets/brochure/LiberationSerif-Regular.ttf',
    'assets/brochure/LiberationSerif-Bold.ttf',
    'assets/brochure/LiberationSerif-Italic.ttf',
    'assets/brochure/LiberationSerif-BoldItalic.ttf',
    'assets/brochure/EBGaramond-Regular.ttf',
    'assets/brochure/EBGaramond-Italic.ttf',
    'assets/brochure/ornement.png',
  ];

  /// Construit les polices à partir des octets lus dans l'ordre de [assetPaths].
  factory BrochureFonts.fromList(List<List<int>> data) => BrochureFonts(
    serifRegular: data[0],
    serifBold: data[1],
    serifItalic: data[2],
    serifBoldItalic: data[3],
    garamondRegular: data[4],
    garamondItalic: data[5],
    ornament: data[6],
  );
}

enum BrochureTextSize {
  /// Texte en 12 pt, comme les brochures de la collection.
  fixed12,

  /// Texte agrandi jusqu'à 13 pt quand cela ne coûte aucune feuille.
  automatic,
}

class BrochureInput {
  const BrochureInput({
    required this.sermonText,
    required this.contactsText,
    required this.chaptersText,
    this.textSize = BrochureTextSize.fixed12,
    this.language = 'auto',
  });

  final String sermonText;
  final String contactsText;
  final String chaptersText;
  final BrochureTextSize textSize;

  /// `auto` (reconnue dans le texte) ou un code de [BrochureLanguage.all].
  final String language;
}

/// Langue d'une brochure : titre de la liste, note, contacts par défaut et
/// langue déclarée à Word. Les autres langues gardent les textes français.
class BrochureLanguage {
  const BrochureLanguage({
    required this.code,
    required this.label,
    required this.word,
    required this.heading,
    required this.subheading,
    required this.note,
    this.contacts = '',
  });

  final String code;
  final String label;
  final String word;
  final String heading;
  final String subheading;
  final String note;
  final String contacts;

  /// Langue non reconnue (chichewa, lingala…) : typographie neutre.
  static const other = 'other';

  static const spanishContacts =
      'Para obtener otros folletos gratuitamente, llamen a los contactos abajo indicados\n'
      'o descarguen la aplicación para teléfono móvil.\n'
      'Den este folleto a un pariente, un amigo o toda otra persona.\n'
      '\n'
      'México: (+52 1 (844)326 89 15)    Bolivia: (+59167184107)\n'
      'Venezuela: (+584248028951)\n'
      '\n'
      'Ediciones Mateo25v6: mat25v6.msg@gmail.com';

  static const all = <String, BrochureLanguage>{
    'fr': BrochureLanguage(
      code: 'fr',
      label: 'Français',
      word: 'fr-FR',
      heading: BrochureBuilder.defaultListHeading,
      subheading: BrochureBuilder.defaultListSubheading,
      note: BrochureBuilder.defaultNote,
      contacts: BrochureBuilder.defaultContacts,
    ),
    'es': BrochureLanguage(
      code: 'es',
      label: 'Español',
      word: 'es-ES',
      heading: 'LISTA DE LOS CAPÍTULOS',
      subheading: '(Disponible en formato escrito y audio)',
      note:
          'NB: Todos estos folletos son disponibles en formato escrito y audio en aplicación para teléfono móvil.',
      contacts: spanishContacts,
    ),
    'en': BrochureLanguage(
      code: 'en',
      label: 'English',
      word: 'en-GB',
      heading: 'LIST OF CHAPTERS',
      subheading: '(Available in written and audio format)',
      note:
          'NB: All these booklets are available in written and audio format and as a mobile phone application.',
    ),
    'pt': BrochureLanguage(
      code: 'pt',
      label: 'Português',
      word: 'pt-PT',
      heading: 'LISTA DOS CAPÍTULOS',
      subheading: '(Disponíveis em formato escrito e áudio)',
      note:
          'NB: Todas estas brochuras estão disponíveis em formato escrito e áudio e em aplicação para telemóvel.',
    ),
  };

  static String labelOf(String code) => all[code]?.label ?? 'autre langue';

  static const _words = <String, String>{
    'fr':
        'les des est dans vous nous une pas qui sur aux du ce il je ne cette mais avec',
    'es':
        'los las del el y por con su se lo una pero como al está muy hay sus para este esta otros otra toda todos ese son',
    'en': 'the and of to is that you was for with this are be it his have from',
    'pt': 'os das dos não uma com ao na do da é um você ele foi mas pelo',
  };
  static final _sets = {
    for (final entry in _words.entries)
      entry.key: entry.value.split(' ').toSet(),
  };

  /// Langue probable : fr, es, en, pt, ou [other] (autre langue, texte court).
  static String detect(String text) {
    final words = RegExp(
      r'\p{L}+',
      unicode: true,
    ).allMatches(text.toLowerCase()).take(4000).map((m) => m[0]!).toList();
    final scores = {for (final code in _sets.keys) code: 0};
    for (final word in words) {
      for (final entry in _sets.entries) {
        if (entry.value.contains(word)) {
          scores[entry.key] = scores[entry.key]! + 1;
        }
      }
    }
    final ranked = scores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final best = ranked[0];
    final second = ranked[1];
    if (best.value < 4 || best.value < second.value * 2) return other;
    // Au moins quatre mots outils différents : un seul mot très fréquent
    // (« na » en chichewa) ne suffit pas à reconnaître une langue.
    final distinct = words.where(_sets[best.key]!.contains).toSet();
    if (distinct.length < 4) return other;
    return best.key;
  }
}

class BrochureChapter {
  const BrochureChapter(this.number, this.title);

  final int number;
  final String title;
}

/// Contenu prêt à mettre en page.
class BrochureContent {
  const BrochureContent({
    required this.title,
    required this.chapterNumber,
    required this.blocks,
    required this.contactLines,
    required this.chapters,
    required this.listHeading,
    required this.listSubheading,
    required this.note,
    this.language = 'fr',
  });

  final String title;
  final int? chapterNumber;
  final List<BrochureBlock> blocks;
  final List<String> contactLines;
  final List<BrochureChapter> chapters;
  final String listHeading;
  final String listSubheading;
  final String note;

  /// Code de [BrochureLanguage.all], ou [BrochureLanguage.other].
  final String language;

  /// Espaces insécables et « Kacou N : » seulement pour le français.
  bool get french => language == 'fr';

  String get shortReference => chapterNumber == null ? '' : 'Kc.$chapterNumber';

  String get baseFileName {
    final name = chapterNumber == null
        ? title.split(':').first.trim()
        : 'KACOU $chapterNumber';
    final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').trim();
    return safe.isEmpty ? 'Brochure' : safe;
  }
}

enum BrochureBlockKind {
  numbered,
  heading,
  note,

  /// Suite d'un paragraphe (réplique, citation) imprimée sans numéro.
  plain,
}

class BrochureBlock {
  const BrochureBlock(this.kind, this.text, {this.number});

  final BrochureBlockKind kind;
  final String text;
  final int? number;
}

class BrochureParseResult {
  const BrochureParseResult({
    required this.content,
    required this.errors,
    required this.warnings,
  });

  final BrochureContent? content;
  final List<String> errors;
  final List<String> warnings;
}

/// Bilan de la mise en page retenue.
class BrochureSummary {
  const BrochureSummary({
    required this.pages,
    required this.sermonPages,
    required this.listPages,
    required this.blankPages,
    required this.bodySize,
    required this.bodyLeading,
    required this.listSize,
  });

  final int pages;
  final int sermonPages;
  final int listPages;
  final int blankPages;
  final double bodySize;
  final double bodyLeading;
  final double listSize;

  int get sheets => pages ~/ 4;
}

class BrochureLayout {
  BrochureLayout._(
    this.content,
    this.summary,
    this._pages,
    this._sermonSource,
    this._listSource,
  );

  final BrochureContent content;
  final BrochureSummary summary;
  final List<_Page> _pages;
  final _SermonLayout _sermonSource;
  final _ListLayout? _listSource;
}

class BrochureFiles {
  const BrochureFiles({
    required this.bookletPdf,
    required this.pagesPdf,
    required this.docx,
  });

  final Uint8List bookletPdf;
  final Uint8List pagesPdf;
  final Uint8List docx;
}

class BrochureBuilder {
  // Géométrie (points) : A5 comme les brochures Word (8410 × 11900 twips).
  static const double pageWidth = 420.5;
  static const double pageHeight = 595.0;
  static const double _inside = 25.5; // 7 mm + 2 mm de reliure
  static const double _outside = 19.85; // 7 mm
  static const double _top = 28.35; // 10 mm
  static const double _bottom = 36.85; // 13 mm
  static const double _headerTop = 14.2; // 5 mm : zone imprimable
  static const double _footerBottom = 14.2;
  static const double _columnGap = 12.75;
  static const double _bodyWidth = pageWidth - _inside - _outside;
  static const double _bodyHeight = pageHeight - _top - _bottom;
  static const double _numberGap = 3; // espaces insécables après le numéro
  static const double _ornamentWidth = 72;

  static const minimumBodySize = 12.0;

  /// Word (mode de compatibilité 15) resserre les espaces des lignes
  /// justifiées avant de renvoyer un mot à la ligne suivante. Valeur calée
  /// sur un rendu Word réel de KACOU 183 (même nombre de lignes, 87 % de
  /// lignes identiques) pour que le PDF et le .docx paginent pareil.
  static const justifiedSpaceShrink = 0.78;
  static const minimumListSize = 8.0;

  static const defaultContacts =
      'Pour obtenir d’autres brochures gratuitement, appelez les numéros ci-dessous\n'
      'ou téléchargez l’application pour téléphone mobile.\n'
      'Donnez cette brochure à un parent, un ami ou toute autre personne.\n'
      '\n'
      'Côte d’Ivoire : (+225 0777777577 – 0170005000)\n'
      'Guinée Conakry : (+224 662932288 – 620987141)\n'
      'Burkina Faso : (+226 76 58 04 99 – 77751290)\n'
      'Togo : (+228 91305401)    Bénin : (+229 95238477 – 96908603)\n'
      '\n'
      'Éditions Matth25v6 : mat25v6.msg@gmail.com';

  static const defaultListHeading = 'LISTE DES CHAPITRES';
  static const defaultListSubheading = '(Disponibles en format écrit et audio)';
  static const defaultNote =
      'NB : Toutes ces brochures sont disponibles en format écrit et audio et en application pour téléphone mobile.';

  // ---------------------------------------------------------------------
  // Lecture des trois entrées
  // ---------------------------------------------------------------------

  static BrochureParseResult parse(BrochureInput input) {
    final errors = <String>[];
    final warnings = <String>[];

    final sermonText = input.sermonText.trim();
    if (sermonText.isEmpty) {
      return const BrochureParseResult(
        content: null,
        errors: ['Colle le texte brut de la prédication.'],
        warnings: [],
      );
    }

    final prepared = _prepare(sermonText);
    final validation = DocxBuilder.validate([
      DocumentSource(name: 'Texte', text: prepared.text),
    ]);
    // Le titre de brochure s'écrit en majuscules : la règle de DEC DOCX sur
    // les titres en capitales ne s'applique pas ici.
    errors.addAll(
      validation.errors.where(
        (error) => !error.startsWith('Titre du chapitre'),
      ),
    );
    final document = validation.documents.firstOrNull;
    if (document == null || document.paragraphs.isEmpty) {
      if (errors.isEmpty) {
        errors.add('Aucun paragraphe numéroté trouvé dans le texte.');
      }
      return BrochureParseResult(
        content: null,
        errors: errors,
        warnings: warnings,
      );
    }

    final rawTitle = _clean(document.title);
    final chapterNumber = DocxBuilder.extractKacouChapterNumber(rawTitle);
    final detected = BrochureLanguage.detect(sermonText);
    final language = BrochureLanguage.all.containsKey(input.language)
        ? input.language
        : detected;
    final locale =
        BrochureLanguage.all[language] ?? BrochureLanguage.all['fr']!;
    final title = _displayTitle(rawTitle, chapterNumber, language);
    final continuations = prepared.lines;
    if (continuations.isNotEmpty) {
      final many = continuations.length > 1;
      final shown = continuations.take(6).join(', ');
      warnings.add(
        '${continuations.length} ligne${many ? 's' : ''} sans numéro '
        'rattachée${many ? 's' : ''} au paragraphe précédent '
        '(ligne${many ? 's' : ''} $shown${continuations.length > 6 ? '…' : ''}) : '
        'vérifiez qu’aucun numéro ne manque.',
      );
    }
    if (language == BrochureLanguage.other &&
        RegExp(r'\d').hasMatch(input.chaptersText)) {
      warnings.add(
        'Langue du texte non reconnue : sans titre de liste ni note dans votre '
        'langue, ceux en français sont utilisés. Collez-les en tête de la '
        'liste des titres pour les remplacer.',
      );
    }

    final blocks = <BrochureBlock>[];

    for (final block in document.blocks) {
      if (block.paragraph != null) {
        // Le paragraphe peut porter des suites sans numéro (voir
        // [_prepare]).
        final parts = block.paragraph!.text.split(_plainMark);
        blocks.add(
          BrochureBlock(
            BrochureBlockKind.numbered,
            _clean(parts.first),
            number: block.paragraph!.number,
          ),
        );
        for (final part in parts.skip(1)) {
          blocks.add(BrochureBlock(BrochureBlockKind.plain, _clean(part)));
        }
      } else if (block.sectionTitle != null || block.subtitle != null) {
        final raw = block.sectionTitle ?? block.subtitle!;
        blocks.add(BrochureBlock(BrochureBlockKind.heading, _clean(raw)));
      } else if (block.concordance != null) {
        final held = prepared.placeholders[block.concordance!.trim()];
        if (held == null) {
          blocks.add(
            BrochureBlock(BrochureBlockKind.note, _clean(block.concordance!)),
          );
        } else {
          for (final part in held.$2.split(_plainMark)) {
            blocks.add(BrochureBlock(held.$1, _clean(part)));
          }
        }
      }
    }
    if (document.similarChapters != null &&
        document.similarChapters!.trim().isNotEmpty) {
      blocks.add(
        BrochureBlock(
          BrochureBlockKind.note,
          _clean(document.similarChapters!),
        ),
      );
    }

    final contactLines = input.contactsText
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((line) => _clean(line))
        .toList();
    while (contactLines.isNotEmpty && contactLines.first.isEmpty) {
      contactLines.removeAt(0);
    }
    while (contactLines.isNotEmpty && contactLines.last.isEmpty) {
      contactLines.removeLast();
    }

    final list = _parseChapters(input.chaptersText);
    final chapters = list.chapters;
    // Contacts ou liste copiés d'une autre langue que le texte.
    if (language != BrochureLanguage.other) {
      void mismatch(String label, String text, {bool plural = false}) {
        final other = BrochureLanguage.detect(text);
        if (other != BrochureLanguage.other && other != language) {
          warnings.add(
            '$label sembl${plural ? 'ent' : 'e'} en '
            '${BrochureLanguage.labelOf(other).toLowerCase()} alors que le '
            'texte est en ${BrochureLanguage.labelOf(language).toLowerCase()}.',
          );
        }
      }

      mismatch('Les contacts', input.contactsText, plural: true);
      mismatch(
        'La liste des titres',
        chapters.map((chapter) => chapter.title).join(' '),
      );
    }
    if (chapters.isEmpty) {
      warnings.add(
        'La liste des titres est vide : la brochure sera imprimée sans liste des chapitres.',
      );
    } else {
      if (chapterNumber != null &&
          !chapters.any((chapter) => chapter.number == chapterNumber)) {
        final ownTitle = _chapterTitleFrom(rawTitle);
        if (ownTitle.isNotEmpty) {
          chapters.add(BrochureChapter(chapterNumber, ownTitle));
          chapters.sort((a, b) => a.number.compareTo(b.number));
          warnings.add(
            'Kacou $chapterNumber ajouté à la liste avec le titre de la prédication.',
          );
        }
      }
      final missing = <int>[];
      for (var i = 1; i < chapters.length; i++) {
        for (
          var n = chapters[i - 1].number + 1;
          n < chapters[i].number && missing.length < 30;
          n++
        ) {
          missing.add(n);
        }
      }
      if (missing.isNotEmpty) {
        warnings.add(
          'Numéros absents de la liste des titres : ${missing.join(', ')}.',
        );
      }
      if (list.duplicates.isNotEmpty) {
        warnings.add(
          'Numéros en double dans la liste (dernier titre conservé) : ${list.duplicates.join(', ')}.',
        );
      }
    }

    return BrochureParseResult(
      content: errors.isNotEmpty
          ? null
          : BrochureContent(
              title: title,
              chapterNumber: chapterNumber,
              blocks: blocks,
              contactLines: contactLines,
              chapters: chapters,
              listHeading: list.heading ?? locale.heading,
              listSubheading: list.subheading ?? locale.subheading,
              note: list.note ?? locale.note,
              language: language,
            ),
      errors: errors,
      warnings: warnings,
    );
  }

  /// Sépare, dans le texte d'un paragraphe, ses suites sans numéro.
  static const _plainMark = '\uE000';

  /// Espace d'une ligne recollée placée devant un nombre : sans lui, « … y
  /// 7. Éste es » recollé au paragraphe 6 serait coupé en un faux
  /// paragraphe 7 par le lecteur de DEC DOCX. Rendu en espace par [_clean].
  static const _spaceMark = '\uE001';

  /// Prépare le texte pour le lecteur de DEC DOCX, sans changer ses règles :
  ///
  /// • un intertitre court en capitales juste avant un paragraphe numéroté
  ///   (« PARTIE DEUX ») serait pris pour un nom d'expéditeur WhatsApp et
  ///   effacé : il est protégé ;
  /// • une ligne sans numéro après le premier paragraphe serait refusée,
  ///   alors que les brochures Word en contiennent (phrase coupée par un
  ///   retour à la ligne, réplique ou citation). Une phrase coupée est
  ///   recollée ; une suite est imprimée sans numéro. Un numéro réellement
  ///   oublié reste détecté par la suite 1, 2, 3…
  ///
  /// Les lignes protégées passent sous la forme d'une concordance
  /// « [Kc.999vN] » que [parse] remplace ensuite par le bon bloc.
  static ({
    String text,
    List<int> lines,
    Map<String, (BrochureBlockKind, String)> placeholders,
  })
  _prepare(String sermonText) {
    final lines = <String>[];
    final origin = <int>[];
    final raw = sermonText.replaceAll('\r\n', '\n').split('\n');
    for (var i = 0; i < raw.length; i++) {
      final line = _compose(raw[i]).trim();
      if (line.isEmpty) continue;
      lines.add(line);
      origin.add(i + 1);
    }
    final numbered = RegExp(r'^[^\p{L}\p{N}]{0,8}\d{1,4}(?!\d)', unicode: true);
    final placeholders = <String, (BrochureBlockKind, String)>{};
    String hold(BrochureBlockKind kind, String text) {
      final key = '[Kc.999v${placeholders.length + 1}]';
      placeholders[key] = (kind, text);
      return key;
    }

    final kept = [...lines];
    for (var i = 0; i + 1 < lines.length; i++) {
      final line = lines[i];
      final capitals =
          RegExp(r'\p{Lu}', unicode: true).hasMatch(line) &&
          !RegExp(r'\p{Ll}', unicode: true).hasMatch(line);
      final senderShape =
          line.length <= 60 &&
          line.split(RegExp(r'\s+')).length <= 5 &&
          RegExp(
            r'^[A-Z][A-Za-z0-9._\-]*(?:\s+[A-Z][A-Za-z0-9._\-]*)*$',
          ).hasMatch(line);
      if (capitals &&
          senderShape &&
          !line.toUpperCase().startsWith('KACOU') &&
          numbered.hasMatch(lines[i + 1])) {
        kept[i] = hold(BrochureBlockKind.heading, line);
      }
    }

    // Ligne(s) finale(s) « Capítulos semejantes: Kc.… » : note de fin, même
    // dans une langue que le lecteur de DEC DOCX ne connaît pas.
    for (var i = kept.length - 1; i >= 0; i--) {
      if (!_similarChaptersLine(kept[i])) break;
      kept[i] = hold(BrochureBlockKind.note, kept[i]);
    }

    final first = DocxBuilder.validate([
      DocumentSource(name: 'Texte', text: kept.join('\n')),
    ]);
    final pattern = RegExp(
      r'ligne \d+ : ce paragraphe n’a pas de numero -> "(.*)"\. Ajoute',
    );
    final rejected = [
      for (final error in first.errors)
        if (pattern.firstMatch(error) case final match?) match.group(1)!,
    ];
    final removed = List<bool>.filled(lines.length, false);
    final numbers = <int>[];
    var from = 0;
    for (final line in rejected) {
      final index = kept.indexOf(line, from);
      if (index < 0) continue;
      from = index + 1;
      var previous = index - 1;
      while (previous >= 0 && removed[previous]) {
        previous--;
      }
      if (previous < 0) continue;
      numbers.add(origin[index]);
      final glued = line.replaceAllMapped(
        RegExp(r'\s+(?=[^\p{L}\p{N}\s]{0,8}\s*\d)', unicode: true),
        (_) => _spaceMark,
      );
      final host = kept[previous];
      final held = placeholders[host];
      if (held == null && numbered.hasMatch(host)) {
        removed[index] = true;
        kept[previous] = _isSoftWrap(host.split(_plainMark).last, line)
            ? '$host $glued'
            : '$host$_plainMark$glued';
      } else if (held != null && held.$1 == BrochureBlockKind.plain) {
        removed[index] = true;
        placeholders[host] = (
          BrochureBlockKind.plain,
          _isSoftWrap(held.$2.split(_plainMark).last, line)
              ? '${held.$2} $line'
              : '${held.$2}$_plainMark$line',
        );
      } else {
        // Après un intertitre ou une concordance : paragraphe sans numéro.
        kept[index] = hold(BrochureBlockKind.plain, line);
      }
    }
    return (
      text: [
        for (var i = 0; i < kept.length; i++)
          if (!removed[i]) kept[i],
      ].join('\n'),
      lines: numbers,
      placeholders: placeholders,
    );
  }

  /// Ligne « Chapitres similaires : Kc.… » (toutes langues connues).
  static bool _similarChaptersLine(String value) {
    final v = value.trim();
    if (RegExp(
      r'^\p{L}[\p{L}\p{M}\s’\x27()\-]{0,100}[:：]\s*Kc\.?\s*\d{1,3}'
      r'(?:\s*[,;،、]\s*(?:Kc\.?\s*)?\d{1,3})*\s*\.?$',
      unicode: true,
      caseSensitive: false,
    ).hasMatch(v)) {
      return true;
    }
    return RegExp(
      r'^(?:chapitres?(?:\s+similaires)?|cap[ií]tulos?(?:\s+(?:similares|'
      r'semejantes))?|similar\s+chapters?|ähnliche\s+kapitel|capitoli\s+simili'
      r'|cap[ií]tulos?\s+semelhantes|ikapitulu\s+solikanana|mharidzo\s+'
      r'dzakaezana|cutubyada\s+la\s+midka\s+ah|chương\s+tương\s+tự|benzer\s+'
      r'bölüm(?:ler)?)[\s ]*:',
      unicode: true,
      caseSensitive: false,
    ).hasMatch(v);
  }

  /// Vrai si `line` prolonge la phrase de `previous` (retour à la ligne).
  static bool _isSoftWrap(String previous, String line) {
    if (RegExp(r'^\p{Ll}', unicode: true).hasMatch(line)) return true;
    return !RegExp(r'[.!?…:;»”"’)\]]\s*$').hasMatch(previous.trim());
  }

  static const _combining = <int, (String, String)>{
    0x300: ('aeiouAEIOU', 'àèìòùÀÈÌÒÙ'),
    0x301: ('aeiouyAEIOUY', 'áéíóúýÁÉÍÓÚÝ'),
    0x302: ('aeiouAEIOU', 'âêîôûÂÊÎÔÛ'),
    0x303: ('anoANO', 'ãñõÃÑÕ'),
    0x308: ('aeiouyAEIOU', 'äëïöüÿÄËÏÖÜ'),
    0x327: ('cC', 'çÇ'),
  };
  static const _greekOxia = <int, int>{
    0x1F71: 0x03AC,
    0x1F73: 0x03AD,
    0x1F75: 0x03AE,
    0x1F77: 0x03AF,
    0x1F79: 0x03CC,
    0x1F7B: 0x03CD,
    0x1F7D: 0x03CE,
  };
  static const _greekLookalikes = <String, String>{
    'ά': 'á',
    'έ': 'é',
    'ί': 'í',
    'ό': 'ó',
    'ύ': 'ú',
    'Ά': 'Á',
    'Έ': 'É',
    'Ί': 'Í',
    'Ό': 'Ó',
    'Ύ': 'Ú',
    'ο': 'o',
    'α': 'a',
  };

  /// Forme composée des lettres accentuées courantes (e + ◌́ → é), et
  /// voyelles grecques glissées dans un mot latin (« ocurriό ») : même
  /// dessin, mais absentes de la police → lettre latine.
  static String _compose(String value) {
    final out = <int>[];
    for (final rune in value.runes) {
      final pair = _combining[rune];
      if (pair != null && out.isNotEmpty) {
        final at = pair.$1.indexOf(String.fromCharCode(out.last));
        if (at >= 0) {
          out[out.length - 1] = pair.$2.codeUnitAt(at);
          continue;
        }
      }
      out.add(_greekOxia[rune] ?? rune);
    }
    return String.fromCharCodes(out).replaceAllMapped(
      RegExp(r'(?<=[A-Za-zÀ-ÿ])[άέίόύΆΈΊΌΎοα]|[άέίόύΆΈΊΌΎοα](?=[A-Za-zÀ-ÿ])'),
      (m) => _greekLookalikes[m[0]!]!,
    );
  }

  static String _clean(String value) => _compose(value)
      .replaceAll(_spaceMark, ' ')
      .replaceAll('\t', ' ')
      .replaceAll(RegExp(r'[​-‍﻿]'), '')
      .replaceAll(RegExp(r'[   ]{2,}'), ' ')
      .trim();

  static final _titlePattern = RegExp(
    r'^\s*KACOU\s*(?:N[°O.]?\s*)?(\d{1,4})\s*(?:\(\s*Kc\.?\s*\d{1,4}\s*\))?\s*[:：]\s*(.*)$',
    caseSensitive: false,
  );

  /// Brochures françaises : « KACOU 183 (Kc.183) : TITRE » ; autres
  /// langues, comme les originaux espagnols : « KACOU 1: TITRE ».
  static String _displayTitle(
    String raw,
    int? number, [
    String language = 'fr',
  ]) {
    final match = _titlePattern.firstMatch(raw);
    if (match == null || number == null) return raw.toUpperCase();
    final rest = match.group(2)!.trim().toUpperCase();
    return language == 'fr'
        ? 'KACOU $number (Kc.$number) : $rest'
        : 'KACOU $number: $rest';
  }

  static String _chapterTitleFrom(String raw) {
    final match = _titlePattern.firstMatch(raw);
    final rest = (match?.group(2) ?? raw).trim();
    if (rest.isEmpty) return '';
    final hasLower = rest.contains(RegExp(r'[a-zà-ÿœ]'));
    if (hasLower) return rest;
    final lower = rest.toLowerCase();
    return lower[0].toUpperCase() + lower.substring(1);
  }

  static ({
    List<BrochureChapter> chapters,
    String? heading,
    String? subheading,
    String? note,
    List<int> duplicates,
  })
  _parseChapters(String text) {
    final byNumber = <int, String>{};
    final duplicates = <int>[];
    String? heading;
    String? subheading;
    String? note;
    int? last;
    final entry = RegExp(
      r'^(?:(?:KACOU|Kc\.?)\s*(?:N[°O.]?\s*)?)?(\d{1,4})\s*(?:\(\s*Kc\.?\s*\d{1,4}\s*\))?\s*[:：.\-–—)]?\s+(.*\S)\s*$',
      caseSensitive: false,
    );
    for (final rawLine in text.replaceAll('\r\n', '\n').split('\n')) {
      final line = _clean(rawLine);
      if (line.isEmpty) continue;
      if (RegExp(
        r'^liste des (chapitres|titres)',
        caseSensitive: false,
      ).hasMatch(line)) {
        heading = line.toUpperCase();
        continue;
      }
      if (RegExp(
        r'^\(?\s*disponibles?\b',
        caseSensitive: false,
      ).hasMatch(line)) {
        subheading = line;
        continue;
      }
      // Avant la première entrée : titre de la liste (toute langue) puis
      // sous-titre entre parenthèses.
      if (last == null && note == null && !entry.hasMatch(line)) {
        if (RegExp(r'^\(.*\)$').hasMatch(line) || heading != null) {
          subheading ??= line;
        } else {
          heading = line.toUpperCase();
        }
        continue;
      }
      if (RegExp(r'^N\.?\s?B\.?\s*[:：]', caseSensitive: false).hasMatch(line)) {
        note = line;
        last = null;
        continue;
      }
      final match = entry.firstMatch(line);
      if (match != null) {
        final number = int.parse(match.group(1)!);
        if (byNumber.containsKey(number)) duplicates.add(number);
        byNumber[number] = match.group(2)!.trim();
        last = number;
      } else if (last != null) {
        byNumber[last] = '${byNumber[last]} $line';
      } else if (note != null) {
        note = '$note $line';
      }
    }
    final numbers = byNumber.keys.toList()..sort();
    return (
      chapters: [for (final n in numbers) BrochureChapter(n, byNumber[n]!)],
      heading: heading,
      subheading: subheading,
      note: note,
      duplicates: duplicates,
    );
  }

  // ---------------------------------------------------------------------
  // Typographie française
  // ---------------------------------------------------------------------

  static const _nbsp = ' ';

  /// Espaces insécables avant « ; : ! ? » et à l'intérieur des guillemets,
  /// pour qu'aucune ponctuation ne commence une ligne.
  static String frenchSpacing(String text) {
    var value = text;
    value = value.replaceAllMapped(
      RegExp(r'[  ]+([;:!?»])'),
      (m) => '$_nbsp${m[1]}',
    );
    value = value.replaceAllMapped(RegExp(r'«[  ]*'), (m) => '«$_nbsp');
    value = value.replaceAllMapped(
      RegExp(r'(\S)»'),
      (m) => m[1] == _nbsp ? m[0]! : '${m[1]}$_nbsp»',
    );
    value = value.replaceAll('$_nbsp$_nbsp', _nbsp);
    return value;
  }

  /// Découpe le texte en segments romains / italiques (citations « … »).
  static List<_Piece> _quoteRuns(String text, _Face roman, _Face italic) {
    final pieces = <_Piece>[];
    final buffer = StringBuffer();
    var depth = 0;
    void flush(_Face face) {
      if (buffer.isEmpty) return;
      pieces.add(_Piece(buffer.toString(), face));
      buffer.clear();
    }

    final chars = text.runes.map(String.fromCharCode).toList();
    for (var i = 0; i < chars.length; i++) {
      final char = chars[i];
      // Références « [Kc.10v1] » en italique, comme dans les brochures Word.
      if (char == '[' &&
          depth == 0 &&
          RegExp(
            r'^\[\s*Kc\.',
            caseSensitive: false,
          ).hasMatch(chars.skip(i).take(6).join())) {
        final end = chars.indexOf(']', i);
        if (end > i) {
          flush(roman);
          buffer.write(chars.sublist(i, end + 1).join());
          flush(italic);
          i = end;
          continue;
        }
      }
      if (char == '«') {
        if (depth == 0) flush(roman);
        depth++;
        buffer.write(char);
      } else if (char == '»' && depth > 0) {
        buffer.write(char);
        depth--;
        if (depth == 0) flush(italic);
      } else {
        buffer.write(char);
      }
    }
    flush(depth > 0 ? italic : roman);
    return pieces;
  }

  // ---------------------------------------------------------------------
  // Mise en page
  // ---------------------------------------------------------------------

  /// Calcule la mise en page qui utilise le moins de feuilles.
  static BrochureLayout layout(
    BrochureContent content,
    BrochureFonts fonts, {
    BrochureTextSize textSize = BrochureTextSize.fixed12,
    (double, double)? forceBody,
    double? forceList,
  }) {
    final metrics = _Metrics(fonts);
    // (taille, interligne, pénalité de lisibilité)
    var bodyOptions = textSize == BrochureTextSize.automatic
        ? const [
            (13.0, 1.15, -2.0),
            (12.5, 1.15, -1.0),
            (12.0, 1.15, 0.0),
            (12.0, 1.12, 1.0),
            (12.0, 1.09, 2.5),
          ]
        : const [(12.0, 1.15, 0.0), (12.0, 1.12, 1.0), (12.0, 1.09, 2.5)];
    var listSizes = const [11.0, 10.5, 10.0, 9.5, 9.0, 8.5, 8.0];
    if (forceBody != null) {
      bodyOptions = [(forceBody.$1, forceBody.$2 / forceBody.$1, 0.0)];
    }
    if (forceList != null) listSizes = [forceList];

    final sermonLayouts = [
      for (final option in bodyOptions)
        _layoutSermon(content, metrics, option.$1, option.$2),
    ];
    final listLayouts = content.chapters.isEmpty
        ? <_ListLayout>[]
        : [for (final size in listSizes) _layoutList(content, metrics, size)];

    _Choice? best;
    for (var b = 0; b < sermonLayouts.length; b++) {
      final sermon = sermonLayouts[b];
      final lists = listLayouts.isEmpty ? <_ListLayout?>[null] : listLayouts;
      for (final list in lists) {
        final used = sermon.pages.length + (list?.pages.length ?? 0);
        final total = ((used + 3) ~/ 4) * 4;
        final choice = _Choice(
          bodyOptions[b].$3,
          sermon,
          list,
          total,
          total - used,
        );
        if (best == null || choice.isBetterThan(best)) best = choice;
      }
    }
    final choice = best!;

    final pages = <_Page>[
      ...choice.sermon.pages,
      for (var i = 0; i < choice.blanks; i++) _Page(blank: true),
      ...?choice.list?.pages,
    ];
    if (choice.list == null) {
      // Sans liste, les pages blanches complètent le livret à la fin.
      pages
        ..removeWhere((page) => page.blank)
        ..addAll([for (var i = 0; i < choice.blanks; i++) _Page(blank: true)]);
    }
    pages.first.noHeader = true;

    return BrochureLayout._(
      content,
      BrochureSummary(
        pages: choice.totalPages,
        sermonPages: choice.sermon.pages.length,
        listPages: choice.list?.pages.length ?? 0,
        blankPages: choice.blanks,
        bodySize: choice.sermon.size,
        bodyLeading: choice.sermon.leading,
        listSize: choice.list?.size ?? 0,
      ),
      pages,
      choice.sermon,
      choice.list,
    );
  }

  /// Typographie française (espaces insécables) seulement pour le français.
  static String Function(String) _typography(BrochureContent content) =>
      content.french ? frenchSpacing : (String text) => text;

  static _SermonLayout _layoutSermon(
    BrochureContent content,
    _Metrics metrics,
    double size,
    double factor,
  ) {
    final frenchSpacing = _typography(content);
    final leading = (size * factor * 20).roundToDouble() / 20;
    final paras = <_Para>[];
    paras.add(
      _Para(
        [_Piece(frenchSpacing(content.title), _Face.serifBold)],
        size: size,
        leading: leading,
        align: _Align.center,
        spaceAfter: leading,
        keepWithNext: true,
        keepTogether: true,
      ),
    );
    for (final block in content.blocks) {
      switch (block.kind) {
        case BrochureBlockKind.numbered:
          paras.add(
            _Para(
              [
                _Piece(
                  '${block.number}${_nbsp * _numberGap.toInt()}',
                  _Face.serifBold,
                ),
                ..._quoteRuns(
                  frenchSpacing(block.text),
                  _Face.serif,
                  _Face.serifItalic,
                ),
              ],
              size: size,
              leading: leading,
              align: _Align.justify,
              numberPrefix: true,
            ),
          );
        case BrochureBlockKind.heading:
          paras.add(
            _Para(
              [_Piece(frenchSpacing(block.text), _Face.serifBold)],
              size: size,
              leading: leading,
              align: _Align.center,
              spaceBefore: leading / 2,
              keepWithNext: true,
              keepTogether: true,
            ),
          );
        case BrochureBlockKind.plain:
          // Suite d'un paragraphe (réplique, citation) : sans numéro.
          paras.add(
            _Para(
              _quoteRuns(
                frenchSpacing(block.text),
                _Face.serif,
                _Face.serifItalic,
              ),
              size: size,
              leading: leading,
              align: _Align.justify,
            ),
          );
        case BrochureBlockKind.note:
          paras.add(
            _Para(
              [_Piece(frenchSpacing(block.text), _Face.serifItalic)],
              size: size,
              leading: leading,
              align: _Align.left,
            ),
          );
      }
    }

    // Bloc final (fleuron, appel, numéros) : toujours sur une même page.
    final endMatter = <_Para>[];
    if (content.contactLines.any((line) => line.isNotEmpty)) {
      if (metrics.ornament != null) {
        endMatter.add(
          _Para.image(
            height: metrics.ornamentHeight(_ornamentWidth),
            spaceBefore: leading * 1.2,
            spaceAfter: leading * .8,
          ),
        );
      } else {
        endMatter.add(_Para.spacer(leading * 2));
      }
      var pendingSpace = 0.0;
      for (final line in content.contactLines) {
        if (line.isEmpty) {
          pendingSpace += 12 * 1.15 * .8;
          continue;
        }
        final isContact =
            _contactGroup.hasMatch(line) ||
            line.contains('@') ||
            line.contains('+');
        final lineSize = isContact ? 12.0 : 11.0;
        endMatter.add(
          _Para(
            _contactRuns(line, french: content.french),
            size: lineSize,
            leading: (lineSize * 1.15 * 20).roundToDouble() / 20,
            align: _Align.center,
            spaceBefore: pendingSpace,
            keepTogether: true,
          ),
        );
        pendingSpace = 0;
      }
      for (var i = 0; i < endMatter.length; i++) {
        endMatter[i].keepTogether = true;
        endMatter[i].keepWithNext = i < endMatter.length - 1;
      }
    }

    final flow = _Flow(metrics, columns: 1);
    flow.placeAll([...paras, ...endMatter]);
    return _SermonLayout(size, leading, flow.finish(), paras, endMatter);
  }

  static final _contactGroup = RegExp(
    r'([^\s():;][^():;]{0,40}?)\s*[:：]\s*(\((?:[^()]|\([^()]*\))*\)|\+[\d\s–\-]+\d)',
  );

  static List<_Piece> _contactRuns(String line, {bool french = true}) {
    final spacing = french ? frenchSpacing : (String text) => text;
    final pieces = <_Piece>[];
    var index = 0;
    for (final match in _contactGroup.allMatches(line)) {
      if (match.start > index) {
        final before = line.substring(index, match.start);
        if (before.trim().isNotEmpty) {
          pieces.add(_Piece(before, _Face.serifItalic));
        } else if (pieces.isNotEmpty) {
          pieces.add(_Piece('   ', _Face.serifItalic));
        }
      }
      final country = match.group(1)!.trim().replaceAll(' ', _nbsp);
      final numbers = match
          .group(2)!
          .replaceAll(RegExp(r'\(\s+'), '(')
          .replaceAll(RegExp(r'\s+\)'), ')')
          .replaceAll(' ', _nbsp);
      pieces.add(
        _Piece(french ? '$country$_nbsp:' : '$country:', _Face.serifBoldItalic),
      );
      pieces.add(_Piece('$_nbsp$numbers', _Face.serifItalic));
      index = match.end;
    }
    if (index < line.length) {
      final rest = line.substring(index);
      if (rest.trim().isNotEmpty) {
        pieces.add(_Piece(spacing(rest.trim()), _Face.serifItalic));
      }
    }
    if (pieces.isEmpty) pieces.add(_Piece(line, _Face.serifItalic));
    return pieces;
  }

  static _ListLayout _layoutList(
    BrochureContent content,
    _Metrics metrics,
    double size,
  ) {
    final frenchSpacing = _typography(content);
    String label(int number) =>
        content.french ? 'Kacou$_nbsp$number$_nbsp:' : 'Kacou$_nbsp$number:';
    final leading = (size * 1.13 * 20).roundToDouble() / 20;
    final items = <_Para>[
      _Para(
        [_Piece(content.listHeading, _Face.garamondBold)],
        size: size,
        leading: leading,
        align: _Align.left,
        underline: true,
        keepWithNext: true,
        keepTogether: true,
      ),
      _Para(
        [_Piece(content.listSubheading, _Face.garamondItalic)],
        size: size,
        leading: leading,
        align: _Align.left,
        spaceAfter: leading * .6,
        keepWithNext: true,
        keepTogether: true,
      ),
      for (final chapter in content.chapters)
        _Para(
          [
            _Piece(label(chapter.number), _Face.garamondBold),
            _Piece(' ${frenchSpacing(chapter.title)}', _Face.garamond),
          ],
          size: size,
          leading: leading,
          align: _Align.left,
          keepTogether: true,
        ),
    ];
    final note = _Para(
      [_Piece(frenchSpacing(content.note), _Face.garamondItalic)],
      size: size,
      leading: leading,
      align: _Align.center,
      spaceBefore: leading,
    );
    final flow = _Flow(metrics, columns: 2);
    flow.placeAll(items);
    final pages = flow.finishColumnsWithNote(note);
    return _ListLayout(size, leading, pages, items, note);
  }

  // ---------------------------------------------------------------------
  // Sorties
  // ---------------------------------------------------------------------

  /// Caractères du texte que les polices de la brochure ne savent pas
  /// dessiner (ils seraient imprimés comme un carré vide).
  static List<String> missingCharacters(
    BrochureContent content,
    BrochureFonts fonts,
  ) {
    final serif = _Cmap.parse(fonts.serifRegular);
    final garamond = _Cmap.parse(fonts.garamondRegular);
    final missing = <String>{};
    void check(String text, _Cmap? font) {
      if (font == null) return;
      for (final rune in text.runes) {
        if (rune < 0x21 ||
            rune == 0xA0 ||
            rune == 0x202F ||
            (rune >= 0x2000 && rune <= 0x200F) ||
            rune == 0xE000) {
          continue;
        }
        if (!font.has(rune)) missing.add(String.fromCharCode(rune));
      }
    }

    check(content.title, serif);
    for (final block in content.blocks) {
      check(block.text, serif);
    }
    for (final line in content.contactLines) {
      check(line, serif);
    }
    if (content.chapters.isNotEmpty) {
      for (final chapter in content.chapters) {
        check(chapter.title, garamond);
      }
      for (final text in [
        content.listHeading,
        content.listSubheading,
        content.note,
      ]) {
        check(text, garamond);
      }
    }
    return missing.toList();
  }

  static BrochureFiles export(BrochureLayout layout, BrochureFonts fonts) {
    return BrochureFiles(
      bookletPdf: _pdf(layout, fonts, booklet: true),
      pagesPdf: _pdf(layout, fonts, booklet: false),
      docx: _docx(layout, fonts),
    );
  }

  /// Ordre des pages sur les feuilles : [gauche, droite] du recto puis du
  /// verso de chaque feuille (numéros de page à partir de 1).
  static List<List<int>> imposition(int pageCount) {
    final sides = <List<int>>[];
    for (var sheet = 0; sheet < pageCount ~/ 4; sheet++) {
      sides.add([pageCount - 2 * sheet, 2 * sheet + 1]);
      sides.add([2 * sheet + 2, pageCount - 2 * sheet - 1]);
    }
    return sides;
  }

  static Uint8List _pdf(
    BrochureLayout layout,
    BrochureFonts fonts, {
    required bool booklet,
  }) {
    final document = PdfDocument();
    document.documentInformation
      ..title = layout.content.title
      ..creator = 'DEC DOCX — brochure d’impression';
    document.pageSettings.margins.all = 0;
    final painter = _Painter(fonts);
    final count = layout._pages.length;

    PdfTemplate pageTemplate(int index) {
      final template = PdfTemplate(pageWidth, pageHeight);
      painter.paint(
        template.graphics!,
        layout._pages[index],
        index + 1,
        layout.content,
      );
      return template;
    }

    if (booklet) {
      document.pageSettings.orientation = PdfPageOrientation.landscape;
      document.pageSettings.size = const Size(595.28, 841.89);
      const sheetWidth = 841.89;
      const sheetHeight = 595.28;
      const offsetX = (sheetWidth - 2 * pageWidth) / 2;
      const offsetY = (sheetHeight - pageHeight) / 2;
      for (final side in imposition(count)) {
        final page = document.pages.add();
        for (var half = 0; half < 2; half++) {
          final template = pageTemplate(side[half] - 1);
          page.graphics.drawPdfTemplate(
            template,
            Offset(offsetX + half * pageWidth, offsetY),
          );
        }
      }
    } else {
      document.pageSettings.size = const Size(pageWidth, pageHeight);
      for (var index = 0; index < count; index++) {
        final page = document.pages.add();
        page.graphics.drawPdfTemplate(pageTemplate(index), Offset.zero);
      }
    }
    final bytes = Uint8List.fromList(document.saveSync());
    document.dispose();
    return bytes;
  }

  // ----------------------------- DOCX --------------------------------

  static Uint8List _docx(BrochureLayout layout, BrochureFonts fonts) {
    final content = layout.content;
    final summary = layout.summary;
    final body = StringBuffer();
    final hasOrnament = fonts.ornament.isNotEmpty;
    final sermon = layout._sermonSource;
    final list = layout._listSource;

    String twips(double points) => (points * 20).round().toString();
    String halfPoints(double points) => (points * 2).round().toString();

    String run(_Piece piece, double size, {bool underline = false}) {
      final face = piece.face;
      final props = StringBuffer();
      if (face.isGaramond) {
        props.write(
          '<w:rFonts w:ascii="Garamond" w:hAnsi="Garamond" w:cs="Garamond"/>',
        );
      }
      if (face.isBold) props.write('<w:b/><w:bCs/>');
      if (face.isItalic) props.write('<w:i/><w:iCs/>');
      if (underline) props.write('<w:u w:val="single"/>');
      if (size != summary.bodySize) {
        props.write(
          '<w:sz w:val="${halfPoints(size)}"/><w:szCs w:val="${halfPoints(size)}"/>',
        );
      }
      return '<w:r><w:rPr>$props</w:rPr><w:t xml:space="preserve">${_escape(piece.text)}</w:t></w:r>';
    }

    String paragraph(_Para para, {String extraProps = ''}) {
      if (para.isImage) {
        return '<w:p><w:pPr>'
            '<w:spacing w:before="${twips(para.spaceBefore)}" w:after="${twips(para.spaceAfter)}" w:line="240" w:lineRule="auto"/>'
            '<w:jc w:val="center"/></w:pPr>'
            '${hasOrnament ? _inlineImage(_ornamentWidth, para.imageHeight) : ''}</w:p>';
      }
      if (para.isSpacer) {
        return '<w:p><w:pPr><w:spacing w:before="0" w:after="0" '
            'w:line="${twips(para.spaceAfter)}" w:lineRule="exact"/></w:pPr></w:p>';
      }
      final props = StringBuffer('<w:pPr>');
      props.write(extraProps);
      // Pas de « paragraphes solidaires » ni « lignes solidaires » : Word
      // afficherait un carré noir dans la marge. Les sauts voulus par la mise
      // en page sont des sauts de section (voir `breakBefore`).
      props.write('<w:widowControl/>');
      props.write(
        '<w:spacing w:before="${twips(para.spaceBefore)}" w:after="${twips(para.spaceAfter)}" '
        'w:line="${twips(para.leading)}" w:lineRule="exact"/>',
      );
      props.write('<w:jc w:val="${para.align.word}"/>');
      props.write('</w:pPr>');
      final runs = para.pieces
          .map((piece) => run(piece, para.size, underline: para.underline))
          .join();
      return '<w:p>$props$runs</w:p>';
    }

    final endMatter = sermon.endMatter;
    final listItems = list?.items ?? const <_Para>[];

    String pageMargins() =>
        '<w:pgSz w:w="8410" w:h="11900" w:orient="landscape" w:code="9"/>'
        '<w:pgMar w:top="${twips(_top)}" w:right="${twips(_outside)}" '
        'w:bottom="${twips(_bottom)}" w:left="${twips(_outside)}" '
        'w:header="${twips(_headerTop)}" w:footer="${twips(_footerBottom)}" '
        'w:gutter="${twips(_inside - _outside)}"/>';

    String section({
      required String type,
      required bool blank,
      int columns = 1,
      bool titlePage = false,
    }) {
      final header = blank ? 'rIdHeaderEmpty' : 'rIdHeader';
      final footer = blank ? 'rIdFooterEmpty' : 'rIdFooter';
      return '<w:sectPr>'
          '<w:headerReference w:type="default" r:id="$header"/>'
          '${titlePage ? '<w:headerReference w:type="first" r:id="rIdHeaderEmpty"/>' : ''}'
          '<w:footerReference w:type="default" r:id="$footer"/>'
          '${titlePage ? '<w:footerReference w:type="first" r:id="rIdFooter"/>' : ''}'
          '<w:type w:val="$type"/>'
          '${pageMargins()}'
          '<w:cols ${columns > 1 ? 'w:num="$columns" ' : ''}w:space="${twips(_columnGap)}"/>'
          '${titlePage ? '<w:titlePg/>' : ''}'
          '</w:sectPr>';
    }

    // Sections : le texte (coupé là où la mise en page change de page pour
    // garder un titre avec la suite ou le bloc final entier), une section
    // par page blanche, la liste à deux colonnes, puis une section continue
    // pour la note (Word équilibre alors les colonnes de la dernière page).
    final sections = <({List<String> paras, String props})>[];
    var current = <String>[];
    var firstSection = true;
    String textSection() {
      final props = section(
        type: 'nextPage',
        blank: false,
        titlePage: firstSection,
      );
      firstSection = false;
      return props;
    }

    for (final para in [...sermon.paras, ...endMatter]) {
      if (para.breakBefore && current.isNotEmpty) {
        sections.add((paras: current, props: textSection()));
        current = <String>[];
      }
      current.add(paragraph(para));
    }
    sections.add((paras: current, props: textSection()));
    for (var i = 0; i < summary.blankPages; i++) {
      sections.add((
        paras: const ['<w:p><w:pPr></w:pPr></w:p>'],
        props: section(type: 'nextPage', blank: true),
      ));
    }
    if (list != null) {
      sections.add((
        paras: [for (final item in listItems) paragraph(item)],
        props: section(type: 'nextPage', blank: false, columns: 2),
      ));
      sections.add((
        paras: [paragraph(list.note)],
        props: section(type: 'continuous', blank: false),
      ));
    }
    for (var s = 0; s < sections.length; s++) {
      final paras = sections[s].paras;
      final isLast = s == sections.length - 1;
      for (var i = 0; i < paras.length; i++) {
        // Le dernier paragraphe d'une section porte son saut de section ;
        // la dernière section est décrite à la fin du corps.
        body.write(
          !isLast && i == paras.length - 1
              ? paras[i].replaceFirst(
                  '</w:pPr>',
                  '${sections[s].props}</w:pPr>',
                )
              : paras[i],
        );
      }
    }
    final finalSection = sections.last.props;
    final documentXml =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:wpc="http://schemas.microsoft.com/office/word/2010/wordprocessingCanvas" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
        'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
        'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
        'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
        'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<w:body>$body$finalSection</w:body></w:document>';

    final reference = content.shortReference;
    final headerXml = _headerFooter(
      'hdr',
      reference.isEmpty
          ? ''
          : '<w:p><w:pPr><w:pStyle w:val="Header"/><w:jc w:val="center"/></w:pPr>'
                '<w:r><w:rPr><w:b/><w:i/><w:sz w:val="16"/></w:rPr><w:t xml:space="preserve">--- </w:t></w:r>'
                '<w:r><w:rPr><w:i/><w:sz w:val="16"/></w:rPr><w:t>${_escape(reference)}</w:t></w:r>'
                '<w:r><w:rPr><w:b/><w:i/><w:sz w:val="16"/></w:rPr><w:t xml:space="preserve"> ---</w:t></w:r></w:p>',
    );
    final footerXml = _headerFooter(
      'ftr',
      '<w:p><w:pPr><w:pStyle w:val="Footer"/><w:jc w:val="center"/></w:pPr>'
          '<w:r><w:rPr><w:sz w:val="22"/></w:rPr><w:t xml:space="preserve">- </w:t></w:r>'
          '<w:r><w:rPr><w:sz w:val="22"/></w:rPr><w:fldChar w:fldCharType="begin"/></w:r>'
          '<w:r><w:rPr><w:sz w:val="22"/></w:rPr><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r>'
          '<w:r><w:rPr><w:sz w:val="22"/></w:rPr><w:fldChar w:fldCharType="separate"/></w:r>'
          '<w:r><w:rPr><w:sz w:val="22"/></w:rPr><w:t>1</w:t></w:r>'
          '<w:r><w:rPr><w:sz w:val="22"/></w:rPr><w:fldChar w:fldCharType="end"/></w:r>'
          '<w:r><w:rPr><w:sz w:val="22"/></w:rPr><w:t xml:space="preserve"> -</w:t></w:r></w:p>',
    );

    final archive = Archive();
    void add(String name, List<int> data) =>
        archive.addFile(ArchiveFile(name, data.length, data));
    void addText(String name, String text) => add(name, utf8.encode(text));

    addText('[Content_Types].xml', _contentTypes);
    addText('_rels/.rels', _rootRels);
    addText('docProps/core.xml', _core(content.title));
    addText('docProps/app.xml', _app);
    addText('word/document.xml', documentXml);
    addText('word/_rels/document.xml.rels', _documentRels(hasOrnament));
    addText(
      'word/styles.xml',
      _styles(summary.bodySize, layout.content.language),
    );
    addText('word/settings.xml', _settings);
    addText('word/header1.xml', headerXml);
    addText('word/header2.xml', _headerFooter('hdr', ''));
    addText('word/footer1.xml', footerXml);
    addText('word/footer2.xml', _headerFooter('ftr', ''));
    if (hasOrnament) add('word/media/ornement.png', fonts.ornament);
    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  static String _inlineImage(double widthPt, double heightPt) {
    final cx = (widthPt * 12700).round();
    final cy = (heightPt * 12700).round();
    return '<w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0">'
        '<wp:extent cx="$cx" cy="$cy"/><wp:docPr id="1" name="Fleuron"/>'
        '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<pic:pic><pic:nvPicPr><pic:cNvPr id="1" name="ornement.png"/><pic:cNvPicPr/></pic:nvPicPr>'
        '<pic:blipFill><a:blip r:embed="rIdOrnament"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
        '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>'
        '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>'
        '</a:graphicData></a:graphic></wp:inline></w:drawing></w:r>';
  }

  static String _headerFooter(String tag, String paragraphs) =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:$tag xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
      'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '${paragraphs.isEmpty ? '<w:p/>' : paragraphs}</w:$tag>';

  static String _escape(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static const _contentTypes =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Default Extension="png" ContentType="image/png"/>'
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
      '<Override PartName="/word/settings.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.settings+xml"/>'
      '<Override PartName="/word/header1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>'
      '<Override PartName="/word/header2.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>'
      '<Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>'
      '<Override PartName="/word/footer2.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>'
      '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
      '<Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>'
      '</Types>';

  static const _rootRels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
      '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>'
      '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/>'
      '</Relationships>';

  static String _documentRels(bool ornament) =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rIdStyles" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '<Relationship Id="rIdSettings" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/settings" Target="settings.xml"/>'
      '<Relationship Id="rIdHeader" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/header" Target="header1.xml"/>'
      '<Relationship Id="rIdHeaderEmpty" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/header" Target="header2.xml"/>'
      '<Relationship Id="rIdFooter" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/>'
      '<Relationship Id="rIdFooterEmpty" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer2.xml"/>'
      '${ornament ? '<Relationship Id="rIdOrnament" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/ornement.png"/>' : ''}'
      '</Relationships>';

  static String _styles(double bodySize, [String language = 'fr']) {
    final size = (bodySize * 2).round();
    final word = BrochureLanguage.all[language]?.word;
    final lang = word == null
        ? ''
        : '<w:lang w:val="$word" w:eastAsia="$word"/>';
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:docDefaults><w:rPrDefault><w:rPr>'
        '<w:rFonts w:ascii="Times New Roman" w:eastAsia="Times New Roman" w:hAnsi="Times New Roman" w:cs="Times New Roman"/>'
        '<w:sz w:val="$size"/><w:szCs w:val="$size"/>$lang'
        '</w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="0" w:line="240" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>'
        '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/><w:pPr><w:widowControl/></w:pPr></w:style>'
        '<w:style w:type="paragraph" w:styleId="Header"><w:name w:val="header"/><w:basedOn w:val="Normal"/><w:pPr><w:tabs><w:tab w:val="center" w:pos="4536"/><w:tab w:val="right" w:pos="9072"/></w:tabs></w:pPr></w:style>'
        '<w:style w:type="paragraph" w:styleId="Footer"><w:name w:val="footer"/><w:basedOn w:val="Normal"/><w:pPr><w:tabs><w:tab w:val="center" w:pos="4536"/><w:tab w:val="right" w:pos="9072"/></w:tabs></w:pPr></w:style>'
        '</w:styles>';
  }

  static const _settings =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:settings xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:zoom w:percent="100"/><w:bookFoldPrinting/>'
      '<w:defaultTabStop w:val="708"/><w:hyphenationZone w:val="425"/>'
      '<w:characterSpacingControl w:val="doNotCompress"/>'
      '<w:compat><w:compatSetting w:name="compatibilityMode" w:uri="http://schemas.microsoft.com/office/word" w:val="15"/></w:compat>'
      '<w:themeFontLang w:val="fr-FR"/>'
      '</w:settings>';

  static String _core(String title) {
    final now = DateTime.now().toUtc().toIso8601String().split('.').first;
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
        'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" '
        'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">'
        '<dc:title>${_escape(title)}</dc:title><dc:creator>DEC DOCX</dc:creator>'
        '<dcterms:created xsi:type="dcterms:W3CDTF">${now}Z</dcterms:created>'
        '<dcterms:modified xsi:type="dcterms:W3CDTF">${now}Z</dcterms:modified>'
        '</cp:coreProperties>';
  }

  static const _app =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties">'
      '<Application>DEC DOCX</Application></Properties>';
}

// -------------------------------------------------------------------------
// Modèle interne
// -------------------------------------------------------------------------

enum _Face {
  serif,
  serifBold,
  serifItalic,
  serifBoldItalic,
  garamond,
  garamondBold,
  garamondItalic,
  garamondBoldItalic;

  bool get isGaramond => index >= 4;
  bool get isBold =>
      this == serifBold ||
      this == serifBoldItalic ||
      this == garamondBold ||
      this == garamondBoldItalic;
  bool get isItalic =>
      this == serifItalic ||
      this == serifBoldItalic ||
      this == garamondItalic ||
      this == garamondBoldItalic;

  /// Garamond n'existe qu'en romain et italique : le gras est simulé.
  bool get fakeBold => isGaramond && isBold;
}

enum _Align {
  left('left'),
  center('center'),
  justify('both');

  const _Align(this.word);
  final String word;
}

class _Piece {
  const _Piece(this.text, this.face);

  final String text;
  final _Face face;
}

class _Para {
  _Para(
    this.pieces, {
    required this.size,
    required this.leading,
    required this.align,
    this.spaceBefore = 0,
    this.spaceAfter = 0,
    this.keepWithNext = false,
    this.keepTogether = false,
    this.underline = false,
    this.numberPrefix = false,
  }) : isImage = false,
       isSpacer = false,
       imageHeight = 0;

  _Para.image({
    required double height,
    this.spaceBefore = 0,
    this.spaceAfter = 0,
  }) : pieces = const [],
       size = 0,
       leading = 0,
       align = _Align.center,
       keepWithNext = true,
       keepTogether = true,
       underline = false,
       numberPrefix = false,
       isImage = true,
       isSpacer = false,
       imageHeight = height;

  _Para.spacer(double height)
    : pieces = const [],
      size = 0,
      leading = 0,
      align = _Align.left,
      spaceBefore = 0,
      spaceAfter = height,
      keepWithNext = true,
      keepTogether = true,
      underline = false,
      numberPrefix = false,
      isImage = false,
      isSpacer = true,
      imageHeight = 0;

  final List<_Piece> pieces;
  final double size;
  final double leading;
  final _Align align;
  final double spaceBefore;
  final double spaceAfter;
  bool keepWithNext;
  bool keepTogether;
  final bool underline;
  final bool numberPrefix;
  final bool isImage;
  final bool isSpacer;
  final double imageHeight;

  /// Placé en haut d'une nouvelle page par les règles d'enchaînement : le
  /// fichier Word porte alors un saut de section juste avant ce paragraphe
  /// (au lieu des marques « paragraphes solidaires » de Word).
  bool breakBefore = false;
}

class _Word {
  _Word(this.pieces, this.width, this.spaceWidth);

  final List<_Piece> pieces;
  final double width;
  double spaceWidth;
}

class _Line {
  _Line(this.words, this.width, {required this.last});

  final List<_Word> words;
  final double width;
  final bool last;
}

sealed class _Op {
  const _Op();
}

class _TextOp extends _Op {
  const _TextOp(this.x, this.y, this.text, this.face, this.size, this.leading);

  final double x; // relatif au bloc de texte
  final double y; // haut de la ligne, relatif à la page
  final String text;
  final _Face face;
  final double size;
  final double leading;
}

class _RuleOp extends _Op {
  const _RuleOp(this.x, this.y, this.width);

  final double x;
  final double y;
  final double width;
}

class _ImageOp extends _Op {
  const _ImageOp(this.x, this.y, this.width, this.height);

  final double x;
  final double y;
  final double width;
  final double height;
}

class _Page {
  _Page({this.blank = false});

  final bool blank;
  bool noHeader = false;
  final ops = <_Op>[];
}

class _SermonLayout {
  _SermonLayout(
    this.size,
    this.leading,
    this.pages,
    this.paras,
    this.endMatter,
  );

  final double size;
  final double leading;
  final List<_Page> pages;
  final List<_Para> paras;
  final List<_Para> endMatter;
}

class _ListLayout {
  _ListLayout(this.size, this.leading, this.pages, this.items, this.note);

  final double size;
  final double leading;
  final List<_Page> pages;
  final List<_Para> items;
  final _Para note;
}

class _Choice {
  _Choice(
    this.bodyPenalty,
    this.sermon,
    this.list,
    this.totalPages,
    this.blanks,
  );

  final double bodyPenalty;
  final _SermonLayout sermon;
  final _ListLayout? list;
  final int totalPages;
  final int blanks;

  /// Plus le score est bas, plus la brochure est agréable à lire : interligne
  /// confortable, liste lisible (10 pt et plus), pas de page blanche.
  double get penalty {
    final listSize = list?.size ?? 10;
    final listPenalty = listSize < 10 ? (10 - listSize) * 2 : 0.0;
    return bodyPenalty + listPenalty + blanks * 2;
  }

  bool isBetterThan(_Choice other) {
    // 1. le moins de feuilles possible ; 2. la meilleure lisibilité.
    if (totalPages != other.totalPages) return totalPages < other.totalPages;
    if ((penalty - other.penalty).abs() > 1e-9) return penalty < other.penalty;
    return (list?.size ?? 0) > (other.list?.size ?? 0);
  }
}

// -------------------------------------------------------------------------
// Mesure du texte
// -------------------------------------------------------------------------

class _Metrics {
  _Metrics(BrochureFonts fonts)
    : _data = {
        _Face.serif: fonts.serifRegular,
        _Face.serifBold: fonts.serifBold,
        _Face.serifItalic: fonts.serifItalic,
        _Face.serifBoldItalic: fonts.serifBoldItalic,
        _Face.garamond: fonts.garamondRegular,
        _Face.garamondBold: fonts.garamondRegular,
        _Face.garamondItalic: fonts.garamondItalic,
        _Face.garamondBoldItalic: fonts.garamondItalic,
      },
      ornament = fonts.ornament.isEmpty ? null : fonts.ornament;

  final Map<_Face, List<int>> _data;
  final List<int>? ornament;
  final _fonts = <_Face, PdfTrueTypeFont>{};
  final _widths = <_Face, Map<int, double>>{};
  static const _unit = 100.0;

  PdfTrueTypeFont _font(_Face face) =>
      _fonts.putIfAbsent(face, () => PdfTrueTypeFont(_data[face]!, _unit));

  double _charWidth(_Face face, int rune) {
    final table = _widths.putIfAbsent(face, () => {});
    return table.putIfAbsent(rune, () {
      final font = _font(face);
      final char = String.fromCharCode(rune == 0x202F ? 0xA0 : rune);
      final width =
          font.measureString('x${char}x').width -
          font.measureString('xx').width;
      // Le gras simulé épaissit le trait d'environ 3 % de la taille.
      return (width + (face.fakeBold ? _unit * .012 : 0)) / _unit;
    });
  }

  double width(String text, _Face face, double size) {
    var total = 0.0;
    for (final rune in text.runes) {
      total += _charWidth(face, rune);
    }
    return total * size;
  }

  double ornamentHeight(double width) {
    final bytes = ornament;
    if (bytes == null || bytes.length < 24) return width / 4;
    final w =
        (bytes[16] << 24) | (bytes[17] << 16) | (bytes[18] << 8) | bytes[19];
    final h =
        (bytes[20] << 24) | (bytes[21] << 16) | (bytes[22] << 8) | bytes[23];
    if (w <= 0 || h <= 0) return width / 4;
    return width * h / w;
  }

  /// Coupe un paragraphe en lignes (algorithme glouton, comme Word).
  List<_Line> breakLines(_Para para, double maxWidth) {
    final words = <_Word>[];
    var current = <_Piece>[];
    var currentWidth = 0.0;

    void finishWord(double spaceWidth) {
      if (current.isEmpty) return;
      words.add(_Word(current, currentWidth, spaceWidth));
      current = <_Piece>[];
      currentWidth = 0;
    }

    for (final piece in para.pieces) {
      final parts = piece.text.split(' ');
      for (var i = 0; i < parts.length; i++) {
        if (i > 0) {
          final space = width(' ', piece.face, para.size);
          if (current.isNotEmpty) {
            finishWord(space);
          } else if (words.isNotEmpty) {
            // Espaces multiples conservées (séparation des groupes).
            words.last.spaceWidth += space;
          }
        }
        final part = parts[i];
        if (part.isEmpty) continue;
        current.add(_Piece(part, piece.face));
        currentWidth += width(part, piece.face, para.size);
      }
    }
    finishWord(0);

    final lines = <_Line>[];
    var line = <_Word>[];
    var lineWidth = 0.0;
    var lineSpaces = 0.0;
    final shrink = para.align == _Align.justify
        ? 1 - BrochureBuilder.justifiedSpaceShrink
        : 0.0;
    for (final word in words) {
      if (word.width > maxWidth) {
        // Mot plus long qu'une ligne (adresse, lien) : coupure forcée.
        if (line.isNotEmpty) {
          lines.add(_Line(line, lineWidth, last: false));
          line = <_Word>[];
          lineWidth = 0;
          lineSpaces = 0;
        }
        for (final chunk in _splitLongWord(word, para.size, maxWidth)) {
          lines.add(_Line([chunk], chunk.width, last: false));
        }
        final tail = lines.removeLast();
        line = [...tail.words];
        lineWidth = tail.width;
        lineSpaces = 0;
        continue;
      }
      final space = line.isEmpty ? 0.0 : line.last.spaceWidth;
      final fits =
          lineWidth + space + word.width - (lineSpaces + space) * shrink <=
          maxWidth + .01;
      if (line.isNotEmpty && !fits) {
        lines.add(_Line(line, lineWidth, last: false));
        line = [word];
        lineWidth = word.width;
        lineSpaces = 0;
      } else {
        line.add(word);
        lineWidth += space + word.width;
        lineSpaces += space;
      }
    }
    if (line.isNotEmpty || lines.isEmpty) {
      lines.add(_Line(line, lineWidth, last: true));
    } else {
      lines[lines.length - 1] = _Line(
        lines.last.words,
        lines.last.width,
        last: true,
      );
    }
    return lines;
  }

  List<_Word> _splitLongWord(_Word word, double size, double maxWidth) {
    final chunks = <_Word>[];
    var pieces = <_Piece>[];
    var buffer = StringBuffer();
    var chunkWidth = 0.0;
    for (final piece in word.pieces) {
      for (final rune in piece.text.runes) {
        final char = String.fromCharCode(rune);
        final w = width(char, piece.face, size);
        if (chunkWidth + w > maxWidth && chunkWidth > 0) {
          if (buffer.isNotEmpty) {
            pieces.add(_Piece(buffer.toString(), piece.face));
          }
          chunks.add(_Word(pieces, chunkWidth, 0));
          pieces = <_Piece>[];
          buffer = StringBuffer();
          chunkWidth = 0;
        }
        buffer.write(char);
        chunkWidth += w;
      }
      if (buffer.isNotEmpty) {
        pieces.add(_Piece(buffer.toString(), piece.face));
        buffer = StringBuffer();
      }
    }
    chunks.add(_Word(pieces, chunkWidth, word.spaceWidth));
    return chunks;
  }
}

// -------------------------------------------------------------------------
// Placement sur les pages
// -------------------------------------------------------------------------

class _Placed {
  _Placed(this.para, this.lines);

  final _Para para;
  final List<_Line> lines;

  double get height => para.isImage
      ? para.imageHeight + para.spaceBefore + para.spaceAfter
      : para.isSpacer
      ? para.spaceAfter
      : para.spaceBefore + lines.length * para.leading + para.spaceAfter;
}

class _Flow {
  _Flow(this.metrics, {required this.columns})
    : columnWidth = columns == 1
          ? BrochureBuilder._bodyWidth
          : (BrochureBuilder._bodyWidth - BrochureBuilder._columnGap) / columns;

  final _Metrics metrics;
  final int columns;
  final double columnWidth;

  static const _top = BrochureBuilder._top;
  static const _bottom = BrochureBuilder._top + BrochureBuilder._bodyHeight;

  final _items = <_Placed>[];

  void placeAll(List<_Para> paras) {
    for (final para in paras) {
      final lines = para.isImage || para.isSpacer
          ? <_Line>[]
          : metrics.breakLines(para, columnWidth);
      _items.add(_Placed(para, lines));
    }
  }

  /// Une colonne de texte suivi, avec veuves/orphelines, paragraphes
  /// insécables et « paragraphe solidaire du suivant ».
  List<_Page> finish() {
    final pages = <_Page>[_Page()];
    var y = _top;
    var atTop = true;

    void newPage() {
      pages.add(_Page());
      y = _top;
      atTop = true;
    }

    double chainHeight(int index) {
      var total = 0.0;
      for (var i = index; i < _items.length; i++) {
        final item = _items[i];
        final para = item.para;
        if (!para.keepWithNext) {
          // Seules les deux premières lignes du dernier paragraphe comptent.
          total += para.keepTogether || item.lines.length <= 3
              ? item.height
              : para.spaceBefore + 2 * para.leading;
          break;
        }
        total += item.height;
      }
      return total;
    }

    for (var i = 0; i < _items.length; i++) {
      final item = _items[i];
      final para = item.para;
      if (para.keepWithNext && !atTop && y + chainHeight(i) > _bottom + .01) {
        newPage();
        para.breakBefore = true;
      }
      final before = atTop ? 0.0 : para.spaceBefore;

      if (para.isImage) {
        if (!atTop && y + before + para.imageHeight > _bottom + .01) newPage();
        final top = y + (atTop ? 0 : para.spaceBefore);
        pages.last.ops.add(
          _ImageOp(
            (BrochureBuilder._bodyWidth - BrochureBuilder._ornamentWidth) / 2,
            top,
            BrochureBuilder._ornamentWidth,
            para.imageHeight,
          ),
        );
        y = top + para.imageHeight + para.spaceAfter;
        atTop = false;
        continue;
      }
      if (para.isSpacer) {
        if (!atTop) y += para.spaceAfter;
        continue;
      }

      final lines = item.lines;
      if (para.keepTogether &&
          !atTop &&
          y + before + lines.length * para.leading > _bottom + .01) {
        newPage();
        para.breakBefore = true;
      }
      y += atTop ? 0 : para.spaceBefore;
      var index = 0;
      while (index < lines.length) {
        final available = ((_bottom - y + .01) / para.leading).floor();
        var take = available.clamp(0, lines.length - index);
        final remaining = lines.length - index;
        if (take < remaining) {
          // Contrôle des veuves et orphelines (2 lignes minimum).
          if (take < 2 && !atTop) take = 0;
          if (remaining - take < 2 && take > 0) take = remaining - 2;
          if (take < 2 && !atTop) take = 0;
          if (take <= 0 && atTop) take = available.clamp(1, remaining);
        }
        for (var k = 0; k < take; k++) {
          _emitLine(pages.last, lines[index + k], para, 0, columnWidth, y);
          y += para.leading;
        }
        index += take;
        atTop = false;
        if (index < lines.length) newPage();
      }
      y += para.spaceAfter;
    }
    if (pages.last.ops.isEmpty && pages.length > 1) pages.removeLast();
    return pages;
  }

  /// Deux colonnes (liste des chapitres) avec équilibrage de la dernière page
  /// et la note centrée en dessous.
  List<_Page> finishColumnsWithNote(_Para note) {
    final noteLines = metrics.breakLines(note, BrochureBuilder._bodyWidth);
    final noteHeight = note.spaceBefore + noteLines.length * note.leading;
    const fullHeight = BrochureBuilder._bodyHeight;

    // Répartition en pages : chaque page = liste d'éléments, remplie colonne
    // par colonne.
    final pageItems = <List<_Placed>>[];
    var start = 0;
    while (start < _items.length) {
      final count = _fitCount(start, fullHeight);
      pageItems.add(_items.sublist(start, start + count));
      start += count;
    }
    if (pageItems.isEmpty) pageItems.add([]);

    // La dernière page doit aussi accueillir la note.
    var last = pageItems.removeLast();
    final carry = <_Placed>[];
    while (last.isNotEmpty &&
        _columnsFor(last, fullHeight - noteHeight) == null) {
      carry.insert(0, last.removeLast());
    }
    if (carry.isNotEmpty) {
      pageItems.add(last);
      last = carry;
    }
    pageItems.add(last);

    final pages = <_Page>[];
    for (var p = 0; p < pageItems.length; p++) {
      final page = _Page();
      final isLast = p == pageItems.length - 1;
      final items = pageItems[p];
      double height = fullHeight;
      if (isLast) {
        // Plus petite hauteur de colonne qui contient tout (équilibrage).
        var low = 0.0;
        var high = fullHeight - noteHeight;
        for (var step = 0; step < 30; step++) {
          final mid = (low + high) / 2;
          if (_columnsFor(items, mid) != null) {
            high = mid;
          } else {
            low = mid;
          }
        }
        height = high;
      }
      final columnsOf = _columnsFor(items, height) ?? [items];
      var bottom = _top;
      for (var c = 0; c < columnsOf.length; c++) {
        var y = _top;
        final x = c * (columnWidth + BrochureBuilder._columnGap);
        for (var i = 0; i < columnsOf[c].length; i++) {
          final item = columnsOf[c][i];
          y += i == 0 ? 0 : item.para.spaceBefore;
          for (final line in item.lines) {
            _emitLine(page, line, item.para, x, columnWidth, y);
            if (item.para.underline) {
              page.ops.add(_RuleOp(x, y + item.para.size * 1.08, line.width));
            }
            y += item.para.leading;
          }
          y += item.para.spaceAfter;
        }
        if (y > bottom) bottom = y;
      }
      if (isLast) {
        var y = bottom + note.spaceBefore;
        for (final line in noteLines) {
          _emitLine(page, line, note, 0, BrochureBuilder._bodyWidth, y);
          y += note.leading;
        }
      }
      pages.add(page);
    }
    return pages;
  }

  /// Nombre d'éléments à partir de [start] qui tiennent sur une page.
  int _fitCount(int start, double height) {
    var column = 0;
    var y = 0.0;
    var count = 0;
    for (var i = start; i < _items.length; i++) {
      final item = _items[i];
      final h = item.height - (y == 0 ? item.para.spaceBefore : 0);
      if (y + h > height + .01 && y > 0) {
        column++;
        y = 0;
        if (column >= columns) break;
        final h2 = item.height - item.para.spaceBefore;
        y = h2;
      } else {
        y += h;
      }
      count++;
    }
    return count == 0 ? 1 : count;
  }

  /// Répartit [items] en colonnes de hauteur [height], ou null si impossible.
  List<List<_Placed>>? _columnsFor(List<_Placed> items, double height) {
    final result = <List<_Placed>>[[]];
    var y = 0.0;
    for (final item in items) {
      final h = item.height - (y == 0 ? item.para.spaceBefore : 0);
      // « Solidaire du suivant » : le titre de liste ne reste pas seul en bas.
      if (y + h > height + .01 && y > 0) {
        if (result.length >= columns) return null;
        result.add([]);
        y = item.height - item.para.spaceBefore;
        if (y > height + .01) return null;
      } else {
        if (h > height + .01) return null;
        y += h;
      }
      result.last.add(item);
    }
    return result;
  }

  void _emitLine(
    _Page page,
    _Line line,
    _Para para,
    double x0,
    double width,
    double y,
  ) {
    if (line.words.isEmpty) return;
    var x = x0;
    var gapExtra = 0.0;
    switch (para.align) {
      case _Align.center:
        x += (width - line.width) / 2;
      case _Align.justify:
        if (!line.last && line.words.length > 1) {
          gapExtra = (width - line.width) / (line.words.length - 1);
        }
      case _Align.left:
        break;
    }
    for (var w = 0; w < line.words.length; w++) {
      final word = line.words[w];
      var wx = x;
      for (final piece in word.pieces) {
        page.ops.add(
          _TextOp(wx, y, piece.text, piece.face, para.size, para.leading),
        );
        wx += metrics.width(piece.text, piece.face, para.size);
      }
      x += word.width;
      if (w < line.words.length - 1) x += word.spaceWidth + gapExtra;
    }
  }
}

// -------------------------------------------------------------------------
// Dessin PDF
// -------------------------------------------------------------------------

class _Painter {
  _Painter(this.fonts) : metrics = _Metrics(fonts);

  final BrochureFonts fonts;
  final _Metrics metrics;
  final _cache = <String, PdfTrueTypeFont>{};
  PdfBitmap? _ornament;

  PdfTrueTypeFont _font(_Face face, double size) {
    final key = '${face.name}@$size';
    return _cache.putIfAbsent(key, () {
      final data = switch (face) {
        _Face.serif => fonts.serifRegular,
        _Face.serifBold => fonts.serifBold,
        _Face.serifItalic => fonts.serifItalic,
        _Face.serifBoldItalic => fonts.serifBoldItalic,
        _Face.garamond || _Face.garamondBold => fonts.garamondRegular,
        _Face.garamondItalic ||
        _Face.garamondBoldItalic => fonts.garamondItalic,
      };
      return PdfTrueTypeFont(data, size);
    });
  }

  void paint(
    PdfGraphics graphics,
    _Page page,
    int number,
    BrochureContent content,
  ) {
    if (page.blank) return;
    final odd = number.isOdd;
    // Page impaire = page de droite : le petit fond (reliure) est à gauche.
    final left = odd ? BrochureBuilder._inside : BrochureBuilder._outside;
    final black = PdfSolidBrush(PdfColor(0, 0, 0));

    void text(
      String value,
      _Face face,
      double size,
      double x,
      double top,
      double leading,
    ) {
      final font = _font(face, size);
      final y = top + (leading - font.height) / 2;
      if (face.fakeBold) {
        graphics.drawString(
          value,
          font,
          pen: PdfPen(PdfColor(0, 0, 0), width: size * .03),
          brush: black,
          bounds: Rect.fromLTWH(x, y, 0, 0),
        );
      } else {
        graphics.drawString(
          value,
          font,
          brush: black,
          bounds: Rect.fromLTWH(x, y, 0, 0),
        );
      }
    }

    for (final op in page.ops) {
      switch (op) {
        case _TextOp():
          text(op.text, op.face, op.size, left + op.x, op.y, op.leading);
        case _RuleOp():
          graphics.drawLine(
            PdfPen(PdfColor(0, 0, 0), width: .5),
            Offset(left + op.x, op.y),
            Offset(left + op.x + op.width, op.y),
          );
        case _ImageOp():
          if (fonts.ornament.isNotEmpty) {
            _ornament ??= PdfBitmap(fonts.ornament);
            graphics.drawImage(
              _ornament!,
              Rect.fromLTWH(left + op.x, op.y, op.width, op.height),
            );
          }
      }
    }

    final center = left + BrochureBuilder._bodyWidth / 2;
    if (!page.noHeader && content.shortReference.isNotEmpty) {
      final parts = [
        ('--- ', _Face.serifBoldItalic),
        (content.shortReference, _Face.serifItalic),
        (' ---', _Face.serifBoldItalic),
      ];
      final total = parts.fold<double>(
        0,
        (sum, part) => sum + metrics.width(part.$1, part.$2, 8),
      );
      var x = center - total / 2;
      for (final part in parts) {
        text(part.$1, part.$2, 8, x, BrochureBuilder._headerTop, 9.6);
        x += metrics.width(part.$1, part.$2, 8);
      }
    }
    final folio = '- $number -';
    final folioWidth = metrics.width(folio, _Face.serif, 11);
    text(
      folio,
      _Face.serif,
      11,
      center - folioWidth / 2,
      BrochureBuilder.pageHeight - BrochureBuilder._footerBottom - 12.65,
      12.65,
    );
  }
}

/// Table « cmap » d'une police TrueType : quels caractères elle dessine.
class _Cmap {
  _Cmap._(this._ranges);

  /// Plages [début, fin] de caractères ayant un dessin.
  final List<(int, int)> _ranges;

  bool has(int rune) {
    var low = 0;
    var high = _ranges.length - 1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      final (start, end) = _ranges[mid];
      if (rune < start) {
        high = mid - 1;
      } else if (rune > end) {
        low = mid + 1;
      } else {
        return true;
      }
    }
    return false;
  }

  static _Cmap? parse(List<int> bytes) {
    try {
      final data = ByteData.sublistView(Uint8List.fromList(bytes));
      final tables = data.getUint16(4);
      var cmap = -1;
      for (var i = 0; i < tables; i++) {
        final record = 12 + i * 16;
        if (String.fromCharCodes(bytes.sublist(record, record + 4)) == 'cmap') {
          cmap = data.getUint32(record + 8);
        }
      }
      if (cmap < 0) return null;
      int? best;
      var bestScore = 0;
      final count = data.getUint16(cmap + 2);
      for (var i = 0; i < count; i++) {
        final platform = data.getUint16(cmap + 4 + i * 8);
        final encoding = data.getUint16(cmap + 6 + i * 8);
        final offset = cmap + data.getUint32(cmap + 8 + i * 8);
        final format = data.getUint16(offset);
        final score = format == 12
            ? 3
            : format == 4 && (platform == 3 || platform == 0)
            ? (encoding == 1 || platform == 0 ? 2 : 1)
            : 0;
        if (score > bestScore) {
          best = offset;
          bestScore = score;
        }
      }
      if (best == null) return null;
      final ranges = <(int, int)>[];
      if (data.getUint16(best) == 12) {
        final groups = data.getUint32(best + 12);
        for (var i = 0; i < groups; i++) {
          final at = best + 16 + i * 12;
          if (data.getUint32(at + 8) == 0) continue;
          ranges.add((data.getUint32(at), data.getUint32(at + 4)));
        }
      } else {
        final segments = data.getUint16(best + 6) ~/ 2;
        final ends = best + 14;
        final starts = ends + segments * 2 + 2;
        final deltas = starts + segments * 2;
        final offsets = deltas + segments * 2;
        for (var i = 0; i < segments; i++) {
          final end = data.getUint16(ends + i * 2);
          final start = data.getUint16(starts + i * 2);
          final delta = data.getInt16(deltas + i * 2);
          final rangeOffset = data.getUint16(offsets + i * 2);
          if (start == 0xFFFF) continue;
          int glyph(int code) {
            if (rangeOffset == 0) return (code + delta) & 0xFFFF;
            final at = offsets + i * 2 + rangeOffset + (code - start) * 2;
            final value = data.getUint16(at);
            return value == 0 ? 0 : (value + delta) & 0xFFFF;
          }

          int? open;
          for (var code = start; code <= end; code++) {
            final present = glyph(code) != 0;
            if (present && open == null) open = code;
            if (!present && open != null) {
              ranges.add((open, code - 1));
              open = null;
            }
          }
          if (open != null) ranges.add((open, end));
        }
      }
      ranges.sort((a, b) => a.$1.compareTo(b.$1));
      return _Cmap._(ranges);
    } catch (_) {
      return null;
    }
  }
}
