import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/core/format/vehicle_units.dart';
import 'package:lubelogger_mobile/core/models/vehicle_info.dart';
import 'package:lubelogger_mobile/core/models/vehicle_record.dart';
import 'package:lubelogger_mobile/core/settings/units_settings.dart';
import 'package:lubelogger_mobile/data/vehicles_repository.dart';
import 'package:lubelogger_mobile/features/vehicle/forms/add_equipment_form.dart';
import 'package:lubelogger_mobile/features/vehicle/forms/add_fuel_form.dart';
import 'package:lubelogger_mobile/features/vehicle/forms/add_generic_record_form.dart';
import 'package:lubelogger_mobile/features/vehicle/forms/add_note_form.dart';
import 'package:lubelogger_mobile/features/vehicle/forms/add_odometer_form.dart';
import 'package:lubelogger_mobile/features/vehicle/forms/add_plan_form.dart';
import 'package:lubelogger_mobile/features/vehicle/forms/add_reminder_form.dart';
import 'package:lubelogger_mobile/features/vehicle/forms/add_supply_form.dart';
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

/// Every record form offers the vehicle select for a new record, so the same
/// control moves a record to another vehicle whichever type it is.
void main() {
  const units = VehicleUnits(UnitsSettings());

  final forms = <String, Future<Object?> Function(BuildContext)>{
    'fuel': (c) => showAddFuelForm(c, 1),
    'odometer': (c) => showAddOdometerForm(c, 1),
    'service': (c) => showGenericRecordForm(c, 1, RecordKind.service),
    'repair': (c) => showGenericRecordForm(c, 1, RecordKind.repair),
    'upgrade': (c) => showGenericRecordForm(c, 1, RecordKind.upgrade),
    'tax': (c) => showGenericRecordForm(c, 1, RecordKind.tax),
    'note': (c) => showAddNoteForm(c, 1),
    'plan': (c) => showAddPlanForm(c, 1),
    'reminder': (c) => showAddReminderForm(c, 1),
    'equipment': (c) => showAddEquipmentForm(c, 1),
    'supply': (c) => showAddSupplyForm(c, 1),
  };

  Future<_CapturingAdapter> pump(
    WidgetTester tester,
    Future<Object?> Function(BuildContext) open, {
    List<VehicleInfo>? vehicles,
    Map<int, VehicleUnits> unitsFor = const {},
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
          vehiclesRepositoryProvider.overrideWithValue(VehiclesRepository(dio)),
          vehicleUnitsProvider.overrideWith((ref, id) => unitsFor[id] ?? units),
          extraFieldTemplatesProvider.overrideWith((ref) async => null),
          garageProvider.overrideWith(
            (ref) async => vehicles ?? [_vehicle(1), _vehicle(2)],
          ),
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
                  onPressed: () => open(context),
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

  for (final entry in forms.entries) {
    testWidgets('the ${entry.key} form offers the vehicle select', (
      tester,
    ) async {
      await pump(tester, entry.value);

      expect(find.byType(DropdownMenu<int>), findsOneWidget);
    });

    testWidgets('the ${entry.key} form has no select for a single vehicle', (
      tester,
    ) async {
      await pump(tester, entry.value, vehicles: [_vehicle(1)]);

      expect(find.byType(DropdownMenu<int>), findsNothing);
    });
  }

  testWidgets('a note is saved to the vehicle picked in the select', (
    tester,
  ) async {
    final adapter = await pump(tester, forms['note']!);

    await tester.tap(find.byType(DropdownMenu<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make Model 2').last);
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Title');
    await tester.enterText(fields.at(1), 'Body');
    await tester.pump();
    final add = find.widgetWithText(FilledButton, en.actionAdd);
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();

    expect(adapter.captured!.queryParameters['vehicleId'], 2);
  });

  testWidgets('switching vehicle clears the odometer typed for the first', (
    tester,
  ) async {
    await pump(tester, forms['service']!);
    final odometer = find.widgetWithText(
      TextFormField,
      en.formOdometerLabel(units.distanceLabel),
    );
    await tester.enterText(odometer, '1234');
    await tester.pump();

    await tester.tap(find.byType(DropdownMenu<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make Model 2').last);
    await tester.pumpAndSettle();

    expect(tester.widget<TextFormField>(odometer).controller!.text, isEmpty);
  });

  // Opened for a sold vehicle (peeked at in the garage), the select must keep
  // offering it after the person switches away, or there is no way back.
  testWidgets('a sold vehicle the form opened for stays selectable', (
    tester,
  ) async {
    await pump(
      tester,
      (c) => showAddNoteForm(c, 2),
      vehicles: [
        _vehicle(1),
        _vehicle(2, soldDate: '2026-09-02'),
      ],
    );
    expect(find.byType(DropdownMenu<int>), findsOneWidget);

    await tester.tap(find.byType(DropdownMenu<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make Model 1').last);
    await tester.pumpAndSettle();

    expect(find.byType(DropdownMenu<int>), findsOneWidget);
    await tester.tap(find.byType(DropdownMenu<int>));
    await tester.pumpAndSettle();
    expect(find.text('Make Model 2'), findsWidgets);
  });

  testWidgets('no select when the garage list lacks the opened vehicle', (
    tester,
  ) async {
    await pump(tester, (c) => showAddNoteForm(c, 3));

    expect(find.byType(DropdownMenu<int>), findsNothing);
  });

  group('fuel form unit change', () {
    const electric = VehicleUnits(UnitsSettings(), isElectric: true);
    final gasLabel = en.formFuelLabel(units.consumptionLabel);
    final electricLabel = en.formEnergyLabel(electric.consumptionLabel);

    Future<void> switchToVehicle2(WidgetTester tester) async {
      await tester.tap(find.byType(DropdownMenu<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Make Model 2').last);
      await tester.pumpAndSettle();
    }

    String fieldText(WidgetTester tester, String label) => tester
        .widget<TextFormField>(find.widgetWithText(TextFormField, label))
        .controller!
        .text;

    testWidgets(
      'switching to a vehicle with another fuel unit drops the amount',
      (tester) async {
        await pump(tester, forms['fuel']!, unitsFor: {2: electric});
        await tester.enterText(
          find.widgetWithText(TextFormField, gasLabel),
          '45',
        );
        await tester.pump();
        expect(electricLabel, isNot(gasLabel));

        await switchToVehicle2(tester);

        expect(fieldText(tester, electricLabel), isEmpty);
      },
    );

    testWidgets('switching between vehicles with the same unit keeps it', (
      tester,
    ) async {
      await pump(tester, forms['fuel']!);
      await tester.enterText(
        find.widgetWithText(TextFormField, gasLabel),
        '45',
      );
      await tester.pump();

      await switchToVehicle2(tester);

      expect(fieldText(tester, gasLabel), '45');
    });
  });
}
