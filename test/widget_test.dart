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
  int picks = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    picks++;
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

  testWidgets('an imported CA is listed, refused over http and removable', (
    tester,
  ) async {
    FilePicker.platform = _CaPicker();
    final l10n = await openSetup(tester);
    await tester.ensureVisible(find.text(l10n.certificateImport));
    await tester.tap(find.text(l10n.certificateImport));
    await tester.pumpAndSettle();
    expect(find.text(l10n.customCaTrusted('root.pem')), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'http://example.test');
    await tester.enterText(find.byType(TextField).last, 'test');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text(l10n.customCaHttps), findsOneWidget);
    // The same refusal again must be a new state, or nothing scrolls to it.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TextField).first),
    );
    final refused = container.read(setupControllerProvider);
    await tester.showKeyboard(find.byType(TextField).last);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(container.read(setupControllerProvider), isNot(same(refused)));

    await tester.ensureVisible(find.byTooltip(l10n.customCaRemove));
    await tester.tap(find.byTooltip(l10n.customCaRemove));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.certificateRemoveConfirm));
    await tester.pumpAndSettle();
    expect(find.text(l10n.customCaTrusted('root.pem')), findsNothing);
  });

  testWidgets('a double tap opens the picker once', (tester) async {
    final picker = _CaPicker();
    FilePicker.platform = picker;
    final l10n = await openSetup(tester);
    final button = find.ancestor(
      of: find.text(l10n.certificateImport),
      matching: find.byWidgetPredicate((widget) => widget is TextButton),
    );

    // Both presses before a frame has disabled the button.
    final press = tester.widget<TextButton>(button).onPressed!;
    press();
    press();
    await tester.pumpAndSettle();

    expect(picker.picks, 1);
  });
}
