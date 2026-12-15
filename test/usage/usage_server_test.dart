import 'package:app_usage/app_usage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/core/usage/usage_server.dart';

/// The server's version leaves the phone as numbers and nothing else: what a
/// server calls itself is input.
void main() {
  group('usageServerVersion', () {
    test('keeps the numbers of a release', () {
      expect(usageServerVersion('1.7.4'), '1.7.4');
      expect(usageServerVersion('v1.6.9'), '1.6.9');
      expect(usageServerVersion(' 1.7 '), '1.7');
    });

    test('drops a suffix and anything after the numbers', () {
      expect(usageServerVersion('1.7.4-beta.2'), '1.7.4');
      expect(usageServerVersion('1.7.4 my-garage.example.com'), '1.7.4');
    });

    test('sends nothing for what is not a version', () {
      expect(usageServerVersion(null), isNull);
      expect(usageServerVersion(''), isNull);
      expect(usageServerVersion('latest'), isNull);
      expect(usageServerVersion('my-garage.example.com'), isNull);
      expect(usageServerVersion('7'), isNull);
    });

    test('is always something the ledger accepts', () {
      for (final raw in ['1.7.4', 'v1.6.9', '1.7', '1.7.4-rc1', '10.20.30']) {
        final version = usageServerVersion(raw)!;
        expect(
          UsageLedger.isValidId(UsageServerTracker.idOf(version)),
          isTrue,
          reason: raw,
        );
      }
    });
  });
}
