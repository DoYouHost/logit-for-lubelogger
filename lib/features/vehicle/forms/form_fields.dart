import 'package:app_diagnostics/app_diagnostics.dart';
import 'package:app_util/app_util.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/dash_theme.dart';
import '../../../l10n/app_localizations.dart';
import '../../../providers.dart';

/// Digits with at most one decimal separator (`.` or `,`) — nothing else.
final _decimalEntry = RegExp(r'^\d*[.,]?\d*$');

/// Free-form decimal entry: the field keeps whatever the user types as long as
/// it stays a plain number — no forced width, leading zeros or fixed decimals.
/// Typed edits that would break that are rejected outright.
///
/// A paste is the exception. A number copied from a receipt or a spreadsheet
/// arrives grouped ("1 250,50", "1,250.50"), which is not a plain number but is
/// one [parseUserDecimal] reads, so it is rewritten plain rather than refused.
/// Only multi-character insertions take that path: typing "1,2." has to stay
/// rejected rather than turn into "12".
final List<TextInputFormatter> decimalInputFormatters = [
  TextInputFormatter.withFunction((oldValue, newValue) {
    if (_decimalEntry.hasMatch(newValue.text)) return newValue;
    final pasted = newValue.text.length - oldValue.text.length > 1
        ? parseUserDecimal(newValue.text)
        : null;
    if (pasted == null || pasted < 0) return oldValue;
    final plain = formatFormNumber(pasted);
    return TextEditingValue(
      text: plain,
      selection: TextSelection.collapsed(offset: plain.length),
    );
  }),
];

/// Free-form whole-number entry (odometers, quantities of whole units).
final List<TextInputFormatter> integerInputFormatters = [
  FilteringTextInputFormatter.digitsOnly,
];

/// Keyboard for a numeric field — decimal point included when [decimal].
TextInputType numberKeyboard({required bool decimal}) =>
    TextInputType.numberWithOptions(decimal: decimal);

/// Renders [value] the way a person would type it, for prefilling a numeric
/// field on edit: no grouping, no padding, no trailing zeros.
String formatFormNumber(num value) {
  if (value == value.truncateToDouble()) return value.toInt().toString();
  // toStringAsFixed avoids exponent notation; drop the zeros it pads with.
  return value
      .toStringAsFixed(4)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'[.,]$'), '');
}

/// Read-only date display with a gold calendar button (design #3). Shared across
/// the record forms. [label] overrides the default "Date" field label.
class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.text,
    required this.onPick,
    this.label,
  });

  final String text;
  final VoidCallback? onPick;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final t = DashTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return Row(
      children: [
        Expanded(
          child: InputDecorator(
            decoration: dashFieldDecoration(
              t,
              labelText: label ?? l10n.colDate,
            ),
            child: Text(
              text,
              style: TextStyle(
                fontFamily: DashTokens.fontMono,
                fontSize: 13.5,
                color: t.textPrimary,
              ),
            ),
          ),
        ),
        const SizedBox(width: DashSpace.sm),
        SizedBox(
          width: 48,
          height: 48,
          child: FilledButton(
            style: dashPrimaryButtonStyle(
              t,
            ).copyWith(padding: const WidgetStatePropertyAll(EdgeInsets.zero)),
            onPressed: onPick,
            child: Icon(
              Icons.calendar_month,
              size: 20,
              // An icon alone on a filled button: the icon's own label is the only
              // name its node can take.
              semanticLabel: MaterialLocalizations.of(
                context,
              ).datePickerHelpText,
            ),
          ),
        ),
      ],
    );
  }
}

/// The vehicle select at the top of a record form, so a new record can go to
/// another vehicle than the one the form was opened for. Shown only when there
/// is a choice; sold vehicles are left out unless the form was opened for one
/// ([openedForId]) or one is selected, so a switch away from a sold vehicle can
/// be switched back. Forms show it for a new record only: an existing one stays
/// on its vehicle.
///
/// Each vehicle has its own units and odometer, so a form clears what it typed
/// for the previous vehicle in [onChanged].
class VehicleSelectField extends ConsumerWidget {
  const VehicleSelectField({
    super.key,
    required this.vehicleId,
    required this.openedForId,
    required this.enabled,
    required this.onChanged,
  });

  final int vehicleId;

  /// The vehicle the form was opened for.
  final int openedForId;
  final bool enabled;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final all = ref.watch(garageProvider).value ?? const [];
    final choices = [
      for (final i in all)
        if (!i.vehicle.isSold ||
            i.vehicle.id == vehicleId ||
            i.vehicle.id == openedForId)
          i.vehicle,
    ];
    // A garage list that does not hold the selected vehicle (stale, or still
    // reloading) would leave the select blank, so it stays hidden then.
    if (choices.length < 2 || !choices.any((v) => v.id == vehicleId)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: DashSpace.lg),
      child: dashCombo<int>(
        context,
        id: 'form.vehicle_select',
        label: Text(l10n.formFuelVehicle),
        initialSelection: vehicleId,
        enabled: enabled,
        entries: [
          for (final v in choices)
            DropdownMenuEntry(
              value: v.id,
              label: v.makeModel,
              labelWidget: logTag(
                'form.vehicle_select.option',
                Text(v.makeModel),
              ),
            ),
        ],
        onSelected: (id) {
          if (id != null && id != vehicleId) onChanged(id);
        },
      ),
    );
  }
}
