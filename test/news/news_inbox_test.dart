import 'dart:convert';

import 'package:app_news_core/app_news_core.dart';
import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/app.dart';
import 'package:lubelogger_mobile/core/news/news_config.dart';
import 'package:lubelogger_mobile/features/bug_report/report_wiring.dart';
import 'package:lubelogger_mobile/features/news/app_update.dart';
import 'package:lubelogger_mobile/features/news/news_providers.dart';
import 'package:lubelogger_mobile/l10n/app_localizations_en.dart';
import 'package:lubelogger_mobile/providers.dart';
import 'package:lubelogger_mobile/router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'news_harness.dart';

final en = AppLocalizationsEn();

// The real app_update and in_app_update run over mocked channels.
const _playMethods = MethodChannel('de.ffuf.in_app_update/methods');
const _playEvents = EventChannel('de.ffuf.in_app_update/stateEvents');

/// Where the news shows: a dot on the garage's news icon, the inbox itself, and
/// the switch in its overflow menu.
void main() {
  late HybridSigningKey key;
  late List<Uri> requests;
  late int clientsBuilt;
  setUpAll(() => key = HybridSigningKey.generate());
  setUp(() {
    requests = [];
    clientsBuilt = 0;
  });

  /// Plays the part of Google Play: [installer] is who installed the app, and
  /// [offer] the `versionCode` it has to give, if any. Returns the Play calls.
  List<String> play(String installer, {int? offer, int installStatus = 0}) {
    PackageInfo.setMockInitialValues(
      appName: 'Logit',
      packageName: 'test',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
      installerStore: installer,
    );
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_playMethods, (call) async {
      calls.add(call.method);
      return call.method == 'checkForUpdate'
          ? {
              'updateAvailability': offer == null ? 1 : 2,
              'immediateAllowed': false,
              'immediateAllowedPreconditions': <int>[],
              'flexibleAllowed': true,
              'flexibleAllowedPreconditions': <int>[],
              'availableVersionCode': offer,
              'installStatus': installStatus,
              'packageName': 'test',
              'clientVersionStalenessDays': null,
              'updatePriority': 0,
            }
          : null;
    });
    messenger.setMockStreamHandler(
      _playEvents,
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    addTearDown(() {
      PackageInfo.setMockInitialValues(
        appName: 'Logit',
        packageName: 'test',
        version: '1.0.0',
        buildNumber: '1',
        buildSignature: '',
      );
      messenger.setMockMethodCallHandler(_playMethods, null);
      messenger.setMockStreamHandler(_playEvents, null);
    });
    return calls;
  }

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    Map<String, Object> prefs = const {},
    List<Map<String, Object?>>? posts,
  }) async {
    SharedPreferences.setMockInitialValues({
      'server_profile': jsonEncode({'baseUrl': 'https://lube.invalid'}),
      ...prefs,
    });
    final stored = await SharedPreferences.getInstance();
    final store = MemoryNewsStateStore();
    if (posts != null) {
      store.state = NewsState(
        serial: 1,
        feedText: jsonEncode(key.sign(payload(posts))),
        // Just checked: the host is not asked, so nothing waits on a network.
        checkedAt: DateTime.now(),
      );
    }
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(stored),
        reportBindingsOverride,
        garageProvider.overrideWith((ref) async => const []),
        newsClientProvider.overrideWith((ref) async {
          clientsBuilt++;
          return NewsClient(
            appId: newsAppId,
            keys: [key.publicKey],
            bases: [Uri.parse('https://news.test')],
            transport:
                (uri, {etag, required maxBytes, onProgress, cancel}) async {
                  requests.add(uri);
                  return const FeedResponse(404);
                },
            store: store,
            now: () => clock.now(),
          );
        }),
        packageInfoProvider.overrideWith(
          (ref) async => PackageInfo(
            appName: 'Logit',
            packageName: 'test',
            version: '1.0.0',
            buildNumber: '1',
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const LubeLoggerApp(),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  bool dotShown(WidgetTester tester) => tester
      .widget<Badge>(
        find.ancestor(
          of: find.byIcon(Icons.campaign_outlined),
          matching: find.byType(Badge),
        ),
      )
      .isLabelVisible;

  Future<void> openNews(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.campaign_outlined));
    await tester.pumpAndSettle();
  }

  final nowIso = DateTime.now().toUtc().toIso8601String();

  testWidgets('an unread post puts a dot on the news icon of the garage', (
    tester,
  ) async {
    await pump(tester, posts: [postJson('a', published: nowIso)]);

    expect(dotShown(tester), isTrue);
  });

  testWidgets('no post, no dot', (tester) async {
    await pump(tester);

    expect(dotShown(tester), isFalse);
  });

  testWidgets('the news icon opens the inbox with the posts', (tester) async {
    await pump(
      tester,
      posts: [
        postJson('a', title: 'First post', published: nowIso),
        postJson('b', title: 'Second post', published: nowIso),
      ],
    );
    await openNews(tester);

    expect(find.text('First post'), findsOneWidget);
    expect(find.text('Second post'), findsOneWidget);
  });

  testWidgets('marking everything read takes the dot away', (tester) async {
    final c = await pump(
      tester,
      posts: [postJson('a', title: 'First post', published: nowIso)],
    );
    await openNews(tester);

    await tester.tap(find.byTooltip(en.newsMarkAllRead));
    await tester.pumpAndSettle();

    expect(c.read(newsUnreadCountProvider), 0);
    expect(find.byTooltip(en.newsMarkAllRead), findsNothing);
  });

  testWidgets('an empty inbox says so', (tester) async {
    await pump(tester);
    await openNews(tester);

    expect(find.text(en.newsEmpty), findsOneWidget);
    expect(find.text(en.newsDesc), findsOneWidget);
  });

  testWidgets('switched off: no posts, no dot, one line with the way back', (
    tester,
  ) async {
    await pump(
      tester,
      prefs: {'news_enabled': false},
      posts: [postJson('a', published: nowIso)],
    );
    expect(dotShown(tester), isFalse);

    await openNews(tester);

    expect(find.text(en.newsOffNote), findsOneWidget);
    expect(find.text(en.newsEmpty), findsNothing);
  });

  testWidgets('the inbox menu turns the channel off, and the line on', (
    tester,
  ) async {
    final c = await pump(tester, posts: [postJson('a', published: nowIso)]);
    await openNews(tester);

    await tester.tap(find.byType(PopupMenuButton<bool>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.newsTurnOff));
    await tester.pumpAndSettle();
    expect(c.read(newsEnabledProvider), isFalse);
    expect(find.text(en.newsOffNote), findsOneWidget);

    await tester.tap(find.text(en.newsTurnOn));
    await tester.pumpAndSettle();
    expect(c.read(newsEnabledProvider), isTrue);
  });

  testWidgets('pulling an empty inbox down asks the host', (tester) async {
    await pump(tester);
    await openNews(tester);
    requests.clear();

    // Nothing to scroll: the pull has to work on a list that fits on screen.
    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(requests, isNotEmpty);
  });

  testWidgets('a post screen for a channel that is off builds no client', (
    tester,
  ) async {
    final c = await pump(
      tester,
      prefs: {'news_enabled': false},
      posts: [postJson('a', published: nowIso)],
    );
    clientsBuilt = 0;

    c.read(routerProvider).go('/news/a');
    await tester.pumpAndSettle();

    expect(find.text(en.newsPostGone), findsOneWidget);
    expect(clientsBuilt, 0);
    expect(requests, isEmpty);
  });

  group('app update', () {
    const playStore = 'com.android.vending';

    testWidgets('an offer from Play is a card in the inbox and a dot', (
      tester,
    ) async {
      play(playStore, offer: 42);
      await pump(tester);

      expect(dotShown(tester), isTrue);
      await openNews(tester);

      expect(find.text(en.appUpdateTitle), findsOneWidget);
      expect(find.text(en.appUpdateButton), findsOneWidget);
      // The card stands in for the empty-inbox line.
      expect(find.text(en.newsEmpty), findsNothing);
    });

    testWidgets('opening the card clears the dot for that version only', (
      tester,
    ) async {
      play(playStore, offer: 42);
      final c = await pump(tester);
      await openNews(tester);

      await tester.tap(find.text(en.appUpdateTitle));
      await tester.pumpAndSettle();

      expect(c.read(appUpdateProvider).unread, isFalse);
      expect(c.read(newsUnreadCountProvider), 0);
      expect(c.read(settingsRepositoryProvider).loadAppUpdateSeen(), 42);
    });

    testWidgets('Update starts the Play flow and counts as seen', (
      tester,
    ) async {
      final calls = play(playStore, offer: 42);
      final c = await pump(tester);
      await openNews(tester);

      await tester.tap(find.text(en.appUpdateButton));
      await tester.pumpAndSettle();

      expect(calls, contains('startFlexibleUpdate'));
      expect(c.read(appUpdateProvider).unread, isFalse);
      expect(c.read(settingsRepositoryProvider).loadAppUpdateSeen(), 42);
    });

    testWidgets('a version already seen is offered but not unread', (
      tester,
    ) async {
      play(playStore, offer: 42);
      final c = await pump(tester, prefs: {'app_update_seen_version': 42});
      await openNews(tester);

      expect(c.read(appUpdateProvider).offered, isTrue);
      expect(c.read(appUpdateProvider).unread, isFalse);
      expect(c.read(newsUnreadCountProvider), 0);
      expect(find.text(en.appUpdateTitle), findsOneWidget);
      expect(find.text(en.newsNew), findsNothing);
    });

    testWidgets('a download in progress shows no button', (tester) async {
      play(playStore, offer: 42, installStatus: 2);
      await pump(tester);
      await openNews(tester);

      expect(find.text(en.appUpdateDownloading), findsOneWidget);
      expect(find.byType(TextButton), findsNothing);
    });

    testWidgets('a downloaded update offers a restart that installs it', (
      tester,
    ) async {
      final calls = play(playStore, offer: 42, installStatus: 11);
      await pump(tester);
      await openNews(tester);

      expect(find.text(en.appUpdateReady), findsOneWidget);
      expect(find.text(en.appUpdateButton), findsNothing);
      await tester.tap(find.text(en.appUpdateRestart));
      await tester.pumpAndSettle();

      expect(calls, contains('completeFlexibleUpdate'));
    });

    testWidgets('a newer version is unread again', (tester) async {
      play(playStore, offer: 43);
      final c = await pump(tester, prefs: {'app_update_seen_version': 42});

      expect(c.read(appUpdateProvider).offered, isTrue);
      expect(c.read(appUpdateProvider).unread, isTrue);
    });

    testWidgets('mark all as read clears the update as well', (tester) async {
      play(playStore, offer: 42);
      final c = await pump(tester);
      await openNews(tester);

      await tester.tap(find.byTooltip(en.newsMarkAllRead));
      await tester.pumpAndSettle();

      expect(c.read(newsUnreadCountProvider), 0);
      expect(c.read(settingsRepositoryProvider).loadAppUpdateSeen(), 42);
      // The card stays: it is an offer, not a post.
      expect(find.text(en.appUpdateTitle), findsOneWidget);
    });

    testWidgets('a sideloaded build never asks Play and shows nothing', (
      tester,
    ) async {
      final calls = play('dev.imranr.obtainium', offer: 42);
      await pump(tester);

      expect(dotShown(tester), isFalse);
      await openNews(tester);

      expect(find.text(en.appUpdateTitle), findsNothing);
      expect(find.text(en.newsEmpty), findsOneWidget);
      expect(calls, isEmpty);
    });

    testWidgets('Play with nothing newer shows nothing', (tester) async {
      final calls = play(playStore);
      await pump(tester);

      expect(calls, contains('checkForUpdate'));
      expect(dotShown(tester), isFalse);
      await openNews(tester);

      expect(find.text(en.appUpdateTitle), findsNothing);
      expect(find.text(en.newsEmpty), findsOneWidget);
    });

    testWidgets('the update shows with the news switched off', (tester) async {
      play(playStore, offer: 42);
      await pump(tester, prefs: {'news_enabled': false});
      await openNews(tester);

      expect(find.text(en.appUpdateTitle), findsOneWidget);
      expect(find.text(en.newsOffNote), findsOneWidget);
    });
  });
}
