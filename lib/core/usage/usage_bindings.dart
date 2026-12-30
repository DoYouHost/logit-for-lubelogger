import 'package:app_usage/app_usage.dart';
import 'package:app_usage_ui/app_usage_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../providers.dart' show serverInfoProvider, serverProfileProvider;
import '../layout/responsive.dart';
import '../settings/settings_repository.dart';
import 'usage_server.dart';

class PrefsUsageStorage implements UsageStorage {
  PrefsUsageStorage(this._settings);

  final SettingsRepository _settings;

  @override
  Future<String?> read() async => _settings.loadUsageStats();

  @override
  Future<void> write(String value) => _settings.saveUsageStats(value);
}

/// Route words after which the next path segment is a value. None of this
/// app's routes carries a name in its path.
const Set<String> usageValueWords = {};

/// While loading or after an error Riverpod still hands out the last good value,
/// which may be another server's, so only an answer is read.
final _usageServerProvider = Provider<UsageServer?>(
  (ref) => switch (ref.watch(serverInfoProvider)) {
    AsyncData(:final value) => switch (usageServerVersion(
      value.currentVersion,
    )) {
      final version? => (version: version, family: null),
      null => null,
    },
    _ => null,
  },
);

final usageBindingsOverride = usageBindingsProvider.overrideWithValue(
  UsageBindings(
    isDemo: serverProfileProvider.select((p) => p?.isDemo ?? false),
    server: _usageServerProvider,
    maxContentWidth: kContentMaxWidth,
    exampleIds: [
      UsageRouteTracker.idOf('/'),
      UsageRouteTracker.idOf('/vehicle/:id'),
      UsageTapTracker.idOf('garage.card'),
      UsageActionTracker.idOf('POST', '/api/vehicle/gasrecords/add'),
      UsageActionTracker.idOf('POST', '/api/vehicle/servicerecords/add'),
      UsageServerTracker.idOf('1.7.4'),
    ],
    texts: (context) {
      final l10n = AppLocalizations.of(context);
      return (
        promptBody: l10n.usagePromptBody,
        screensExample: l10n.usageSentScreensEx,
        tapsExample: l10n.usageSentTapsEx,
        writesExample: l10n.usageSentWritesEx,
        sentServer: l10n.usageSentServer,
        notSentNames: l10n.usageNotSentNames,
        notSentSecrets: l10n.usageNotSentSecrets,
      );
    },
  ),
);
