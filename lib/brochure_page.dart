// Écran « Brochure d'impression » : trois entrées séparées (texte brut,
// contacts, liste des titres) → livret A5 prêt à imprimer en PDF et en Word.
import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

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
  final warnings = [...parsed.warnings];
  final missing = BrochureBuilder.missingCharacters(content, fonts);
  if (missing.isNotEmpty) {
    final many = missing.length > 1;
    final shown = missing
        .take(12)
        .map(
          (c) =>
              '« $c » (U+${c.runes.first.toRadixString(16).toUpperCase().padLeft(4, '0')})',
        )
        .join(', ');
    warnings.add(
      'Caractère${many ? 's' : ''} absent${many ? 's' : ''} de la police, '
      '${many ? 'imprimés' : 'imprimé'} comme un carré vide : $shown. '
      'Remplace${many ? '-les' : '-le'} dans le texte.',
    );
  }
  final listSize = layout.summary.listSize;
  if (listSize > 0 && listSize < 10) {
    final sheets = layout.summary.sheets;
    warnings.add(
      'Liste des titres réduite à ${'$listSize'.replaceAll('.', ',').replaceAll(RegExp(r',0$'), '')} pt '
      'pour garder $sheets feuille${sheets > 1 ? 's' : ''}.',
    );
  }
  return BrochureResult(
    errors: const [],
    warnings: warnings,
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

  /// Mémorisation des contacts et listes (remplaçable dans les tests).
  @visibleForTesting
  static Future<Map<String, String>> Function() loadPrefs = loadBrochurePrefs;
  @visibleForTesting
  static Future<void> Function(Map<String, String>) savePrefs =
      saveBrochurePrefs;

  @override
  State<BrochurePage> createState() => _BrochurePageState();
}

class _BrochurePageState extends State<BrochurePage> {
  static const _contactsKey = 'contacts';
  static const _chaptersKey = 'chapitres';
  static const _languageKey = 'langue';
  static const _shownKey = 'langue_affichee';
  static const _textSizeKey = 'taille';

  /// Contacts et liste sont mémorisés par langue (les clés sans suffixe
  /// restent celles du français, comme avant).
  static String _keyOf(String key, String code) =>
      code == 'fr' ? key : '$key.$code';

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
  String? _savedPath;
  BrochureFonts? _fonts;

  /// Langue choisie (`auto` : reconnue dans le texte).
  var _language = 'auto';

  /// Langue dont les contacts et la liste sont affichés.
  var _shown = 'fr';
  String? _detected;
  final _prefs = <String, String>{};
  var _swapping = false;

  @override
  void initState() {
    super.initState();
    BrochurePage.loadPrefs().then((prefs) {
      if (!mounted) return;
      _prefs.addAll(prefs);
      final shown = prefs[_shownKey];
      final language = prefs[_languageKey];
      setState(() {
        if (BrochureLanguage.all.containsKey(language)) _language = language!;
        if (prefs[_textSizeKey] == BrochureTextSize.automatic.name) {
          _textSize = BrochureTextSize.automatic;
        }
      });
      _showFields(BrochureLanguage.all.containsKey(shown) ? shown! : 'fr');
      _syncLanguage();
    });
    final initial = _sermonController.text;
    if (initial.trim().isNotEmpty) _detected = BrochureLanguage.detect(initial);
    for (final controller in [
      _sermonController,
      _contactsController,
      _chaptersController,
    ]) {
      controller.addListener(_invalidate);
    }
    _sermonController.addListener(_syncLanguage);
  }

  /// Affiche les contacts et la liste mémorisés pour [code].
  void _showFields(String code) {
    _swapping = true;
    final contacts = _prefs[_keyOf(_contactsKey, code)];
    _contactsController.text = contacts != null && contacts.trim().isNotEmpty
        ? contacts
        : BrochureLanguage.all[code]?.contacts ?? '';
    _chaptersController.text = _prefs[_keyOf(_chaptersKey, code)] ?? '';
    _shown = code;
    _swapping = false;
  }

