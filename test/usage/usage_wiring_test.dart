import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app_usage/app_usage.dart';
import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/app.dart';
import 'package:lubelogger_mobile/core/api/api_client.dart';
import 'package:lubelogger_mobile/core/cache/http_cache.dart';
import 'package:lubelogger_mobile/core/cache/offline_interceptor.dart';
import 'package:lubelogger_mobile/core/cache/write_queue.dart';
import 'package:lubelogger_mobile/core/models/server_info.dart';
import 'package:lubelogger_mobile/core/usage/usage_bindings.dart';
import 'package:app_usage_ui/app_usage_ui.dart';
import 'package:lubelogger_mobile/features/bug_report/report_wiring.dart';
import 'package:lubelogger_mobile/providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'usage_fakes.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.status, {this.offline = false, this.body = '{}'});

  final int status;
  final bool offline;
  final String body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (offline) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'test: server is off',
      );
    }
    return ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// What the user does on one day, and what has left the phone by the next.
void main() {
  final monday = DateTime(2026, 12, 7, 9);
  final tuesday = DateTime(2026, 12, 8, 9);

  late FakeUsageStorage storage;
  late FakeUsageTransport transport;
  late UsageReporter reporter;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = FakeUsageStorage();
    transport = FakeUsageTransport();
    reporter = UsageReporter(storage: storage, transport: transport);
    await reporter.load();
  });

  tearDown(() => UsageStats.reporter = null);

  /// Everything handed to the transport once the day is over.
  Future<List<String>> nextDay() async {
    await withClock(Clock.fixed(tuesday), reporter.flush);
    return transport.sent.toList();
  }

  group('what the app sends for a request', () {
    Dio dioAnswering(int status, {String base = 'http://server.test'}) {
      UsageStats.reporter = reporter;
      return createBareDio()
        ..options.baseUrl = base
        ..httpClientAdapter = _Adapter(status);
    }

    test('a write the server accepted is an action', () async {
      await reporter.setConsent(UsageConsent.granted);
      final dio = dioAnswering(200);

      await withClock(
        Clock.fixed(monday),
        () => dio.post(
          '/api/vehicle/gasrecords/add',
          queryParameters: {'vehicleId': 7},
        ),
      );

      expect(await nextDay(), ['action:POST:/api/vehicle/gasrecords/add']);
    });

    test('a delete keeps its path and drops the id in the query', () async {
      await reporter.setConsent(UsageConsent.granted);
      final dio = dioAnswering(200);

      await withClock(
        Clock.fixed(monday),
        () => dio.delete('/api/vehicles/delete', queryParameters: {'id': 3}),
      );

      expect(await nextDay(), ['action:DELETE:/api/vehicles/delete']);
    });

    test(
      'the prefix the server is served under never leaves the phone',
      () async {
        await reporter.setConsent(UsageConsent.granted);
        final dio = dioAnswering(200, base: 'https://home.example.com/my-cars');

        await withClock(
          Clock.fixed(monday),
          () => dio.post('/api/vehicle/notes/add'),
        );

        expect(await nextDay(), ['action:POST:/api/vehicle/notes/add']);
      },
    );

    test('a read and a refused write are not an action', () async {
      await reporter.setConsent(UsageConsent.granted);
      final ok = dioAnswering(200);
      final refused = dioAnswering(409);

      await withClock(Clock.fixed(monday), () async {
        await ok.get('/api/vehicles');
        try {
          await refused.post('/api/vehicle/notes/add');
        } on DioException {
          // The refusal is the case under test.
        }
      });

      expect(await nextDay(), isEmpty);
    });

    test('LubeLogger refuses a write with a 200 and success false', () async {
      await reporter.setConsent(UsageConsent.granted);
      final refused = dioAnswering(200)
        ..httpClientAdapter = _Adapter(
          200,
          body: '{"success": false, "message": "no"}',
        );
      final accepted = dioAnswering(200)
        ..httpClientAdapter = _Adapter(
          200,
          body: '{"success": true, "message": ""}',
        );

      await withClock(Clock.fixed(monday), () async {
        await refused.post('/api/vehicle/notes/add');
        await accepted.post('/api/vehicle/gasrecords/add');
      });

      expect(await nextDay(), ['action:POST:/api/vehicle/gasrecords/add']);
    });

    test('before the user has agreed nothing is recorded', () async {
      final dio = dioAnswering(200);

      await withClock(
        Clock.fixed(monday),
        () => dio.post('/api/vehicle/notes/add'),
      );

      expect(await nextDay(), isEmpty);
    });

    test('a write that is only queued for later is not counted', () async {
      await reporter.setConsent(UsageConsent.granted);
      final root = await Directory.systemTemp.createTemp('usage_queue_test');
      addTearDown(() => root.delete(recursive: true));
      final dio = dioAnswering(200, base: 'https://one.example');
      dio.httpClientAdapter = _Adapter(200, offline: true);
      dio.interceptors.add(
        OfflineInterceptor(
          cache: HttpCache(
            baseUrl: 'https://one.example',
            supportDirectory: () async => root,
          ),
          queue: WriteQueue(await SharedPreferences.getInstance()),
          status: OfflineStatus(),
        ),
      );

      final response = await withClock(
        Clock.fixed(monday),
        () => dio.post(
          '/api/vehicle/notes/add',
          queryParameters: {'vehicleId': 1},
          data: {'description': 'x'},
        ),
      );

      expect(response.statusCode, 202);
      expect(await nextDay(), isEmpty);
    });
  });

  group('the running app', () {
    Future<ProviderContainer> pump(
      WidgetTester tester, {
      String version = '1.7.4',
      String baseUrl = 'https://lube.invalid',
      Future<ServerInfo>? info,
    }) async {
      SharedPreferences.setMockInitialValues({
        'server_profile': jsonEncode({'baseUrl': baseUrl}),
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        retry: neverRetry,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          reportBindingsOverride,
          usageReporterProvider.overrideWithValue(reporter),
          usageAvailableProvider.overrideWithValue(true),
          usageBindingsOverride,
          garageProvider.overrideWith((ref) async => const []),
          serverInfoProvider.overrideWith(
            (ref) =>
                info ??
                Future.value(
                  ServerInfo(
                    currentVersion: version,
                    locale: 'en-US',
                    currencySymbol: r'$',
                    decimalSeparator: '.',
                    dateFormat: 'M/d/yyyy',
                  ),
                ),
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const LubeLoggerApp(),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    /// The tap probe holds a semantics handle until the controller is disposed,
    /// and a test may not end with one open.
    Future<void> close(WidgetTester tester, ProviderContainer c) async {
      await tester.pumpWidget(const SizedBox.shrink());
      c.dispose();
    }

    testWidgets('the garage is a screen once the user has agreed', (
      tester,
    ) async {
      await reporter.setConsent(UsageConsent.granted);
      final c = await withClock(Clock.fixed(monday), () => pump(tester));
      await close(tester, c);

      expect(await nextDay(), contains('screen:/'));
    });

    testWidgets("the server's version is noted, as numbers", (tester) async {
      await reporter.setConsent(UsageConsent.granted);
      final c = await withClock(
        Clock.fixed(monday),
        () => pump(tester, version: '1.7.4-beta my-garage.example.com'),
      );
      await close(tester, c);

      final sent = await nextDay();
      expect(sent, contains('server:1.7.4'));
      expect(sent.where((id) => id.contains('example.com')), isEmpty);
    });

    testWidgets('nothing is recorded before the answer', (tester) async {
      final c = await withClock(Clock.fixed(monday), () => pump(tester));
      await close(tester, c);

      expect(await nextDay(), isEmpty);
    });

    testWidgets('a demo is never counted', (tester) async {
      await reporter.setConsent(UsageConsent.granted);
      final c = await withClock(
        Clock.fixed(monday),
        () => pump(tester, baseUrl: 'https://demo.lubelogger.app'),
      );
      await close(tester, c);

      expect(await nextDay(), isEmpty);
    });

    testWidgets('withdrawing the answer empties what was recorded', (
      tester,
    ) async {
      await reporter.setConsent(UsageConsent.granted);
      final container = await withClock(
        Clock.fixed(monday),
        () => pump(tester),
      );

      await container
          .read(usageControllerProvider.notifier)
          .setConsent(UsageConsent.denied);
      await close(tester, container);

      expect(await nextDay(), isEmpty);
      expect(transport.discards, greaterThan(0));
    });
  });

  group('the controller', () {
    Future<ProviderContainer> container() async {
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(
        retry: neverRetry,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          usageReporterProvider.overrideWithValue(reporter),
          usageAvailableProvider.overrideWithValue(true),
          usageBindingsOverride,
          serverInfoProvider.overrideWith(
            (ref) => Future.value(
              const ServerInfo(
                currentVersion: '1.7.4',
                locale: 'en-US',
                currencySymbol: r'$',
                decimalSeparator: '.',
                dateFormat: 'M/d/yyyy',
              ),
            ),
          ),
        ],
      );
      return c;
    }

    testWidgets('a failed write still leaves the answer the reporter holds', (
      tester,
    ) async {
      final failing = _FailingStorage();
      reporter = UsageReporter(storage: failing, transport: transport);
      await reporter.load();
      await reporter.setConsent(UsageConsent.granted);
      final c = await container();
      expect(c.read(usageControllerProvider), UsageConsent.granted);

      failing.failWrites = true;
      await expectLater(
        c
            .read(usageControllerProvider.notifier)
            .setConsent(UsageConsent.denied),
        throwsA(isA<StateError>()),
      );

      expect(reporter.consent, UsageConsent.denied);
      expect(c.read(usageControllerProvider), UsageConsent.denied);
      c.dispose();
    });

    testWidgets('a withdrawal shows at once, not after a send in flight', (
      tester,
    ) async {
      final gate = Completer<void>();
      final slow = _BlockingTransport(gate);
      reporter = UsageReporter(storage: storage, transport: slow);
      await reporter.load();
      await reporter.setConsent(UsageConsent.granted);
      withClock(Clock.fixed(monday), () => reporter.use('screen:/'));
      final c = await container();
      expect(c.read(usageControllerProvider), UsageConsent.granted);

      // A flush is on the wire when the user switches statistics off.
      final flushing = withClock(Clock.fixed(tuesday), reporter.flush);
      await tester.pump();
      final answer = c
          .read(usageControllerProvider.notifier)
          .setConsent(UsageConsent.denied);

      expect(c.read(usageControllerProvider), UsageConsent.denied);
      gate.complete();
      await answer;
      await flushing;
      c.dispose();
    });

    testWidgets('disposing it leaves the reporter with no stale pause check', (
      tester,
    ) async {
      final c = await container();
      c.read(usageControllerProvider);
      c.dispose();

      expect(reporter.isPaused(), isFalse);
    });
  });
}

class _FailingStorage extends FakeUsageStorage {
  bool failWrites = false;

  @override
  Future<void> write(String v) async {
    if (failWrites) throw StateError('disk full');
    return super.write(v);
  }
}

/// A transport whose send waits for [gate], so a flush can be caught on the wire.
class _BlockingTransport extends FakeUsageTransport {
  _BlockingTransport(this.gate);

  final Completer<void> gate;

  @override
  Future<void> send(String id, {required String day}) async {
    await gate.future;
    return super.send(id, day: day);
  }
}
