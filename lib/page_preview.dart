import 'package:flutter/material.dart';

import 'docx_builder.dart';

// Format réel du Word généré (docx_builder.dart) : A4, marges 2,54 cm,
// Arial 12 pt, interligne simple, aucun espacement après les paragraphes.
const double _pageWidth = 595.3; // 11906 twips
const double _pageHeight = 841.9; // 16838 twips
const double _margin = 72; // 1440 twips
const double _contentWidth = _pageWidth - 2 * _margin;
const double _contentHeight = _pageHeight - 2 * _margin;

const _ink = Color(0xFF000000);
const _green = Color(0xFF008000);
const _blue = Color(0xFF0000FF);

const _base = TextStyle(
  fontFamily: 'Arial',
  fontFamilyFallback: [
    'Liberation Sans',
    'Helvetica',
    'DengXian',
    'sans-serif',
  ],
  fontSize: 12,
  height: 1.15,
  color: _ink,
);

final _concordance = RegExp(
  r'\[\s*Kc\.\s*\d{1,3}\s*v\s*\d{1,3}(?:\s*[-–—]\s*\d{1,3})?\s*\]',
  caseSensitive: false,
);
final _han = RegExp(r'[㐀-鿿⺀-⿟]');
final _pinyin = RegExp(r'\n(?=Pinyin\b)', caseSensitive: false);

/// Morceau d'un paragraphe posé sur une page (découpe entre deux lignes).
class _Fragment {
  const _Fragment(this.painter, this.top, this.bottom, this.y);

  final TextPainter painter;
  final double top;
  final double bottom;
  final double y;
}

class _PreviewPage {
  final fragments = <_Fragment>[];
}

List<InlineSpan> _runs(String text) {
  final spans = <InlineSpan>[];
  var index = 0;
  for (final match in _concordance.allMatches(text)) {
    if (match.start > index) {
      spans.add(TextSpan(text: text.substring(index, match.start)));
    }
    spans.add(
      TextSpan(
        text: match.group(0),
        style: const TextStyle(fontStyle: FontStyle.italic, color: _green),
      ),
    );
    index = match.end;
  }
  if (index < text.length) spans.add(TextSpan(text: text.substring(index)));
  return spans;
}

TextPainter _painter(InlineSpan span, {TextAlign align = TextAlign.left}) =>
    TextPainter(
      text: TextSpan(style: _base, children: [span]),
      textDirection: TextDirection.ltr,
      textAlign: align,
    )..layout(minWidth: _contentWidth, maxWidth: _contentWidth);

/// Paragraphes Word, dans l'ordre exact de docx_builder.dart.
List<List<TextPainter>> _paragraphs(List<ParsedDocument> documents) {
  const bold = TextStyle(fontWeight: FontWeight.w700);
  const italic = TextStyle(fontStyle: FontStyle.italic);
  return [
    for (final document in documents)
      [
        _painter(TextSpan(text: document.title, style: bold)),
        for (final block in document.blocks)
          ...() {
            final section = block.sectionTitle;
            final subtitle = block.subtitle;
            final concordance = block.concordance;
            final paragraph = block.paragraph;
            if (section != null && section.isNotEmpty) {
              return [_painter(TextSpan(text: section, style: bold))];
            }
            if (subtitle != null && subtitle.isNotEmpty) {
              return [_painter(TextSpan(text: subtitle, style: italic))];
            }
            if (concordance != null && concordance.isNotEmpty) {
              return [
                _painter(
                  TextSpan(
                    text: concordance,
                    style: italic.copyWith(color: _green),
                  ),
                ),
              ];
            }
            if (paragraph == null) return <TextPainter>[];
            final number = TextSpan(text: '${paragraph.number} ', style: bold);
            final text = paragraph.text;
            final split = _pinyin.firstMatch(text);
            if (split != null &&
                _han.hasMatch(text.substring(0, split.start))) {
              return [
                _painter(
                  TextSpan(
                    children: [
                      number,
                      ..._runs(text.substring(0, split.start)),
                    ],
                  ),
                ),
                _painter(TextSpan(children: _runs(text.substring(split.end)))),
              ];
            }
            return [
              _painter(TextSpan(children: [number, ..._runs(text)])),
            ];
          }(),
        if (document.similarChapters != null)
          _painter(
            TextSpan(
              text: document.similarChapters,
              style: italic.copyWith(color: _blue),
            ),
            align: TextAlign.center,
          ),
      ],
  ];
}

