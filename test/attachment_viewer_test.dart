import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_test_kit/app_test_kit.dart';
import 'package:app_util/app_util.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/core/cache/photo_cache.dart';
import 'package:lubelogger_mobile/core/models/attachment.dart';
import 'package:lubelogger_mobile/core/settings/server_profile.dart';
import 'package:lubelogger_mobile/core/theme/dash_theme.dart';
import 'package:lubelogger_mobile/data/vehicles_repository.dart';
import 'package:lubelogger_mobile/features/vehicle/attachments/attachment_viewer.dart';
import 'package:lubelogger_mobile/l10n/app_localizations.dart';
import 'package:lubelogger_mobile/l10n/app_localizations_en.dart';
import 'package:lubelogger_mobile/providers.dart';
import 'package:material_ui/material_ui.dart';
// Only to hand the viewer a temporary directory.
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One transparent pixel.
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgAAIAAAUAAXpeqz8AAAAASUVORK5CYII=';

/// Refuses the download only when the test says so.
class _HeldRepository extends VehiclesRepository {
  _HeldRepository(this.answer) : super(Dio());

  final Completer<void> answer;

  @override
  Future<void> downloadDocument(String location, String savePath) =>
      answer.future;
}

/// A page over `home` whose button opens a document.
Future<void> _pumpDocumentPage(
  WidgetTester tester,
  Completer<void> answer,
) async {
  PathProviderPlatform.instance = TempDirProvider('unused');
  await tester.pumpWidget(
    ProviderScope(
      retry: neverRetry,
      overrides: [
        vehiclesRepositoryProvider.overrideWithValue(_HeldRepository(answer)),
      ],
      child: const MaterialApp(
        localizationsDelegates: [AppLocalizations.delegate],
        home: Text('home'),
      ),
    ),
  );
  tester
      .state<NavigatorState>(find.byType(Navigator))
      .push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => openAttachment(
                  context,
                  ref,
                  const Attachment(name: 'a.pdf', location: '/documents/a.pdf'),
                ),
                child: const Text('page'),
              ),
            ),
          ),
        ),
      );
  await tester.pumpAndSettle();
}

void main() {
  final en = AppLocalizationsEn();

  testWidgets('back during a download closes the spinner and not the page', (
    tester,
  ) async {
    final answer = Completer<void>();
    await _pumpDocumentPage(tester, answer);
    await tester.tap(find.text('page'));
    await settle(tester);
    expect(find.byType(DashLoading), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(DashLoading), findsNothing);
    answer.completeError(StateError('refused'));
    await tester.pumpAndSettle();

    expect(find.text('page'), findsOneWidget);
    expect(find.text(en.attachmentOpenError), findsOneWidget);
  });

  testWidgets('a download over before the first frame leaves no spinner', (
    tester,
  ) async {
    final answer = Completer<void>()..future.ignore();
    answer.completeError(StateError('refused'));
    await _pumpDocumentPage(tester, answer);
    await tester.tap(find.text('page'));
    await tester.pumpAndSettle();

    expect(find.byType(DashLoading), findsNothing);
    expect(find.text('page'), findsOneWidget);
    expect(find.text(en.attachmentOpenError), findsOneWidget);
  });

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
