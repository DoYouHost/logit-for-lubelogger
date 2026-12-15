import 'dart:convert';

import 'package:app_news_core/app_news_core.dart';
import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/app.dart';
import 'package:lubelogger_mobile/core/news/news_config.dart';
import 'package:lubelogger_mobile/features/bug_report/report_wiring.dart';
import 'package:lubelogger_mobile/features/news/news_providers.dart';
import 'package:lubelogger_mobile/l10n/app_localizations_en.dart';
import 'package:lubelogger_mobile/providers.dart';
import 'package:lubelogger_mobile/router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'news_harness.dart';

final en = AppLocalizationsEn();

/// Where the news shows: a dot on the garage's settings button, the switch and
/// the row in Settings, and the inbox itself.
void main() {
  late HybridSigningKey key;
  late List<Uri> requests;
  late int clientsBuilt;
  setUpAll(() => key = HybridSigningKey.generate());
  setUp(() {
    requests = [];
    clientsBuilt = 0;
  });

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
          of: find.byIcon(Icons.settings_outlined),
          matching: find.byType(Badge),
        ),
      )
      .isLabelVisible;

  Future<void> openSettings(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(
      f,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
  }

  final nowIso = DateTime.now().toUtc().toIso8601String();

  testWidgets('an unread post puts a dot on the garage settings button', (
    tester,
  ) async {
    await pump(tester, posts: [postJson('a', published: nowIso)]);

    expect(dotShown(tester), isTrue);
  });

  testWidgets('no post, no dot', (tester) async {
    await pump(tester);

    expect(dotShown(tester), isFalse);
  });

  testWidgets('the settings row counts what is new and opens the inbox', (
    tester,
  ) async {
    await pump(
      tester,
      posts: [
        postJson('a', title: 'First post', published: nowIso),
        postJson('b', title: 'Second post', published: nowIso),
      ],
    );
    await openSettings(tester);
    final row = find.text(en.newsOpen(2));
    await reveal(tester, row);
    await tester.tap(row);
    await tester.pumpAndSettle();

    expect(find.text('First post'), findsOneWidget);
    expect(find.text('Second post'), findsOneWidget);
  });

  testWidgets('marking everything read takes the dot away', (tester) async {
    final c = await pump(
      tester,
      posts: [postJson('a', title: 'First post', published: nowIso)],
    );
    await openSettings(tester);
    final row = find.text(en.newsOpen(1));
    await reveal(tester, row);
    await tester.tap(row);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip(en.newsMarkAllRead));
    await tester.pumpAndSettle();

    expect(c.read(newsUnreadCountProvider), 0);
    expect(find.byTooltip(en.newsMarkAllRead), findsNothing);
  });

  testWidgets('an empty inbox says so', (tester) async {
    await pump(tester);
    await openSettings(tester);
    final row = find.text(en.newsOpen(0));
    await reveal(tester, row);
    await tester.tap(row);
    await tester.pumpAndSettle();

    expect(find.text(en.newsEmpty), findsOneWidget);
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

    await openSettings(tester);
    final row = find.text(en.newsOpen(0));
    await reveal(tester, row);
    await tester.tap(row);
    await tester.pumpAndSettle();

    expect(find.text(en.newsOffNote), findsOneWidget);
    expect(find.text(en.newsEmpty), findsNothing);
  });

  testWidgets('the Settings switch turns the channel off and on', (
    tester,
  ) async {
    final c = await pump(tester, posts: [postJson('a', published: nowIso)]);
    await openSettings(tester);
    final label = find.text(en.newsSwitchTitle);
    await reveal(tester, label);

    await tester.tap(label);
    await tester.pumpAndSettle();
    expect(c.read(newsEnabledProvider), isFalse);

    await tester.tap(label);
    await tester.pumpAndSettle();
    expect(c.read(newsEnabledProvider), isTrue);
  });

  testWidgets('pulling an empty inbox down asks the host', (tester) async {
    await pump(tester);
    await openSettings(tester);
    final row = find.text(en.newsOpen(0));
    await reveal(tester, row);
    await tester.tap(row);
    await tester.pumpAndSettle();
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
}
