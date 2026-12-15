import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:lubelogger_mobile/core/news/news_config.dart';

Map<String, Object?> fileJson(String path, List<int> bytes) => {
  'path': path,
  'sha256': crypto.sha256.convert(bytes).toString(),
  'size': bytes.length,
};

Uint8List bytesOf(String text) => Uint8List.fromList(text.codeUnits);

/// A feed payload with [posts] (each a map of the post's fields).
Map<String, Object?> payload(List<Map<String, Object?>> posts) => {
  'format': 1,
  'app': newsAppId,
  'serial': 1,
  'published_at': '2026-12-09T12:00:00Z',
  'mirrors': <String>[],
  'posts': posts,
};

/// One post of the feed: [en] title, with the HTML [body] it names.
Map<String, Object?> postJson(
  String id, {
  String title = 'Post',
  String published = '2026-12-01T10:00:00Z',
  List<int> body = const [],
  Map<String, Object?>? cover,
  String level = 'info',
  Map<String, Object?> extra = const {},
}) => {
  'id': id,
  'level': level,
  'published_at': published,
  'texts': {
    'en': {'title': title, 'body': fileJson('$id.html', body)},
  },
  'cover': ?cover,
  ...extra,
};
