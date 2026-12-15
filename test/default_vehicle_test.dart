import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/app.dart';
import 'package:lubelogger_mobile/core/format/vehicle_units.dart';
import 'package:lubelogger_mobile/core/models/vehicle_info.dart';
import 'package:lubelogger_mobile/core/settings/units_settings.dart';
import 'package:lubelogger_mobile/data/vehicles_repository.dart';
import 'package:lubelogger_mobile/features/bug_report/report_wiring.dart';
import 'package:lubelogger_mobile/features/garage/widgets/vehicle_card.dart';
import 'package:lubelogger_mobile/features/vehicle/forms/add_fuel_form.dart';
import 'package:lubelogger_mobile/l10n/app_localizations.dart';
import 'package:lubelogger_mobile/l10n/app_localizations_en.dart';
import 'package:lubelogger_mobile/providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final en = AppLocalizationsEn();

class _CapturingAdapter implements HttpClientAdapter {
  RequestOptions? captured;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method != 'GET') captured = options;
    return ResponseBody.fromString(
      jsonEncode({'success': true, 'message': ''}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// The default vehicle: pinned first and starred in the garage, remembered on
/// the phone, and offered as a choice in the fuel form.
void main() {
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

  group('garage', () {
    Future<void> pumpGarage(
      WidgetTester tester, {
      Map<String, Object> prefs = const {},
      List<VehicleInfo>? vehicles,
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
            garageProvider.overrideWith(
              (ref) async => vehicles ?? [vehicle(1), vehicle(2), vehicle(3)],
            ),
          ],
          child: const LubeLoggerApp(),
        ),
      );
      await tester.pumpAndSettle();
    }

    List<int> order(WidgetTester tester) => [
      for (final c in tester.widgetList<VehicleCard>(find.byType(VehicleCard)))
        c.info.vehicle.id,
    ];

    testWidgets('the default vehicle is pinned first and starred', (
      tester,
    ) async {
      await pumpGarage(tester, prefs: {'default_vehicle_id': 3});

      expect(order(tester), [3, 1, 2]);
      expect(find.byIcon(Icons.star_rounded), findsOneWidget);
      final first = tester.widget<VehicleCard>(find.byType(VehicleCard).first);
      expect(first.isDefault, isTrue);
    });

    testWidgets('with no default the garage keeps the server order', (
      tester,
    ) async {
      await pumpGarage(tester);

      expect(order(tester), [1, 2, 3]);
      expect(find.byIcon(Icons.star_rounded), findsNothing);
    });

    testWidgets('a default that no longer exists is ignored', (tester) async {
      await pumpGarage(tester, prefs: {'default_vehicle_id': 99});

      expect(order(tester), [1, 2, 3]);
      expect(find.byIcon(Icons.star_rounded), findsNothing);
    });

    testWidgets('a sold default stays hidden with the rest of the sold', (
      tester,
    ) async {
      await pumpGarage(
        tester,
        prefs: {'default_vehicle_id': 2},
        vehicles: [
          vehicle(1),
          vehicle(2, soldDate: '2026-09-02'),
        ],
      );

      expect(order(tester), [1]);
      expect(find.byIcon(Icons.star_rounded), findsNothing);
    });
  });

  test('the default survives a restart and can be cleared', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(c.dispose);

    expect(c.read(defaultVehicleIdProvider), isNull);
    await c.read(defaultVehicleIdProvider.notifier).set(7);
    expect(prefs.getInt('default_vehicle_id'), 7);
    await c.read(defaultVehicleIdProvider.notifier).set(null);
    expect(prefs.containsKey('default_vehicle_id'), isFalse);
  });

  group('fuel form vehicle select', () {
    const units = VehicleUnits(UnitsSettings());

    Future<_CapturingAdapter> pumpForm(
      WidgetTester tester, {
      required List<VehicleInfo> vehicles,
    }) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final adapter = _CapturingAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'http://server'))
        ..httpClientAdapter = adapter;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            vehiclesRepositoryProvider.overrideWithValue(
              VehiclesRepository(dio),
            ),
            vehicleUnitsProvider.overrideWith((ref, id) => units),
            extraFieldTemplatesProvider.overrideWith((ref) async => null),
            garageProvider.overrideWith((ref) async => vehicles),
          ],
          child: MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showAddFuelForm(context, 1),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return adapter;
    }

    final select = find.byType(DropdownMenu<int>);

    testWidgets('a new record can switch to another vehicle', (tester) async {
      final adapter = await pumpForm(
        tester,
        vehicles: [vehicle(1), vehicle(2)],
      );

      expect(select, findsOneWidget);
      await tester.tap(select);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Make Model 2').last);
      await tester.pumpAndSettle();

      Future<void> type(String label, String value) async {
        final f = find.widgetWithText(TextFormField, label);
        await tester.ensureVisible(f);
        await tester.enterText(f, value);
        await tester.pump();
      }

      await type(en.formOdometerLabel(units.distanceLabel), '1234');
      await type(en.formFuelLabel(units.consumptionLabel), '40');
      await type(en.colCost, '200');
      final add = find.widgetWithText(FilledButton, en.actionAdd);
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();

      expect(adapter.captured!.queryParameters['vehicleId'], 2);
    });

    testWidgets('switching vehicle clears the odometer typed for the first', (
      tester,
    ) async {
      await pumpForm(tester, vehicles: [vehicle(1), vehicle(2)]);
      final odometer = find.widgetWithText(
        TextFormField,
        en.formOdometerLabel(units.distanceLabel),
      );
      await tester.enterText(odometer, '1234');
      await tester.pump();

      await tester.tap(select);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Make Model 2').last);
      await tester.pumpAndSettle();

      expect(tester.widget<TextFormField>(odometer).controller!.text, isEmpty);
    });

    testWidgets('a single vehicle gets no select', (tester) async {
      await pumpForm(tester, vehicles: [vehicle(1)]);

      expect(select, findsNothing);
    });

    testWidgets('sold vehicles are not offered', (tester) async {
      await pumpForm(
        tester,
        vehicles: [
          vehicle(1),
          vehicle(2, soldDate: '2026-09-02'),
        ],
      );

      expect(select, findsNothing);
    });
  });
}
