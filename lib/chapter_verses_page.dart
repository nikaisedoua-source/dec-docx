import 'package:flutter/material.dart';

import 'chapter_audit.dart';

class ChapterVersesPage extends StatelessWidget {
  const ChapterVersesPage({
    super.key,
    required this.report,
    required this.previous,
  });
  final ChapterAudit report;
  final Map<int, String>? previous;

  @override
  Widget build(BuildContext context) {
    final numbers = {...report.french.keys, ...report.target.keys}.toList()
      ..sort();
    return Scaffold(
      appBar: AppBar(title: Text('Kacou ${report.number} · versets')),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: numbers.length,
        itemBuilder: (context, index) {
          final n = numbers[index];
          final finding = report.findings[n];
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Verset $n',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final french = _passage(
                        'Français',
                        report.french[n] ?? 'Absent',
                      );
                      final target = report.target[n] ?? 'Absent';
                      final excerpt = finding?.underlineIn(target);
                      final translated = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Traduction',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          if (excerpt != null)
                            SelectableText.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: target.substring(
                                      0,
                                      target.indexOf(excerpt),
                                    ),
                                  ),
                                  TextSpan(
                                    text: excerpt,
                                    style: const TextStyle(
                                      decoration: TextDecoration.underline,
                                      decorationColor: Colors.red,
                                    ),
                                  ),
                                  TextSpan(
                                    text: target.substring(
                                      target.indexOf(excerpt) + excerpt.length,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            SelectableText(
                              target,
                              style: finding?.issue == true
                                  ? const TextStyle(
                                      decoration: TextDecoration.underline,
                                      decorationColor: Colors.red,
                                    )
                                  : null,
                            ),
                        ],
                      );
                      return constraints.maxWidth >= 480
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: french),
                                const SizedBox(width: 16),
                                Expanded(child: translated),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [french, translated],
                            );
                    },
                  ),
                  for (final signal in report.signals[n] ?? const [])
                    Text('À vérifier · ${signal.message}'),
                  if (report.embeddedFrench.containsKey(n))
                    Text(
                      'Numéro présent dans le bloc français ${report.embeddedFrench[n]}.',
                    ),
                  if (report.embeddedTarget.containsKey(n))
                    Text(
                      'Numéro présent dans le bloc traduit ${report.embeddedTarget[n]}. Mise en forme à vérifier.',
                    ),
                  if (report.duplicateFrench.containsKey(n))
                    for (final text in report.duplicateFrench[n]!)
                      _passage('Occurrence française répétée', text),
                  if (report.duplicateTarget.containsKey(n))
                    for (final text in report.duplicateTarget[n]!)
                      _passage('Occurrence de traduction répétée', text),
                  if (report.changed.contains(n))
                    _passage(
                      'Français précédent',
                      previous?[n] ?? 'Verset absent du rapport précédent',
                    ),
                  if (finding != null) ...[
                    Text(
                      finding.issue ? 'Écart possible' : 'Aucun écart signalé',
                    ),
                    SelectableText(finding.explanation),
                    if (finding.issue)
                      _passage('Proposition à valider', finding.proposal),
                  ] else
                    const Text('Sens non analysé'),
                ],
              ),
            ),
          );
        },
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
