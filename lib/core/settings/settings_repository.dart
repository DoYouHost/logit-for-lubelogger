import 'dart:convert';

import 'package:app_diagnostics/app_diagnostics.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../format/chart_range.dart';
import '../models/dashboard_chart.dart';
import '../format/fuel_entry_mode.dart';
import '../models/vehicle_tab.dart';
import 'server_profile.dart';
import 'units_settings.dart';

/// Persists the server profile and display preferences in SharedPreferences.
/// The URL is not a secret — [CredentialsStore] holds the API key.
class SettingsRepository {
  SettingsRepository(this._prefs);

  static const _profileKey = 'server_profile';
  static const _unitsKey = 'units_settings';
  static const _visibleTabsKey = 'visible_tabs';
  static const _tabOrderKey = 'tab_order';
  static const _chartOrderKey = 'dashboard_chart_order';
  static const _dragHintShownKey = 'dashboard_reorder_hint_shown';
  static const _remindersEnabledKey = 'reminder_notifications_enabled';
  static const _backgroundRefreshKey = 'background_refresh_enabled';
  static const _chartRangeKey = 'chart_default_range';
  static const _fuelEntryModeKey = 'fuel_entry_mode';
  static const _hideSoldKey = 'hide_sold_vehicles';
  static const _closeAfterShortcutKey = 'close_after_shortcut';
  static const _defaultVehicleKey = 'default_vehicle_id';
  static const _usageStatsKey = 'usage_stats';
  static const _newsEnabledKey = 'news_enabled';
  static const _newsReadKey = 'news_read_ids';
  static const _appUpdateSeenKey = 'app_update_seen_version';

  final SharedPreferences _prefs;

  ServerProfile? loadProfile() {
    final raw = _prefs.getString(_profileKey);
    if (raw == null) return null;
    try {
      return ServerProfile.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      // Treat a corrupted entry as no profile — the user goes through setup
      // again instead of the app crashing on launch.
      return null;
    }
  }

  Future<void> saveProfile(ServerProfile profile) {
    // Not the URL — that is the user's private host, and the session header
    // already carries its shape. What matters here is that the server the log
    // describes changed halfway through.
    _logChange('profile', profile.isDemo ? 'demo' : 'saved');
    return _prefs.setString(_profileKey, jsonEncode(profile.toJson()));
  }

  Future<void> clearProfile() {
    _logChange('profile', 'cleared');
    return _prefs.remove(_profileKey);
  }

  UnitsSettings loadUnits() {
    final raw = _prefs.getString(_unitsKey);
    if (raw == null) return const UnitsSettings();
    try {
      return UnitsSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return const UnitsSettings();
    }
  }

  Future<void> saveUnits(UnitsSettings units) {
    _logChange('units', _unitFacts(units));
    return _prefs.setString(_unitsKey, jsonEncode(units.toJson()));
  }

  /// The record tabs the user wants visible. Absent (never set) defaults to all
  /// tabs; unknown persisted ids are dropped so removing a tab type can't break
  /// loading.
  Set<VehicleTab> loadVisibleTabs() {
    final names = _prefs.getStringList(_visibleTabsKey);
    if (names == null) return VehicleTab.values.toSet();
    return {for (final n in names) ?VehicleTab.byName(n)};
  }

  Future<void> saveVisibleTabs(Set<VehicleTab> tabs) {
    _logChange('tabs_visible', _hiddenTabs(tabs));
    return _prefs.setStringList(_visibleTabsKey, [
      for (final t in tabs) t.name,
    ]);
  }

  /// The order record tabs appear in — on the vehicle screen (after the always-
  /// first Dashboard) and in the FAB add sheet. A full permutation of
  /// [VehicleTab.values]; visibility is tracked separately by [loadVisibleTabs].
  /// Absent (never set) defaults to enum order; unknown persisted ids are
  /// dropped, and any tab missing from the stored order (e.g. one added in a
  /// newer app version) is appended so it can never disappear.
  List<VehicleTab> loadTabOrder() =>
      _loadOrder(_tabOrderKey, VehicleTab.values);

  /// The stored permutation of [values]: unknown names and repeats are dropped,
  /// values missing from the store are appended.
  List<T> _loadOrder<T extends Enum>(String key, List<T> values) {
    final byName = values.asNameMap();
    return {
      for (final n in _prefs.getStringList(key) ?? const <String>[]) ?byName[n],
      ...values,
    }.toList();
  }

