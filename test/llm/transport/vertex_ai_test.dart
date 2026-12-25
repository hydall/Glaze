import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/llm/transport/chat_transport_request.dart';
import 'package:glaze_flutter/core/llm/transport/endpoint_normalizer.dart';
import 'package:glaze_flutter/core/llm/transport/gemini_chat_transport.dart';
import 'package:glaze_flutter/core/llm/transport/google_service_account.dart';
import 'package:glaze_flutter/core/llm/transport/llm_protocol.dart';
import 'package:glaze_flutter/core/llm/transport/vertex_endpoint.dart';
import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/export.dart';

/// A throwaway key, generated so that no private key sits in the repository.
AsymmetricKeyPair<RSAPublicKey, RSAPrivateKey> _generateKey() {
  final random = FortunaRandom()
    ..seed(
      KeyParameter(
        Uint8List.fromList(
          List.generate(32, (_) => Random.secure().nextInt(256)),
        ),
      ),
    );
  final generator = RSAKeyGenerator()
    ..init(
      ParametersWithRandom(
        RSAKeyGeneratorParameters(BigInt.from(65537), 1024, 12),
        random,
      ),
    );
  final pair = generator.generateKeyPair();
  return AsymmetricKeyPair(pair.publicKey, pair.privateKey);
}

/// The key as Google writes it: PKCS#1 inside PKCS#8 inside PEM.
String _pem(RSAPrivateKey key) {
  final p = key.p!, q = key.q!, d = key.privateExponent!;
  final rsa = ASN1Sequence(
    elements: [
      for (final n in [
        BigInt.zero,
        key.modulus!,
        BigInt.from(65537),
        d,
        p,
        q,
        d % (p - BigInt.one),
        d % (q - BigInt.one),
        q.modInverse(p),
      ])
        ASN1Integer(n),
    ],
  );
  final outer = ASN1Sequence(
    elements: [
      ASN1Integer(BigInt.zero),
      ASN1Sequence(
        elements: [
          ASN1ObjectIdentifier.fromIdentifierString('1.2.840.113549.1.1.1'),
          ASN1Null(),
        ],
      ),
      ASN1OctetString(octets: rsa.encode()),
    ],
  );
  return '-----BEGIN PRIVATE KEY-----\n'
      '${base64.encode(outer.encode())}\n'
      '-----END PRIVATE KEY-----\n';
}

class _Adapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final body = options.uri.host == 'oauth2.googleapis.com'
        ? {'access_token': 'token-1', 'expires_in': 3600}
        : {
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': 'Hi'},
                  ],
                },
              },
            ],
          };
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

String _persist(String raw, {String model = 'gemini-2.5-pro'}) =>
    EndpointNormalizer.persistedLlmEndpoint(
      raw: raw,
      protocol: LlmProtocol.gemini,
      model: model,
      stream: false,
    );

ChatTransportRequest _request(String endpoint, String apiKey) =>
    ChatTransportRequest(
      endpoint: endpoint,
      apiKey: apiKey,
      model: 'gemini-2.5-pro',
      messages: const [
        {'role': 'user', 'content': 'Hello'},
      ],
      maxTokens: 100,
      temperature: 1,
      topP: 1,
      topK: 0,
      frequencyPenalty: 0,
      presencePenalty: 0,
      stream: false,
    );

void main() {
  test('region and project survive saving again with another model', () {
    final first = _persist(
      const VertexEndpoint(region: 'europe-west1', projectId: 'p-1').modelsBase,
    );
    expect(
      first,
      'https://europe-west1-aiplatform.googleapis.com/v1/projects/p-1'
      '/locations/europe-west1/publishers/google/models'
      '/gemini-2.5-pro:generateContent',
    );
    final second = _persist(first, model: 'gemini-2.5-flash');
    expect(second, endsWith('/gemini-2.5-flash:generateContent'));
    expect(VertexEndpoint.tryParse(second)!.projectId, 'p-1');
  });

  test('the global region has no host prefix', () {
    const global = VertexEndpoint(region: 'global');
    expect(
      global.modelsBase,
      'https://aiplatform.googleapis.com/v1/publishers/google/models',
    );
    expect(VertexEndpoint.tryParse(global.modelsBase)!.region, 'global');
  });

  test('only the official host counts as Vertex', () {
    expect(VertexEndpoint.matches('https://proxy.example/v1'), isFalse);
    expect(
      VertexEndpoint.matches(
        'https://x-aiplatform.googleapis.com.evil.example',
      ),
      isFalse,
    );
    expect(VertexEndpoint.isValidRegion('evil.example/'), isFalse);
  });

  test('an API key travels in the URL', () {
    final built = GeminiChatTransport.buildRequest(
      _request(_persist(const VertexEndpoint().modelsBase), 'express-key'),
    );
    expect(
      built.url,
      'https://us-central1-aiplatform.googleapis.com/v1/publishers/google'
      '/models/gemini-2.5-pro:generateContent?key=express-key',
    );
    expect(
      (built.body['safetySettings'] as List).map((s) => (s as Map)['category']),
      contains('HARM_CATEGORY_JAILBREAK'),
    );
  });

  test('a service account signs in with a token, once', () async {
    final pair = _generateKey();
    final json = jsonEncode({
      'client_email': 'bot@p-2.iam.gserviceaccount.com',
      'private_key': _pem(pair.privateKey),
      'project_id': 'p-2',
    });

    final parts = GoogleServiceAccount.parse(
      json,
    ).buildAssertion(DateTime.utc(2026)).split('.');
    final verifier = RSASigner(SHA256Digest(), '0609608648016503040201')
      ..init(false, PublicKeyParameter<RSAPublicKey>(pair.publicKey));
    expect(
      verifier.verifySignature(
        Uint8List.fromList(utf8.encode('${parts[0]}.${parts[1]}')),
        RSASignature(base64Url.decode(base64Url.normalize(parts[2]))),
      ),
      isTrue,
    );

    final adapter = _Adapter();
    final transport = GeminiChatTransport(
      dio: Dio()..httpClientAdapter = adapter,
    );
    final request = _request(_persist(const VertexEndpoint().modelsBase), json);
    for (var i = 0; i < 2; i++) {
      String? reply;
      await transport.stream(
        request: request,
        onComplete: (text, _, {rawResponseJson}) => reply = text,
        onError: (e) => fail('$e'),
      );
      expect(reply, 'Hi');
    }

    expect(adapter.requests.map((r) => r.uri.host), [
      'oauth2.googleapis.com',
      'us-central1-aiplatform.googleapis.com',
      'us-central1-aiplatform.googleapis.com',
    ]);
    final sent = adapter.requests.last;
    expect(sent.headers['Authorization'], 'Bearer token-1');
    expect(sent.uri.path, contains('/projects/p-2/locations/us-central1/'));
    expect(sent.uri.query, isEmpty);
  });

  test('a broken service account names the problem, not the key', () {
    expect(
      () => GoogleServiceAccount.parse('{"client_email": "secret@x"}'),
      throwsA(
        isA<FormatException>().having(
          (e) => e.toString(),
          'message',
          allOf(contains('private_key'), isNot(contains('secret'))),
        ),
      ),
    );
  });
}