  void _rememberFields() {
    _prefs[_keyOf(_contactsKey, _shown)] = _contactsController.text;
    _prefs[_keyOf(_chaptersKey, _shown)] = _chaptersController.text;
    _prefs[_shownKey] = _shown;
    _prefs[_languageKey] = _language;
    _prefs[_textSizeKey] = _textSize.name;
  }

  /// Langue choisie ou reconnue ; null si le texte n'est pas reconnu.
  String? get _effectiveLanguage => _language != 'auto' ? _language : _detected;

  /// Reconnaît la langue du texte et, si elle change, affiche les contacts et
  /// la liste de cette langue (ceux de l'autre langue restent mémorisés).
  void _syncLanguage() {
    if (_swapping) return;
    final text = _sermonController.text;
    final detected = text.trim().isEmpty ? null : BrochureLanguage.detect(text);
    if (detected != _detected) setState(() => _detected = detected);
    final code = _effectiveLanguage;
    if (code == null ||
        code == BrochureLanguage.other ||
        code == _shown ||
        !BrochureLanguage.all.containsKey(code)) {
      return;
    }
    _rememberFields();
    _showFields(code);
    setState(() {});
    unawaited(BrochurePage.savePrefs({..._prefs, _shownKey: code}));
  }

  String get _languageHint {
    if (_language != 'auto' || _detected == null) return '';
    return _detected == BrochureLanguage.other
        ? ' · non reconnue'
        : ' · ${BrochureLanguage.labelOf(_detected!)}';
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
        _savedPath = null;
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
      _savedPath = null;
    });
    try {
      _rememberFields();
      unawaited(BrochurePage.savePrefs(Map.of(_prefs)));
      final fonts = await _loadFonts();
      final input = BrochureInput(
        sermonText: _sermonController.text,
        contactsText: _contactsController.text,
        chaptersText: _chaptersController.text,
        textSize: _textSize,
        language: _language,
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
        setState(() {
          _savedPath = kIsWeb ? null : path;
          _status = kIsWeb
              ? '$fileName téléchargé.'
              : path == null
              ? null
              : 'Enregistré : $path';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _status = 'Enregistrement impossible : $error');
      }
    }
  }

  static bool get _desktop =>
      !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

  /// Ouvre le fichier enregistré avec l'application choisie par le système
  /// (Aperçu, Acrobat, Word…).
  Future<void> _openSaved({bool folder = false}) async {
    final path = _savedPath;
    if (path == null) return;
    final opened = await launchUrl(
      Uri.file(folder ? File(path).parent.path : path),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && mounted) {
      setState(() => _status = 'Ouverture impossible : $path');
    }
  }

  /// Mobile : « Ouvrir avec… » propose les applications installées.
  Future<void> _shareSaved(BuildContext buttonContext) async {
    final path = _savedPath;
    if (path == null) return;
    final box = buttonContext.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path)],
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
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
                  helper:
                      'Mémorisé pour les prochaines brochures, '
                      'une version par langue.',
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
                    DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _language,
                        borderRadius: BorderRadius.circular(12),
                        items: [
                          DropdownMenuItem(
                            value: 'auto',
                            child: Text('Langue automatique$_languageHint'),
                          ),
                          for (final language in BrochureLanguage.all.values)
                            DropdownMenuItem(
                              value: language.code,
                              child: Text(language.label),
                            ),
                        ],
                        onChanged: (value) {
                          if (value == null) return;
                          setState(() => _language = value);
                          _invalidate();
                          _syncLanguage();
                        },
                      ),
                    ),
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
                if (_savedPath != null) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (_desktop) ...[
                        TextButton.icon(
                          onPressed: _openSaved,
                          icon: const Icon(Icons.open_in_new, size: 18),
                          label: const Text('Ouvrir'),
                        ),
                        TextButton.icon(
                          onPressed: () => _openSaved(folder: true),
                          icon: const Icon(
                            Icons.folder_open_outlined,
                            size: 18,
                          ),
                          label: const Text('Afficher dans le dossier'),
                        ),
                      ] else
                        Builder(
                          builder: (buttonContext) => TextButton.icon(
                            onPressed: () => _shareSaved(buttonContext),
                            icon: const Icon(Icons.ios_share, size: 18),
                            label: const Text('Ouvrir avec…'),
                          ),
                        ),
                    ],
                  ),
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
