import 'package:dec_docx/brochure_builder.dart';
import 'package:dec_docx/brochure_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _colors = BrochureColors(
  background: Colors.white,
  surface: Colors.white,
  text: Colors.black,
  mutedText: Colors.grey,
  accent: Colors.blue,
  accentText: Colors.white,
  border: Colors.grey,
);

const _spanish =
    'KACOU 1: AQUÍ ES LA VOZ\n'
    '1 Como los profetas de la Biblia, yo recibo la visitación de un Ángel '
    'que me comisiona para un Mensaje destinado a toda la tierra.\n'
    '2 Vine a la conversión por una visión en la cual me vi levantado por '
    'los aires con todos los que estaban en la casa.';

Future<void> _tallScreen(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

String _contacts(WidgetTester tester) => tester
    .widgetList<TextField>(find.byType(TextField))
    .elementAt(1)
    .controller!
    .text;

void main() {
  final stored = <String, String>{};
  setUp(() {
    stored.clear();
    BrochurePage.loadPrefs = () async => Map.of(stored);
    BrochurePage.savePrefs = (values) async => stored
      ..clear()
      ..addAll(values);
  });

  testWidgets('la langue du texte choisit les contacts affichés', (
    tester,
  ) async {
    await _tallScreen(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: BrochurePage(colors: _colors, initialSermonText: _spanish),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Langue automatique · Español'), findsOneWidget);
    expect(_contacts(tester), BrochureLanguage.spanishContacts);

    // Langue imposée : les contacts français reviennent.
    await tester.tap(find.text('Langue automatique · Español'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Français').last);
    await tester.pumpAndSettle();
    expect(_contacts(tester), BrochureBuilder.defaultContacts);

    // Retour en automatique : les contacts espagnols, tels que laissés.
    await tester.tap(find.text('Français').first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Langue automatique').last);
    await tester.pumpAndSettle();
    expect(_contacts(tester), BrochureLanguage.spanishContacts);
  });

  testWidgets('un texte non reconnu garde les contacts affichés', (
    tester,
  ) async {
    await _tallScreen(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: BrochurePage(
          colors: _colors,
          initialSermonText:
              'KACOU 183: BWERANI, AMBUYE YESU!\n1 Awa ndi mawu a Mulungu '
              'amene anatumizidwa kwa anthu onse a dziko lapansi lero.',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Langue automatique · non reconnue'), findsOneWidget);
    expect(_contacts(tester), BrochureBuilder.defaultContacts);
  });
}
