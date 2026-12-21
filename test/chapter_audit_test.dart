import 'package:dec_docx/chapter_audit.dart';
import 'package:dec_docx/site_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

class _Catalog extends SiteCatalog {
  const _Catalog();
  @override
  Future<SiteChapter> chapter(String locale, int number) async => SiteChapter(
    number: number,
    chapter: 'Kacou $number',
    title: 'Titre',
    verses: locale == 'fr-fr'
        ? {1: 'Bonjour', 2: 'Il vient'}
        : {1: '你好', 3: '再见'},
  );
}

class _UntranslatedCatalog extends SiteCatalog {
  const _UntranslatedCatalog();
  @override
  Future<SiteChapter> chapter(String locale, int number) async => SiteChapter(
    number: number,
    chapter: 'Kacou $number',
    title: 'Titre',
    verses: locale == 'fr-fr' ? {1: 'Bonjour', 2: 'Il vient'} : const {},
  );
}

void main() {
  test('ranges are sorted and deduplicated', () {
    expect(parseChapterRange('3-5, 1, 4'), [1, 3, 4, 5]);
    expect(() => parseChapterRange('5-2'), throwsFormatException);
  });

  test('audit compares verse numbers and historical French', () async {
    final report = await const ChapterAuditService(catalog: _Catalog()).audit(
      number: 1,
      locale: 'zh-cn',
      language: 'chinois',
      semantic: false,
      previousFrench: {1: 'Bonjour', 2: 'Il part'},
      cancelled: () => false,
      progress: (_, _) {},
    );
    expect(report.missing, [2]);
    expect(report.extra, [3]);
    expect(report.changed, [2]);
    expect(report.titleVerified, isTrue);
    expect(report.reviewComplete, isFalse);
    final baseline = readAuditBaseline(
      '{"schema":1,"chapters":[{"number":1,"french":{"1":"Bonjour"}}]}',
    );
    expect(baseline[1]![1], 'Bonjour');
  });

  test('an untranslated chapter is not reported as missing verses', () async {
    final report =
        await const ChapterAuditService(catalog: _UntranslatedCatalog()).audit(
          number: 9,
          locale: 'sw-sw',
          language: 'Swahili',
          semantic: false,
          cancelled: () => false,
          progress: (_, _) {},
        );

    expect(report.hasTranslation, isFalse);
    expect(report.missing, isEmpty);
    expect(report.extra, isEmpty);
  });

  test('audio overlap handles Chinese and empty transcripts', () {
    expect(audioTextSimilarity('上帝爱世人', '上帝爱世人'), 1);
    expect(audioTextSimilarity('上帝爱世人', ''), 0);
  });
}
