import 'dart:async';
import 'dart:convert';

import 'package:app_news_core/app_news_core.dart';
import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/core/news/news_config.dart';
import 'package:lubelogger_mobile/features/news/news_providers.dart';
import 'package:lubelogger_mobile/providers.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'news_harness.dart';

void main() {
  // AppLifecycleListener, which the feed holds for resumes, needs a binding.
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;
  late HybridSigningKey key;
  late MemoryNewsStateStore store;
  late List<Uri> requests;
  late int clientsBuilt;
  late Map<String, Object?> hostFeed;

  final noon = Clock.fixed(DateTime.utc(2026, 12, 9, 12));

  setUpAll(() => key = HybridSigningKey.generate());

  Map<String, Object?> signed(int serial, List<Map<String, Object?>> posts) =>
      key.sign({...payload(posts), 'serial': serial});

  Future<void> boot({String baseUrl = 'https://lube.invalid'}) async {
    SharedPreferences.setMockInitialValues({
      'server_profile': jsonEncode({'baseUrl': baseUrl}),
    });
    prefs = await SharedPreferences.getInstance();
  }

  setUp(() async {
    await boot();
    requests = [];
    clientsBuilt = 0;
    hostFeed = {};
    store = MemoryNewsStateStore();
  });

  /// The host answers with [hostFeed] when it has one, with 404 otherwise.
  NewsClient makeClient() => NewsClient(
    appId: newsAppId,
    keys: [key.publicKey],
    bases: [Uri.parse('https://news.test')],
    transport: (uri, {etag, required maxBytes, onProgress, cancel}) async {
      requests.add(uri);
      return hostFeed.isEmpty
          ? const FeedResponse(404)
          : FeedResponse(200, body: utf8.encode(jsonEncode(hostFeed)));
    },
    store: store,
    now: () => clock.now(),
  );

  ProviderContainer container({
    String version = '1.0.0',
    Future<String>? pendingVersion,
  }) {
    final c = ProviderContainer(
      retry: neverRetry,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        newsClientProvider.overrideWith((ref) async {
          clientsBuilt++;
          return makeClient();
        }),
        packageInfoProvider.overrideWith((ref) async {
          final v = await (pendingVersion ?? Future.value(version));
          return PackageInfo(
            appName: 'Logit',
            packageName: 'test',
            version: v,
            buildNumber: '1',
          );
        }),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  /// A feed already on disk, last checked long enough ago to be checked again.
  void storeFeed(int serial, List<Map<String, Object?>> posts) {
    store.state = NewsState(
      serial: serial,
      feedText: jsonEncode(signed(serial, posts)),
      checkedAt: DateTime.utc(2026, 12, 9, 9),
    );
  }

  /// The feed and the version it is judged against, both known.
  Future<void> ready(ProviderContainer c) async {
    await c.read(newsFeedProvider.future);
    await c.read(packageInfoProvider.future);
  }

  Future<void> later([int ms = 50]) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  group('the feed', () {
    test('off: nothing, and the host is never reached', () async {
      await withClock(noon, () async {
        await prefs.setBool('news_enabled', false);
        storeFeed(3, [postJson('a')]);
        final c = container();
        expect(await c.read(newsFeedProvider.future), isNull);
        await later();
        expect(clientsBuilt, 0, reason: 'not even a client is made');
        expect(requests, isEmpty);
      });
    });

    test(
      'on by default: the stored feed first, then the host is asked',
      () async {
        await withClock(noon, () async {
          storeFeed(3, [postJson('a', title: 'Stored')]);
          final c = container();
          c.listen(newsFeedProvider, (_, _) {});
          final feed = await c.read(newsFeedProvider.future);
          expect(feed!.posts.single.id, 'a');
          expect(requests, isEmpty, reason: 'the stored feed needs no network');
          await later();
          expect(requests.single.path, '/$newsAppId/feed.json');
        });
      },
    );

    test('a newer feed from the host replaces the stored one', () async {
      await withClock(noon, () async {
        storeFeed(3, [postJson('a')]);
        hostFeed = signed(4, [postJson('a'), postJson('b')]);
        final c = container();
        c.listen(newsFeedProvider, (_, _) {});
        await c.read(newsFeedProvider.future);
        await later();
        expect(c.read(newsFeedProvider).value!.posts.map((p) => p.id).toSet(), {
          'a',
          'b',
        });
      });
    });

    test('a feed signed by another key is not shown', () async {
      await withClock(noon, () async {
        final other = HybridSigningKey.generate();
        store.state = NewsState(
          serial: 9,
          feedText: jsonEncode(
            other.sign({
              ...payload([postJson('evil')]),
              'serial': 9,
            }),
          ),
        );
        final c = container();
        expect(await c.read(newsFeedProvider.future), isNull);
      });
    });

    test('off: even a forced refresh asks nobody', () async {
      await withClock(noon, () async {
        storeFeed(3, [postJson('a')]);
        hostFeed = signed(4, [postJson('a'), postJson('b')]);
        final c = container();
        c.listen(newsFeedProvider, (_, _) {});
        await c.read(newsFeedProvider.future);
        await later();
        await c.read(newsEnabledProvider.notifier).set(false);
        requests.clear();
        await c.read(newsFeedProvider.notifier).refresh(force: true);
        expect(requests, isEmpty);
      });
    });

    test('off drops the posts, and on brings them back', () async {
      await withClock(noon, () async {
        storeFeed(3, [postJson('a')]);
        final c = container();
        c.listen(newsFeedProvider, (_, _) {});
        await ready(c);
        expect(c.read(newsPostsProvider), hasLength(1));
        await c.read(newsEnabledProvider.notifier).set(false);
        // At once, before the feed provider has rebuilt: a frame that still had
        // the posts would offer their pictures to be fetched.
        expect(c.read(newsPostsProvider), isEmpty);
        expect(await c.read(newsFeedProvider.future), isNull);
        await c.read(newsEnabledProvider.notifier).set(true);
        expect((await c.read(newsFeedProvider.future))!.posts, hasLength(1));
        expect(c.read(newsPostsProvider), hasLength(1));
      });
    });

    test('the demo has no news and asks nobody', () async {
      await boot(baseUrl: 'https://demo.lubelogger.app');
      await withClock(noon, () async {
        storeFeed(3, [postJson('a')]);
        final c = container();
        expect(await c.read(newsFeedProvider.future), isNull);
        await later();
        expect(requests, isEmpty);
        expect(clientsBuilt, 0);
      });
    });

    test('the switch is saved on the phone, on unless turned off', () async {
      final c = container();
      expect(c.read(newsEnabledProvider), isTrue);
      await c.read(newsEnabledProvider.notifier).set(false);
      expect(prefs.getBool('news_enabled'), isFalse);
    });
  });

  group('which posts', () {
    test(
      'by version, by the window, by a version that cannot be read',
      () async {
        await withClock(noon, () async {
          storeFeed(1, [
            postJson('all'),
            postJson(
              'two',
              extra: {
                'target': {'min_version': '2.0.0'},
              },
            ),
            postJson(
              'one',
              extra: {
                'target': {'max_version': '1.0.0'},
              },
            ),
            postJson('later', extra: {'not_before': '2026-12-10T00:00:00Z'}),
            postJson('over', extra: {'not_after': '2026-12-01T00:00:00Z'}),
          ]);
          Future<Set<String>> shownAt(String version) async {
            final c = container(version: version);
            await ready(c);
            return c.read(newsPostsProvider).map((p) => p.id).toSet();
          }

          expect(await shownAt('1.0.0'), {'all', 'one', 'over'});
          expect(await shownAt('2.3.4'), {'all', 'two', 'over'});
          expect(await shownAt('dev-build'), {'all', 'one', 'over'});
        });
      },
    );

    test(
      'none before the version is known, so none shows to the wrong readers',
      () async {
        await withClock(noon, () async {
          storeFeed(1, [
            postJson('all'),
            postJson(
              'old',
              extra: {
                'target': {'max_version': '0.9.0'},
              },
            ),
          ]);
          final never = Completer<String>();
          final c = container(pendingVersion: never.future);
          await c.read(newsFeedProvider.future);
          expect(c.read(newsPostsProvider), isEmpty);
          never.complete('1.0.0');
          await c.read(packageInfoProvider.future);
          expect(c.read(newsPostsProvider).map((p) => p.id), ['all']);
        });
      },
    );
  });

  group('read and unread', () {
    test(
      'opening reads a post, saves it, and keeps only what the feed has',
      () async {
        await withClock(noon, () async {
          storeFeed(1, [postJson('a'), postJson('b')]);
          final c = container();
          await ready(c);
          expect(c.read(newsUnreadCountProvider), 2);
          await c.read(newsReadProvider.notifier).markRead(['a', 'long-gone']);
          expect(c.read(newsReadProvider), {'a'});
          expect(prefs.getStringList('news_read_ids'), ['a']);
          expect(c.read(newsUnreadCountProvider), 1);
        });
      },
    );

    test('what was read in an earlier run is still read', () async {
      await withClock(noon, () async {
        await prefs.setStringList('news_read_ids', ['a']);
        storeFeed(1, [postJson('a'), postJson('b')]);
        final c = container();
        await ready(c);
        expect(c.read(newsUnreadCountProvider), 1);
      });
    });

    test('an archived post is history, never a dot', () async {
      await withClock(noon, () async {
        storeFeed(1, [
          postJson('old', extra: {'archived': true}),
          postJson('new'),
        ]);
        final c = container();
        await ready(c);
        expect(c.read(newsUnreadCountProvider), 1);
      });
    });
  });
}
