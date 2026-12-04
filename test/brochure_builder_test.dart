import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:dec_docx/brochure_builder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

BrochureFonts _fonts() => BrochureFonts.fromList([
  for (final path in BrochureFonts.assetPaths) File(path).readAsBytesSync(),
]);

String _sermon(int paragraphs) {
  final buffer = StringBuffer('KACOU 200 (Kc.200) : la foi qui demeure\n');
  for (var i = 1; i <= paragraphs; i++) {
    buffer.writeln(
      '$i Ceci est le paragraphe numéro $i de la prédication ; il contient '
      'assez de mots pour occuper plusieurs lignes : « une citation » et '
      'des signes de ponctuation ! Est-ce bien justifié ? Oui, Frères et '
      'Sœurs, et la mise en page doit rester propre jusqu’au bout.',
    );
  }
  return buffer.toString();
}

const _chapters = '''
LISTE DES CHAPITRES
(Disponibles en format écrit et audio)
Kacou 1 : Le prophète de la génération
Kacou 2 : La voix qui crie dans le désert
3. Le message du soir
4 - La foi des élus
Kacou 5 : Le chemin de la vie
NB : Toutes ces brochures sont gratuites.
''';

void main() {
  test('analyse les trois entrées séparées', () {
    final result = BrochureBuilder.parse(
      BrochureInput(
        sermonText: _sermon(3),
        contactsText: BrochureBuilder.defaultContacts,
        chaptersText: _chapters,
      ),
    );
    expect(result.errors, isEmpty);
    final content = result.content!;
    expect(content.chapterNumber, 200);
    expect(content.shortReference, 'Kc.200');
    expect(content.baseFileName, 'KACOU 200');
    expect(content.title, startsWith('KACOU 200 (Kc.200) : LA FOI'));
    expect(
      content.blocks.where((b) => b.kind == BrochureBlockKind.numbered),
      hasLength(3),
    );
    // Les chapitres 1 à 5 + le chapitre courant ajouté automatiquement.
    expect(content.chapters.map((c) => c.number), [1, 2, 3, 4, 5, 200]);
  });

  test('typographie française : espaces insécables', () {
    expect(
      BrochureBuilder.frenchSpacing('Oui ! « Non » ; a : b ?'),
      'Oui ! « Non » ; a : b ?',
    );
  });

  test('imposition du livret', () {
    expect(BrochureBuilder.imposition(8), [
      [8, 1],
      [2, 7],
      [6, 3],
      [4, 5],
    ]);
  });

  test('met en page et exporte un livret imprimable', () {
    final fonts = _fonts();
    final parsed = BrochureBuilder.parse(
      BrochureInput(
        sermonText: _sermon(40),
        contactsText: BrochureBuilder.defaultContacts,
        chaptersText: _chapters,
      ),
    );
    final layout = BrochureBuilder.layout(parsed.content!, fonts);
    final summary = layout.summary;
    expect(summary.pages % 4, 0);
    expect(summary.bodySize, greaterThanOrEqualTo(12));
    expect(summary.listSize, greaterThanOrEqualTo(8));
    expect(
      summary.sermonPages + summary.listPages + summary.blankPages,
      summary.pages,
    );

    final files = BrochureBuilder.export(layout, fonts);
    expect(ascii.decode(files.bookletPdf.sublist(0, 5)), '%PDF-');
    expect(ascii.decode(files.pagesPdf.sublist(0, 5)), '%PDF-');

    final archive = ZipDecoder().decodeBytes(files.docx);
    for (final file in archive.files.where((f) => f.name.endsWith('.xml'))) {
      XmlDocument.parse(utf8.decode(file.content as List<int>));
    }
    final document = utf8.decode(
      archive.findFile('word/document.xml')!.content as List<int>,
    );
    final settings = utf8.decode(
      archive.findFile('word/settings.xml')!.content as List<int>,
    );
    expect(settings, contains('bookFoldPrinting'));
    expect(document, contains('Garamond'));
  });

  test('le mode automatique ne coûte jamais plus de feuilles', () {
    final fonts = _fonts();
    final content = BrochureBuilder.parse(
      BrochureInput(
        sermonText: _sermon(25),
        contactsText: BrochureBuilder.defaultContacts,
        chaptersText: _chapters,
      ),
    ).content!;
    final fixed = BrochureBuilder.layout(content, fonts);
    final auto = BrochureBuilder.layout(
      content,
      fonts,
      textSize: BrochureTextSize.automatic,
    );
    expect(auto.summary.pages, lessThanOrEqualTo(fixed.summary.pages));
    expect(auto.summary.bodySize, greaterThanOrEqualTo(12));
  });
}
