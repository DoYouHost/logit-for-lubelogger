import 'dart:convert';

import 'package:app_usage/app_usage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/app.dart';
import 'package:lubelogger_mobile/core/usage/usage_bindings.dart';
import 'package:lubelogger_mobile/features/bug_report/report_wiring.dart';
import 'package:app_usage_ui/app_usage_ui.dart';
import 'package:app_usage_ui/l10n/usage_localizations_en.dart';
import 'package:lubelogger_mobile/providers.dart';
import 'package:lubelogger_mobile/router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'usage_fakes.dart';

final en = UsageLocalizationsEn();

/// The question, the switch and the page that says what is sent.
void main() {
  late FakeUsageStorage storage;
  late UsageReporter reporter;

  setUp(() async {
    storage = FakeUsageStorage();
    reporter = UsageReporter(storage: storage, transport: FakeUsageTransport());
    await reporter.load();
  });

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    bool available = true,
    String baseUrl = 'https://lube.invalid',
  }) async {
    SharedPreferences.setMockInitialValues({
      'server_profile': jsonEncode({'baseUrl': baseUrl}),
    });
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        reportBindingsOverride,
        usageReporterProvider.overrideWithValue(reporter),
        usageBindingsOverride,
        usageAvailableProvider.overrideWithValue(available),
        garageProvider.overrideWith((ref) async => const []),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const LubeLoggerApp(),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  /// The tap probe holds a semantics handle until the controller is disposed,
  /// and a test may not end with one open.
  Future<void> close(WidgetTester tester, ProviderContainer c) async {
    await tester.pumpWidget(const SizedBox.shrink());
    c.dispose();
  }

  group('the question', () {
    testWidgets('is asked once, on the garage, and agreeing records it', (
      tester,
    ) async {
      final c = await pump(tester);
      expect(find.text(en.usagePromptTitle), findsOneWidget);

      await tester.tap(find.text(en.usagePromptAllow));
      await tester.pumpAndSettle();

      expect(find.text(en.usagePromptTitle), findsNothing);
      expect(reporter.consent, UsageConsent.granted);
      expect(c.read(usageControllerProvider), UsageConsent.granted);
      await close(tester, c);
    });

    testWidgets('declining is an answer, and it is not asked again', (
      tester,
    ) async {
      final c = await pump(tester);
      await tester.tap(find.text(en.usagePromptDecline));
      await tester.pumpAndSettle();
      expect(reporter.consent, UsageConsent.denied);
      await close(tester, c);

      final again = await pump(tester);
      expect(find.text(en.usagePromptTitle), findsNothing);
      await close(tester, again);
    });

    testWidgets('neither the barrier nor back answers it', (tester) async {
      final c = await pump(tester);

      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text(en.usagePromptTitle), findsOneWidget);
      expect(reporter.consent, UsageConsent.unknown);
      await close(tester, c);
    });

    testWidgets('reading the details does not cost the question', (
      tester,
    ) async {
      final c = await pump(tester);

      await tester.tap(find.text(en.usagePromptDetails));
      await tester.pumpAndSettle();
      expect(find.text(en.usageDetailsTitle), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text(en.usagePromptTitle), findsOneWidget);
      expect(reporter.consent, UsageConsent.unknown);
      await close(tester, c);
    });

    testWidgets('leaving the garage under the question closes it, quietly', (
      tester,
    ) async {
      final c = await pump(tester);
      expect(find.text(en.usagePromptTitle), findsOneWidget);

      // A notification tap or a shortcut leads away from the garage; the dialog
      // goes with the page it was opened over, and that is not an answer.
      c.read(routerProvider).go('/settings');
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text(en.usagePromptTitle), findsNothing);
      expect(reporter.consent, UsageConsent.unknown);
      await close(tester, c);
    });

    testWidgets('a second garage over the first does not stack a question', (
      tester,
    ) async {
      final c = await pump(tester);
      expect(find.text(en.usagePromptTitle), findsOneWidget);

      c.read(routerProvider).push('/');
      await tester.pumpAndSettle();

      // The first dialog is under the second garage, so it is off stage; a
      // second question would be another dialog in the tree.
      expect(
        find.text(en.usagePromptTitle, skipOffstage: false),
        findsOneWidget,
      );
      await close(tester, c);
    });

    testWidgets('a build that cannot send never asks', (tester) async {
      final c = await pump(tester, available: false);

      expect(find.text(en.usagePromptTitle), findsNothing);
      await close(tester, c);
    });

    testWidgets('a demo waits for the first real server', (tester) async {
      final c = await pump(tester, baseUrl: 'https://demo.lubelogger.app');

      expect(find.text(en.usagePromptTitle), findsNothing);
      await close(tester, c);
    });
  });

  group('settings', () {
    Future<ProviderContainer> openSettings(
      WidgetTester tester, {
      bool available = true,
    }) async {
      await reporter.setConsent(UsageConsent.granted);
      final c = await pump(tester, available: available);
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      return c;
    }

    testWidgets('the switch shows the answer and changes it', (tester) async {
      final c = await openSettings(tester);
      final row = find.text(en.usageSwitchTitle);
      await tester.scrollUntilVisible(
        row,
        300,
        scrollable: find.byType(Scrollable).first,
      );

      Switch usageSwitch() => tester.widget<Switch>(
        find.descendant(
          of: find.ancestor(of: row, matching: find.byType(InkWell)).first,
          matching: find.byType(Switch),
        ),
      );
      expect(usageSwitch().value, isTrue);

      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();

      expect(reporter.consent, UsageConsent.denied);
      expect(usageSwitch().value, isFalse);
      await close(tester, c);
    });

    testWidgets('the details open from the settings', (tester) async {
      final c = await openSettings(tester);
      final row = find.text(en.usageDetailsTitle);
      await tester.scrollUntilVisible(
        row,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();

      expect(find.text(en.usageSentScreens), findsOneWidget);
      await close(tester, c);
    });

    testWidgets('a build that cannot send does not offer the switch', (
      tester,
    ) async {
      final c = await openSettings(tester, available: false);

      expect(find.text(en.usageSectionTitle), findsNothing);
      await close(tester, c);
    });
  });

  group('the details', () {
    test('every example line is something the ledger would accept', () {
      final c = ProviderContainer(overrides: [usageBindingsOverride]);
      addTearDown(c.dispose);
      for (final id in c.read(usageBindingsProvider).exampleIds) {
        expect(UsageLedger.isValidId(id), isTrue, reason: id);
      }
    });
  });
}
