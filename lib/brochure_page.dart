// Écran « Brochure d'impression » : trois entrées séparées (texte brut,
// contacts, liste des titres) → livret A5 prêt à imprimer en PDF et en Word.
import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'brochure_builder.dart';
import 'brochure_prefs_io.dart'
    if (dart.library.js_interop) 'brochure_prefs_web.dart';

class BrochureColors {
  const BrochureColors({
    required this.background,
    required this.surface,
    required this.text,
    required this.mutedText,
    required this.accent,
    required this.accentText,
    required this.border,
  });

  final Color background;
  final Color surface;
  final Color text;
  final Color mutedText;
  final Color accent;
  final Color accentText;
  final Color border;
}

class BrochureResult {
  const BrochureResult({
    required this.errors,
    required this.warnings,
    this.summary,
    this.files,
    this.baseFileName = 'Brochure',
  });

  final List<String> errors;
  final List<String> warnings;
  final BrochureSummary? summary;
  final BrochureFiles? files;
  final String baseFileName;
}

/// Analyse, met en page et exporte (exécuté hors du fil de l'interface).
BrochureResult buildBrochure((BrochureInput, BrochureFonts) job) {
  final (input, fonts) = job;
  final parsed = BrochureBuilder.parse(input);
  final content = parsed.content;
  if (content == null || parsed.errors.isNotEmpty) {
    return BrochureResult(errors: parsed.errors, warnings: parsed.warnings);
  }
  final layout = BrochureBuilder.layout(
    content,
    fonts,
    textSize: input.textSize,
  );
  return BrochureResult(
    errors: const [],
    warnings: parsed.warnings,
    summary: layout.summary,
    files: BrochureBuilder.export(layout, fonts),
    baseFileName: content.baseFileName,
  );
}

class BrochurePage extends StatefulWidget {
  const BrochurePage({
    super.key,
    required this.colors,
    this.initialSermonText = '',
  });

  final BrochureColors colors;
  final String initialSermonText;

  @override
  State<BrochurePage> createState() => _BrochurePageState();
}

class _BrochurePageState extends State<BrochurePage> {
  static const _contactsKey = 'contacts';
  static const _chaptersKey = 'chapitres';

  late final _sermonController = TextEditingController(
    text: widget.initialSermonText,
  );
  final _contactsController = TextEditingController(
    text: BrochureBuilder.defaultContacts,
  );
  final _chaptersController = TextEditingController();
  var _textSize = BrochureTextSize.fixed12;
  var _busy = false;
  BrochureResult? _result;
  String? _status;
  BrochureFonts? _fonts;

  @override
  void initState() {
    super.initState();
    loadBrochurePrefs().then((prefs) {
      if (!mounted) return;
      final contacts = prefs[_contactsKey];
      final chapters = prefs[_chaptersKey];
      if (contacts != null && contacts.trim().isNotEmpty) {
        _contactsController.text = contacts;
      }
      if (chapters != null && _chaptersController.text.isEmpty) {
        _chaptersController.text = chapters;
      }
    });
    for (final controller in [
      _sermonController,
      _contactsController,
      _chaptersController,
    ]) {
      controller.addListener(_invalidate);
    }
  }

  @override
  void dispose() {
    _sermonController.dispose();
    _contactsController.dispose();
    _chaptersController.dispose();
    super.dispose();
  }

  void _invalidate() {
    if (_result != null || _status != null) {
      setState(() {
        _result = null;
        _status = null;
      });
    }
  }

  Future<BrochureFonts> _loadFonts() async {
    final cached = _fonts;
    if (cached != null) return cached;
    final data = await Future.wait(
      BrochureFonts.assetPaths.map((path) async {
        final bytes = await rootBundle.load(path);
        return bytes.buffer.asUint8List(
          bytes.offsetInBytes,
          bytes.lengthInBytes,
        );
      }),
    );
    return _fonts = BrochureFonts.fromList(data);
  }