  Future<void> saveTabOrder(List<VehicleTab> order) {
    _logChange('tab_order', [for (final t in order) t.name]);
    return _prefs.setStringList(_tabOrderKey, [for (final t in order) t.name]);
  }

  /// The order of the dashboard cards, with the same rules as [loadTabOrder].
  List<DashboardChart> loadChartOrder() =>
      _loadOrder(_chartOrderKey, DashboardChart.values);

  Future<void> saveChartOrder(List<DashboardChart> order) {
    final names = [for (final c in order) c.name];
    _logChange('chart_order', names);
    return _prefs.setStringList(_chartOrderKey, names);
  }

  /// Whether the one-time animation showing that dashboard cards can be dragged
  /// has played.
  bool loadDragHintShown() => _prefs.getBool(_dragHintShownKey) ?? false;

  Future<void> saveDragHintShown() => _prefs.setBool(_dragHintShownKey, true);

  /// Whether the background check may post past-due reminder notifications.
  /// Opt-in (defaults off) since it needs the Android 13+ notification
  /// permission. Also read by the WorkManager background isolate.
  bool loadRemindersEnabled() => _prefs.getBool(_remindersEnabledKey) ?? false;

  Future<void> saveRemindersEnabled(bool enabled) {
    _logChange('reminders', enabled);
    return _prefs.setBool(_remindersEnabledKey, enabled);
  }

  /// Whether the background pass may refresh stored data, so the app opens onto
  /// something current instead of a spinner. Defaults on — unlike the reminder
  /// check it needs no permission — but it is the app's only unprompted network
  /// use, which is reason enough for a switch. Also read by the background
  /// isolate. Queued writes are delivered either way.
  bool loadBackgroundRefreshEnabled() =>
      _prefs.getBool(_backgroundRefreshKey) ?? true;

  Future<void> saveBackgroundRefreshEnabled(bool enabled) {
    _logChange('background_refresh', enabled);
    return _prefs.setBool(_backgroundRefreshKey, enabled);
  }

  /// The range dashboard charts open on. Three months unless the user chose
  /// otherwise; an unknown stored name falls back to that too.
  ChartRangePreset loadChartDefaultRange() =>
      ChartRangePreset.byName(_prefs.getString(_chartRangeKey) ?? '') ??
      ChartRangePreset.threeMonths;

  Future<void> saveChartDefaultRange(ChartRangePreset preset) {
    _logChange('chart_range', preset.name);
    return _prefs.setString(_chartRangeKey, preset.name);
  }

  /// The pair a new fuel record opens with. Cost and fuel (price calculated),
  /// the form's only pair before price existed, until the user picks another;
  /// an unknown stored name falls back to that too.
  FuelEntryMode loadFuelEntryMode() =>
      FuelEntryMode.byName(_prefs.getString(_fuelEntryModeKey) ?? '') ??
      FuelEntryMode.costAndFuel;

  Future<void> saveFuelEntryMode(FuelEntryMode mode) {
    _logChange('fuel_entry_mode', mode.name);
    return _prefs.setString(_fuelEntryModeKey, mode.name);
  }

  /// Whether the garage hides vehicles that have a sold date. On by default, as
  /// in LubeLogger's web app; the server's own setting is not readable over the API.
  bool loadHideSoldVehicles() => _prefs.getBool(_hideSoldKey) ?? true;

  Future<void> saveHideSoldVehicles(bool hide) {
    _logChange('hide_sold', hide);
    return _prefs.setBool(_hideSoldKey, hide);
  }

  /// Whether the app closes once a record started from a launcher shortcut is
  /// saved. Off by default: closing is a choice, not what the app always did.
  bool loadCloseAfterShortcut() =>
      _prefs.getBool(_closeAfterShortcutKey) ?? false;

  Future<void> saveCloseAfterShortcut(bool close) {
    _logChange('close_after_shortcut', close);
    return _prefs.setBool(_closeAfterShortcutKey, close);
  }

  /// The vehicle the garage stars and the Add fuel shortcut opens, or null.
  /// Kept on this phone: the server has no such notion.
  int? loadDefaultVehicleId() => _prefs.getInt(_defaultVehicleKey);

  Future<void> saveDefaultVehicleId(int? id) {
    _logChange('default_vehicle', id != null);
    return id == null
        ? _prefs.remove(_defaultVehicleKey)
        : _prefs.setInt(_defaultVehicleKey, id);
  }

  /// The usage-statistics consent and the days not yet sent, as the one JSON
  /// string `app_usage` keeps. Absent until the user is asked.
  String? loadUsageStats() => _prefs.getString(_usageStatsKey);

