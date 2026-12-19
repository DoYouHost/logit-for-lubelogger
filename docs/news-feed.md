# DoYouHost news: the app's own announcements

Announcements about the app itself, read from `news.doyouhost.dev`. **Read this before
touching `lib/features/news/`, `lib/core/news/`, the news icon of the garage or the news
paragraphs of the privacy policy.** The shared code is `app_news_core` (the trust:
signatures, targeting, fetching) and `app_news_ui` (transport, state file, HTML cleaning,
cards, post and video screens) in `DoYouHost/app-shared`, the same one bambuddy-mobile
uses; the publisher is `DoYouHost/news-publisher` (private). This page is what is specific
to this app.

## What the user sees

- **Where**: a megaphone icon on the garage's app bar opens the inbox (`/news`); it carries a
  dot while a post or an app update is unread. There is **no Settings section**: the switch lives in the
  inbox's overflow menu. Nothing is raised: no notification, ever, and no badge on the
  launcher.
- **The inbox** ([news_screens.dart](../lib/features/news/news_screens.dart)): the posts for
  this app version, newest first, what has run out under "Earlier". A post with a picture
  or a video's still is a card with a thumbnail, one without is the plain card. A post
  opens as its own screen (`/news/:id`), a video on another (`/news/:id/video?path=`).
- **The switch** (`newsEnabledProvider`) is **on by default**. Off means **no request to the host at all**: the feed notifier returns
  `null` before a client is built (`news_providers_test.dart` counts the clients). The inbox
  then keeps one line, "DoYouHost news is off", with a way back.
- **Demo mode has no news**: its posts would not be real ones.

## The id the publisher signs for

The feed is `https://news.doyouhost.dev/<app id>/feed.json` and its payload names the same
id, or it is refused. This app's id is `logit-for-lubelogger`, the repository's name
([news_config.dart](../lib/core/news/news_config.dart)); `news-publisher` defines no ids of
its own, only a pattern (`[a-z0-9][a-z0-9._-]{0,63}`), so the publisher's `app.json` for this
app has to say `"app": "logit-for-lubelogger"`. **No feed exists under it until the publisher
creates one** (to do later); until then the host answers 404, the client keeps the last good
feed (none) and the inbox is empty.

## How it is judged

- **Keys**: `lib/core/news/news_keys.dart` holds the publisher's main key and its spare, both
  public halves, each an Ed25519 and an ML-DSA-87 key that count only together. They are the
  publisher's, not the app's: the same file, byte for byte, as in bambuddy-mobile
  (`news_keys_test.dart` pins their ids). The spare is there from the first release on
  purpose: the app trusts only what it was built with, so a key introduced after a leak
  would reach nobody.
- **Targeting**: a post names an app version range and a window (`not_before`,
  `not_after`). `newsPostsProvider` applies them with `clock.now()`, never the real clock,
  and returns **nothing until the app version is known**, or a post for another version
  would show for a frame. An unreadable version counts as 0.0.0.
- **Unread** is local: the ids of opened posts, kept in preferences (`news_read_ids`) and
  pruned to the ids the feed still has. A post that is history (past its window, or
  flagged) is never a dot.
- **Refresh**: the stored feed is shown first and the host asked after it; again on every
  resume; the pull on the inbox forces it (`NewsClient` keeps a 15-minute floor otherwise).
  Every host is asked and the highest `serial` wins.
- **Links** go only to `newsLinkHosts`; the page has no script and loads nothing; the post
  page judges every tap.

## What leaves the phone

An HTTPS GET for a file, `User-Agent: logit-for-lubelogger` (a library's default agent is
refused by Cloudflare). No version, no device, no identifier; the host, like any server,
sees the IP address. The privacy policy and the Play Data safety row say exactly this;
change one and the other two in the same commit.

## The app update beside the posts

The inbox also pins one entry of its own: the Google Play flexible in-app update
([app_update.dart](../lib/features/news/app_update.dart), `app_update` in app-shared,
the same one bambuddy-mobile uses). It never touches the news host, so the news switch
does not govern it, and it is asked of Play, not of us. Only a Play install asks
(`installerStore`): a sideloaded build never sees it, and a local build cannot try it
(use [internal app sharing](https://developer.android.com/guide/playcore/in-app-updates/test)).
Play is asked when the garage first watches the unread count and on every resume. The
garage dot counts an unread update, per `versionCode` (`app_update_seen_version`).
No diagnostic log record is written for it, unlike bambuddy-mobile.

## Left out on purpose

- **No background check.** bambuddy-mobile refreshes hourly while its print monitor runs;
  this app has no such service, and nothing may run in the background just for a feed. The
  feed is read when the garage is on screen (the dot watches it) and on resume.
- **No system notification** for an important post.
- **The demo's own posts.**

## Not verified

The web view's navigation delegate and first load, `video_player` on a real file, and a
release build with the two plugins this brings (`webview_flutter_android`,
`video_player_android`) were not tried from this repository ([release.md](release.md)).
