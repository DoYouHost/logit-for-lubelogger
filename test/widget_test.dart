import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/features/bug_report/report_wiring.dart';
import 'package:lubelogger_mobile/features/setup/providers.dart';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lubelogger_mobile/app.dart';
import 'package:lubelogger_mobile/l10n/app_localizations.dart';
import 'package:lubelogger_mobile/providers.dart';

class _CaPicker extends Fake
    with MockPlatformInterfaceMixin
    implements FilePicker {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    final bytes = File('test/fixtures/private_ca/ca.pem').readAsBytesSync();
    return Future<FilePickerResult?>.value(
      FilePickerResult([
        PlatformFile(name: 'root.pem', size: bytes.length, bytes: bytes),
      ]),
    );
  }
}

void main() {
  Future<AppLocalizations> openSetup(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          reportBindingsOverride,
        ],
        child: const LubeLoggerApp(),
      ),
    );
    await tester.pumpAndSettle();

    return AppLocalizations.delegate.load(const Locale('en'));
  }

  testWidgets('shows the login screen when unconfigured', (tester) async {
    final l10n = await openSetup(tester);
    expect(find.text(l10n.connectToServer), findsWidgets);
    expect(find.text(l10n.serverAddressLabel), findsOneWidget);
    expect(find.text(l10n.connect), findsOneWidget);
  });

  testWidgets(
    'private CA requires a file for both keyboard and button submission',
    (tester) async {
      FilePicker.platform = _CaPicker();
      final l10n = await openSetup(tester);
      final connect = find.widgetWithText(FilledButton, l10n.connect);
      await tester.ensureVisible(find.text(l10n.customCaUse));
      await tester.tap(find.text(l10n.customCaUse));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(connect).onPressed, isNull);
      await tester.showKeyboard(find.byType(TextField).last);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text(l10n.errMissingUrl), findsNothing);

      await tester.ensureVisible(find.text(l10n.customCaSelect));
      await tester.tap(find.text(l10n.customCaSelect));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(connect).onPressed, isNotNull);
      await tester.enterText(
        find.byType(TextField).first,
        'http://example.test',
      );
      await tester.enterText(find.byType(TextField).last, 'test');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text(l10n.customCaHttps), findsOneWidget);
      // The same refusal again must be a new state, or nothing scrolls to it.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SwitchListTile)),
      );
      final refused = container.read(setupControllerProvider);
      await tester.showKeyboard(find.byType(TextField).last);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(container.read(setupControllerProvider), isNot(same(refused)));
      await tester.ensureVisible(find.text(l10n.tryDemo));
      await tester.tap(find.text(l10n.tryDemo));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );
    },
  );
}
