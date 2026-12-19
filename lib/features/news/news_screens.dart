import 'dart:async';
import 'dart:io';

import 'package:app_diagnostics/app_diagnostics.dart';
import 'package:app_news_core/app_news_core.dart';
import 'package:app_news_ui/app_news_ui.dart';
import 'package:app_update/app_update.dart';
import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/layout/responsive.dart';
import '../../core/news/news_config.dart';
import '../../core/theme/dash_theme.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import 'app_update.dart';
import 'news_providers.dart';
import 'news_strings.dart';

const newsRoute = '/news';

String newsPostPath(String id) => '$newsRoute/${Uri.encodeComponent(id)}';

String newsVideoPath(String id, String file) =>
    '${newsPostPath(id)}/video?path=${Uri.encodeQueryComponent(file)}';

/// Where the downloaded videos are kept: the cache, which the system may empty.
final newsVideoCacheProvider = FutureProvider<Directory>((ref) async {
  final dir = await getTemporaryDirectory();
  return Directory('${dir.path}/news_video');
});

NewsPost? _postOf(WidgetRef ref, String id) =>
    ref.watch(newsPostsProvider).where((p) => p.id == id).firstOrNull;

/// A link of a post, in the browser. The page has already judged it against
/// [newsLinkHosts]; this only opens what it let through.
void _openLink(Uri uri) =>
    unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));

/// The inbox: the DoYouHost posts for this version, newest first, what has run
/// out under "Earlier".
class NewsScreen extends ConsumerStatefulWidget {
  const NewsScreen({super.key});

  @override
  ConsumerState<NewsScreen> createState() => _NewsScreenState();
}

