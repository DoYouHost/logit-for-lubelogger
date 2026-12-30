import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app_util/app_util.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/core/cache/http_cache.dart';
import 'package:lubelogger_mobile/core/cache/offline_interceptor.dart';
import 'package:lubelogger_mobile/core/cache/write_queue.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Plays a scripted sequence of outcomes, one per attempt, and counts how many
/// times it was asked.
class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this.outcomes);

  /// Each entry is either an `int` status code or a [DioExceptionType] to throw.
  final List<Object> outcomes;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final outcome = outcomes[calls.clamp(0, outcomes.length - 1)];
    calls++;
    if (outcome is DioExceptionType) {
      throw DioException(requestOptions: options, type: outcome);
    }
    return ResponseBody.fromString(
      jsonEncode({'ok': calls}),
      outcome as int,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The order of the two interceptors is the whole point: retrying *after* the
  // offline fallback would never run, because the fallback answers the error
  // with the stored copy and the request succeeds.
  group('ahead of the offline fallback', () {
    late Directory root;
    late WriteQueue queue;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('lubelogger_retry_test');
      SharedPreferences.setMockInitialValues({});
      queue = WriteQueue(await SharedPreferences.getInstance());
    });

    tearDown(() async {
      if (root.existsSync()) await root.delete(recursive: true);
    });

    ({Dio dio, OfflineStatus status, HttpCache cache}) chain(
      List<Object> outcomes,
    ) {
      final cache = HttpCache(
        baseUrl: 'https://example.test',
        supportDirectory: () async => root,
      );
      final status = OfflineStatus();
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
        ..httpClientAdapter = _ScriptedAdapter(outcomes);
      dio.interceptors
        ..add(
          RetryInterceptor(
            dio: dio,
            isOffline: () => status.offline,
            sleep: (_) async {},
          ),
        )
        ..add(OfflineInterceptor(cache: cache, queue: queue, status: status));
      return (dio: dio, status: status, cache: cache);
    }

    test('a blip is retried, not turned into "you are offline"', () async {
      final (:dio, :status, :cache) = chain([
        DioExceptionType.connectionError,
        200,
      ]);
      await cache.write(
        HttpCache.keyFor(method: 'GET', path: '/api/vehicles', query: const {}),
        {'ok': 'stale'},
      );

      final res = await dio.get<Map<String, dynamic>>('/api/vehicles');

      expect(res.data, {'ok': 2}, reason: 'the fresh body, not the stored one');
      expect(status.offline, isFalse, reason: 'no banner for one lost packet');
    });

    test(
      'a real outage still falls back once the attempts are spent',
      () async {
        final (:dio, :status, :cache) = chain([
          DioExceptionType.connectionError,
        ]);
        await cache.write(
          HttpCache.keyFor(
            method: 'GET',
            path: '/api/vehicles',
            query: const {},
          ),
          {'ok': 'stale'},
        );

        final res = await dio.get<Map<String, dynamic>>('/api/vehicles');

        expect(res.data, {'ok': 'stale'});
        expect(status.offline, isTrue);
      },
    );
  });
}
