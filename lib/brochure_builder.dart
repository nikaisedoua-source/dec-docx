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
  });

  final String sermonText;
  final String contactsText;
  final String chaptersText;
  final BrochureTextSize textSize;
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
  });

  final String title;
  final int? chapterNumber;
  final List<BrochureBlock> blocks;
  final List<String> contactLines;
  final List<BrochureChapter> chapters;
  final String listHeading;
  final String listSubheading;
  final String note;

  String get shortReference => chapterNumber == null ? '' : 'Kc.$chapterNumber';

  String get baseFileName {
    final name = chapterNumber == null
        ? title.split(':').first.trim()
        : 'KACOU $chapterNumber';
    final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').trim();
    return safe.isEmpty ? 'Brochure' : safe;
  }
}

enum BrochureBlockKind { numbered, heading, note }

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

    final validation = DocxBuilder.validate([
      DocumentSource(name: 'Texte', text: sermonText),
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
    final title = _displayTitle(rawTitle, chapterNumber);

    final blocks = <BrochureBlock>[];
    for (final block in document.blocks) {
      if (block.paragraph != null) {
        blocks.add(
          BrochureBlock(
            BrochureBlockKind.numbered,
            _clean(block.paragraph!.text),
            number: block.paragraph!.number,
          ),
        );
      } else if (block.sectionTitle != null || block.subtitle != null) {
        blocks.add(
          BrochureBlock(
            BrochureBlockKind.heading,
            _clean(block.sectionTitle ?? block.subtitle!),
          ),
        );
      } else if (block.concordance != null) {
        blocks.add(
          BrochureBlock(BrochureBlockKind.note, _clean(block.concordance!)),
        );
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
              listHeading: list.heading ?? defaultListHeading,
              listSubheading: list.subheading ?? defaultListSubheading,
              note: list.note ?? defaultNote,
            ),
      errors: errors,
      warnings: warnings,
    );
  }

  static String _clean(String value) => value
      .replaceAll('\t', ' ')
      .replaceAll(RegExp(r'[​-‍﻿]'), '')
      .replaceAll(RegExp(r'[   ]{2,}'), ' ')
      .trim();

  static final _titlePattern = RegExp(
    r'^\s*KACOU\s*(?:N[°O.]?\s*)?(\d{1,4})\s*(?:\(\s*Kc\.?\s*\d{1,4}\s*\))?\s*[:：]\s*(.*)$',
    caseSensitive: false,
  );

  static String _displayTitle(String raw, int? number) {
    final match = _titlePattern.firstMatch(raw);
    if (match == null || number == null) return raw.toUpperCase();
    final rest = match.group(2)!.trim();
    return 'KACOU $number (Kc.$number) : ${rest.toUpperCase()}';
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

    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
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

  static _SermonLayout _layoutSermon(
    BrochureContent content,
    _Metrics metrics,
    double size,
    double factor,
  ) {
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
            _contactRuns(line),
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
    r'([^\s():;][^():;]{0,40}?)\s*[:：]\s*(\([^)]*\)|\+[\d\s–\-]+\d)',
  );

  static List<_Piece> _contactRuns(String line) {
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
      pieces.add(_Piece('$country$_nbsp:', _Face.serifBoldItalic));
      pieces.add(_Piece('$_nbsp$numbers', _Face.serifItalic));
      index = match.end;
    }
    if (index < line.length) {
      final rest = line.substring(index);
      if (rest.trim().isNotEmpty) {
        pieces.add(_Piece(frenchSpacing(rest.trim()), _Face.serifItalic));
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
            _Piece('Kacou$_nbsp${chapter.number}$_nbsp:', _Face.garamondBold),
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
        return '<w:p><w:pPr><w:keepNext/><w:keepLines/>'
            '<w:spacing w:before="${twips(para.spaceBefore)}" w:after="${twips(para.spaceAfter)}" w:line="240" w:lineRule="auto"/>'
            '<w:jc w:val="center"/></w:pPr>'
            '${hasOrnament ? _inlineImage(_ornamentWidth, para.imageHeight) : ''}</w:p>';
      }
      if (para.isSpacer) {
        return '<w:p><w:pPr><w:keepNext/><w:spacing w:before="0" w:after="0" '
            'w:line="${twips(para.spaceAfter)}" w:lineRule="exact"/></w:pPr></w:p>';
      }
      final props = StringBuffer('<w:pPr>');
      props.write(extraProps);
      if (para.keepWithNext) props.write('<w:keepNext/>');
      if (para.keepTogether) props.write('<w:keepLines/>');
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

    for (final para in sermon.paras) {
      body.write(paragraph(para));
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

    // Fin de la première section : le dernier paragraphe porte le saut.
    final sermonEnd = <String>[for (final para in endMatter) paragraph(para)];
    final firstSection = section(
      type: 'nextPage',
      blank: false,
      titlePage: true,
    );
    if (sermonEnd.isEmpty) {
      body.write('<w:p><w:pPr>$firstSection</w:pPr></w:p>');
    } else {
      for (var i = 0; i < sermonEnd.length - 1; i++) {
        body.write(sermonEnd[i]);
      }
      final lastPara = endMatter.last;
      body.write(
        paragraph(lastPara).replaceFirst('</w:pPr>', '$firstSection</w:pPr>'),
      );
    }

    if (summary.blankPages > 0 && list != null) {
      for (var i = 0; i < summary.blankPages; i++) {
        final isLast = i == summary.blankPages - 1;
        body.write(
          '<w:p><w:pPr>${i > 0 ? '<w:pageBreakBefore/>' : ''}'
          '${isLast ? section(type: 'nextPage', blank: true) : ''}</w:pPr></w:p>',
        );
      }
    }

    if (list != null) {
      // Section à deux colonnes, puis section continue pour la note :
      // Word équilibre alors les colonnes de la dernière page.
      for (var i = 0; i < listItems.length; i++) {
        final xml = paragraph(listItems[i]);
        body.write(
          i == listItems.length - 1
              ? xml.replaceFirst(
                  '</w:pPr>',
                  '${section(type: 'nextPage', blank: false, columns: 2)}</w:pPr>',
                )
              : xml,
        );
      }
      body.write(paragraph(list.note));
    }

    final trailingBlanks = list == null ? summary.blankPages : 0;
    for (var i = 0; i < trailingBlanks; i++) {
      body.write('<w:p><w:pPr><w:pageBreakBefore/></w:pPr></w:p>');
    }

    final finalSection = section(
      type: list != null ? 'continuous' : 'nextPage',
      blank: false,
    );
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
    addText('word/styles.xml', _styles(summary.bodySize));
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

  static String _styles(double bodySize) {
    final size = (bodySize * 2).round();
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:docDefaults><w:rPrDefault><w:rPr>'
        '<w:rFonts w:ascii="Times New Roman" w:eastAsia="Times New Roman" w:hAnsi="Times New Roman" w:cs="Times New Roman"/>'
        '<w:sz w:val="$size"/><w:szCs w:val="$size"/><w:lang w:val="fr-FR" w:eastAsia="fr-FR"/>'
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
