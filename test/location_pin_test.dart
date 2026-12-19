import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/core/format/vehicle_units.dart';
import 'package:lubelogger_mobile/core/location/location_service.dart';
import 'package:lubelogger_mobile/core/models/extra_field.dart';
import 'package:lubelogger_mobile/core/settings/units_settings.dart';
import 'package:lubelogger_mobile/data/vehicles_repository.dart';
import 'package:lubelogger_mobile/features/vehicle/forms/add_odometer_form.dart';
import 'package:lubelogger_mobile/l10n/app_localizations.dart';
import 'package:lubelogger_mobile/l10n/app_localizations_en.dart';
import 'package:lubelogger_mobile/providers.dart';
import 'package:material_ui/material_ui.dart';

final en = AppLocalizationsEn();

class _CapturingAdapter implements HttpClientAdapter {
  /// The last write; the reads that follow a save are not the point.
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

/// Holds every write until [gate] opens, to keep a form submitting.
class _GatedAdapter extends _CapturingAdapter {
  final gate = Completer<void>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method != 'GET') await gate.future;
    return super.fetch(options, requestStream, cancelFuture);
  }
}

/// A reading that arrives when the test says so.
class _SlowLocation implements LocationService {
  final reading = Completer<String>();
  int calls = 0;

  @override
  Future<String> current() {
    calls++;
    return reading.future;
  }

  /// Ends the reading with a refusal instead of a position.
  void fail(LocationFailure failure) =>
      reading.completeError(LocationException(failure));
}

/// Answers from a queue, so a test chooses what each tap on the pin gets.
class _FakeLocation implements LocationService {
  _FakeLocation(this._answers);

  final List<Object> _answers;
  int calls = 0;

  @override
  Future<String> current() async {
    final answer =
        _answers[calls < _answers.length ? calls : _answers.length - 1];
    calls++;
    if (answer is LocationFailure) throw LocationException(answer);
    return answer as String;
  }
}

