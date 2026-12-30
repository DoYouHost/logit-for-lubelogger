import 'package:app_usage/app_usage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/core/settings/settings_repository.dart';
import 'package:lubelogger_mobile/core/usage/usage_bindings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A build that cannot send (no key or host) records nothing, whatever an
/// earlier build stored.
void main() {
  test('the test build has nowhere to send to', () {
    expect(UsageConfig.isConfigured, isFalse);
  });

  test('an unconfigured build ignores a stored "granted"', () async {
    SharedPreferences.setMockInitialValues({
      'usage_stats': '{"consent":"granted","days":{}}',
    });
    final reporter = await UsageStats.open(
      PrefsUsageStorage(
        SettingsRepository(await SharedPreferences.getInstance()),
      ),
    );

    expect(reporter.consent, UsageConsent.unknown);
    expect(UsageStats.reporter, isNull);
  });
}
