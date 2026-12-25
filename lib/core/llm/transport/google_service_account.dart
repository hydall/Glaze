import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/export.dart';

/// A Google Cloud service account key, pasted into the API key field as the
/// JSON file Google hands out. The alternative to a Vertex AI API key.
class GoogleServiceAccount {
  final String clientEmail;
  final String privateKeyPem;
  final String projectId;

  const GoogleServiceAccount({
    required this.clientEmail,
    required this.privateKeyPem,
    required this.projectId,
  });

  static const String _tokenUrl = 'https://oauth2.googleapis.com/token';
  static const String _scope = 'https://www.googleapis.com/auth/cloud-platform';

  /// Tokens live for an hour; one is reused until it is about to expire.
  static final Map<String, ({String token, DateTime expiresAt})> _tokens = {};

  /// Whether the key field holds JSON rather than a plain API key.
  static bool looksLikeJson(String apiKey) => apiKey.trimLeft().startsWith('{');

  /// Throws a [FormatException] that names the problem but never the key.
  factory GoogleServiceAccount.parse(String json) {
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      throw const FormatException('Service account JSON is not valid JSON');
    }
    String field(String name) {
      final value = decoded is Map ? decoded[name] : null;
      if (value is! String || value.isEmpty) {
        throw FormatException('Service account JSON has no "$name"');
      }
      return value;
    }

    return GoogleServiceAccount(
      clientEmail: field('client_email'),
      privateKeyPem: field('private_key'),
      projectId: field('project_id'),
    );
  }

  /// The signed JWT that is exchanged for an access token.
  String buildAssertion(DateTime now) {
    String encode(List<int> bytes) =>
        base64Url.encode(bytes).replaceAll('=', '');
    final issuedAt = now.millisecondsSinceEpoch ~/ 1000;
    final header = encode(
      utf8.encode(jsonEncode({'alg': 'RS256', 'typ': 'JWT'})),
    );
    final payload = encode(
      utf8.encode(
        jsonEncode({
          'iss': clientEmail,
          'scope': _scope,
          'aud': _tokenUrl,
          'iat': issuedAt,
          'exp': issuedAt + 3600,
        }),
      ),
    );
    final input = '$header.$payload';
    // The hex string is the DER identifier of SHA-256.
    final signer = RSASigner(SHA256Digest(), '0609608648016503040201')
      ..init(true, PrivateKeyParameter<RSAPrivateKey>(_parsePrivateKey()));
    final signature = signer.generateSignature(
      Uint8List.fromList(utf8.encode(input)),
    );
    return '$input.${encode(signature.bytes)}';
  }

  Future<String> accessToken(Dio dio, {CancelToken? cancelToken}) async {
    final now = DateTime.now();
    final cacheKey = '$clientEmail\n$privateKeyPem';
    final cached = _tokens[cacheKey];
    if (cached != null && cached.expiresAt.isAfter(now)) return cached.token;

    final response = await dio.post<dynamic>(
      _tokenUrl,
      options: Options(contentType: Headers.formUrlEncodedContentType),
      data: {
        'grant_type': 'urn:ietf:params:oauth:grant-type:jwt-bearer',
        'assertion': buildAssertion(now),
      },
      cancelToken: cancelToken,
    );
    final data = response.data;
    final token = data is Map ? data['access_token'] : null;
    if (token is! String || token.isEmpty) {
      throw Exception('Google returned no access token');
    }
    final lifetime = data is Map && data['expires_in'] is int
        ? data['expires_in'] as int
        : 3600;
    _tokens[cacheKey] = (
      token: token,
      expiresAt: now.add(Duration(seconds: lifetime - 300)),
    );
    return token;
  }

  /// Unwraps the PKCS#8 container Google uses down to the RSA key inside.
  RSAPrivateKey _parsePrivateKey() {
    try {
      final der = base64.decode(
        privateKeyPem
            .replaceAll(RegExp('-----[A-Z ]+-----'), '')
            .replaceAll(RegExp(r'\s'), ''),
      );
      final outer = ASN1Parser(der).nextObject() as ASN1Sequence;
      final wrapped = outer.elements![2] as ASN1OctetString;
      final rsa = ASN1Parser(wrapped.valueBytes!).nextObject() as ASN1Sequence;
      BigInt number(int index) =>
          (rsa.elements![index] as ASN1Integer).integer!;
      // PKCS#1 order: version, n, e, d, p, q, …
      return RSAPrivateKey(number(1), number(3), number(4), number(5));
    } catch (_) {
      throw const FormatException(
        'Service account JSON has an unreadable "private_key"',
      );
    }
  }
}
