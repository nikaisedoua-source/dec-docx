import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'chapter_audit.dart';
import 'chapter_verses_page.dart';
import 'review_connection_fields.dart';
import 'site_catalog.dart';
import 'translation_review.dart';

class ChapterAuditPage extends StatefulWidget {
  const ChapterAuditPage({super.key, this.chapter});
  final int? chapter;

  @override
  State<ChapterAuditPage> createState() => _ChapterAuditPageState();
}

class _ChapterAuditPageState extends State<ChapterAuditPage> {
  final _url = TextEditingController(
    text: const String.fromEnvironment('DEC_REVIEW_URL'),
  );
  final _token = TextEditingController();
  final _audioLanguage = TextEditingController(text: 'zh');
  final _reports = <ChapterAudit>[];
  List<SiteLanguage> _languages = [];
  List<SiteChapterLink> _frenchChapters = [];
  List<SiteChapterLink> _targetChapters = [];
  SiteLanguage? _selectedLanguage;
  final _selection = <int>{};
  final _detailsKey = GlobalKey();
  Map<int, Map<int, String>> _baseline = {};
  String? _baselineName;
  String? _status;
  bool _semantic = false;
  bool _issuesOnly = false;
  bool _busy = false;
  bool _loading = false;
  bool _cancel = false;
  int _done = 0;
  int _total = 0;
  PlatformFile? _audio;
  int? _audioChapter;
  String? _transcript;
  double? _audioScore;
  String? _audioStatus;

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  Future<void> _loadCatalog() async {
    setState(() {
      _loading = true;
      _status = 'Chargement du catalogue du site…';
    });
    try {
      final languages = await const SiteCatalog().languages();
      final chapters = await const SiteCatalog().chapters('fr-fr');
      if (!mounted) return;
      setState(() {
        _languages = languages;
        _frenchChapters = chapters;
        _status = 'Catalogue chargé. Choisis une langue.';
      });
    } catch (e) {
      if (mounted) setState(() => _status = 'Catalogue indisponible : $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _chooseLanguage() async {
    var query = '';
    final selected = await showDialog<SiteLanguage>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) {
          final filtered = _languages
              .where(
                (l) => '${l.name} ${l.code}'.toLowerCase().contains(
                  query.toLowerCase(),
                ),
              )
              .toList();
          return AlertDialog(
            title: const Text('Choisir la langue du site'),
            content: SizedBox(
              width: 420,
              height: 440,
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Rechercher une langue',
                    ),
                    onChanged: (v) => refresh(() => query = v),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (context, i) => ListTile(
                        title: Text(filtered[i].name),
                        subtitle: Text(filtered[i].code),
                        onTap: () => Navigator.pop(context, filtered[i]),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _loading = true;
      _selectedLanguage = selected;
      _targetChapters = [];
      _selection.clear();
      _reports.clear();
      _status = 'Chargement des chapitres…';
    });
    try {
      final chapters = await const SiteCatalog().chapters(selected.code);
      if (!mounted) return;
      setState(() {
        _targetChapters = chapters;
        _selection.clear();
        if (widget.chapter != null &&
            chapters.any((c) => c.number == widget.chapter) &&
            _frenchChapters.any((c) => c.number == widget.chapter)) {
          _selection.add(widget.chapter!);
        }
        _status = widget.chapter != null && _selection.isNotEmpty
            ? 'Chapitre ${widget.chapter} prêt à contrôler.'
            : '${chapters.length} chapitre(s) disponibles. Choisis les chapitres à contrôler.';
      });
    } catch (e) {
      if (mounted) setState(() => _status = 'Chapitres indisponibles : $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _chooseChapters() async {
    final selected = Set<int>.of(_selection);
    final target = {for (final c in _targetChapters) c.number};
    final result = await showDialog<Set<int>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('Choisir les chapitres'),
          content: SizedBox(
            width: 480,
            height: 440,
            child: Column(
              children: [
                TextButton(
                  onPressed: () => refresh(() {
                    selected
                      ..clear()
                      ..addAll(_frenchChapters.map((c) => c.number));
                  }),
                  child: const Text('Tous les chapitres français'),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      for (final c in _frenchChapters)
                        CheckboxListTile(
                          value: selected.contains(c.number),
                          title: Text('Kacou ${c.number} · ${c.title}'),
                          subtitle: target.contains(c.number)
                              ? null
                              : const Text('Absent dans la langue choisie'),
                          onChanged: (v) => refresh(() {
                            if (v == true) {
                              selected.add(c.number);
                            } else {
                              selected.remove(c.number);
                            }
                          }),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, selected),
              child: const Text('Valider'),
            ),
          ],
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _selection
          ..clear()
          ..addAll(result);
      });
    }
  }

  TranslationReviewService get _reviewer => TranslationReviewService(
    endpoint: _url.text.trim(),
    token: _token.text.trim(),
  );

  Future<void> _run() async {
    final language = _selectedLanguage;
    if (language == null || _selection.isEmpty) {
      setState(() => _status = 'Choisis une langue et au moins un chapitre.');
      return;
    }
    if (_semantic && (_url.text.trim().isEmpty || _token.text.trim().isEmpty)) {
      setState(
        () => _status = 'Configure le service en ligne pour analyser le sens.',
      );
      return;
    }
    final chapters = _selection.toList()..sort();
    final available = _targetChapters.map((c) => c.number).toSet();
    setState(() {
      _busy = true;
      _cancel = false;
      _reports.clear();
      _done = 0;
      _total = chapters.length;
      _status = 'Chargement des chapitres…';
      _transcript = null;
      _audioScore = null;
    });
    for (final number in chapters) {
      if (_cancel || !mounted) break;
      setState(() => _status = 'Chapitre $number · chargement…');
      try {
        final report = await ChapterAuditService(reviewer: _reviewer).audit(
          number: number,
          locale: language.code,
          language: language.name,
          semantic: _semantic,
          targetAvailable: available.contains(number),
          previousFrench: _baseline[number],
          cancelled: () => _cancel || !mounted,
          progress: (done, total) {
            if (mounted) {
              setState(
                () => _status = 'Chapitre $number · versets $done / $total',
              );
            }
          },
        );
        if (!mounted) return;
        setState(() => _reports.add(report));
        if (_semantic && report.error != null) {
          _cancel = true;
          break;
        }
      } catch (e) {
        if (!mounted) return;
        setState(
          () => _reports.add(
            ChapterAudit(
              number: number,
              french: {},
              target: {},
              frenchTitle: null,
              targetTitle: null,
              checked: 0,
              findings: {},
              changed: [],
              hasBaseline: _baseline.containsKey(number),
              hasTranslation: false,
              error: '$e',
            ),
          ),
        );
      }
      if (mounted) setState(() => _done++);
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _status = _cancel
            ? 'Contrôle arrêté. Rapport partiel disponible.'
            : 'Contrôle terminé.';
      });
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    _audioLanguage.dispose();
    super.dispose();
  }

  Future<void> _loadBaseline() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );
      if (result == null) return;
      final bytes = result.files.single.bytes;
      if (bytes == null) throw const FormatException('Fichier illisible.');
      final baseline = readAuditBaseline(utf8.decode(bytes));
      if (baseline.isEmpty) {
        throw const FormatException('Aucun chapitre français dans ce rapport.');
      }
      if (mounted) {
        setState(() {
          _baseline = baseline;
          _baselineName = result.files.single.name;
          _status = 'Référence historique chargée.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _status = 'Import impossible : $e');
    }
  }

  Future<void> _export() async {
    try {
      final bytes = utf8.encode(
        const JsonEncoder.withIndent('  ').convert({
          'schema': 1,
          'date': DateTime.now().toUtc().toIso8601String(),
          'locale': _selectedLanguage?.code,
          'chapters': _reports.map((r) => r.toJson()).toList(),
        }),
      );
      final path = await FilePicker.saveFile(
        fileName: 'dec-relecture.json',
        type: FileType.custom,
        allowedExtensions: ['json'],
        bytes: Uint8List.fromList(bytes),
      );
      if (!kIsWeb && path != null) {
        await File(path).writeAsBytes(bytes, flush: true);
      }
      if (mounted && path != null) {
        setState(() => _status = 'Rapport enregistré.');
      }
    } catch (e) {
      if (mounted) setState(() => _status = 'Export impossible : $e');
    }
  }

  Future<void> _pickAudio() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['wav'],
        withData: true,
      );
      if (result == null) return;
      if (result.files.single.bytes == null) {
        throw const FormatException('Audio illisible.');
      }
      if (mounted) {
        setState(() {
          _audio = result.files.single;
          _transcript = null;
          _audioScore = null;
          _audioStatus =
              'Audio sélectionné. Choisis le chapitre correspondant.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _audioStatus = 'Sélection impossible : $e');
    }
  }

  Future<void> _checkAudio() async {
    final chapter = _reports
        .where((r) => r.number == _audioChapter && r.target.isNotEmpty)
        .firstOrNull;
    if (_audio?.bytes == null ||
        chapter == null ||
        !RegExp(r'^[a-z]{2,3}$').hasMatch(_audioLanguage.text.trim())) {
      return;
    }
    setState(() {
      _busy = true;
      _audioStatus = 'Transcription en ligne en cours…';
      _transcript = null;
      _audioScore = null;
    });
    try {
      final transcript = await _reviewer.transcribe(
        _audio!.bytes!,
        _audioLanguage.text.trim(),
      );
      final keys = chapter.target.keys.toList()..sort();
      final expected = keys.map((n) => chapter.target[n]!).join(' ');
      final score = audioTextSimilarity(expected, transcript);
      if (mounted) {
        setState(() {
          _transcript = transcript;
          _audioScore = score;
          _audioStatus =
              'Comparaison indicative terminée. Une écoute reste nécessaire.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _audioStatus =
              'Transcription impossible. Vérifie le service de relecture en ligne. $e',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final errors = _reports.where((r) => r.error != null).length;
    final missing = _reports.fold<int>(0, (sum, r) => sum + r.missing.length);
    final extra = _reports.fold<int>(0, (sum, r) => sum + r.extra.length);
    final flagged = _reports.fold<int>(0, (sum, r) => sum + r.flagged.length);
    final changed = _reports.fold<int>(0, (sum, r) => sum + r.changed.length);
    final signalCount = _reports.fold<int>(
      0,
      (sum, r) =>
          sum + r.signals.values.fold<int>(0, (n, list) => n + list.length),
    );
    final common = _reports.fold<int>(0, (sum, r) => sum + r.common);
    final untranslated = _reports
        .where((r) => !r.hasTranslation && r.error == null)
        .length;
    return Scaffold(
      appBar: AppBar(title: const Text('Contrôle des chapitres')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Compare les chapitres en ligne avec le français. Les textes du site et du traducteur restent inchangés.',
            ),
            const SizedBox(height: 12),
            if (_loading) const LinearProgressIndicator(),
            OutlinedButton.icon(
              onPressed: _busy || _loading || _languages.isEmpty
                  ? null
                  : _chooseLanguage,
              icon: const Icon(Icons.language),
              label: Text(
                _selectedLanguage?.name ?? 'Choisir une langue du site',
              ),
            ),
            if (_languages.isEmpty && !_loading)
              TextButton(
                onPressed: _busy ? null : _loadCatalog,
                child: const Text('Réessayer le catalogue'),
              ),
            OutlinedButton.icon(
              onPressed: _busy || _loading || _selectedLanguage == null
                  ? null
                  : _chooseChapters,
              icon: const Icon(Icons.menu_book),
              label: Text('${_selection.length} chapitre(s) sélectionné(s)'),
            ),
            SwitchListTile(
              title: const Text('Analyser aussi le sens des traductions'),
              subtitle: const Text(
                'Envoie les versets au service configuré. Deux passes par défaut, avec des frais possibles.',
              ),
              value: _semantic,
              onChanged: _busy ? null : (v) => setState(() => _semantic = v),
            ),
            const Text(
              'Le contrôle sans IA compare les numéros, références bibliques explicites et négations prises en charge. Il vérifie tous les versets disponibles et signale les écarts; il ne certifie pas à lui seul le sens complet.',
            ),
            ReviewConnectionFields(url: _url, token: _token, enabled: !_busy),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: _busy ? null : _loadBaseline,
                  child: const Text('Charger un ancien rapport'),
                ),
                if (_baselineName != null)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _baseline = {};
                            _baselineName = null;
                          }),
                    child: const Text('Retirer l’historique'),
                  ),
              ],
            ),
            if (_baselineName != null) Text('Historique : $_baselineName'),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _busy
                  ? () => setState(() => _cancel = true)
                  : _loading
                  ? null
                  : _run,
              child: Text(
                _busy
                    ? 'Arrêter après la requête en cours'
                    : 'Contrôler les chapitres',
              ),
            ),
            if (_busy)
              LinearProgressIndicator(
                value: _total == 0 ? null : _done / _total,
              ),
            if (_status != null) Text('$_done / $_total chapitres · $_status'),
            if (_reports.isNotEmpty) ...[
              Card(
                margin: const EdgeInsets.only(top: 8, bottom: 16),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            errors == 0 ? Icons.fact_check : Icons.warning,
                            color: errors == 0
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context).colorScheme.error,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Résumé du contrôle',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          Chip(
                            label: Text(
                              _busy
                                  ? 'En cours'
                                  : errors == 0
                                  ? 'Terminé'
                                  : '$errors incomplet(s)',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '$common versets rapprochés dans ${_reports.length} chapitre(s).',
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _SummaryMetric(
                            label: 'Chapitres non traduits',
                            value: '$untranslated',
                            icon: Icons.menu_book_outlined,
                          ),
                          _SummaryMetric(
                            label: 'Versets manquants',
                            value: '$missing',
                            icon: Icons.remove_circle_outline,
                          ),
                          _SummaryMetric(
                            label: 'Versets en supplément',
                            value: '$extra',
                            icon: Icons.add_circle_outline,
                          ),
                          _SummaryMetric(
                            label: 'Signaux automatiques',
                            value: '$signalCount',
                            icon: Icons.rule,
                          ),
                          _SummaryMetric(
                            label: 'Écarts relevés par IA',
                            value: '$flagged',
                            icon: Icons.auto_awesome,
                          ),
                          _SummaryMetric(
                            label: 'Changements français',
                            value: '$changed',
                            icon: Icons.update,
                          ),
                          _SummaryMetric(
                            label: 'Numéros intégrés au texte',
                            value:
                                '${_reports.fold<int>(0, (sum, r) => sum + r.embeddedFrench.length + r.embeddedTarget.length)}',
                            icon: Icons.format_bold,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Les signaux automatiques demandent une vérification; ils ne confirment pas à eux seuls une erreur de traduction. Sans ancien rapport, la date d’une mise à jour française ne peut pas être établie.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: _busy
                                ? null
                                : () {
                                    final target = _detailsKey.currentContext;
                                    if (target != null) {
                                      Scrollable.ensureVisible(
                                        target,
                                        duration: const Duration(
                                          milliseconds: 300,
                                        ),
                                        alignment: 0.05,
                                      );
                                    }
                                  },
                            icon: const Icon(Icons.list_alt),
                            label: const Text('Détails par chapitre'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _export,
                            icon: const Icon(Icons.download_outlined),
                            label: const Text('Enregistrer le rapport'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (untranslated > 0)
                Card(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.menu_book_outlined,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSecondaryContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Chapitres non traduits dans ${_selectedLanguage?.name ?? 'la langue choisie'}',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            Chip(label: Text('$untranslated')),
                          ],
                        ),
                        const Text(
                          'Aucun texte traduit n’a été trouvé pour ces chapitres. Ils ne sont pas comptés comme des versets manquants.',
                        ),
                        for (final r in _reports.where(
                          (report) =>
                              !report.hasTranslation && report.error == null,
                        ))
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.menu_book_outlined),
                            title: Text('Kacou ${r.number}'),
                            subtitle: Text(
                              '${r.french.length} versets français · aucune traduction trouvée',
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              if (missing > 0)
                Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.error_outline,
                              color: Theme.of(
                                context,
                              ).colorScheme.onErrorContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Versets manquants dans ${_selectedLanguage?.name ?? 'la traduction'}',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            Chip(label: Text('$missing')),
                          ],
                        ),
                        const Text(
                          'Ces numéros existent en français, mais ne figurent pas dans le chapitre traduit.',
                        ),
                        for (final r in _reports.where(
                          (report) => report.missing.isNotEmpty,
                        ))
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.menu_book_outlined),
                            title: Text('Kacou ${r.number}'),
                            subtitle: Text(
                              '${r.missing.length} verset(s) absent(s) · numéro(s) : ${r.missing.join(', ')}',
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              if (extra > 0)
                Card(
                  color: Theme.of(context).colorScheme.tertiaryContainer,
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.add_circle_outline,
                              color: Theme.of(
                                context,
                              ).colorScheme.onTertiaryContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Versets en supplément dans ${_selectedLanguage?.name ?? 'la traduction'}',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            Chip(label: Text('$extra')),
                          ],
                        ),
                        const Text(
                          'Ces numéros apparaissent dans la traduction, mais pas dans le chapitre français correspondant. Vérifie le chapitre et la numérotation.',
                        ),
                        for (final r in _reports.where(
                          (report) => report.extra.isNotEmpty,
                        ))
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.add_circle_outline),
                            title: Text('Kacou ${r.number}'),
                            subtitle: Text(
                              '${r.extra.length} verset(s) en supplément · numéro(s) : ${r.extra.join(', ')}',
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              Card(
                key: _detailsKey,
                margin: const EdgeInsets.only(bottom: 8),
                child: SwitchListTile(
                  title: const Text(
                    'Afficher seulement les chapitres à vérifier',
                  ),
                  subtitle: Text(
                    _issuesOnly
                        ? 'Les chapitres sans signalement sont masqués.'
                        : 'Tous les chapitres contrôlés sont affichés.',
                  ),
                  value: _issuesOnly,
                  onChanged: (v) => setState(() => _issuesOnly = v),
                ),
              ),
              for (final r in _reports.where(
                (r) =>
                    !_issuesOnly ||
                    r.error != null ||
                    !r.hasTranslation ||
                    r.hasDuplicates ||
                    r.hasEmbedded ||
                    r.signals.isNotEmpty ||
                    r.titleMismatch ||
                    r.missing.isNotEmpty ||
                    r.extra.isNotEmpty ||
                    r.flagged.isNotEmpty ||
                    r.changed.isNotEmpty,
              ))
                Card(
                  child: ExpansionTile(
                    initiallyExpanded: _reports.length == 1,
                    title: Text('Kacou ${r.number} · ${_label(r)}'),
                    subtitle: Text(_chapterSubtitle(r)),
                    children: [
                      if (!r.hasTranslation && r.error == null)
                        const ListTile(
                          dense: true,
                          leading: Icon(Icons.menu_book_outlined),
                          title: Text('Chapitre non traduit'),
                          subtitle: Text(
                            'Le chapitre français est disponible, mais aucun chapitre traduit n’a été trouvé dans la langue choisie.',
                          ),
                        ),
                      if (r.french.isNotEmpty)
                        TextButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ChapterVersesPage(
                                report: r,
                                previous: _baseline[r.number],
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.compare_arrows),
                          label: const Text('Voir tous les versets'),
                        ),
                      const ListTile(
                        dense: true,
                        leading: Icon(Icons.fact_check_outlined),
                        title: Text('Structure et numérotation'),
                      ),
                      if (r.frenchTitle != null)
                        Text('Français : ${r.frenchTitle}'),
                      if (r.targetTitle != null)
                        Text('Traduction : ${r.targetTitle}'),
                      if (r.titleMismatch)
                        const Text(
                          'Le numéro du titre ne correspond pas au chapitre demandé.',
                        ),
                      if (!r.titleVerified && r.error == null)
                        const Text('Identité du titre à confirmer.'),
                      for (final e in r.embeddedFrench.entries)
                        Text(
                          'Français · verset ${e.key} présent dans le bloc ${e.value}, numéro intégré au texte. Mise en forme à vérifier.',
                        ),
                      for (final e in r.embeddedTarget.entries)
                        Text(
                          'Traduction · verset ${e.key} présent dans le bloc ${e.value}, numéro intégré au texte. Mise en forme à vérifier.',
                        ),
                      if (r.duplicateFrench.isNotEmpty)
                        Text(
                          'Numéros répétés en français : ${r.duplicateFrench.keys.join(', ')}',
                        ),
                      if (r.duplicateTarget.isNotEmpty)
                        Text(
                          'Numéros répétés dans la traduction : ${r.duplicateTarget.keys.join(', ')}',
                        ),
                      if (r.missing.isNotEmpty)
                        Text('Manquants : ${r.missing.join(', ')}'),
                      if (r.extra.isNotEmpty)
                        Text('En supplément : ${r.extra.join(', ')}'),
                      if (!r.hasBaseline)
                        const Text('Aucun historique français disponible.'),
                      if (r.changed.isNotEmpty)
                        const ListTile(
                          dense: true,
                          leading: Icon(Icons.update),
                          title: Text('Modifications du texte français'),
                        ),
                      for (final n in r.changed)
                        ListTile(
                          title: Text('Français modifié · verset $n'),
                          subtitle: SelectableText(
                            'Avant : ${_baseline[r.number]?[n] ?? "Absent"}\nActuel : ${r.french[n] ?? "Verset retiré"}',
                          ),
                        ),
                      if (r.signals.isNotEmpty)
                        const ListTile(
                          dense: true,
                          leading: Icon(Icons.rule),
                          title: Text('Signaux automatiques à vérifier'),
                        ),
                      for (final e in r.signals.entries)
                        ListTile(
                          title: Text('Signal de sens · verset ${e.key}'),
                          subtitle: Text(
                            e.value.map((s) => s.message).join('\n'),
                          ),
                        ),
                      if (r.flagged.isNotEmpty)
                        const ListTile(
                          dense: true,
                          leading: Icon(Icons.auto_awesome),
                          title: Text('Analyse IA et propositions'),
                        ),
                      for (final n in r.flagged)
                        ListTile(
                          title: Text('Écart possible · verset $n'),
                          subtitle: SelectableText(
                            'Français : ${r.french[n]}\nTraduction : ${r.target[n]}\n${r.findings[n]!.explanation}\nProposition : ${r.findings[n]!.proposal}',
                          ),
                        ),
                    ],
                  ),
                ),
            ],
            const Divider(),
            Text(
              'Contrôle audio en ligne',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const Text(
              'Après le contrôle du chapitre, sélectionne un WAV. La transcription envoie le WAV au service configuré. Le score est indicatif.',
            ),
            OutlinedButton(
              onPressed: _busy ? null : _pickAudio,
              child: Text(_audio?.name ?? 'Choisir un WAV'),
            ),
            DropdownButton<int>(
              isExpanded: true,
              value: _reports.any((r) => r.number == _audioChapter)
                  ? _audioChapter
                  : null,
              hint: const Text('Chapitre de l’audio'),
              items: [
                for (final r in _reports.where((r) => r.target.isNotEmpty))
                  DropdownMenuItem(
                    value: r.number,
                    child: Text('Kacou ${r.number}'),
                  ),
              ],
              onChanged: _busy
                  ? null
                  : (v) => setState(() {
                      _audioChapter = v;
                      _transcript = null;
                      _audioScore = null;
                    }),
            ),
            TextField(
              controller: _audioLanguage,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: 'Code audio Whisper, par exemple zh',
              ),
            ),
            FilledButton(
              onPressed: !_busy && _audio != null && _audioChapter != null
                  ? _checkAudio
                  : null,
              child: const Text('Envoyer, transcrire et comparer'),
            ),
            if (_audioStatus != null) Text(_audioStatus!),
            if (_audioScore != null)
              Text(
                'Similarité indicative des caractères : ${(_audioScore! * 100).toStringAsFixed(1)} %',
              ),
            if (_transcript != null) SelectableText(_transcript!),
          ],
        ),
      ),
    );
  }

  String _label(ChapterAudit r) {
    if (r.error != null) return 'Contrôle incomplet';
    if (!r.hasTranslation) return 'Non traduit';
    if (r.hasDuplicates ||
        r.hasEmbedded ||
        r.titleMismatch ||
        r.missing.isNotEmpty ||
        r.extra.isNotEmpty ||
        r.flagged.isNotEmpty) {
      return 'À vérifier';
    }
    if (r.changed.isNotEmpty) return 'Français modifié';
    if (!r.reviewComplete || !r.titleVerified) return 'Vérification partielle';
    return r.hasBaseline
        ? 'Aucun écart détecté'
        : 'Aucun écart détecté · historique inconnu';
  }

  String _chapterSubtitle(ChapterAudit r) {
    if (r.error != null) return r.error!;
    if (!r.hasTranslation) {
      return 'Aucune traduction trouvée · ${r.french.length} versets français de référence';
    }
    final signals = r.signals.values.fold<int>(
      0,
      (total, list) => total + list.length,
    );
    return '${r.common} versets rapprochés · $signals signaux automatiques · ${r.flagged.length} écarts IA';
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: 158,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: colors.primary),
              const SizedBox(height: 6),
              Text(value, style: Theme.of(context).textTheme.titleLarge),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}