/// The pin button of a Location extra field: it fills that one field with the
/// phone's position when tapped, and reads nothing otherwise (issue #47).
void main() {
  const units = VehicleUnits(UnitsSettings());
  const template = [
    ExtraField(name: 'Station', fieldType: ExtraFieldType.location),
    ExtraField(name: 'Workshop', fieldType: ExtraFieldType.location),
    ExtraField(name: 'Remark'),
  ];

  late _CapturingAdapter adapter;

  Future<void> pump(
    WidgetTester tester,
    LocationService location, {
    _CapturingAdapter? using,
  }) async {
    adapter = using ?? _CapturingAdapter();
    final dio = Dio(BaseOptions(baseUrl: 'http://server'))
      ..httpClientAdapter = adapter;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vehiclesRepositoryProvider.overrideWithValue(VehiclesRepository(dio)),
          vehicleUnitsProvider.overrideWith((ref, id) => units),
          extraFieldTemplatesProvider.overrideWith(
            (ref) async => {ExtraFieldRecordType.odometer: template},
          ),
          odometerRecordsProvider.overrideWith((ref, id) async => const []),
          locationServiceProvider.overrideWithValue(location),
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
                  onPressed: () => showAddOdometerForm(context, 1),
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
  }

  final pins = find.byTooltip(en.extraFieldLocationTooltip);

  String text(WidgetTester tester, String label) => tester
      .widget<TextFormField>(find.widgetWithText(TextFormField, label))
      .controller!
      .text;

  Future<void> tapPin(WidgetTester tester, int index) async {
    await tester.ensureVisible(pins.at(index));
    await tester.pumpAndSettle();
    await tester.tap(pins.at(index));
    await tester.pumpAndSettle();
  }

  testWidgets('nothing is read until the pin is tapped', (tester) async {
    final location = _FakeLocation(['50.064700,19.945000']);
    await pump(tester, location);

    expect(location.calls, 0);
    expect(text(tester, 'Station'), isEmpty);
  });

  testWidgets('only the Location fields get a pin', (tester) async {
    await pump(tester, _FakeLocation(['1,1']));

    expect(pins, findsNWidgets(2));
  });

  testWidgets('a tap fills that field only, and the position is saved', (
    tester,
  ) async {
    final location = _FakeLocation(['50.064700,19.945000']);
    await pump(tester, location);

    await tapPin(tester, 1);
    expect(text(tester, 'Workshop'), '50.064700,19.945000');
    expect(text(tester, 'Station'), isEmpty);
    expect(location.calls, 1);

    await tester.enterText(
      find.widgetWithText(
        TextFormField,
        en.formOdometerLabel(units.distanceLabel),
      ),
      '1000',
    );
    await tester.tap(find.widgetWithText(FilledButton, en.actionAdd));
    await tester.pumpAndSettle();

    final sent =
        (adapter.captured!.data as Map<String, dynamic>)['extraFields']
            as List<dynamic>;
    expect(
      {for (final f in sent) f['name']: f['value']},
      {'Workshop': '50.064700,19.945000'},
    );
  });

  testWidgets(
    'a refusal says why, leaves the field alone, and can be retried',
    (tester) async {
      final location = _FakeLocation([
        LocationFailure.denied,
        '50.064700,19.945000',
      ]);
      await pump(tester, location);

      await tapPin(tester, 0);
      expect(find.text(en.extraFieldLocationDenied), findsOneWidget);
      expect(text(tester, 'Station'), isEmpty);

      await tapPin(tester, 0);
      expect(find.text(en.extraFieldLocationDenied), findsNothing);
      expect(text(tester, 'Station'), '50.064700,19.945000');
    },
  );

  testWidgets('every failure has its own message', (tester) async {
    final messages = {
      LocationFailure.servicesOff: en.extraFieldLocationServicesOff,
      LocationFailure.denied: en.extraFieldLocationDenied,
      LocationFailure.deniedForever: en.extraFieldLocationDeniedForever,
      LocationFailure.unavailable: en.extraFieldLocationUnavailable,
    };
    await pump(tester, _FakeLocation(messages.keys.toList()));

    for (final message in messages.values) {
      await tapPin(tester, 0);
      expect(find.text(message), findsOneWidget);
    }
  });

  testWidgets('typing over a failed reading clears the message', (
    tester,
  ) async {
    await pump(tester, _FakeLocation([LocationFailure.servicesOff]));

    await tapPin(tester, 0);
    expect(find.text(en.extraFieldLocationServicesOff), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Station'),
      '50.1,19.9',
    );
    await tester.pumpAndSettle();
    expect(find.text(en.extraFieldLocationServicesOff), findsNothing);
  });

  testWidgets('text typed while the reading is pending is kept', (
    tester,
  ) async {
    final location = _SlowLocation();
    await pump(tester, location);

    await tester.ensureVisible(pins.at(0));
    await tester.tap(pins.at(0));
    await tester.pump();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Station'),
      'Shell A4',
    );
    location.reading.complete('50.064700,19.945000');
    await tester.pumpAndSettle();

    expect(text(tester, 'Station'), 'Shell A4');
  });

  testWidgets('a failed reading is not shown under text typed meanwhile', (
    tester,
  ) async {
    final location = _SlowLocation();
    await pump(tester, location);

    await tester.ensureVisible(pins.at(0));
    await tester.tap(pins.at(0));
    await tester.pump();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Station'),
      'Shell A4',
    );
    location.fail(LocationFailure.denied);
    await tester.pumpAndSettle();

    expect(text(tester, 'Station'), 'Shell A4');
    expect(find.text(en.extraFieldLocationDenied), findsNothing);
  });

  testWidgets('a reading that arrives after Save is not written', (
    tester,
  ) async {
    final location = _SlowLocation();
    final gated = _GatedAdapter();
    await pump(tester, location, using: gated);

    await tester.ensureVisible(pins.at(0));
    await tester.tap(pins.at(0));
    await tester.pump();
    await tester.enterText(
      find.widgetWithText(
        TextFormField,
        en.formOdometerLabel(units.distanceLabel),
      ),
      '1000',
    );
    await tester.tap(find.widgetWithText(FilledButton, en.actionAdd));
    await tester.pump();
    location.reading.complete('50.064700,19.945000');
    await tester.pump();

    expect(text(tester, 'Station'), isEmpty);
    gated.gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('one reading at a time: the other pins wait', (tester) async {
    final location = _SlowLocation();
    await pump(tester, location);

    await tester.ensureVisible(pins.at(0));
    await tester.tap(pins.at(0));
    await tester.pump();

    final second = tester.widget<IconButton>(
      find.ancestor(of: pins.at(1), matching: find.byType(IconButton)),
    );
    expect(second.onPressed, isNull);
    expect(location.calls, 1);

    location.reading.complete('1.000000,2.000000');
    await tester.pumpAndSettle();
    final again = tester.widget<IconButton>(
      find.ancestor(of: pins.at(1), matching: find.byType(IconButton)),
    );
    expect(again.onPressed, isNotNull);
  });

  group('formatCoordinates', () {
    test('uses a dot and six decimals', () {
      expect(formatCoordinates(50.0647, 19.945), '50.064700,19.945000');
      expect(formatCoordinates(-33.8688, -70.5), '-33.868800,-70.500000');
    });

    test('never falls back to an exponent near zero', () {
      expect(formatCoordinates(0.0000001, -0.0000001), '0.000000,-0.000000');
    });
  });
}