class _NewsScreenState extends ConsumerState<NewsScreen> {
  bool _earlierOpen = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = DashTokens.of(context);
    final newsOn = ref.watch(newsEnabledProvider);
    final posts = ref.watch(newsPostsProvider);
    final unread = ref.watch(newsUnreadCountProvider);
    final update = ref.watch(appUpdateProvider);
    final now = clock.now();
    final current = [
      for (final p in posts)
        if (!p.isArchived(now)) p,
    ];
    final earlier = [
      for (final p in posts)
        if (p.isArchived(now)) p,
    ];
    return DashBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: dashAppBar(
          context,
          title: l10n.newsTitle,
          actions: [
            if (unread > 0)
              IconButton(
                tooltip: l10n.newsMarkAllRead,
                icon: const Icon(Icons.done_all),
                onPressed: () {
                  ref.read(appUpdateProvider.notifier).markRead();
                  unawaited(
                    ref.read(newsReadProvider.notifier).markRead([
                      for (final p in posts) p.id,
                    ]),
                  );
                },
              ).tagged('news.mark_all_read'),
            // The one switch of the channel: Settings has none, so it is turned
            // off, and back on, from the inbox.
            PopupMenuButton<bool>(
              onSelected: (on) =>
                  unawaited(ref.read(newsEnabledProvider.notifier).set(on)),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: !newsOn,
                  child: Text(
                    newsOn ? l10n.newsTurnOff : l10n.newsTurnOn,
                  ).tagged('news.menu_switch'),
                ),
              ],
            ).tagged('news.menu'),
          ],
        ),
        body: MaxContentWidth(
          maxWidth: kContentMaxWidth,
          child: RefreshIndicator(
            onRefresh: () =>
                ref.read(newsFeedProvider.notifier).refresh(force: true),
            child: ListView(
              padding: withSystemNavInset(
                context,
                const EdgeInsets.fromLTRB(
                  DashSpace.lg,
                  DashSpace.sm,
                  DashSpace.lg,
                  DashSpace.xxl,
                ),
              ),
              children: [
                if (update.offered) _AppUpdateCard(update),
                if (current.isEmpty && newsOn && !update.offered)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: DashSpace.xl),
                    child: Text(
                      l10n.newsEmpty,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: DashTokens.fontUi,
                        fontSize: 14,
                        color: t.textSecondary,
                      ),
                    ),
                  ),
                for (final p in current) _card(p, archived: false),
                if (earlier.isNotEmpty) ...[
                  logTag(
                    'news.earlier',
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        l10n.newsEarlier(earlier.length),
                        style: TextStyle(
                          fontFamily: DashTokens.fontUi,
                          fontWeight: FontWeight.w700,
                          color: t.textSecondary,
                        ),
                      ),
                      trailing: Icon(
                        _earlierOpen ? Icons.expand_less : Icons.expand_more,
                        color: t.textTertiary,
                      ),
                      onTap: () => setState(() => _earlierOpen = !_earlierOpen),
                    ),
                  ),
                  if (_earlierOpen)
                    for (final p in earlier) _card(p, archived: true),
                ],
                if (!newsOn) const _NewsOffNote(),
                if (newsOn)
                  Padding(
                    padding: const EdgeInsets.only(top: DashSpace.lg),
                    child: Text(
                      l10n.newsDesc,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: DashTokens.fontUi,
                        fontSize: 11.5,
                        color: t.textTertiary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(NewsPost post, {required bool archived}) {
    final l10n = AppLocalizations.of(context);
    final cover = post.cover;
    return NewsCard(
      post: post,
      text: post.textFor(Localizations.localeOf(context).toLanguageTag()),
      dateText: ref.watch(unitsSettingsProvider).formatDate(post.publishedAt),
      strings: newsStringsOf(l10n),
      unread: !archived && !ref.watch(newsReadProvider).contains(post.id),
      loadThumbnail: cover == null
          ? null
          : () async {
              // Off means no request: not before the client is made, and not
              // after, when the switch may have been turned meanwhile.
              if (!ref.read(newsEnabledProvider)) {
                throw StateError('news is off');
              }
              final client = await ref.read(newsClientProvider.future);
              if (!ref.read(newsEnabledProvider)) {
                throw StateError('news is off');
              }
              return client.fetchFile(post, cover.file);
            },
      onTap: () {
        unawaited(ref.read(newsReadProvider.notifier).markRead([post.id]));
        unawaited(context.push(newsPostPath(post.id)));
      },
    );
  }
}

/// The app's own entry, pinned above the posts. There is nothing to expand.
class _AppUpdateCard extends ConsumerWidget {
  const _AppUpdateCard(this.update);

  final AppUpdate update;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final t = DashTokens.of(context);
    final updates = ref.read(appUpdateProvider.notifier);
    final (title, body, action) = switch (update.play.phase) {
      PlayUpdatePhase.ready => (
        l10n.appUpdateReady,
        null,
        TextButton(
          onPressed: updates.install,
          child: Text(l10n.appUpdateRestart),
        ).tagged('news.app_update_restart'),
      ),
      PlayUpdatePhase.downloading => (
        l10n.appUpdateTitle,
        l10n.appUpdateDownloading,
        null,
      ),
      _ => (
        l10n.appUpdateTitle,
        l10n.appUpdateBody,
        TextButton(
          onPressed: () => unawaited(updates.download()),
          child: Text(l10n.appUpdateButton),
        ).tagged('news.app_update_download'),
      ),
    };
    TextStyle style(double size, FontWeight weight, Color color) => TextStyle(
      fontFamily: DashTokens.fontUi,
      fontSize: size,
      fontWeight: weight,
      color: color,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: DashSpace.xs),
      child: logTag(
        'news.app_update',
        // The ripple needs a Material below the card's opaque fill: Ink paints
        // the fill onto it, so the splash lands on top of the fill.
        Material(
          color: Colors.transparent,
          child: Ink(
            decoration: t.cardBox,
            child: InkWell(
              borderRadius: BorderRadius.circular(DashRadius.xl),
              onTap: update.unread ? updates.markRead : null,
              child: Padding(
                padding: const EdgeInsets.all(DashSpace.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.smartphone,
                          size: DashIcon.sm,
                          color: t.accentInk,
                        ),
                        const SizedBox(width: DashSpace.sm),
                        Expanded(
                          child: Text(
                            title,
                            style: style(15, FontWeight.w700, t.textPrimary),
                          ),
                        ),
                        if (update.unread) ...[
                          const SizedBox(width: DashSpace.sm),
                          DashPill(
                            label: l10n.newsNew,
                            accent: t.accent,
                            accentInk: t.accentInk,
                            dense: true,
                          ),
                        ],
                      ],
                    ),
                    if (body != null) ...[
                      const SizedBox(height: DashSpace.xs),
                      Text(
                        body,
                        style: style(13, FontWeight.w400, t.textSecondary),
                      ),
                    ],
                    if (action != null)
                      Align(alignment: Alignment.centerLeft, child: action),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The one line the inbox keeps for the channel the user switched off, with the
/// way back.
class _NewsOffNote extends ConsumerWidget {
  const _NewsOffNote();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final t = DashTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: DashSpace.lg),
      child: Column(
        children: [
          Text(
            l10n.newsOffNote,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: DashTokens.fontUi,
              fontSize: 13,
              color: t.textTertiary,
            ),
          ),
          TextButton(
            onPressed: () =>
                unawaited(ref.read(newsEnabledProvider.notifier).set(true)),
            child: Text(l10n.newsTurnOn),
          ).tagged('news.turn_on'),
        ],
      ),
    );
  }
}

/// What the screens say of a post that is not in the feed (any more): a link
/// from an older feed, or the channel switched off while the screen was open.
class _Gone extends StatelessWidget {
  const _Gone();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = DashTokens.of(context);
    return DashBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: dashAppBar(context, title: l10n.newsTitle),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(DashSpace.xl),
            child: Text(
              l10n.newsPostGone,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: DashTokens.fontUi,
                fontSize: 14,
                color: t.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A post of the feed as its own screen.
class NewsPostScreen extends ConsumerWidget {
  const NewsPostScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = _postOf(ref, id);
    // Before the client is asked for: a post that is not there (the channel is
    // off, or it is a demo) must not cost a client.
    if (post == null) return const _Gone();
    final client = ref.watch(newsClientProvider).value;
    if (client == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return NewsPostPage(
      client: client,
      post: post,
      languageTag: Localizations.localeOf(context).toLanguageTag(),
      dateText: ref.watch(unitsSettingsProvider).formatDate(post.publishedAt),
      strings: newsStringsOf(AppLocalizations.of(context)),
      linkHosts: newsLinkHosts,
      onOpenLink: _openLink,
      onPlayVideo: (file) => context.push(newsVideoPath(post.id, file.path)),
    );
  }
}

/// A video of a post, on a screen of its own: fetched at the tap, with progress
/// and a Cancel, and played.
class NewsVideoScreen extends ConsumerWidget {
  const NewsVideoScreen({super.key, required this.id, required this.path});

  final String id;
  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = _postOf(ref, id);
    final file = post?.assets.where((f) => f.path == path).firstOrNull;
    if (post == null || file == null) return const _Gone();
    final client = ref.watch(newsClientProvider).value;
    final cache = ref.watch(newsVideoCacheProvider).value;
    if (client == null || cache == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return NewsVideoPage(
      client: client,
      post: post,
      file: file,
      cacheDir: cache,
      strings: newsStringsOf(AppLocalizations.of(context)),
      title: post
          .textFor(Localizations.localeOf(context).toLanguageTag())
          .title,
    );
  }
}
