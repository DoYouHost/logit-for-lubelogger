import 'dart:async';

import 'package:app_test_kit/app_test_kit.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lubelogger_mobile/core/models/note_record.dart';
import 'package:lubelogger_mobile/data/vehicles_repository.dart';
import 'package:lubelogger_mobile/features/vehicle/forms/add_note_form.dart';
import 'package:lubelogger_mobile/l10n/app_localizations.dart';
import 'package:lubelogger_mobile/l10n/app_localizations_en.dart';
import 'package:lubelogger_mobile/providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers the delete only when the test says so.
class _HeldRepository extends VehiclesRepository {
  _HeldRepository() : super(Dio());

  final answer = Completer<void>();

  @override
  Future<void> deleteNote(int id) => answer.future;
}

void main() {
  final en = AppLocalizationsEn();

  late _HeldRepository repo;
  late int noteReads;

  /// A page over `home`, with the note form open over it and its delete sent.
  Future<void> pumpDeleting(WidgetTester tester) async {
    usePhoneWindow(tester);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    repo = _HeldRepository();
    noteReads = 0;
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          vehiclesRepositoryProvider.overrideWithValue(repo),
          notesProvider.overrideWith((ref, vehicleId) async {
            noteReads++;
            return const [];
          }),
          extraFieldTemplatesProvider.overrideWith((ref) async => null),
        ],
        child: MaterialApp(
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Text('home'),
        ),
      ),
    );
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: Consumer(
                // Watches the list, as the notes tab under the form does.
                builder: (context, ref, _) {
                  ref.watch(notesProvider(1));
                  return TextButton(
                    onPressed: () => showAddNoteForm(
                      context,
                      1,
                      existing: NoteRecord.fromJson(const {
                        'id': 7,
                        'description': 'n',
                        'noteText': 'x',
                      }),
                    ),
                    child: const Text('page'),
                  );
                },
              ),
            ),
          ),
        );
    await tester.pumpAndSettle();
    await tester.tap(find.text('page'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, en.actionDelete));
    // Not pumpAndSettle: the submit button now spins until the answer.
    await settle(tester);
  }

  testWidgets('a delete answered while the form slides away leaves the page', (
    tester,
  ) async {
    await pumpDeleting(tester);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(byLogId('form.submit'), findsOneWidget);
    repo.answer.complete();
    await tester.pumpAndSettle();

    expect(byLogId('form.submit'), findsNothing);
    expect(find.text('page'), findsOneWidget);
    expect(find.text(en.recordDeleted), findsOneWidget);
  });

  testWidgets('a delete that lands after the user left is said and shown', (
    tester,
  ) async {
    await pumpDeleting(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(byLogId('form.submit'), findsNothing);
    final readsBefore = noteReads;
    repo.answer.complete();
    await tester.pumpAndSettle();

    expect(find.text(en.recordDeleted), findsOneWidget);
    expect(find.text('page'), findsOneWidget);
    expect(noteReads, readsBefore + 1);
  });

  for (final (moment, wait) in [
    ('after the form is gone', const Duration(seconds: 1)),
    ('while the form slides away', const Duration(milliseconds: 50)),
  ]) {
    testWidgets('a delete refused $moment is said', (tester) async {
      await pumpDeleting(tester);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(wait);
      repo.answer.completeError(StateError('refused'));
      await tester.pumpAndSettle();

      expect(
        find.widgetWithText(SnackBar, en.recordDeleteError),
        findsOneWidget,
      );
      expect(find.text('page'), findsOneWidget);
    });
  }

  testWidgets('a delete refused in the open form is said only there', (
    tester,
  ) async {
    await pumpDeleting(tester);
    repo.answer.completeError(StateError('refused'));
    await tester.pumpAndSettle();

    expect(find.text(en.recordDeleteError), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(byLogId('form.submit'), findsOneWidget);
  });
}
