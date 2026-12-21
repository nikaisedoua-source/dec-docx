import 'package:flutter/material.dart';

import 'chapter_audit_page.dart';
import 'review_connection_fields.dart';
import 'sermon_reference.dart';
import 'translation_review.dart';

class TranslationReviewPage extends StatefulWidget {
  const TranslationReviewPage({
    super.key,
    this.chapter,
    this.initialText = '',
    this.initialLanguage = '',
  });
  final int? chapter;
  final String initialText;
  final String initialLanguage;

  @override
  State<TranslationReviewPage> createState() => _TranslationReviewPageState();
}

class _TranslationReviewPageState extends State<TranslationReviewPage> {
  late final _chapter = TextEditingController(
    text: widget.chapter?.toString() ?? '',
  );
  late final _target = TextEditingController(text: widget.initialText);
  late final _language = TextEditingController(
    text: widget.initialLanguage.isEmpty ? 'chinois' : widget.initialLanguage,
  );
  final _url = TextEditingController();
  final _reviewUrl = TextEditingController(
    text: const String.fromEnvironment('DEC_REVIEW_URL'),
  );
  final _reviewToken = TextEditingController();
  Map<int, String> _french = {};
  final _findings = <int, TranslationFinding>{};
  bool _busy = false;
  String? _status;
  String? _source;
  int? _loadedChapter;

