import 'dart:async';

import 'package:app_update/app_update.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers.dart';

/// The Google Play update the inbox offers beside the DoYouHost posts. It never
/// touches the news host, so the news switch does not govern it. `unread` is kept
/// on the phone, per version.
typedef AppUpdate = ({PlayUpdateState play, bool unread});

extension AppUpdateOffer on AppUpdate {
  bool get offered => play.phase != PlayUpdatePhase.none;
}

final appUpdateProvider = NotifierProvider<AppUpdateNotifier, AppUpdate>(
  AppUpdateNotifier.new,
);

class AppUpdateNotifier extends Notifier<AppUpdate> {
  late PlayUpdate _play;

  @override
  AppUpdate build() {
    final play = _play = PlayUpdate();
    play.addListener(() => state = _snapshot(play.value));
    // Asked again on every resume: that is how a download finished in the
    // background, or by an earlier process, is found.
    final lifecycle = AppLifecycleListener(
      onResume: () => unawaited(play.check()),
    );
    ref.onDispose(() {
      lifecycle.dispose();
      play.dispose();
    });
    unawaited(play.check());
    return _snapshot(play.value);
  }

  // Preferences are read only once there is an offer, which only a Play install
  // ever has.
  AppUpdate _snapshot(PlayUpdateState play) => (
    play: play,
    unread:
        play.phase != PlayUpdatePhase.none &&
        ref.read(settingsRepositoryProvider).loadAppUpdateSeen() !=
            play.versionCode,
  );

  void markRead() {
    final code = state.play.versionCode;
    if (!state.unread || code == null) return;
    unawaited(ref.read(settingsRepositoryProvider).saveAppUpdateSeen(code));
    state = (play: state.play, unread: false);
  }

  Future<void> download() {
    markRead();
    return _play.download();
  }

  void install() {
    markRead();
    _play.install();
  }
}
