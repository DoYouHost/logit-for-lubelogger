import 'dart:async';

import 'package:app_diagnostics/app_diagnostics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/models/attachment.dart';
import '../../../core/theme/dash_theme.dart';
import '../../../l10n/app_localizations.dart';
import '../../../providers.dart';
import '../../common/vehicle_image.dart';

const _imageExtensions = {
  'jpg',
  'jpeg',
  'png',
  'gif',
  'webp',
  'bmp',
  'heic',
  'heif',
};

String _extension(String name) {
  final dot = name.lastIndexOf('.');
  return dot == -1 ? '' : name.substring(dot + 1).toLowerCase();
}

bool _isImage(String name) => _imageExtensions.contains(_extension(name));

/// Replace path separators so a file name can't escape the cache directory.
String _safeName(String name) => name.replaceAll(RegExp(r'[/\\]'), '_');

/// Open an attachment. Images open in an in-app zoomable viewer, authenticated
/// with the `x-api-key` header so the key never lands in a URL. Other types are
/// downloaded with the authenticated client and handed to the OS's default app
/// (the server accepts the key for `/documents`). Failures surface as a snackbar.
Future<void> openAttachment(
  BuildContext context,
  WidgetRef ref,
  Attachment file,
) async {
  // The extension, not the name: it decides which of the two paths runs, and it
  // is the difference between "the picture will not show" and "the PDF will not
  // open" — two reports with nothing in common. The name is the user's.
  _log('attachment_open', fields: {'ext': _extension(file.name)});
  if (_isImage(file.name)) {
    await _openImage(context, ref, file);
  } else {
    await _downloadAndOpen(context, ref, file);
  }
}

void _log(
  String evt, {
  LogLevel lvl = LogLevel.info,
  Map<String, Object?> fields = const {},
}) =>
    DiagnosticRecorder.active?.add(LogSource.ui, evt, lvl: lvl, fields: fields);

Future<void> _openImage(
  BuildContext context,
  WidgetRef ref,
  Attachment file,
) async {
  final profile = ref.read(serverProfileProvider);
  if (profile == null) return;
  final apiKey = await ref.read(apiKeyProvider.future);
  if (!context.mounted) return;
  final ImageProvider image;
  if (file.location.startsWith('assets/')) {
    image = AssetImage(file.location);
  } else if (profile.customCa != null) {
    // NetworkImage shares one client across profiles. Keep attachments off disk.
    image = CachedPhotoImage(
      path: file.location,
      cache: ref.read(photoCacheProvider),
      cacheOnDisk: false,
    );
  } else {
    image = NetworkImage(
      '${profile.baseUrl}${file.location}',
      headers: apiKey == null ? null : {'x-api-key': apiKey},
    );
  }
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) => _ImageViewerPage(image: image, title: file.name),
    ),
  );
}

Future<void> _downloadAndOpen(
  BuildContext context,
  WidgetRef ref,
  Attachment file,
) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final nav = Navigator.of(context, rootNavigator: true);

  // Blocking spinner while the file downloads.
  final spinner = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const DashLoading(),
  );
  unawaited(nav.push(spinner));

  String? savePath;
  try {
    final dir = await getTemporaryDirectory();
    savePath = '${dir.path}/${_safeName(file.name)}';
    await ref
        .read(vehiclesRepositoryProvider)
        .downloadDocument(file.location, savePath);
  } on Object catch (error) {
    savePath = null;
    _log(
      'attachment_download_failed',
      lvl: LogLevel.error,
      fields: {'type': error.runtimeType.toString()},
    );
  }

  // Back may have closed the spinner already; a bare pop would then take the
  // screen under it.
  if (spinner.isActive) nav.removeRoute(spinner);

  if (savePath == null) {
    messenger.snack(l10n.attachmentOpenError);
    return;
  }
  final result = await OpenFilex.open(savePath);
  if (result.type != ResultType.done) {
    // Which way the handoff failed: no app for the type, a permission, or the
    // file the download just wrote not being there. `OpenFilex` reports it and
    // nothing else in the app can.
    _log(
      'attachment_open_failed',
      lvl: LogLevel.warn,
      fields: {'reason': result.type.name},
    );
    messenger.snack(l10n.attachmentOpenError);
  }
}

/// Full-screen, pinch-to-zoom image viewer. Loads the image with the auth
/// header so the API key stays out of the URL.
class _ImageViewerPage extends StatelessWidget {
  const _ImageViewerPage({required this.image, required this.title});

  final ImageProvider image;
  final String title;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return logSurface(
      'attachment.image',
      Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text(title, overflow: TextOverflow.ellipsis),
        ),
        body: Center(
          child: InteractiveViewer(
            minScale: 1,
            maxScale: 5,
            child: Image(
              image: image,
              fit: BoxFit.contain,
              // Not `loadingBuilder`: CachedPhotoImage reports no progress.
              frameBuilder: (context, child, frame, sync) =>
                  sync || frame != null
                  ? child
                  : const CircularProgressIndicator(),
              errorBuilder: (context, error, stack) {
                // Image downloads bypass Dio and its HTTP probe.
                _log(
                  'attachment_image_failed',
                  lvl: LogLevel.warn,
                  fields: {'type': error.runtimeType.toString()},
                );
                return Padding(
                  padding: const EdgeInsets.all(DashSpace.xl),
                  child: Text(
                    l10n.attachmentOpenError,
                    style: const TextStyle(color: Colors.white70),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
