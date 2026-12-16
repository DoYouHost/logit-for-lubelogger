import 'package:app_usage/app_usage.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/layout/responsive.dart';
import '../../core/theme/dash_theme.dart';
import '../../l10n/app_localizations.dart';

/// One day of statistics as it would leave the phone. Built from the same id
/// builders the trackers use, so the example cannot drift from what is sent; a
/// test holds every line to the ledger's alphabet. The system line is
/// illustrative: the real one carries the installed versions.
final List<String> usageExampleIds = [
  UsageRouteTracker.idOf('/'),
  UsageRouteTracker.idOf('/vehicle/:id'),
  UsageTapTracker.idOf('garage.card'),
  UsageActionTracker.idOf('POST', '/api/vehicle/gasrecords/add'),
  UsageActionTracker.idOf('POST', '/api/vehicle/servicerecords/add'),
  UsageServerTracker.idOf('1.7.4'),
];

const _exampleDay = '2026-12-09';
const _exampleSystem = 'Android 15, 1.2.0, en_US';

/// What the usage statistics contain, in the order a reader asks: what is sent,
/// what is not, and last an example, so the list of what is *not* sent stays on
/// the first screen at a large text size.
class UsageDetailsScreen extends StatelessWidget {
  const UsageDetailsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = DashTokens.of(context);
    return DashBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: dashAppBar(context, title: l10n.usageDetailsTitle),
        body: MaxContentWidth(
          maxWidth: kContentMaxWidth,
          child: ListView(
            padding: withSystemNavInset(
              context,
              const EdgeInsets.fromLTRB(
                DashSpace.lg,
                DashSpace.sm,
                DashSpace.lg,
                DashSpace.xxl,
              ),
            ),
            children: [
              _Header(l10n.usageSentHeader),
              _Card(
                children: [
                  _Item(
                    l10n.usageSentScreens,
                    example: l10n.usageSentScreensEx,
                  ),
                  _Item(l10n.usageSentTaps, example: l10n.usageSentTapsEx),
                  _Item(l10n.usageSentWrites, example: l10n.usageSentWritesEx),
                  _Item(l10n.usageSentServer),
                  _Item(l10n.usageSentSystem),
                ],
              ),
              _Note(l10n.usageSentNote),
              const SizedBox(height: DashSpace.xl),
              _Header(l10n.usageNotSentHeader),
              _Card(
                children: [
                  _Item(l10n.usageNotSentNames),
                  _Item(l10n.usageNotSentSecrets),
                  _Item(l10n.usageNotSentDevice),
                ],
              ),
              // Named outright, below the list of what is not sent, so a large
              // text size never pushes that list off the first screen.
              _Note(l10n.usageServerNote),
              const SizedBox(height: DashSpace.xl),
              _Header(l10n.usageExampleHeader),
              _Card(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(DashSpace.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Mono('day: $_exampleDay', color: t.textSecondary),
                        const SizedBox(height: DashSpace.sm),
                        for (final id in usageExampleIds) _Mono(id),
                        const SizedBox(height: DashSpace.sm),
                        _Mono(_exampleSystem, color: t.textSecondary),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = DashTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: DashSpace.sm),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: TextStyle(
            fontFamily: DashTokens.fontUi,
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.2,
            color: t.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = DashTokens.of(context);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: t.cardGradient,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = DashTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: DashSpace.sm),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: DashTokens.fontUi,
          fontSize: 11.5,
          color: t.textTertiary,
        ),
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item(this.title, {this.example});

  final String title;
  final String? example;

  @override
  Widget build(BuildContext context) {
    final t = DashTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: DashSpace.lg,
        vertical: DashSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontFamily: DashTokens.fontUi,
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: t.textPrimary,
            ),
          ),
          if (example != null)
            Text(
              example!,
              style: TextStyle(
                fontFamily: DashTokens.fontUi,
                fontSize: 12.5,
                color: t.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}

class _Mono extends StatelessWidget {
  const _Mono(this.text, {this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = DashTokens.of(context);
    return Text(
      text,
      style: TextStyle(
        fontFamily: DashTokens.fontMono,
        fontSize: 12,
        color: color ?? t.textPrimary,
      ),
    );
  }
}
