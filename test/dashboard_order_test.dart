import 'dart:async';
import 'dart:convert';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/core/demo/demo_config.dart';
import 'package:lubelogger_mobile/core/format/vehicle_units.dart';
import 'package:lubelogger_mobile/core/models/vehicle_info.dart';
import 'package:lubelogger_mobile/core/settings/settings_repository.dart';
import 'package:lubelogger_mobile/core/settings/units_settings.dart';
import 'package:lubelogger_mobile/core/theme/dash_theme.dart';
import 'package:lubelogger_mobile/features/dashboard/dashboard_screen.dart';
import 'package:lubelogger_mobile/features/dashboard/widgets/dashboard_charts.dart';
import 'package:lubelogger_mobile/l10n/app_localizations.dart';
import 'package:lubelogger_mobile/l10n/app_localizations_en.dart';
import 'package:lubelogger_mobile/providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final en = AppLocalizationsEn();

const byType = DashboardChart.expensesByType;
const distance = DashboardChart.expensesDistance;
const reminders = DashboardChart.reminders;
const economy = DashboardChart.economy;

Future<SharedPreferences> prefsWith(Map<String, Object> values) {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

Future<void> pumpDashboard(
  WidgetTester tester,
  SharedPreferences prefs, {
  bool settle = true,
  double height = 1600,
  double width = 400,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // Data the cards can draw empty: never completing keeps the network out.
  Future<T> never<T>() => Completer<T>().future;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        vehicleInfoProvider.overrideWith(
          (ref, id) async => VehicleInfo.fromJson({
            'vehicleData': {'id': 1, 'year': 2020, 'make': 'M', 'model': 'X'},
          }),
        ),
        vehicleUnitsProvider.overrideWith(
          (ref, id) => const VehicleUnits(UnitsSettings()),
        ),
        currencySymbolProvider.overrideWithValue(r'$'),
        gasStatsProvider.overrideWith((ref, id) => never()),
        expenseTimelineProvider.overrideWith((ref, id) => never()),
        lastOdometerDateProvider.overrideWith((ref, id) => never()),
      ],
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: const Scaffold(body: DashboardTab(vehicleId: 1)),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    // The info future, then the hint's post-frame start.
    await tester.pump();
    await tester.pump();
  }
}

double top(WidgetTester tester, String title) =>
    tester.getTopLeft(find.text(title)).dy;

