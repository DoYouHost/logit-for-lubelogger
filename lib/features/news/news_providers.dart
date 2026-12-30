import 'dart:async';

import 'package:app_news_core/app_news_core.dart';
import 'package:app_news_ui/app_news_ui.dart';
import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/news/news_config.dart';
import '../../providers.dart';
import 'app_update.dart';

bool _isDemo(Ref ref) => ref.read(serverProfileProvider)?.isDemo ?? false;

/// The switch of the user's: off, the app does not contact the host at all.
final newsEnabledProvider = NotifierProvider<NewsEnabledNotifier, bool>(
  NewsEnabledNotifier.new,
);

class NewsEnabledNotifier extends Notifier<bool> {
  @override
  bool build() => ref.watch(settingsRepositoryProvider).loadNewsEnabled();

  Future<void> set(bool on) async {
    await ref.read(settingsRepositoryProvider).saveNewsEnabled(on);
    if (!ref.mounted) return;
    state = on;
  }
}

/// The client of the feed: the check of its signatures, the fetch from the host
/// and the last good feed kept in a file.
final newsClientProvider = FutureProvider<NewsClient>(
  (ref) => openNewsClient(newsAppId),
);

/// The last accepted feed: what is stored at once, then what the host has. `null`
/// while the channel is off, in a demo (its posts would not be real ones), and
/// before any feed has ever been accepted.
final newsFeedProvider = AsyncNotifierProvider<NewsFeedNotifier, NewsFeed?>(
  NewsFeedNotifier.new,
);

class NewsFeedNotifier extends AsyncNotifier<NewsFeed?> {
  @override
  Future<NewsFeed?> build() async {
    if (!ref.watch(newsEnabledProvider)) return null;
    if (ref.watch(serverProfileProvider)?.isDemo ?? false) return null;
    final client = await ref.watch(newsClientProvider.future);
    final stored = await client.load();
    // The switch or the server may have changed while the file was read: nothing
    // below may be set up for a build that is already gone.
    if (!ref.mounted) return null;
    // After the stored feed is on screen, not before it: asking the host takes
    // as long as the network takes, and a feed on disk needs none of it.
    final first = Timer(Duration.zero, () => unawaited(refresh()));
    final resumed = AppLifecycleListener(onResume: () => unawaited(refresh()));
    ref.onDispose(() {
      first.cancel();
      resumed.dispose();
    });
    return stored;
  }

  /// Asks the hosts. A feed that is not newer, or that no host could give,
  /// leaves what is on screen; [force] is the user's pull to refresh.
  Future<void> refresh({bool force = false}) async {
    if (!ref.read(newsEnabledProvider) || _isDemo(ref)) return;
    final client = await ref.read(newsClientProvider.future);
    // Read again after the wait: turned off (or switched to a demo) meanwhile,
    // the host is not asked.
    if (!ref.mounted || !ref.read(newsEnabledProvider) || _isDemo(ref)) return;
    final result = await client.refresh(force: force);
    if (!ref.mounted) return;
    final feed = result.feed;
    final shown = state.value;
    if (feed != null && (shown == null || feed.serial > shown.serial)) {
      state = AsyncData(feed);
    }
    // Which posts have started or ended depends on the time, not only on the feed,
    // and a feed that did not change would never say so.
    ref.read(_newsTickProvider.notifier).bump();
  }
}

/// Bumped by every check, so what depends on the time is worked out again.
final _newsTickProvider = NotifierProvider<_NewsTick, int>(_NewsTick.new);

class _NewsTick extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

/// The posts for this application version that have started, newest first.
final newsPostsProvider = Provider<List<NewsPost>>((ref) {
  ref.watch(_newsTickProvider);
  // Off, or a demo: nothing, at once. The feed provider drops its posts only
  // when its rebuild has run, and a frame that still showed them would offer
  // their pictures to be fetched.
  if (!ref.watch(newsEnabledProvider) ||
      (ref.watch(serverProfileProvider)?.isDemo ?? false)) {
    return const [];
  }
  final feed = ref.watch(newsFeedProvider).value;
  if (feed == null) return const [];
  final raw = ref.watch(packageInfoProvider).value?.version;
  // Not before the version is known: a post that names one would show for a
  // frame to the wrong readers and be taken away.
  if (raw == null) return const [];
  // A version that cannot be read is treated as the oldest there is: a post
  // for everyone shows, and so does one with only a `max_version`; one with a
  // `min_version` does not.
  final version = AppVersion.tryParse(raw) ?? const AppVersion(0, 0, 0);
  return feed.forVersion(version, clock.now());
});

/// The posts the user has opened.
final newsReadProvider = NotifierProvider<NewsReadNotifier, Set<String>>(
  NewsReadNotifier.new,
);

class NewsReadNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => ref.watch(settingsRepositoryProvider).loadNewsRead();

  Future<void> markRead(Iterable<String> ids) async {
    final next = {...state, ...ids};
    if (next.length == state.length) return;
    // Only what the feed still has is kept: a post that left it is not carried
    // for ever.
    final inFeed = {
      for (final p in ref.read(newsFeedProvider).value?.posts ?? const []) p.id,
    };
    final kept = next.where(inFeed.contains).toSet();
    state = kept;
    await ref.read(settingsRepositoryProvider).saveNewsRead(kept);
  }
}

/// Unread posts that are current, and an unread app update: an archived post is
/// history, never a dot. Watching it also starts the Play check, so the garage's
/// dot finds an update without the inbox being opened.
final newsUnreadCountProvider = Provider<int>((ref) {
  final read = ref.watch(newsReadProvider);
  final now = clock.now();
  final posts = ref
      .watch(newsPostsProvider)
      .where((p) => !p.isArchived(now) && !read.contains(p.id))
      .length;
  return posts + (ref.watch(appUpdateProvider).unread ? 1 : 0);
});
