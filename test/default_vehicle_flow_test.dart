import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/app.dart';
import 'package:lubelogger_mobile/core/format/vehicle_units.dart';
import 'package:lubelogger_mobile/core/models/vehicle_info.dart';
import 'package:lubelogger_mobile/core/quick_actions_service.dart';
import 'package:lubelogger_mobile/core/settings/units_settings.dart';
import 'package:lubelogger_mobile/data/vehicles_repository.dart';
import 'package:lubelogger_mobile/features/bug_report/report_wiring.dart';
import 'package:lubelogger_mobile/features/garage/add_vehicle_form.dart';
import 'package:lubelogger_mobile/features/quick_actions/quick_action_handler.dart';
import 'package:lubelogger_mobile/l10n/app_localizations.dart';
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

/// How the default vehicle is chosen (the vehicle's own edit form) and used
/// (the Add fuel launcher shortcut).
void main() {
  const units = VehicleUnits(UnitsSettings());
  // Vehicle 2 counts engine hours, so a form shows which vehicle it opened for.
  const hoursUnits = VehicleUnits(UnitsSettings(), useHours: true);

  group('launcher shortcuts', () {
    Future<void> pumpApp(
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
              (ref) async => vehicles ?? [_vehicle(1), _vehicle(2)],
            ),
            vehicleUnitsProvider.overrideWith(
              (ref, id) => id == 2 ? hoursUnits : units,
            ),
            extraFieldTemplatesProvider.overrideWith((ref) async => null),
          ],
          child: const LubeLoggerApp(),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tapShortcut(WidgetTester tester, String action) async {
      pendingQuickAction.value = action;
      // The handler defers to a post-frame callback, and a test only draws a
      // frame that something scheduled.
      tester.binding.scheduleFrame();
      await tester.pump();
      await tester.pumpAndSettle();
    }

    testWidgets('Add fuel opens the default vehicle without the picker', (
      tester,
    ) async {
      await pumpApp(tester, prefs: {'default_vehicle_id': 2});
      await tapShortcut(tester, QuickActionsService.addFuel);

      expect(find.text(en.formFuelTitle), findsOneWidget);
      expect(find.text(en.quickActionSelectVehicle), findsNothing);
      final select = tester.widget<DropdownMenu<int>>(
        find.byType(DropdownMenu<int>),
      );
      expect(select.initialSelection, 2);
    });

    testWidgets('Add fuel still asks without a default', (tester) async {
      await pumpApp(tester);
      await tapShortcut(tester, QuickActionsService.addFuel);

      expect(find.text(en.quickActionSelectVehicle), findsOneWidget);
    });

    testWidgets('Add fuel asks when the default no longer exists', (
      tester,
    ) async {
      await pumpApp(tester, prefs: {'default_vehicle_id': 99});
      await tapShortcut(tester, QuickActionsService.addFuel);

      expect(find.text(en.quickActionSelectVehicle), findsOneWidget);
    });

    testWidgets('Add fuel asks when the default is sold and hidden', (
      tester,
    ) async {
      await pumpApp(
        tester,
        prefs: {'default_vehicle_id': 3},
        vehicles: [
          _vehicle(1),
          _vehicle(2),
          _vehicle(3, soldDate: '2026-09-02'),
        ],
      );
      await tapShortcut(tester, QuickActionsService.addFuel);

      expect(find.text(en.quickActionSelectVehicle), findsOneWidget);
    });

    testWidgets('Add fuel opens a sold default when sold vehicles are shown', (
      tester,
    ) async {
      await pumpApp(
        tester,
        prefs: {'default_vehicle_id': 2, 'hide_sold_vehicles': false},
        vehicles: [
          _vehicle(1),
          _vehicle(2, soldDate: '2026-09-02'),
        ],
      );
      await tapShortcut(tester, QuickActionsService.addFuel);

      expect(find.text(en.formFuelTitle), findsOneWidget);
      expect(find.text(en.quickActionSelectVehicle), findsNothing);
    });

    testWidgets('a single active vehicle is used without the picker', (
      tester,
    ) async {
      await pumpApp(
        tester,
        vehicles: [
          _vehicle(1),
          _vehicle(2, soldDate: '2026-09-02'),
        ],
      );
      await tapShortcut(tester, QuickActionsService.addOdometer);

      expect(find.text(en.quickActionSelectVehicle), findsNothing);
      expect(find.text(en.formOdometerTitle), findsOneWidget);
      expect(
        find.widgetWithText(
          TextFormField,
          en.formOdometerLabel(units.distanceLabel),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a lone sold vehicle still opens directly', (tester) async {
      await pumpApp(tester, vehicles: [_vehicle(1, soldDate: '2026-09-02')]);
      await tapShortcut(tester, QuickActionsService.addOdometer);

      expect(find.text(en.quickActionSelectVehicle), findsNothing);
      expect(find.text(en.formOdometerTitle), findsOneWidget);
    });

    testWidgets('a sold default is opened when every vehicle is sold', (
      tester,
    ) async {
      await pumpApp(
        tester,
        prefs: {'default_vehicle_id': 2},
        vehicles: [
          _vehicle(1, soldDate: '2026-09-02'),
          _vehicle(2, soldDate: '2026-09-03'),
        ],
      );
      await tapShortcut(tester, QuickActionsService.addFuel);

      expect(find.text(en.quickActionSelectVehicle), findsNothing);
      expect(find.text(en.formFuelTitle), findsOneWidget);
    });

    testWidgets('the picker leaves sold vehicles out while hiding is on', (
      tester,
    ) async {
      await pumpApp(
        tester,
        vehicles: [
          _vehicle(1),
          _vehicle(2),
          _vehicle(3, soldDate: '2026-09-02'),
        ],
      );
      await tapShortcut(tester, QuickActionsService.addOdometer);

      expect(find.text(en.quickActionSelectVehicle), findsOneWidget);
      expect(find.text('2020 Make Model 1'), findsOneWidget);
      expect(find.text('2020 Make Model 2'), findsOneWidget);
      expect(find.text('2020 Make Model 3'), findsNothing);
    });

    testWidgets('the picker lists sold vehicles when hiding is off', (
      tester,
    ) async {
      await pumpApp(
        tester,
        prefs: {'hide_sold_vehicles': false},
        vehicles: [
          _vehicle(1),
          _vehicle(2),
          _vehicle(3, soldDate: '2026-09-02'),
        ],
      );
      await tapShortcut(tester, QuickActionsService.addOdometer);

      expect(find.text(en.quickActionSelectVehicle), findsOneWidget);
      expect(find.text('2020 Make Model 1'), findsOneWidget);
      expect(find.text('2020 Make Model 3'), findsOneWidget);
    });

    testWidgets('a garage of only sold vehicles still offers them', (
      tester,
    ) async {
      await pumpApp(
        tester,
        vehicles: [
          _vehicle(1, soldDate: '2026-09-02'),
          _vehicle(2, soldDate: '2026-09-03'),
        ],
      );
      await tapShortcut(tester, QuickActionsService.addOdometer);

      expect(find.text(en.quickActionSelectVehicle), findsOneWidget);
      expect(find.text('2020 Make Model 1'), findsOneWidget);
      expect(find.text('2020 Make Model 2'), findsOneWidget);
    });

    testWidgets('Add odometer keeps asking even with a default', (
      tester,
    ) async {
      await pumpApp(tester, prefs: {'default_vehicle_id': 2});
      await tapShortcut(tester, QuickActionsService.addOdometer);

      expect(find.text(en.quickActionSelectVehicle), findsOneWidget);
    });
  });

  group('vehicle edit form', () {
    Future<SharedPreferences> pumpForm(
      WidgetTester tester, {
      int? currentDefault,
    }) async {
      SharedPreferences.setMockInitialValues({
        'default_vehicle_id': ?currentDefault,
      });
      final prefs = await SharedPreferences.getInstance();
      final dio = Dio(BaseOptions(baseUrl: 'http://server'))
        ..httpClientAdapter = _OkAdapter();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            vehiclesRepositoryProvider.overrideWithValue(
              VehiclesRepository(dio),
            ),
            extraFieldTemplatesProvider.overrideWith((ref) async => null),
            garageProvider.overrideWith((ref) async => [_vehicle(1)]),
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
                    onPressed: () =>
                        showVehicleForm(context, existing: _vehicle(1).vehicle),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return prefs;
    }

    Future<void> toggleAndSave(WidgetTester tester) async {
      final sw = find.widgetWithText(SwitchListTile, en.formVehicleDefault);
      await tester.ensureVisible(sw);
      await tester.tap(sw);
      await tester.pump();
      final save = find.widgetWithText(FilledButton, en.actionSave);
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
    }

    testWidgets('turning the switch on marks the vehicle as default', (
      tester,
    ) async {
      final prefs = await pumpForm(tester);
      await toggleAndSave(tester);

      expect(prefs.getInt('default_vehicle_id'), 1);
    });

    testWidgets('turning it off clears the default', (tester) async {
      final prefs = await pumpForm(tester, currentDefault: 1);
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, en.formVehicleDefault),
            )
            .value,
        isTrue,
      );
      await toggleAndSave(tester);

      expect(prefs.containsKey('default_vehicle_id'), isFalse);
    });

    testWidgets('saving a non-default vehicle leaves another default alone', (
      tester,
    ) async {
      final prefs = await pumpForm(tester, currentDefault: 2);
      final save = find.widgetWithText(FilledButton, en.actionSave);
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(prefs.getInt('default_vehicle_id'), 2);
    });
  });
}