Future<void> drag(WidgetTester tester, String from, String to) async {
  final gesture = await tester.startGesture(tester.getCenter(find.text(from)));
  await tester.pump(const Duration(seconds: 1));
  await gesture.moveTo(tester.getCenter(find.text(to).last));
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  group('stored order', () {
    test('nothing stored keeps the order shipped before', () async {
      final repo = SettingsRepository(await prefsWith({}));
      expect(repo.loadChartOrder(), [byType, distance, reminders, economy]);
    });

    test('drops unknown and repeated names, appends missing ones', () async {
      final repo = SettingsRepository(
        await prefsWith({
          'dashboard_chart_order': ['economy', 'gone', 'economy'],
        }),
      );
      expect(repo.loadChartOrder(), [economy, byType, distance, reminders]);
    });

    test('a move survives a restart', () async {
      final prefs = await prefsWith({});
      ProviderContainer container() => ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      final first = container();
      await first.read(chartOrderProvider.notifier).move(economy, 0);
      first.dispose();

      final second = container();
      addTearDown(second.dispose);
      expect(second.read(chartOrderProvider), [
        economy,
        byType,
        distance,
        reminders,
      ]);
    });
  });

  testWidgets('holding a card and dropping it takes that place', (
    tester,
  ) async {
    final prefs = await prefsWith({'dashboard_reorder_hint_shown': true});
    await pumpDashboard(tester, prefs);

    await drag(tester, en.chartRemindersByUrgency, en.chartExpensesByType);

    expect(
      top(tester, en.chartRemindersByUrgency),
      lessThan(top(tester, en.chartExpensesByType)),
    );
    expect(prefs.getStringList('dashboard_chart_order'), [
      'reminders',
      'expensesByType',
      'expensesDistance',
      'economy',
    ]);
  });

  testWidgets('dropping a card on itself changes nothing', (tester) async {
    final prefs = await prefsWith({'dashboard_reorder_hint_shown': true});
    await pumpDashboard(tester, prefs);

    await drag(tester, en.chartRemindersByUrgency, en.chartRemindersByUrgency);

    expect(prefs.getStringList('dashboard_chart_order'), isNull);
  });

  testWidgets('a card held at the edge scrolls, and the scroll stops with it', (
    tester,
  ) async {
    await pumpDashboard(
      tester,
      await prefsWith({'dashboard_reorder_hint_shown': true}),
      height: 640,
    );
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;

    final gesture = await tester.startGesture(
      tester.getCenter(find.text(en.chartExpensesByType)),
    );
    await tester.pump(const Duration(seconds: 1));
    await gesture.moveTo(const Offset(200, 630));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // Far enough that the held card's own slot is well out of view.
    expect(position.pixels, position.maxScrollExtent);
    await gesture.moveTo(const Offset(200, 320));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('letting go at the edge stops the scroll there', (tester) async {
    await pumpDashboard(
      tester,
      await prefsWith({'dashboard_reorder_hint_shown': true}),
      height: 640,
    );
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;

    final gesture = await tester.startGesture(
      tester.getCenter(find.text(en.chartExpensesByType)),
    );
    await tester.pump(const Duration(seconds: 1));
    await gesture.moveTo(const Offset(200, 630));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(position.pixels, lessThan(position.maxScrollExtent));
  });

  testWidgets('leaving while the list scrolls does not throw', (tester) async {
    await pumpDashboard(
      tester,
      await prefsWith({'dashboard_reorder_hint_shown': true}),
      height: 640,
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.text(en.chartExpensesByType)),
    );
    await tester.pump(const Duration(seconds: 1));
    await gesture.moveTo(const Offset(200, 630));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await gesture.up();

    expect(tester.takeException(), isNull);
  });

  testWidgets('in two columns a card sits right under the one above it', (
    tester,
  ) async {
    final prefs = await prefsWith({'dashboard_reorder_hint_shown': true});
    await pumpDashboard(tester, prefs, width: 900);
    Rect card(DashboardChart chart) =>
        tester.getRect(find.byKey(ValueKey(chart)));

    void expectColumns(List<DashboardChart> order) {
      expect(card(order[1]).left, greaterThan(card(order[0]).right));
      for (final (above, below) in [
        (order[0], order[2]),
        (order[1], order[3]),
      ]) {
        expect(card(below).left, card(above).left);
        expect(card(below).top, card(above).bottom + DashSpace.lg);
      }
    }

    expectColumns([byType, distance, reminders, economy]);

    // Across the columns: the dragged card takes the place it is dropped on.
    await drag(tester, en.chartExpensesDistance, en.chartExpensesByType);

    expectColumns([distance, byType, reminders, economy]);
  });

  for (final width in [400.0, 900.0]) {
    testWidgets('at $width a screen reader hears the stored order', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpDashboard(
        tester,
        await prefsWith({'dashboard_reorder_hint_shown': true}),
        width: width,
        height: 2000,
      );
      final titles = [
        en.colOdometer,
        en.chartExpensesByType,
        en.chartExpensesDistance,
        en.chartRemindersByUrgency,
        en.chartFuelMileage,
      ];

      final heard = [
        for (final node in tester.semantics.simulatedAccessibilityTraversal())
          ...titles.where(node.label.contains),
      ];

      expect(heard, titles);
      handle.dispose();
    });
  }

  testWidgets('a screen reader moves a card down', (tester) async {
    final handle = tester.ensureSemantics();
    final prefs = await prefsWith({'dashboard_reorder_hint_shown': true});
    await pumpDashboard(tester, prefs);

    tester.semantics.customAction(
      find.semantics.byAction(SemanticsAction.customAction).first,
      CustomSemanticsAction(
        label: const DefaultWidgetsLocalizations().reorderItemDown,
      ),
    );
    await tester.pumpAndSettle();

    expect(prefs.getStringList('dashboard_chart_order')!.take(2), [
      'expensesDistance',
      'expensesByType',
    ]);
    handle.dispose();
  });

  testWidgets('the demo plays the hint on every visit and saves nothing', (
    tester,
  ) async {
    final prefs = await prefsWith({
      'server_profile': jsonEncode({'baseUrl': DemoConfig.baseUrl}),
    });
    for (var visit = 0; visit < 2; visit++) {
      await pumpDashboard(tester, prefs, settle: false);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(en.dashDragHint), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    }
    expect(prefs.getBool('dashboard_reorder_hint_shown'), isNull);
  });

  testWidgets('with animations off there is no hint and nothing is saved', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final prefs = await prefsWith({});
    await pumpDashboard(tester, prefs);

    await tester.tapAt(tester.getCenter(find.text(en.chartExpensesByType)));
    await tester.pumpAndSettle();

    expect(find.text(en.dashDragHint), findsNothing);
    expect(prefs.getBool('dashboard_reorder_hint_shown'), isNull);

    // Switched back on with the dashboard open: now it has its turn.
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(en.dashDragHint), findsOneWidget);
  });

  testWidgets('a move with animations off needs no hint later', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final prefs = await prefsWith({});
    await pumpDashboard(tester, prefs);

    await drag(tester, en.chartRemindersByUrgency, en.chartExpensesByType);

    expect(prefs.getBool('dashboard_reorder_hint_shown'), isTrue);
  });

  testWidgets('a card moved into first place does not replay the hint', (
    tester,
  ) async {
    await pumpDashboard(
      tester,
      await prefsWith({
        'server_profile': jsonEncode({'baseUrl': DemoConfig.baseUrl}),
      }),
    );

    await drag(tester, en.chartRemindersByUrgency, en.chartExpensesByType);
    await tester.pump(const Duration(seconds: 1));

    expect(find.text(en.dashDragHint), findsNothing);
  });

  testWidgets('the drag hint plays once', (tester) async {
    final prefs = await prefsWith({});
    await pumpDashboard(tester, prefs);
    expect(prefs.getBool('dashboard_reorder_hint_shown'), isTrue);

    await tester.pumpWidget(const SizedBox());
    await pumpDashboard(tester, prefs);
    await tester.pump(const Duration(milliseconds: 900));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('the drag hint acts out a hold and drag, then goes', (
    tester,
  ) async {
    await pumpDashboard(tester, await prefsWith({}), settle: false);
    final title = find.text(en.chartExpensesByType);
    final rest = tester.getTopLeft(title.first).dy;
    final chart = tester.element(find.byType(CategoryShareChart).first);

    // Holding: the finger is on the first card, not further down the page.
    await tester.pump(const Duration(milliseconds: 1000));
    expect(
      tester.getCenter(find.byIcon(Icons.touch_app)).dy,
      lessThan(top(tester, en.chartExpensesDistance)),
    );

    // Halfway: held, lifted and carried towards the next card.
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.text(en.dashDragHint), findsOneWidget);
    expect(tester.getTopLeft(title.last).dy, greaterThan(rest + 100));

    await tester.pumpAndSettle();
    expect(find.text(en.dashDragHint), findsNothing);
    expect(title, findsOneWidget);
    // Not rebuilt from scratch, which would drop its open tooltip.
    expect(tester.element(find.byType(CategoryShareChart)), same(chart));
  });

  testWidgets('leaving during the drag hint keeps it for next time', (
    tester,
  ) async {
    final prefs = await prefsWith({});
    await pumpDashboard(tester, prefs, settle: false);
    await tester.pump(const Duration(seconds: 1));

    await tester.pumpWidget(const SizedBox());

    expect(prefs.getBool('dashboard_reorder_hint_shown'), isNull);
  });

  testWidgets('touching anywhere on the dashboard ends the drag hint', (
    tester,
  ) async {
    final prefs = await prefsWith({});
    await pumpDashboard(tester, prefs, settle: false);
    await tester.pump(const Duration(seconds: 1));

    await tester.tapAt(tester.getCenter(find.text(en.chartExpensesDistance)));
    await tester.pump();

    expect(find.text(en.dashDragHint), findsNothing);
    expect(prefs.getBool('dashboard_reorder_hint_shown'), isTrue);
  });

  testWidgets('dragging another card during the hint does not replay it', (
    tester,
  ) async {
    await pumpDashboard(tester, await prefsWith({}), settle: false);
    await tester.pump(const Duration(milliseconds: 500));

    await drag(tester, en.chartRemindersByUrgency, en.chartExpensesByType);

    expect(find.text(en.dashDragHint), findsNothing);
  });
}