  @override
  void initState() {
    super.initState();
    if (widget.chapter != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadFrench();
      });
    }
  }

  @override
  void dispose() {
    _chapter.dispose();
    _target.dispose();
    _language.dispose();
    _url.dispose();
    _reviewUrl.dispose();
    _reviewToken.dispose();
    super.dispose();
  }

  Future<void> _loadFrench() async {
    final number = int.tryParse(_chapter.text.trim());
    if (number == null || number < 1 || number > 999) {
      setState(() => _status = 'Indique un numéro de chapitre valide.');
      return;
    }
    setState(() {
      _busy = true;
      _status = 'Chargement du français…';
      _findings.clear();
      _french = {};
      _loadedChapter = null;
    });
    try {
      final result = await const SermonReferenceService()
          .fetchFrenchParagraphCount(number);
      final content = result.content;
      if (content == null || !content.isComplete(result.paragraphCount)) {
        throw const FormatException('La référence française est incomplète.');
      }
      if (!mounted) return;
      setState(() {
        _french = Map.of(content.paragraphs);
        _loadedChapter = number;
        _source = result.url.toString();
        _status = 'Référence française chargée.';
      });
    } catch (e) {
      if (mounted) setState(() => _status = 'Chargement impossible : $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadTranslation() async {
    final uri = Uri.tryParse(_url.text.trim());
    final segments = uri?.pathSegments ?? [];
    if (uri == null ||
        uri.scheme != 'https' ||
        !['www.philippekacou.org', 'philippekacou.org'].contains(uri.host) ||
        segments.length != 3 ||
        segments[1] != 'sermons' ||
        !RegExp(r'^[a-z]{2}-[a-z]{2,4}$').hasMatch(segments.first) ||
        int.tryParse(segments[2]) != _loadedChapter ||
        _loadedChapter == null) {
      setState(
        () => _status =
            'Utilise le lien HTTPS du même chapitre sur philippekacou.org.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _status = 'Chargement de la traduction…';
      _findings.clear();
    });
    try {
      final result = await const SermonReferenceService().fetchReference(
        _loadedChapter!,
        locale: segments.first,
      );
      final paragraphs = result.content?.paragraphs;
      if (paragraphs == null || paragraphs.isEmpty) {
        throw const FormatException('Aucun verset trouvé.');
      }
      if (!mounted) return;
      setState(() {
        _target.text = paragraphs.entries
            .map((e) => '${e.key} ${e.value}')
            .join('\n');
        _status = 'Traduction chargée dans la copie de relecture.';
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => _status =
              'Import impossible. Tu peux coller le texte numéroté. $e',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Map<int, String> _parseTarget() => parseReviewVerses(_target.text);

  void _applyProposal(int number, String proposal) {
    final verses = _parseTarget();
    verses[number] = proposal.trim();
    final ordered = verses.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    _target.text = ordered
        .map((entry) => '${entry.key} ${entry.value}')
        .join('\n');
    setState(() => _findings.remove(number));
  }

  void _sendToGenerator() {
    Map<int, String> verses;
    try {
      verses = _parseTarget();
    } catch (e) {
      setState(() => _status = '$e');
      return;
    }
    final number = int.tryParse(_chapter.text.trim());
    if (_loadedChapter == null || number != _loadedChapter || verses.isEmpty) {
      setState(
        () => _status =
            'Charge le chapitre depuis le site et vérifie sa numérotation avant le transfert.',
      );
      return;
    }
    Navigator.of(context).pop({
      'chapter': '$number',
      'language': _language.text.trim(),
      'text': _target.text.trim(),
    });
  }

  Future<void> _review() async {
    Map<int, String> target;
    try {
      target = _parseTarget();
    } catch (e) {
      setState(() => _status = '$e');
      return;
    }
    if (_loadedChapter == null ||
        int.tryParse(_chapter.text.trim()) != _loadedChapter ||
        target.isEmpty ||
        _language.text.trim().isEmpty) {
      setState(
        () => _status =
            'Charge le chapitre français et ajoute une traduction numérotée avec sa langue.',
      );
      return;
    }
    final numbers = _french.keys.where(target.containsKey).toList()..sort();
    if (numbers.isEmpty) {
      setState(() => _status = 'Aucun numéro de verset commun.');
      return;
    }
    setState(() {
      _busy = true;
      _findings.clear();
      _status = 'Relecture en ligne en cours…';
    });
    var completed = 0;
    try {
      for (final n in numbers) {
        final finding =
            await TranslationReviewService(
              endpoint: _reviewUrl.text.trim(),
              token: _reviewToken.text.trim(),
            ).review(
              number: n,
              french: _french[n]!,
              translation: target[n]!,
              language: _language.text.trim(),
            );
        if (!mounted) return;
        completed++;
        setState(() {
          _findings[n] = finding;
          _status = '$completed / ${numbers.length} versets examinés.';
        });
      }
      if (mounted) {
        setState(
          () => _status =
              'Relecture terminée. Les propositions restent à valider par un traducteur.',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _status =
              'Relecture interrompue après $completed verset(s). Vérifie la configuration du service en ligne. $e',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Map<int, String> target;
    try {
      target = _parseTarget();
    } catch (_) {
      target = {};
    }
    final numbers = {..._french.keys, ...target.keys}.toList()..sort();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Relecture des traductions'),
        actions: [
          IconButton(
            tooltip: 'Transférer au générateur DOCX',
            icon: const Icon(Icons.description_outlined),
            onPressed: _busy ? null : _sendToGenerator,
          ),
          IconButton(
            tooltip: 'Contrôler tous les chapitres',
            icon: const Icon(Icons.fact_check_outlined),
            onPressed: _busy
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ChapterAuditPage(),
                    ),
                  ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Compare le français du site et une copie de la traduction. Le texte du traducteur reste intact.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _chapter,
              enabled: !_busy,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Numéro Kacou'),
            ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: _busy ? null : _sendToGenerator,
              icon: const Icon(Icons.description_outlined),
              label: const Text('Utiliser ce texte dans le générateur DOCX'),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: _busy ? null : _loadFrench,
                  child: const Text('Charger le français'),
                ),
              ],
            ),
            if (_source != null) SelectableText('Source française : $_source'),
            const SizedBox(height: 12),
            TextField(
              controller: _language,
              enabled: !_busy,
              onChanged: (_) => setState(() => _findings.clear()),
              decoration: const InputDecoration(labelText: 'Langue cible'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _url,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: 'Lien de la traduction sur le site (facultatif)',
              ),
            ),
            TextButton(
              onPressed: _busy ? null : _loadTranslation,
              child: const Text('Importer depuis le lien'),
            ),
            TextField(
              controller: _target,
              enabled: !_busy,
              minLines: 4,
              maxLines: 12,
              onChanged: (_) => setState(() => _findings.clear()),
              decoration: const InputDecoration(
                labelText: 'Copie de la traduction numérotée',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 8),
            ReviewConnectionFields(
              url: _reviewUrl,
              token: _reviewToken,
              enabled: !_busy,
            ),
            FilledButton.icon(
              onPressed: _busy ? null : _review,
              icon: const Icon(Icons.manage_search),
              label: const Text('Vérifier le sens en ligne'),
            ),
            const Text(
              'Les versets sont envoyés au service configuré. Cette analyse peut entraîner des frais et se tromper.',
            ),
            if (_busy) const LinearProgressIndicator(),
            if (_status != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(_status!),
              ),
            for (final n in numbers)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Verset $n',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final finding = _findings[n];
                            final original = target[n];
                            final excerpt = original == null
                                ? null
                                : finding?.underlineIn(original);
                            final parts = <Widget>[
                              _passage(
                                'Français',
                                _french[n] ?? 'Verset absent',
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Traduction',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  if (excerpt != null && original != null)
                                    SelectableText.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(
                                            text: original.substring(
                                              0,
                                              original.indexOf(excerpt),
                                            ),
                                          ),
                                          TextSpan(
                                            text: excerpt,
                                            style: const TextStyle(
                                              decoration:
                                                  TextDecoration.underline,
                                              decorationColor: Colors.red,
                                              decorationThickness: 2,
                                            ),
                                          ),
                                          TextSpan(
                                            text: original.substring(
                                              original.indexOf(excerpt) +
                                                  excerpt.length,
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  else if (finding?.issue == true &&
                                      original != null)
                                    SelectableText(
                                      original,
                                      style: const TextStyle(
                                        decoration: TextDecoration.underline,
                                        decorationColor: Colors.red,
                                        decorationThickness: 2,
                                      ),
                                    )
                                  else
                                    SelectableText(original ?? 'Verset absent'),
                                ],
                              ),
                            ];
                            return constraints.maxWidth >= 480
                                ? Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(child: parts[0]),
                                      const SizedBox(width: 16),
                                      Expanded(child: parts[1]),
                                    ],
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: parts,
                                  );
                          },
                        ),
                        if (_findings[n] case final finding?) ...[
                          const SizedBox(height: 8),
                          Text(
                            finding.issue
                                ? 'Écart possible'
                                : 'Aucun écart signalé',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          SelectableText(finding.explanation),
                          if (finding.issue) ...[
                            const Text(
                              'Proposition à valider',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            SelectableText(finding.proposal),
                            OutlinedButton.icon(
                              onPressed: _busy
                                  ? null
                                  : () => _applyProposal(n, finding.proposal),
                              icon: const Icon(Icons.check),
                              label: const Text('Appliquer cette proposition'),
                            ),
                          ],
                        ],
                        if (!_french.containsKey(n) || !target.containsKey(n))
                          const Text('Verset sans correspondance, à vérifier.'),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _passage(String label, String text) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
      SelectableText(text),
    ],
  );
}