/// Mise en pages : chaque paragraphe est coupé entre deux lignes si besoin.
List<_PreviewPage> _paginate(List<List<TextPainter>> documents) {
  final pages = <_PreviewPage>[_PreviewPage()];
  var y = 0.0;
  void newPage() {
    pages.add(_PreviewPage());
    y = 0;
  }

  for (var d = 0; d < documents.length; d++) {
    if (d > 0) newPage(); // saut de page entre chapitres
    for (final painter in documents[d]) {
      final lines = painter.computeLineMetrics();
      final bottoms = <double>[];
      var sum = 0.0;
      for (final line in lines) {
        sum += line.height;
        bottoms.add(sum);
      }
      if (bottoms.isEmpty) bottoms.add(painter.height);
      var start = 0.0;
      var first = 0;
      while (first < bottoms.length) {
        var last = first;
        while (last < bottoms.length &&
            bottoms[last] - start <= _contentHeight - y + .01) {
          last++;
        }
        if (last == first) {
          if (y > 0) {
            newPage();
            continue;
          }
          last =
              first + 1; // ligne plus haute qu'une page : on la pose quand même
        }
        final end = bottoms[last - 1];
        pages.last.fragments.add(_Fragment(painter, start, end, y));
        y += end - start;
        start = end;
        first = last;
        if (first < bottoms.length) newPage();
      }
    }
  }
  return pages;
}

class _PagePainter extends CustomPainter {
  const _PagePainter(this.page);

  final _PreviewPage page;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / _pageWidth);
    for (final fragment in page.fragments) {
      canvas.save();
      canvas.clipRect(
        Rect.fromLTWH(
          _margin - 6,
          _margin + fragment.y,
          _contentWidth + 12,
          fragment.bottom - fragment.top,
        ),
      );
      fragment.painter.paint(
        canvas,
        Offset(_margin, _margin + fragment.y - fragment.top),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_PagePainter oldDelegate) => oldDelegate.page != page;
}

/// Aperçu fidèle des pages A4 du Word qui sera généré.
class DocumentPreview extends StatefulWidget {
  const DocumentPreview({
    super.key,
    required this.documents,
    required this.pageLabel,
    required this.emptyLabel,
    required this.mutedColor,
    required this.lineColor,
    this.controller,
    this.padding = EdgeInsets.zero,
  });

  /// Documents analysés par DocxBuilder.validateChapter (null : rien à montrer).
  final List<ParsedDocument>? documents;
  final String Function(int page, int count) pageLabel;
  final String emptyLabel;
  final Color mutedColor;
  final Color lineColor;
  final ScrollController? controller;
  final EdgeInsets padding;

  @override
  State<DocumentPreview> createState() => _DocumentPreviewState();
}

class _DocumentPreviewState extends State<DocumentPreview> {
  List<List<TextPainter>> _painters = const [];
  List<_PreviewPage> _pages = const [];

  @override
  void initState() {
    super.initState();
    _layout();
  }

  @override
  void didUpdateWidget(DocumentPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.documents, widget.documents)) _layout();
  }

  void _layout() {
    _dispose();
    final documents = widget.documents;
    if (documents == null || documents.isEmpty) {
      _pages = const [];
      return;
    }
    _painters = _paragraphs(documents);
    _pages = _paginate(_painters);
  }

  void _dispose() {
    for (final group in _painters) {
      for (final painter in group) {
        painter.dispose();
      }
    }
    _painters = const [];
  }

  @override
  void dispose() {
    _dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_pages.isEmpty) {
      return Padding(
        padding: widget.padding,
        child: AspectRatio(
          aspectRatio: _pageWidth / _pageHeight,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: widget.lineColor),
            ),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  widget.emptyLabel,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: widget.mutedColor, height: 1.5),
                ),
              ),
            ),
          ),
        ),
      );
    }
    final count = _pages.length;
    return ListView.separated(
      controller: widget.controller,
      padding: widget.padding,
      itemCount: count,
      separatorBuilder: (_, _) => const SizedBox(height: 18),
      itemBuilder: (context, index) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: _pageWidth / _pageHeight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(2),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x1F000000),
                    blurRadius: 2,
                    offset: Offset(0, 1),
                  ),
                  BoxShadow(
                    color: Color(0x14000000),
                    blurRadius: 18,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: RepaintBoundary(
                child: CustomPaint(painter: _PagePainter(_pages[index])),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            widget.pageLabel(index + 1, count),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: widget.mutedColor,
              fontSize: 12,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
