import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../core/cache/photo_cache.dart';

/// [ImageProvider] for a vehicle photo, shared by every widget that shows one
/// (garage card, vehicle header, quick-action picker).
///
/// Demo-mode vehicles carry a bundled asset path (`assets/...`) so their photos
/// render fully offline; real vehicles carry a server-relative path resolved
/// by [cache] with the api key attached. Real server paths always start
/// with `/`, so the `assets/` prefix is an unambiguous discriminator.
///
/// Pair it with `ImageProbe.errorBuilder`, which is what makes a photo that will
/// not load visible in a bug report — these requests go out through
/// [PhotoCache], so the HTTP probe never sees them.
///
/// [cacheWidth] is the width the photo is *painted* at, in physical pixels. A
/// vehicle photo comes off the user's camera, so decoded whole it is a 12 MP,
/// ~50 MB bitmap being scaled down into a 44px avatar on every frame; give the
/// widest box it will fill and the decoder scales once instead.
ImageProvider vehicleImageProvider({
  required String imageLocation,
  required PhotoCache cache,
  int? cacheWidth,
}) {
  final ImageProvider provider = imageLocation.startsWith('assets/')
      ? AssetImage(imageLocation)
      : CachedPhotoImage(path: imageLocation, cache: cache);
  return ResizeImage.resizeIfNeeded(cacheWidth, null, provider);
}

/// A photo painted from [PhotoCache]: off the disk when it is there, off the
/// server otherwise — which is what leaves the garage its covers when the
/// server is gone.
///
/// Replaces `NetworkImage`, whose only cache is in memory and dies with the
/// process.
@immutable
class CachedPhotoImage extends ImageProvider<CachedPhotoImage> {
  const CachedPhotoImage({
    required this.path,
    required this.cache,
    this.cacheOnDisk = true,
  });

  /// Server-relative location of the photo (`/images/<guid>.jpg`).
  final String path;

  final PhotoCache cache;
  final bool cacheOnDisk;

  @override
  Future<CachedPhotoImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    CachedPhotoImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _load(key, decode),
    scale: 1,
    debugLabel: path,
    informationCollector: () => [DiagnosticsProperty('Photo', path)],
  );

  Future<ui.Codec> _load(
    CachedPhotoImage key,
    ImageDecoderCallback decode,
  ) async {
    try {
      final bytes = await cache.bytes(path, cacheOnDisk: cacheOnDisk);
      return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    } catch (_) {
      // Flutter keeps a failed load under its key, so the next try would not
      // ask again. A microtask, so the entry exists by then.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  /// Rebuilding the store must not force a re-decode of every garage photo, and
  /// a new CA must, or a mounted `Image` would not resolve again.
  @override
  bool operator ==(Object other) =>
      other is CachedPhotoImage &&
      other.path == path &&
      other.cache.baseUrl == cache.baseUrl &&
      other.cache.customCa == cache.customCa;

  @override
  int get hashCode => Object.hash(path, cache.baseUrl, cache.customCa);
}
