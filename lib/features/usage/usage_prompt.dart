import 'package:app_diagnostics/app_diagnostics.dart';
import 'package:app_usage/app_usage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/dash_theme.dart';
import '../../core/usage/usage_providers.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart' show serverProfileProvider;
import 'usage_details_screen.dart';

/// Whether the user is still to be asked: a build that can send, an answer not
/// yet given, and a real server. A demo is skipped, not answered: the question
/// waits for the first real one.
bool usagePromptDue(WidgetRef ref) =>
    ref.read(usageAvailableProvider) &&
    ref.read(usageControllerProvider) == UsageConsent.unknown &&
    !(ref.read(serverProfileProvider)?.isDemo ?? false);

/// The one-time question about usage statistics, and the answer it gets.
///
/// No way out but an answer: the barrier and the back button are shut, because
/// a dismissal that counted as "no" would record a refusal nobody gave, and one
/// that counted as "later" would ask on every launch. "No, thanks" is as near as
/// the other button, so nobody is trapped. The details open *over* the dialog,
/// so reading them never costs the question.
Future<void> askForUsageStats(BuildContext context, WidgetRef ref) async {
  // Taken before the dialog: the screen that asked may be gone by the time the
  // answer comes, and its `ref` with it; the controller is app-wide.
  final controller = ref.read(usageControllerProvider.notifier);
  // One question at a time: a second garage can be mounted over the first while
  // its dialog is still up (a shortcut or a notification tap pushes `/` again).
  if (controller.asking || !usagePromptDue(ref)) return;
  controller.asking = true;
  try {
    await _ask(context, controller);
  } finally {
    controller.asking = false;
  }
}

Future<void> _ask(BuildContext context, UsageController controller) async {
  final l10n = AppLocalizations.of(context);
  final t = DashTokens.of(context);
  final answer = await showDialog<UsageConsent>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => logSurface(
      'usage_prompt',
      PopScope(
        canPop: false,
        // A `Dialog` and not an `AlertDialog`: that one wraps its content in an
        // `IntrinsicWidth`, which the button pair's measuring cannot answer.
        child: Dialog(
          child: SingleChildScrollView(
            // A large system font can make the text taller than the screen.
            padding: const EdgeInsets.all(DashSpace.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.usagePromptTitle,
                  style: Theme.of(dialogContext).textTheme.headlineSmall,
                ),
                const SizedBox(height: DashSpace.md),
                Text(l10n.usagePromptBody),
                const SizedBox(height: DashSpace.md),
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const UsageDetailsScreen(),
                    ),
                  ),
                  child: Text(l10n.usagePromptDetails),
                ).tagged('usage_prompt.details'),
                const SizedBox(height: DashSpace.lg),
                ButtonPair(
                  primaryLabel: l10n.usagePromptDecline,
                  secondaryLabel: l10n.usagePromptAllow,
                  primaryStyle: OutlinedButtonTheme.of(dialogContext).style,
                  secondaryStyle: dashPrimaryButtonStyle(t),
                  primary: OutlinedButton(
                    onPressed: () =>
                        Navigator.pop(dialogContext, UsageConsent.denied),
                    child: Text(l10n.usagePromptDecline),
                  ).tagged('usage_prompt.decline'),
                  secondary: FilledButton(
                    style: dashPrimaryButtonStyle(t),
                    onPressed: () =>
                        Navigator.pop(dialogContext, UsageConsent.granted),
                    child: Text(l10n.usagePromptAllow),
                  ).tagged('usage_prompt.allow'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  if (answer == null) return;
  await controller.setConsent(answer);
}
