import 'dart:io';

import 'package:app_news_core/app_news_core.dart';
import 'package:app_news_ui/app_news_ui.dart';
import 'package:clock/clock.dart';
import 'package:path_provider/path_provider.dart';

import 'news_config.dart';
import 'news_keys.dart';

/// The one place the feed client is put together. The state file sits in the
/// application support directory and not in a cache: it holds the last feed that
/// was accepted, which the system must not empty to make room.
Future<NewsClient> openNewsClient() async {
  final dir = await getApplicationSupportDirectory();
  return NewsClient(
    appId: newsAppId,
    keys: newsTrustedKeys,
    bases: [newsBase],
    transport: DioNewsTransport(userAgent: newsUserAgent).call,
    store: FileNewsStateStore(File('${dir.path}/news_state.json')),
    now: () => clock.now(),
  );
}
