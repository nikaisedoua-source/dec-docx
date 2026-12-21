import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:dec_docx/translation_review.dart';

void main() {
  test('reads numbered Chinese verses and preserves the original text', () {
    const original = '1 上帝爱世人。\n2 他没有离开。';
    final verses = parseReviewVerses(original);
    expect(verses[1], '上帝爱世人。');
    expect(verses[2], '他没有离开。');
    expect(original, '1 上帝爱世人。\n2 他没有离开。');
  });

  test('rejects duplicate numbers', () {
    expect(() => parseReviewVerses('1 Texte\n1 Autre'), throwsFormatException);
  });

  test('validates hosted review and underlines only literal text', () async {
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map;
      expect(body['language'], 'chinois');
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'issue': true,
            'explanation': 'La négation manque.',
            'proposal': '他没有离开。',
            'excerpt': '离开',
          }),
        ),
        200,
      );
    });
    final finding =
        await const TranslationReviewService(
          endpoint: 'https://example.test',
          token: 'test',
        ).review(
          number: 2,
          french: 'Il ne partit pas.',
          translation: '他离开了。',
          language: 'chinois',
          client: client,
        );
    expect(finding.underlineIn('他离开了。'), '离开');
    expect(finding.underlineIn('别的文字'), isNull);
    expect(finding.proposal, '他没有离开。');
    client.close();
  });

  test('rejects incomplete proposals', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({'issue': true, 'explanation': 'Omission'}),
        200,
      ),
    );
    await expectLater(
      const TranslationReviewService(
        endpoint: 'https://example.test',
        token: 'test',
      ).review(
        number: 1,
        french: 'Bonjour',
        translation: '你好',
        language: 'chinois',
        client: client,
      ),
      throwsFormatException,
    );
    client.close();
  });

  test(
    'sends a numbered batch and rejects duplicates in the response',
    () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/review-batch');
        final body = jsonDecode(request.body) as Map;
        expect(body['verses'], hasLength(2));
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'findings': [
                {
                  'number': 2,
                  'issue': false,
                  'explanation': 'Fidèle.',
                  'proposal': '',
                  'excerpt': '',
                },
                {
                  'number': 1,
                  'issue': true,
                  'explanation': 'Négation.',
                  'proposal': '他没有来。',
                  'excerpt': '他来了',
                },
              ],
            }),
          ),
          200,
        );
      });
      final result =
          await const TranslationReviewService(
            endpoint: 'https://example.test',
            token: 'test',
          ).reviewBatch(
            french: {1: 'Il ne vient pas.', 2: 'Bonjour.'},
            translation: {1: '他来了。', 2: '你好。'},
            language: 'chinois',
            client: client,
          );
      expect(result.keys, containsAll([1, 2]));
      expect(result[1]!.underlineIn('他来了。'), '他来了');
      client.close();
    },
  );
}
