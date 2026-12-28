import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/db/app_db.dart';
import 'package:glaze_flutter/core/db/repositories/api_config_repo.dart';
import 'package:glaze_flutter/core/llm/transport/endpoint_normalizer.dart';
import 'package:glaze_flutter/core/llm/transport/llm_protocol.dart';
import 'package:glaze_flutter/core/llm/transport/llm_provider.dart';
import 'package:glaze_flutter/core/models/api_config.dart';

void main() {
  String resolve(
    String protocol,
    String endpoint, {
    String providerId = 'openai',
    bool responses = false,
  }) => LlmProvider.resolve(
    providerId: providerId,
    protocol: protocol,
    endpoint: endpoint,
    useResponsesApi: responses,
  );

  group('resolve', () {
    test('names a connection to an official host', () {
      expect(
        resolve(
          LlmProtocol.gemini,
          'https://generativelanguage.googleapis.com/v1beta/models/x:generateContent',
        ),
        LlmProvider.aiStudio,
      );
      expect(
        resolve(
          LlmProtocol.gemini,
          'https://europe-west1-aiplatform.googleapis.com',
        ),
        LlmProvider.vertex,
      );
      expect(
        resolve(LlmProtocol.anthropic, 'https://api.anthropic.com/v1/messages'),
        LlmProvider.anthropic,
      );
      for (final protocol in [
        LlmProtocol.openai,
        LlmProtocol.openaiResponses,
      ]) {
        expect(
          resolve(protocol, 'https://api.openai.com/v1'),
          LlmProvider.chatGpt,
        );
      }
      expect(resolve(LlmProtocol.openrouter, ''), LlmProvider.openrouter);
      expect(
        resolve(
          LlmProtocol.customChatCompletion,
          'https://api.deepseek.com/v1/chat/completions',
          providerId: 'custom_chat_completion',
        ),
        LlmProvider.deepSeek,
      );
      expect(
        resolve(
          LlmProtocol.customChatCompletion,
          'https://api.trustedrouter.com/v1/chat/completions',
          providerId: 'custom_chat_completion',
        ),
        LlmProvider.trustedRouter,
      );
    });

    test('keeps proxies and unusual pairings custom', () {
      for (final (protocol, endpoint) in [
        (LlmProtocol.anthropic, 'https://proxy.example/v1/messages'),
        (LlmProtocol.openai, 'https://api.openai.com.proxy.example/v1'),
        (LlmProtocol.gemini, 'https://proxy.example'),
        (LlmProtocol.openai, ''),
        (LlmProtocol.openai, 'https://api.deepseek.com/v1'),
        (LlmProtocol.anthropic, 'https://api.deepseek.com/anthropic'),
        // Moving this one to ChatGPT would change what it sends.
        (LlmProtocol.customChatCompletion, 'https://api.openai.com/v1'),
      ]) {
        expect(
          resolve(protocol, endpoint),
          LlmProvider.custom,
          reason: '$protocol $endpoint',
        );
      }
      expect(
        resolve(
          LlmProtocol.customChatCompletion,
          'https://api.deepseek.com/v1/responses',
          responses: true,
        ),
        LlmProvider.custom,
      );
    });

    test('an explicit custom choice is never renamed', () {
      expect(
        resolve(
          LlmProtocol.openai,
          'https://api.openai.com/v1',
          providerId: LlmProvider.custom,
        ),
        LlmProvider.custom,
      );
    });

    test('every named provider resolves to itself from its defaults', () {
      for (final provider in LlmProvider.all) {
        if (provider == LlmProvider.custom) continue;
        final protocol = LlmProvider.defaultProtocol(provider)!;
        expect(
          resolve(
            protocol,
            EndpointNormalizer.persistedLlmEndpoint(
              raw: LlmProvider.defaultEndpoint(provider)!,
              protocol: protocol,
              model: 'm',
              stream: true,
            ),
          ),
          provider,
        );
      }
    });
  });

  test('a row saved by an older version is read under its provider', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = ApiConfigRepo(db);
    Future<ApiConfig> stored(String protocol, String endpoint) async {
      await db
          .into(db.apiConfigs)
          .insertOnConflictUpdate(
            ApiConfigsCompanion.insert(configId: 'a', name: 'n').copyWith(
              providerId: const Value('openai'),
              protocol: Value(protocol),
              endpoint: Value(endpoint),
              apiKey: const Value('key'),
              model: const Value('m'),
            ),
          );
      return (await repo.getById('a'))!;
    }

    const official = 'https://api.anthropic.com/v1/messages';
    final config = await stored(LlmProtocol.anthropic, official);
    expect(config.providerId, LlmProvider.anthropic);
    expect(config.protocol, LlmProtocol.anthropic);
    expect(config.endpoint, official);
    expect(config.apiKey, 'key');

    const proxy = 'https://proxy.example/v1/messages';
    final proxied = await stored(LlmProtocol.anthropic, proxy);
    expect(proxied.providerId, LlmProvider.custom);
    expect(proxied.protocol, LlmProtocol.anthropic);

    // Saving it back changes the label only.
    await repo.put(proxied);
    expect(await repo.getById('a'), proxied);
  });

  test('a key is only shared within one service', () {
    expect(
      LlmProvider.sharesHost(
        LlmProvider.openrouter,
        'https://openrouter.ai/api/v1/chat/completions',
      ),
      isTrue,
    );
    expect(
      LlmProvider.sharesHost(LlmProvider.chatGpt, 'https://proxy.example/v1'),
      isFalse,
    );
    expect(LlmProvider.sharesHost(LlmProvider.chatGpt, ''), isFalse);
    expect(
      LlmProvider.sharesHost(
        LlmProvider.trustedRouter,
        'https://openrouter.ai/api/v1/chat/completions',
      ),
      isFalse,
    );
  });
}
