import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/app.dart';
import 'package:lubelogger_mobile/core/models/vehicle.dart';
import 'package:lubelogger_mobile/core/models/vehicle_info.dart';
import 'package:lubelogger_mobile/features/bug_report/report_wiring.dart';
import 'package:lubelogger_mobile/features/garage/widgets/vehicle_card.dart';
import 'package:lubelogger_mobile/l10n/app_localizations_en.dart';
import 'package:lubelogger_mobile/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Hiding sold vehicles in the garage: on by default, a per-visit peek that
/// leaves the saved setting alone, and nothing hidden once the setting is off.
void main() {
  final en = AppLocalizationsEn();
  final hiddenOne = en.garageSoldHidden(1);
  final shown = en.garageSoldShown;

  Future<SharedPreferences> pumpGarage(
    WidgetTester tester,
    List<VehicleInfo> vehicles, {
    Map<String, Object> prefs = const {},
  }) async {
    SharedPreferences.setMockInitialValues({
      'server_profile': jsonEncode({'baseUrl': 'https://lube.invalid'}),
      ...prefs,
    });
    final stored = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(stored),
          reportBindingsOverride,
          garageProvider.overrideWith((ref) async => vehicles),
        ],
        child: const LubeLoggerApp(),
      ),
    );
    await tester.pumpAndSettle();
    return stored;
  }

  VehicleInfo vehicle(int id, {String? soldDate}) => VehicleInfo.fromJson({
    'vehicleData': {
      'id': id,
      'year': 2020,
      'make': 'Make',
      'model': 'Model $id',
      'licensePlate': 'PLATE$id',
      'imageLocation': '',
      'soldDate': ?soldDate,
    },
    'lastReportedOdometer': 1000 * id,
    'serviceRecordCost': 10,
    'repairRecordCost': 0,
    'upgradeRecordCost': 0,
    'taxRecordCost': 0,
    'gasRecordCost': 0,
    'veryUrgentReminderCount': 0,
    'urgentReminderCount': 0,
    'notUrgentReminderCount': 0,
    'pastDueReminderCount': 0,
  });

  Future<void> reveal(WidgetTester tester, Finder f) => tester
      .scrollUntilVisible(f, 300, scrollable: find.byType(Scrollable).first);

  group('Vehicle.isSold', () {
    Vehicle parse(Object? sold) => Vehicle.fromJson({'soldDate': sold});

    test('a missing, null or blank date means still owned', () {
      expect(Vehicle.fromJson(const {}).isSold, isFalse);
      expect(parse(null).isSold, isFalse);
      expect(parse('').isSold, isFalse);
      expect(parse('   ').isSold, isFalse);
    });

    test('any other value means sold, as in the web app', () {
      expect(parse('2026-09-02').isSold, isTrue);
      expect(parse('last spring').isSold, isTrue);
    });
  });

  testWidgets('sold vehicles are hidden by default and counted', (
    tester,
  ) async {
    await pumpGarage(tester, [vehicle(1), vehicle(2, soldDate: '2026-09-02')]);

    expect(find.text('Make Model 1'), findsOneWidget);
    expect(find.text('Make Model 2'), findsNothing);
    await reveal(tester, find.text(hiddenOne));
    expect(find.text(hiddenOne), findsOneWidget);
  });

  testWidgets('the peek shows sold vehicles without changing the setting', (
    tester,
  ) async {
    final prefs = await pumpGarage(tester, [
      vehicle(1),
      vehicle(2, soldDate: '2026-09-02'),
    ]);

    await reveal(tester, find.text(hiddenOne));
    await tester.tap(find.text(hiddenOne));
    await tester.pumpAndSettle();

    expect(find.text('Make Model 2'), findsOneWidget);
    expect(find.textContaining(en.garageSoldBadge('').trim()), findsOneWidget);
    expect(prefs.containsKey('hide_sold_vehicles'), isFalse);

    await reveal(tester, find.text(shown));
    await tester.tap(find.text(shown));
    await tester.pumpAndSettle();
    expect(find.text('Make Model 2'), findsNothing);
  });

  testWidgets(
    'with the setting off every vehicle shows and there is no toggle',
    (tester) async {
      await pumpGarage(
        tester,
        [vehicle(1), vehicle(2, soldDate: '2026-09-02')],
        prefs: {'hide_sold_vehicles': false},
      );

      expect(find.text('Make Model 2'), findsOneWidget);
      await reveal(tester, find.byType(AddVehicleTile));
      expect(find.text(hiddenOne), findsNothing);
      expect(find.text(shown), findsNothing);
    },
  );

  testWidgets('a garage of only sold vehicles still offers add and the peek', (
    tester,
  ) async {
    await pumpGarage(tester, [vehicle(1, soldDate: '2026-09-02')]);

    expect(find.byType(VehicleCard), findsNothing);
    expect(find.text(en.garageEmpty), findsNothing);
    expect(find.byType(AddVehicleTile), findsOneWidget);
    expect(find.text(hiddenOne), findsOneWidget);
  });

  test('the setting defaults on and survives a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(c.dispose);

    expect(c.read(hideSoldVehiclesProvider), isTrue);
    await c.read(hideSoldVehiclesProvider.notifier).set(false);
    expect(c.read(hideSoldVehiclesProvider), isFalse);
    expect(prefs.getBool('hide_sold_vehicles'), isFalse);
  });
}
