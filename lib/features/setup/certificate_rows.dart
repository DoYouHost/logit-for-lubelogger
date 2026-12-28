import 'package:app_diagnostics/app_diagnostics.dart';
import 'package:app_util/app_util.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/dash_theme.dart';
import '../../l10n/app_localizations.dart';

/// The imported CA with a way to remove it, and the button that imports one.
/// Sign-in keeps the choice until Connect; Settings stores it at once.
class CaCertificateRows extends StatefulWidget {
  const CaCertificateRows({
    super.key,
    required this.ca,
    required this.onChanged,
    required this.area,
    this.enabled = true,
  });

  final CustomCa? ca;
  final Future<void> Function(CustomCa? ca) onChanged;

  /// Prefix of the diagnostic ids.
  final String area;
  final bool enabled;

  @override
  State<CaCertificateRows> createState() => _CaCertificateRowsState();
}

class _CaCertificateRowsState extends State<CaCertificateRows> {
  /// A second tap while the picker opens would fail as "already active" and
  /// read as a broken file.
  bool _picking = false;

  Future<void> _import() async {
    // The button is only disabled from the next frame.
    if (_picking) return;
    setState(() => _picking = true);
    try {
      CustomCa? ca;
      try {
        final result = await FilePicker.platform.pickFiles();
        if (result == null) return;
        final file = result.files.single;
        if (file.bytes != null) {
          ca = CustomCa.parse(file.name, file.bytes!);
        } else if (file.path != null &&
            await file.xFile.length() <= CustomCa.maxBytes) {
          ca = CustomCa.parse(file.name, await file.xFile.readAsBytes());
        }
      } on Object {
        // Picker and file errors read the same as an invalid certificate.
      }
      // Disabled meanwhile: a sign-in started without this certificate.
      if (!mounted || !widget.enabled) return;
      if (ca == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).customCaInvalid)),
        );
        return;
      }
      await widget.onChanged(ca);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = DashTokens.of(context);
    final ca = widget.ca;
    final enabled = widget.enabled && !_picking;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (ca != null)
          DashInstalledRow(
            id: '${widget.area}.ca_remove',
            icon: Icons.verified_user,
            label: l10n.customCaTrusted(ca.name),
            removeTooltip: l10n.customCaRemove,
            confirmTitle: l10n.customCaRemoveTitle,
            confirmMessage: l10n.customCaRemoveMessage,
            confirmLabel: l10n.certificateRemoveConfirm,
            onRemove: enabled ? () => widget.onChanged(null) : null,
          ),
        TextButton.icon(
          onPressed: enabled ? _import : null,
          icon: Icon(
            Icons.verified_user_outlined,
            size: DashIcon.md,
            color: t.textSecondary,
          ),
          label: Text(l10n.certificateImport),
          style: TextButton.styleFrom(foregroundColor: t.textSecondary),
        ).tagged('${widget.area}.cert_import'),
      ],
    );
  }
}