  Future<void> _build() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _result = null;
      _status = null;
    });
    try {
      unawaited(
        saveBrochurePrefs({
          _contactsKey: _contactsController.text,
          _chaptersKey: _chaptersController.text,
        }),
      );
      final fonts = await _loadFonts();
      final input = BrochureInput(
        sermonText: _sermonController.text,
        contactsText: _contactsController.text,
        chaptersText: _chaptersController.text,
        textSize: _textSize,
      );
      final result = await compute(buildBrochure, (input, fonts));
      if (mounted) setState(() => _result = result);
    } catch (error) {
      if (mounted) {
        setState(() => _status = 'La mise en page a échoué : $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(String fileName, String extension, Uint8List bytes) async {
    try {
      final path = await FilePicker.saveFile(
        dialogTitle: 'Enregistrer $fileName',
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: [extension],
        bytes: bytes,
      );
      if (!kIsWeb && path != null) {
        await File(path).writeAsBytes(bytes, flush: true);
      }
      if (mounted) {
        setState(
          () => _status = kIsWeb
              ? '$fileName téléchargé.'
              : path == null
              ? null
              : 'Enregistré : $path',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() => _status = 'Enregistrement impossible : $error');
      }
    }
  }

  String _size(double value) => value == value.roundToDouble()
      ? '${value.toInt()}'
      : '$value'.replaceAll('.', ',');

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final result = _result;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        foregroundColor: colors.text,
        title: const Text('Brochure d’impression'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
              children: [
                Text(
                  'Livret A5 plié (2 pages par feuille A4, recto-verso) : '
                  'texte en Times New Roman 12 pt minimum, liste des titres en '
                  'Garamond 8 pt minimum, avec le moins de feuilles possible.',
                  style: TextStyle(color: colors.mutedText, height: 1.4),
                ),
                const SizedBox(height: 16),
                _field(
                  controller: _sermonController,
                  label: '1. Texte brut de la prédication',
                  hint:
                      'KACOU 183 (Kc.183) : VIENS, SEIGNEUR JÉSUS !\n'
                      '1 Ce sont ici les oracles…\n2 …',
                  minLines: 8,
                  maxLines: 16,
                ),
                const SizedBox(height: 12),
                _field(
                  controller: _contactsController,
                  label: '2. Numéros et contacts (fin de brochure)',
                  minLines: 4,
                  maxLines: 10,
                  helper: 'Mémorisé pour les prochaines brochures.',
                ),
                const SizedBox(height: 12),
                _field(
                  controller: _chaptersController,
                  label: '3. Liste des titres des prédications',
                  hint:
                      'Kacou 1 : Le prophète de la génération\n'
                      'Kacou 2 : …',
                  minLines: 5,
                  maxLines: 12,
                  helper:
                      'Une ligne par prédication (« Kacou 12 : Titre », '
                      '« 12. Titre » ou « 12 - Titre »). Mémorisée aussi.',
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SegmentedButton<BrochureTextSize>(
                      segments: const [
                        ButtonSegment(
                          value: BrochureTextSize.fixed12,
                          label: Text('Texte 12 pt'),
                        ),
                        ButtonSegment(
                          value: BrochureTextSize.automatic,
                          label: Text('Automatique'),
                          tooltip:
                              'Agrandit le texte jusqu’à 13 pt quand cela '
                              'n’ajoute aucune feuille.',
                        ),
                      ],
                      selected: {_textSize},
                      onSelectionChanged: (value) {
                        setState(() => _textSize = value.first);
                        _invalidate();
                      },
                    ),
                    FilledButton.icon(
                      onPressed: _busy ? null : _build,
                      icon: _busy
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.auto_stories_outlined, size: 18),
                      label: Text(_busy ? 'Mise en page…' : 'Mettre en page'),
                    ),
                  ],
                ),
                if (result != null) ...[
                  const SizedBox(height: 18),
                  _resultCard(result),
                ],
                if (_status != null) ...[
                  const SizedBox(height: 12),
                  Text(_status!, style: TextStyle(color: colors.mutedText)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    String? hint,
    String? helper,
    required int minLines,
    required int maxLines,
  }) {
    return TextField(
      controller: controller,
      minLines: minLines,
      maxLines: maxLines,
      keyboardType: TextInputType.multiline,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helper,
        alignLabelWithHint: true,
      ),
    );
  }

  Widget _resultCard(BrochureResult result) {
    final colors = widget.colors;
    final summary = result.summary;
    final files = result.files;
    final name = result.baseFileName;
    final messages = [
      for (final error in result.errors) (Icons.error_outline, error),
      for (final warning in result.warnings)
        (Icons.warning_amber_rounded, warning),
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (summary != null) ...[
            Text(
              '${summary.sheets} feuille${summary.sheets > 1 ? 's' : ''} A4 '
              '· ${summary.pages} pages A5',
              style: TextStyle(
                color: colors.text,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Prédication : ${summary.sermonPages} pages, Times New Roman '
              '${_size(summary.bodySize)} pt (interligne '
              '${_size(double.parse(summary.bodyLeading.toStringAsFixed(2)))} pt)\n'
              '${summary.listPages > 0 ? 'Liste des titres : ${summary.listPages} '
                        'page${summary.listPages > 1 ? 's' : ''}, Garamond ${_size(summary.listSize)} pt' : 'Pas de liste des titres'}'
              '${summary.blankPages > 0 ? '\nPages blanches : ${summary.blankPages}' : ''}',
              style: TextStyle(color: colors.mutedText, height: 1.45),
            ),
          ],
          for (final (icon, message) in messages)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 18, color: colors.mutedText),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(message, style: TextStyle(color: colors.text)),
                  ),
                ],
              ),
            ),
          if (files != null) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                FilledButton.icon(
                  onPressed: () => _save(
                    '$name - livret à imprimer.pdf',
                    'pdf',
                    files.bookletPdf,
                  ),
                  icon: const Icon(Icons.print_outlined, size: 18),
                  label: const Text('Livret PDF à imprimer'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _save('$name.pdf', 'pdf', files.pagesPdf),
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  label: const Text('PDF pages A5'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _save('$name.docx', 'docx', files.docx),
                  icon: const Icon(Icons.description_outlined, size: 18),
                  label: const Text('Word (pliage livre)'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Impression du livret PDF : A4 paysage, recto-verso avec '
              'retournement sur le bord court, taille réelle (100 %). '
              'Empilez les feuilles dans l’ordre, pliez au milieu et agrafez. '
              'Le fichier Word est déjà réglé en « Pliage livre » pour Word.',
              style: TextStyle(
                color: colors.mutedText,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
