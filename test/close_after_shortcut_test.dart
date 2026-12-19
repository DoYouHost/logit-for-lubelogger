import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/app.dart';
import 'package:lubelogger_mobile/core/format/vehicle_units.dart';
import 'package:lubelogger_mobile/core/models/vehicle_info.dart';
import 'package:lubelogger_mobile/core/quick_actions_service.dart';
import 'package:lubelogger_mobile/core/settings/units_settings.dart';
import 'package:lubelogger_mobile/data/vehicles_repository.dart';
import 'package:lubelogger_mobile/features/bug_report/report_wiring.dart';
import 'package:lubelogger_mobile/features/quick_actions/quick_action_handler.dart';
import 'package:lubelogger_mobile/l10n/app_localizations_en.dart';
import 'package:lubelogger_mobile/providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final en = AppLocalizationsEn();

class _OkAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode({'success': true, 'message': ''}),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

VehicleInfo _vehicle(int id, {String? soldDate}) => VehicleInfo.fromJson({
  'vehicleData': {
    'soldDate': ?soldDate,
    'id': id,
    'year': 2020,
    'make': 'Make',
    'model': 'Model $id',
    'licensePlate': 'PLATE$id',
    'imageLocation': '',
  },
  'lastReportedOdometer': 0,
  'serviceRecordCost': 0,
  'repairRecordCost': 0,
  'upgradeRecordCost': 0,
  'taxRecordCost': 0,
  'gasRecordCost': 0,
  'veryUrgentReminderCount': 0,
  'urgentReminderCount': 0,
  'notUrgentReminderCount': 0,
  'pastDueReminderCount': 0,
});

/// The Settings switch that closes the app once a record added from a
/// launcher shortcut is saved (issue #48). Off unless the user turns it on.
void main() {
  const units = VehicleUnits(UnitsSettings());

  /// Counts `SystemNavigator.pop`, which is how a Flutter app closes itself.
  late int pops;

  Future<void> pumpApp(
    WidgetTester tester, {
    Map<String, Object> prefs = const {},
  }) async {
    pops = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.pop') pops++;
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    SharedPreferences.setMockInitialValues({
      'server_profile': jsonEncode({'baseUrl': 'https://lube.invalid'}),
      ...prefs,
    });
    final stored = await SharedPreferences.getInstance();
    final dio = Dio(BaseOptions(baseUrl: 'https://lube.invalid'))
      ..httpClientAdapter = _OkAdapter();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          reportBindingsOverride,
          vehiclesRepositoryProvider.overrideWithValue(VehiclesRepository(dio)),
          garageProvider.overrideWith((ref) async => [_vehicle(1)]),
          vehicleUnitsProvider.overrideWith((ref, id) => units),
          extraFieldTemplatesProvider.overrideWith((ref) async => null),
        ],
        child: const LubeLoggerApp(),
      ),
    );
    await tester.pumpAndSettle();
    pendingQuickAction.value = QuickActionsService.addOdometer;
    tester.binding.scheduleFrame();
    await tester.pump();
    await tester.pumpAndSettle();
  }

  Future<void> saveReading(WidgetTester tester) async {
    await tester.enterText(
      find.widgetWithText(
        TextFormField,
        en.formOdometerLabel(units.distanceLabel),
      ),
      '1000',
    );
    await tester.tap(find.widgetWithText(FilledButton, en.actionAdd));
    await tester.pumpAndSettle();
  }

  testWidgets('is off by default and the choice is stored', (tester) async {
    await pumpApp(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(LubeLoggerApp)),
    );
    expect(container.read(closeAfterShortcutProvider), isFalse);

    await container.read(closeAfterShortcutProvider.notifier).set(true);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('close_after_shortcut'), isTrue);
  });

  testWidgets('a saved shortcut record closes the app when it is on', (
    tester,
  ) async {
    await pumpApp(tester, prefs: {'close_after_shortcut': true});
    await saveReading(tester);

    expect(pops, 1);
  });

  testWidgets('a saved shortcut record leaves the app open when it is off', (
    tester,
  ) async {
    await pumpApp(tester);
    await saveReading(tester);

    expect(find.text(en.formOdometerTitle), findsNothing);
    expect(pops, 0);
  });

  testWidgets('backing out of the form never closes the app', (tester) async {
    await pumpApp(tester, prefs: {'close_after_shortcut': true});
    expect(find.text(en.formOdometerTitle), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, en.actionCancel));
    await tester.pumpAndSettle();

    expect(find.text(en.formOdometerTitle), findsNothing);
    expect(pops, 0);
  });
}
