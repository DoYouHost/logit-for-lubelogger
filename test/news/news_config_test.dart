import 'package:lubelogger_mobile/core/news/news_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the links allowed are plain host names', () {
    for (final h in newsLinkHosts) {
      expect(h, isNot(contains('/')));
      expect(h, isNot(contains(':')));
      expect(h, h.toLowerCase());
    }
  });

  test('the feed is asked for under the id the publisher signs for', () {
    expect(newsAppId, 'logit-for-lubelogger');
  });
}
