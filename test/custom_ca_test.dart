import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/core/api/api_client.dart';
import 'package:lubelogger_mobile/core/api/api_exceptions.dart';
import 'package:lubelogger_mobile/core/api/custom_ca.dart';
import 'package:lubelogger_mobile/core/auth/auth_service.dart';
import 'package:lubelogger_mobile/core/auth/credentials_store.dart';
import 'package:lubelogger_mobile/core/cache/photo_cache.dart';
import 'package:lubelogger_mobile/core/settings/server_profile.dart';

class _Credentials extends Fake implements CredentialsStore {
  String? key;

  @override
  Future<void> writeApiKey(String key) async => this.key = key;

  @override
  Future<String?> readApiKey() async => key;
}

// Public test fixtures from bambuddy-mobile/test/fixtures/tls, for loopback only.
List<int> _fixture(String name) =>
    File('test/fixtures/private_ca/$name').readAsBytesSync();

void main() {
  final pem = ascii.decode(_fixture('ca.pem'));
  final ca = CustomCa.parse('ca.pem', _fixture('ca.pem'))!;

  test('PEM bundles keep certificates only, DER imports the same root', () {
    final bundle = CustomCa.parse('ca.pem', [
      ..._fixture('server.key'),
      ..._fixture('ca.pem'),
    ]);
    expect(bundle, ca);
    final der = base64.decode(
      pem.split('\n').where((line) => !line.startsWith('-')).join(),
    );
    expect(CustomCa.parse('ca.pem', der), ca);
  });

  test('rejects invalid and oversized certificates', () {
    expect(CustomCa.parse('bad.pem', utf8.encode('not a certificate')), isNull);
    expect(CustomCa.parse('key.pem', _fixture('server.key')), isNull);
    expect(
      CustomCa.parse('large.pem', [
        ...List.filled(CustomCa.maxBytes, 0),
        ..._fixture('ca.pem'),
      ]),
      isNull,
    );
  });

  test('old profiles and unreadable CA data keep the system trust store', () {
    final json = const ServerProfile(baseUrl: 'https://example.test').toJson();
    expect(ServerProfile.fromJson(json).customCa, isNull);
    json['customCa'] = {'name': 'ca.pem', 'pem': 'broken'};
    expect(ServerProfile.fromJson(json).customCa, isNull);
  });

  test(
    'only the login probe and the saved profile use the imported CA',
    () async {
      final context = SecurityContext()
        ..useCertificateChainBytes(_fixture('server.pem'))
        ..usePrivateKeyBytes(_fixture('server.key'));
      final server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        context,
      );
      addTearDown(() => server.close(force: true));
      final url = 'https://127.0.0.1:${server.port}';
      server.listen((request) {
        final response = request.response;
        if (request.headers.value('x-api-key') != 'test') {
          response.statusCode = HttpStatus.unauthorized;
        } else if (request.uri.path == '/api/whoami') {
          response.headers.contentType = ContentType.json;
          response.write('{"username":"driver"}');
        } else {
          response.add([1, 2, 3]);
        }
        response.close();
      });

      final credentials = _Credentials();
      final bare = createBareDio();
      addTearDown(bare.close);
      final auth = AuthService(bareDio: bare, credentials: credentials);
      Future<AuthProbeResult> login(CustomCa? root, String key) =>
          auth.verifyAndStoreApiKey(baseUrl: url, apiKey: key, customCa: root);
      await expectLater(login(ca, 'wrong'), throwsA(isA<AuthException>()));
      await expectLater(login(null, 'test'), throwsA(isA<NetworkException>()));
      expect(credentials.key, isNull);
      final result = await login(ca, 'test');
      expect(result.who.username, 'driver');
      expect(credentials.key, 'test');

      final saved = ServerProfile(
        baseUrl: result.baseUrl,
        customCa: ca,
      ).toJson();
      final profile = ServerProfile.fromJson(saved);
      final api = ApiClient(profile: profile, credentials: credentials);
      addTearDown(api.dio.close);
      final response = await api.dio.get<Map<String, dynamic>>('/api/whoami');
      expect(response.data?['username'], 'driver');
      final photos = PhotoCache(
        baseUrl: profile.baseUrl,
        apiKey: credentials.key,
        customCa: profile.customCa,
      );
      expect(await photos.bytes('/documents/test.jpg', cacheOnDisk: false), [
        1,
        2,
        3,
      ]);
      await expectLater(
        httpGetPhoto(Uri.parse('$url/images/test.jpg'), {}),
        throwsA(isA<HandshakeException>()),
      );

      // The test certificate covers 127.0.0.1 only.
      final other = await HttpServer.bindSecure('127.0.0.2', 0, context);
      addTearDown(() => other.close(force: true));
      other.listen((request) => request.response.close());
      await expectLater(
        httpGetPhoto(
          Uri.parse('https://127.0.0.2:${other.port}/'),
          {},
          customCa: ca,
        ),
        throwsA(isA<HandshakeException>()),
      );
    },
  );
}