  Future<void> saveUsageStats(String json) =>
      _prefs.setString(_usageStatsKey, json);

  /// Whether the app may ask the DoYouHost news host for its feed. On by default,
  /// as in bambuddy-mobile; off means no request to that host at all.
  bool loadNewsEnabled() => _prefs.getBool(_newsEnabledKey) ?? true;

  Future<void> saveNewsEnabled(bool on) {
    _logChange('news_enabled', on);
    return _prefs.setBool(_newsEnabledKey, on);
  }

  /// The ids of the news posts the user has opened.
  Set<String> loadNewsRead() => {
    ..._prefs.getStringList(_newsReadKey) ?? const <String>[],
  };

  Future<void> saveNewsRead(Set<String> ids) =>
      _prefs.setStringList(_newsReadKey, ids.toList()..sort());

  /// The Google Play `versionCode` whose update entry was last marked read.
  int? loadAppUpdateSeen() => _prefs.getInt(_appUpdateSeenKey);

  Future<void> saveAppUpdateSeen(int versionCode) =>
      _prefs.setInt(_appUpdateSeenKey, versionCode);

  /// The diagnostic recording in progress, over the preferences key both
  /// applications shipped. Written by the UI isolate and read by the
  /// WorkManager one, which is how a recording started in the app reaches an
  /// isolate that shares no Dart state with it.
  ///
  /// A leftover id at startup means the app died mid-recording; the bug-report
  /// controller clears it and offers the salvaged files.
  DiagnosticsSessionStore get diagnosticsSessions =>
      SharedPreferencesSessionStore(_prefs);

  String? loadDiagnosticsSession() => diagnosticsSessions.loadSession();

  Future<void> saveDiagnosticsSession(String? session) =>
      diagnosticsSessions.saveSession(session);

  /// Every preference that changes what the user sees, for the top of a bug
  /// report.
  ///
  /// This app displays other people's numbers, and almost all of how it displays
  /// them is decided here: whether the server's `148230` is kilometres or miles,
  /// which symbol goes next to a cost, and in which order a date's fields are
  /// printed. Without this snapshot, "the odometer is wrong" and "the date is
  /// wrong" both begin with a round of questions whose answers were on the phone
  /// all along.
  ///
  /// None of it is personal: the values are this app's own enum names.
  Map<String, Object?> diagnosticsSnapshot() {
    final hidden = _hiddenTabs(loadVisibleTabs());
    final order = [for (final t in loadTabOrder()) t.name];
    final defaultOrder = [for (final t in VehicleTab.values) t.name];
    final charts = loadChartOrder();
    return {
      'units': _unitFacts(loadUnits()),
      if (hidden.isNotEmpty) 'tabs_hidden': hidden,
      // Only when the user moved something: the default permutation is twelve
      // names that say nothing, printed at the top of every report.
      if (!_sameOrder(order, defaultOrder)) 'tab_order': order,
      if (!_sameOrder(
        [for (final c in charts) c.name],
        [for (final c in DashboardChart.values) c.name],
      ))
        'chart_order': [for (final c in charts) c.name],
      'reminders': loadRemindersEnabled(),
      'chart_range': loadChartDefaultRange().name,
    };
  }

  /// The units settings, plus the date pattern they add up to. The pattern is
  /// derived rather than stored, and it is the field a reader actually wants:
  /// `dd/MM/yyyy` next to a date the server sent as `01/15/2024` is the whole
  /// diagnosis.
  static Map<String, Object?> _unitFacts(UnitsSettings units) => {
    'base': units.base.name,
    'currency': units.currency.name,
    'distance': units.distance.name,
    'economy': units.economy.name,
    'date_fmt': units.dateOrder.pattern.join(units.dateSeparator.value),
  };

  /// Hidden rather than visible: the default is that nothing is hidden, so this
  /// is empty in the common case and names exactly what the user turned off.
  static List<String> _hiddenTabs(Set<VehicleTab> visible) => [
    for (final t in VehicleTab.values)
      if (!visible.contains(t)) t.name,
  ];

  static bool _sameOrder(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// One preference changed while a recording was running.
  ///
  /// Here rather than in the notifiers that call it, because this class is the
  /// single door every preference goes through — a setting added later is logged
  /// by the same line that persists it, and cannot be forgotten separately.
  static void _logChange(String name, Object? value) => DiagnosticRecorder
      .active
      ?.add(LogSource.app, 'setting', fields: {'name': name, 'value': value});
}
