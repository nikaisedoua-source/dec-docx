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
    // Pas de carrés noirs « paragraphes solidaires » dans la marge de Word.
    expect(document, isNot(contains('keepNext')));
    expect(document, isNot(contains('keepLines')));
    expect(document, isNot(contains('pageBreakBefore')));
    expect(document, contains('<w:titlePg/>'));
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

  // Régressions tirées des brochures réelles (KACOU 1, 2, 3 en espagnol,
  // KACOU 183 en français, « Kacou 183 pronto » en chichewa).
  const spanish =
      'KACOU 1: LA HORA DE LA SALVACIÓN\n'
      '1 Dios ha enviado a su profeta por la salvación de los hombres y el mundo entero está en las tinieblas.\n'
      '2 Lo que el profeta ha dicho, es la Palabra del Señor para los que creen, y hay muy pocos que la escuchan con su corazón.\n'
      'esta línea continúa el párrafo anterior porque empieza en minúscula.\n'
      'Esta otra línea es un párrafo sin número.\n'
      '3 Al final, el Señor está con los suyos [Kc.12v4] como lo ha prometido.';
  const chichewa =
      'KACOU 183: MAWU A MULUNGU\n'
      '1 Mulungu anatumiza mneneri wake kwa anthu onse a dziko lapansi na mphamvu.\n'
      '2 Iwo amene akhulupirira na mtima wawo onse adzapulumuka na Mulungu wawo na chikondi.\n'
      '3 Amen na Amen.';
  const french =
      'KACOU 9 : Le titre\n'
      '1 Dans cette assemblée, nous sommes avec le prophète qui nous parle de la vie.\n'
      '2 Il est venu pour que vous ne soyez pas dans les ténèbres mais dans la lumière.';

  test('reconnaît la langue du texte', () {
    expect(BrochureLanguage.detect(spanish), 'es');
    expect(BrochureLanguage.detect(french), 'fr');
    // « na » seul ne fait pas du chichewa du portugais.
    expect(BrochureLanguage.detect(chichewa), BrochureLanguage.other);
    expect(BrochureLanguage.detect('1 2 3'), BrochureLanguage.other);
    expect(BrochureLanguage.detect(BrochureLanguage.spanishContacts), 'es');
  });

  test('lignes sans numéro : recollées ou paragraphe libre', () {
    final result = BrochureBuilder.parse(
      const BrochureInput(
        sermonText: spanish,
        contactsText: BrochureLanguage.spanishContacts,
        chaptersText:
            'LISTA DE LOS CAPÍTULOS\n(Disponible en formato escrito y audio)\n'
            '1: La hora de la salvación\n2: El tiempo\n'
            'NB: Todos estos folletos son disponibles.',
      ),
    );
    expect(result.errors, isEmpty);
    final content = result.content!;
    expect(content.language, 'es');
    expect(content.title, 'KACOU 1: LA HORA DE LA SALVACIÓN');
    expect(content.blocks.map((b) => b.kind), [
      BrochureBlockKind.numbered,
      BrochureBlockKind.numbered,
      BrochureBlockKind.plain,
      BrochureBlockKind.numbered,
    ]);
    expect(content.blocks[1].text, contains('corazón. esta línea continúa'));
    expect(content.blocks[2].text, 'Esta otra línea es un párrafo sin número.');
    expect(content.listHeading, 'LISTA DE LOS CAPÍTULOS');
    expect(content.listSubheading, '(Disponible en formato escrito y audio)');
    expect(content.note, startsWith('NB: Todos'));
    expect(
      result.warnings.where((w) => w.contains('2 lignes sans numéro')),
      hasLength(1),
    );
    expect(result.warnings.where((w) => w.contains('semble')), isEmpty);
  });

  test('suite sans numéro après un intertitre', () {
    final result = BrochureBuilder.parse(
      const BrochureInput(
        sermonText:
            'KACOU 4: EL CAMINO\n1 Primer párrafo del texto.\nPARTE DOS\n'
            'Texto libre después del intertítulo.\n2 Segundo párrafo.',
        contactsText: '',
        chaptersText: '',
      ),
    );
    expect(result.errors, isEmpty);
    expect(result.content!.blocks.map((b) => b.kind), [
      BrochureBlockKind.numbered,
      BrochureBlockKind.heading,
      BrochureBlockKind.plain,
      BrochureBlockKind.numbered,
    ]);
  });

  test('intertitres en capitales gardés avant un paragraphe', () {
    final result = BrochureBuilder.parse(
      const BrochureInput(
        sermonText:
            'KACOU 4 : Le chemin\nINTRODUCTION\n1 Premier paragraphe.\n'
            'PARTIE DEUX\n2 Deuxième paragraphe.',
        contactsText: '',
        chaptersText: '',
      ),
    );
    expect(result.errors, isEmpty);
    expect(result.content!.blocks.map((b) => '${b.kind.name}:${b.text}'), [
      'heading:INTRODUCTION',
      'numbered:Premier paragraphe.',
      'heading:PARTIE DEUX',
      'numbered:Deuxième paragraphe.',
    ]);
  });

  test(
    'une ligne recollée qui contient un nombre ne crée pas de paragraphe',
    () {
      final result = BrochureBuilder.parse(
        const BrochureInput(
          sermonText:
              'KACOU 2: PRONUNCIA EL JUICIO\n6 Veamos los versículos 6\n'
              'y 7. Éste es el primer Mensaje.\n7 Y el ángel dijo.',
          contactsText: '',
          chaptersText: '',
        ),
      );
      expect(result.errors, isEmpty);
      final blocks = result.content!.blocks;
      expect(blocks.map((b) => b.number), [6, 7]);
      expect(
        blocks.first.text,
        'Veamos los versículos 6 y 7. Éste es el primer Mensaje.',
      );
    },
  );

  test('chapitres semblables en espagnol : note de fin', () {
    final result = BrochureBuilder.parse(
      const BrochureInput(
        sermonText:
            'KACOU 1: AQUÍ ES LA VOZ\n1 Uno.\n2 Dos.\n'
            'Capítulos semejantes: Kc.36, Kc.64 y Kc.133',
        contactsText: '',
        chaptersText: '',
      ),
    );
    expect(result.errors, isEmpty);
    expect(result.warnings.where((w) => w.contains('sans numéro')), isEmpty);
    expect(result.content!.blocks.map((b) => b.kind.name), [
      'numbered',
      'numbered',
      'note',
    ]);
  });

  test('un numéro oublié reste une erreur', () {
    final result = BrochureBuilder.parse(
      const BrochureInput(
        sermonText: 'KACOU 12 : Titre\n1 Un.\n3 Trois.',
        contactsText: '',
        chaptersText: '',
      ),
    );
    expect(result.content, isNull);
    expect(result.errors.first, contains('Attendu 2 mais trouve 3'));
  });

  test('langue imposée, valeurs par défaut et contacts mélangés', () {
    final es = BrochureBuilder.parse(
      const BrochureInput(
        sermonText: spanish,
        contactsText: '',
        chaptersText: '1: Uno\n2: Dos',
      ),
    ).content!;
    expect(es.listHeading, BrochureLanguage.all['es']!.heading);
    expect(es.note, BrochureLanguage.all['es']!.note);
    final forced = BrochureBuilder.parse(
      const BrochureInput(
        sermonText: spanish,
        contactsText: '',
        chaptersText: '',
        language: 'fr',
      ),
    ).content!;
    expect(forced.title, 'KACOU 1 (Kc.1) : LA HORA DE LA SALVACIÓN');
    final mixed = BrochureBuilder.parse(
      const BrochureInput(
        sermonText: french,
        contactsText: BrochureLanguage.spanishContacts,
        chaptersText: '',
      ),
    );
    expect(
      mixed.warnings.where((w) => w.contains('contacts semblent en español')),
      hasLength(1),
    );
    final ny = BrochureBuilder.parse(
      const BrochureInput(
        sermonText: chichewa,
        contactsText: '',
        chaptersText: '1: Mutu woyamba',
      ),
    );
    expect(ny.errors, isEmpty);
    expect(ny.content!.language, BrochureLanguage.other);
    expect(
      ny.warnings.where((w) => w.contains('Langue du texte non reconnue')),
      hasLength(1),
    );
  });

  test('lettres grecques et accents décomposés', () {
    final content = BrochureBuilder.parse(
      const BrochureInput(
        sermonText:
            'KACOU 2: EL TIEMPO\n1 Esto ocurriό en el pueblo y la gente lo vio.\n'
            '2 Café y más.',
        contactsText: '',
        chaptersText: '',
      ),
    ).content!;
    expect(content.blocks[0].text, contains('ocurrió'));
    expect(content.blocks[1].text, startsWith('Café'));
    final fonts = _fonts();
    expect(BrochureBuilder.missingCharacters(content, fonts), isEmpty);
    final armenian = BrochureContent(
      title: 'KACOU 2: T',
      chapterNumber: 2,
      blocks: const [BrochureBlock(BrochureBlockKind.numbered, 'Ա', number: 1)],
      contactLines: const [],
      chapters: const [],
      listHeading: '',
      listSubheading: '',
      note: '',
    );
    expect(BrochureBuilder.missingCharacters(armenian, fonts), ['Ա']);
  });

  test('brochure espagnole : liste « Kacou N: » et langue Word', () {
    final fonts = _fonts();
    final content = BrochureBuilder.parse(
      const BrochureInput(
        sermonText: spanish,
        contactsText: BrochureLanguage.spanishContacts,
        chaptersText: '1: La hora de la salvación\n2: El tiempo',
      ),
    ).content!;
    final layout = BrochureBuilder.layout(content, fonts);
    final files = BrochureBuilder.export(layout, fonts);
    final archive = ZipDecoder().decodeBytes(files.docx);
    String part(String name) =>
        utf8.decode(archive.findFile(name)!.content as List<int>);
    expect(part('word/styles.xml'), contains('w:val="es-ES"'));
    final text = XmlDocument.parse(
      part('word/document.xml'),
    ).findAllElements('w:t').map((t) => t.innerText).join();
    expect(text, contains('KACOU 1: LA HORA DE LA SALVACIÓN'));
    expect(text, contains('Kacou 1:'));
    expect(text, isNot(contains('Kacou 1 :')));
    expect(text, contains('LISTA DE LOS CAPÍTULOS'));
    expect(text, contains('México:'));
    for (final word in ['corazón', 'minúscula', 'número', 'prometido']) {
      expect(text, contains(word));
    }

    final ny = BrochureBuilder.parse(
      const BrochureInput(
        sermonText: chichewa,
        contactsText: '',
        chaptersText: '',
      ),
    ).content!;
    final nyFiles = BrochureBuilder.export(
      BrochureBuilder.layout(ny, fonts),
      fonts,
    );
    final nyStyles = utf8.decode(
      ZipDecoder()
              .decodeBytes(nyFiles.docx)
              .findFile('word/styles.xml')!
              .content
          as List<int>,
    );
    expect(nyStyles, isNot(contains('w:lang')));
  });
}
