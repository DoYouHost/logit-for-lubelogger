import 'dart:convert';
import 'dart:io';

/// Extra trust roots for one LubeLogger profile, shared by its API and images.
class CustomCa {
  CustomCa._(this.name, this.pem, this._context);

  final SecurityContext _context;

  HttpClient createClient() => HttpClient(context: _context);

  /// The file it came from, shown on the setup screen.
  final String name;

  /// Only the `CERTIFICATE` blocks of the file, so a private key picked by
  /// mistake is never stored.
  final String pem;

  static final _block = RegExp(
    '-----BEGIN CERTIFICATE-----[A-Za-z0-9+/=\\s]+?-----END CERTIFICATE-----',
  );

  /// A root certificate is a few KB and a chain file a few times that; the cap
  /// keeps a video picked by mistake from being decoded on the UI isolate.
  static const maxBytes = 64 * 1024;

  /// Reads a `.pem`, `.crt` or `.cer` file, PEM or DER. Null when it holds no
  /// certificate `dart:io` accepts.
  static CustomCa? parse(String name, List<int> bytes) {
    if (bytes.isEmpty || bytes.length > maxBytes) return null;
    final text = utf8.decode(bytes, allowMalformed: true);
    final blocks = _block.allMatches(text).map((m) => m[0]!).toList();
    final pem = blocks.isNotEmpty ? '${blocks.join('\n')}\n' : _derToPem(bytes);
    return _load(name, pem);
  }

  static CustomCa? _load(String name, String pem) {
    try {
      final context = SecurityContext(withTrustedRoots: true)
        ..setTrustedCertificatesBytes(utf8.encode(pem));
      return CustomCa._(name, pem, context);
    } on TlsException {
      return null;
    }
  }

  static String _derToPem(List<int> der) {
    final b64 = base64.encode(der);
    final lines = [
      for (var i = 0; i < b64.length; i += 64)
        b64.substring(i, i + 64 > b64.length ? b64.length : i + 64),
    ];
    return '-----BEGIN CERTIFICATE-----\n${lines.join('\n')}\n'
        '-----END CERTIFICATE-----\n';
  }

  static CustomCa? fromJson(Object? json) => switch (json) {
    {'name': String name, 'pem': String pem} => _load(name, pem),
    _ => null,
  };

  Map<String, dynamic> toJson() => {'name': name, 'pem': pem};

  @override
  bool operator ==(Object other) =>
      other is CustomCa && other.name == name && other.pem == pem;

  @override
  int get hashCode => Object.hash(name, pem);
}
