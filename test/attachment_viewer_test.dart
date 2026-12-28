import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_util/app_util.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/core/cache/photo_cache.dart';
import 'package:lubelogger_mobile/core/models/attachment.dart';
import 'package:lubelogger_mobile/core/settings/server_profile.dart';
import 'package:lubelogger_mobile/features/vehicle/attachments/attachment_viewer.dart';
import 'package:lubelogger_mobile/l10n/app_localizations.dart';
import 'package:lubelogger_mobile/providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One transparent pixel.
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgAAIAAAUAAXpeqz8AAAAASUVORK5CYII=';

void main() {
  testWidgets('a picture behind a private CA spins while it downloads', (
    tester,
  ) async {
    final ca = CustomCa.parse(
      'ca.pem',
      File('test/fixtures/private_ca/ca.pem').readAsBytesSync(),
    );
    final profile = ServerProfile(baseUrl: 'https://one.example', customCa: ca);
    SharedPreferences.setMockInitialValues({
      'server_profile': jsonEncode(profile.toJson()),
    });
    final prefs = await SharedPreferences.getInstance();
    final download = Completer<FetchedPhoto>();

    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          apiKeyProvider.overrideWith((ref) => 'key'),
          photoCacheProvider.overrideWithValue(
            PhotoCache(
              baseUrl: profile.baseUrl,
              fetch: (url, headers) => download.future,
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: const [AppLocalizations.delegate],
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => openAttachment(
                context,
                ref,
                const Attachment(name: 'a.png', location: '/documents/a.png'),
              ),
              child: const Icon(Icons.image),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.image));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // Decoding happens outside the fake clock.
    await tester.runAsync(() async {
      download.complete((bytes: base64Decode(_png), contentType: 'image/png'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
