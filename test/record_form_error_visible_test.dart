import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/core/format/vehicle_units.dart';
import 'package:lubelogger_mobile/core/models/gas_record.dart';
import 'package:lubelogger_mobile/core/settings/units_settings.dart';
import 'package:lubelogger_mobile/data/vehicles_repository.dart';
import 'package:lubelogger_mobile/features/setup/setup_screen.dart';
import 'package:lubelogger_mobile/features/vehicle/forms/add_fuel_form.dart';
import 'package:lubelogger_mobile/l10n/app_localizations.dart';
import 'package:lubelogger_mobile/l10n/app_localizations_en.dart';
import 'package:lubelogger_mobile/providers.dart';
import 'package:material_ui/material_ui.dart';
// Only for the mixin that lets a test replace the platform picker.
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A server that refuses every write, as one does for an API key without the
/// Delete scope (issue #46).
class _DenyingAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode({'success': false, 'message': 'Access Denied'}),
    403,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

/// A picker that fails, as one does when no document provider answers.
class _BrokenPicker extends FilePicker with MockPlatformInterfaceMixin {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError('no picker');
}

void main() {
  final en = AppLocalizationsEn();

  testWidgets('a refused delete shows its error outside the scroll area', (
    tester,
  ) async {
    // A phone-sized screen, where the fuel form is taller than the sheet.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final dio = Dio(BaseOptions(baseUrl: 'http://server'))
      ..httpClientAdapter = _DenyingAdapter();
    final existing = GasRecord(
      id: 2,
      date: DateTime(2026, 12, 1),
      odometer: 2000,
      fuelConsumed: 40.5,
      cost: 200,
      isFillToFull: true,
      missedFuelUp: false,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          vehiclesRepositoryProvider.overrideWithValue(VehiclesRepository(dio)),
          vehicleUnitsProvider.overrideWith(
            (ref, id) => const VehicleUnits(UnitsSettings()),
          ),
          extraFieldTemplatesProvider.overrideWith((ref) async => null),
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
                      showAddFuelForm(context, 1, existing: existing),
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
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, en.actionDelete));
    await tester.pumpAndSettle();

    final error = find.text(en.errForbidden);
    expect(error, findsOneWidget);
    expect(
      find.descendant(of: find.byType(SingleChildScrollView), matching: error),
      findsNothing,
      reason: 'inside the scroll view it is clipped below the fold',
    );
    expect(
      tester.getRect(error).bottom,
      lessThanOrEqualTo(
        tester.getRect(find.widgetWithText(FilledButton, en.actionSave)).top,
      ),
    );
  });

  testWidgets('a failed attachment is scrolled into view at the form end', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    FilePicker.platform = _BrokenPicker();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final dio = Dio(BaseOptions(baseUrl: 'http://server'))
      ..httpClientAdapter = _DenyingAdapter();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          vehiclesRepositoryProvider.overrideWithValue(VehiclesRepository(dio)),
          vehicleUnitsProvider.overrideWith(
            (ref, id) => const VehicleUnits(UnitsSettings()),
          ),
          extraFieldTemplatesProvider.overrideWith((ref) async => null),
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
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final scroll = find.byType(SingleChildScrollView).last;
    await tester.drag(scroll, const Offset(0, -3000));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.attachmentAddButton));
    await tester.pumpAndSettle();

    final error = tester.getRect(find.text(en.attachmentUploadError));
    final viewport = tester.getRect(scroll);
    expect(error.top, greaterThanOrEqualTo(viewport.top));
    expect(error.bottom, lessThanOrEqualTo(viewport.bottom));
  });

  testWidgets('a sign-in error is scrolled into view on a small phone', (
    tester,
  ) async {
    // 360x640 with the keyboard up: the error sits below the Connect button
    // and the Demo button, past the visible part of the page.
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3;
    tester.view.viewInsets = const FakeViewPadding(bottom: 280 * 3);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SetupScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(FilledButton).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton).first);
    await tester.pumpAndSettle();

    final error = tester.getRect(find.text(en.errMissingUrl));
    final viewport = tester.getRect(find.byType(SingleChildScrollView).first);
    expect(error.top, greaterThanOrEqualTo(viewport.top));
    expect(error.bottom, lessThanOrEqualTo(viewport.bottom));
  });

  testWidgets('a repeated sign-in error is scrolled into view again', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3;
    tester.view.viewInsets = const FakeViewPadding(bottom: 280 * 3);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SetupScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final connect = find.byType(FilledButton).first;
    final page = find.byType(SingleChildScrollView).first;

    await tester.ensureVisible(connect);
    await tester.pumpAndSettle();
    await tester.tap(connect);
    await tester.pumpAndSettle();

    // Back to the top, then down until the button sits at the bottom edge: the
    // same refusal arrives again without the error ever having gone away.
    await tester.drag(page, const Offset(0, 2000));
    await tester.pumpAndSettle();
    final edge = tester.getRect(page).bottom;
    await tester.drag(
      page,
      Offset(0, -(tester.getRect(connect).bottom - edge + 4)),
    );
    await tester.pumpAndSettle();
    await tester.tap(connect);
    await tester.pumpAndSettle();

    final error = tester.getRect(find.text(en.errMissingUrl));
    final viewport = tester.getRect(page);
    expect(error.top, greaterThanOrEqualTo(viewport.top));
    expect(error.bottom, lessThanOrEqualTo(viewport.bottom));
  });
}
