import '../../core/llm/transport/endpoint_normalizer.dart';
import 'image_gen_models.dart';

/// Who draws the pictures — the main choice in the image settings, stored in
/// `ImageGenSettings.providerId`. The image counterpart of `LlmProvider`.
///
/// A provider is a name for a protocol plus an official address. Requests are
/// still driven by [ImageGenApiType] and the address stored for it; the
/// provider only decides what those are and which fields the sheet shows.
/// [custom] leaves both to the user.
class ImageGenProvider {
  ImageGenProvider._();

  static const String chatGpt = 'chatgpt';
  static const String aiStudio = 'ai_studio';
  static const String xai = 'xai';
  static const String openrouter = 'openrouter';
  static const String novelai = 'novelai';
  static const String naistera = 'naistera';
  static const String routmy = 'routmy';
  static const String electronhub = 'electronhub';
  static const String tensorart = 'tensorart';
  static const String custom = 'custom';

  /// Selector order.
  static const List<String> all = [
    chatGpt,
    aiStudio,
    xai,
    openrouter,
    novelai,
    naistera,
    routmy,
    electronhub,
    tensorart,
    custom,
  ];

  /// Brand names, the same in every language. [custom] is translated by the UI.
  static const Map<String, String> labels = {
    chatGpt: 'OpenAI',
    aiStudio: 'Google AI Studio',
    xai: 'xAI Imagine',
    openrouter: 'OpenRouter',
    novelai: 'NovelAI',
    naistera: 'Naistera',
    routmy: 'rout.my',
    electronhub: 'Electron Hub',
    tensorart: 'Tensor Art',
  };

  static const Map<String, ImageGenApiType> _protocols = {
    chatGpt: ImageGenApiType.openai,
    aiStudio: ImageGenApiType.gemini,
    xai: ImageGenApiType.xai,
    openrouter: ImageGenApiType.openrouter,
    novelai: ImageGenApiType.novelai,
    naistera: ImageGenApiType.naistera,
    routmy: ImageGenApiType.routmy,
    electronhub: ImageGenApiType.electronhub,
    tensorart: ImageGenApiType.tensorart,
  };

  /// Protocols offered under [custom]. Naistera, rout.my and Tensor Art are
  /// absent: only their own servers speak them.
  static const List<ImageGenApiType> customProtocols = [
    ImageGenApiType.openai,
    ImageGenApiType.gemini,
    ImageGenApiType.openrouter,
    ImageGenApiType.xai,
    ImageGenApiType.novelai,
    ImageGenApiType.a1111,
    ImageGenApiType.comfyui,
  ];

  /// The protocol a provider speaks; null for [custom].
  static ImageGenApiType? protocolOf(String provider) => _protocols[provider];

  /// The provider that speaks [protocol] at an official address, or null for
  /// the servers users run themselves.
  static String? officialFor(ImageGenApiType protocol) {
    for (final entry in _protocols.entries) {
      if (entry.value == protocol) return entry.key;
    }
    return null;
  }

  /// Whether [endpoint] is the official address of [protocol]. An empty one is
  /// for every protocol with a default; OpenAI and Gemini have none.
  static bool isOfficialEndpoint(ImageGenApiType protocol, String endpoint) {
    final official = switch (protocol) {
      ImageGenApiType.naistera ||
      ImageGenApiType.routmy ||
      ImageGenApiType.tensorart => null,
      ImageGenApiType.a1111 || ImageGenApiType.comfyui => '',
      ImageGenApiType.openai => OpenAIConstants.defaultEndpoint,
      ImageGenApiType.gemini => GeminiConstants.defaultEndpoint,
      ImageGenApiType.xai => XaiConstants.defaultEndpoint,
      ImageGenApiType.openrouter => OpenRouterConstants.defaultEndpoint,
      ImageGenApiType.electronhub => ElectronHubConstants.defaultEndpoint,
      ImageGenApiType.novelai => NovelAIConstants.defaultEndpoint,
    };
    if (official == null) return true;
    if (official.isEmpty) return false;
    if (endpoint.trim().isEmpty) {
      return protocol != ImageGenApiType.openai &&
          protocol != ImageGenApiType.gemini;
    }
    if (protocol == ImageGenApiType.novelai) {
      return NovelAIConstants.isOfficialEndpoint(endpoint);
    }
    return EndpointNormalizer.parse(endpoint).origin ==
        EndpointNormalizer.parse(official).origin;
  }

  /// The model a provider starts on when nothing was picked there yet. Only
  /// for the protocols whose model field has no default of its own.
  static String _defaultModel(String provider) => switch (provider) {
    chatGpt => 'gpt-image-1.5',
    aiStudio => 'gemini-3.1-flash-image-preview',
    _ => '',
  };
}

/// Switching between providers and protocols.
///
/// The per-protocol fields of [ImageGenSettings] always hold the connection in
/// use. Several services can share one protocol — OpenRouter and a proxy
/// speaking its API — so the address, key and model of the one being left are
/// put away in `connections` and those of the one being entered are taken
/// out. That is what keeps a key from being sent to another vendor.
///
/// A service is named by a [serviceId]: a provider id, or
/// `custom:<protocol>`.
extension ImageGenServices on ImageGenSettings {
  static const _customPrefix = '${ImageGenProvider.custom}:';

  /// The provider of the connection in use.
  ///
  /// This is also the migration of settings saved before providers existed: it
  /// only names what the protocol and address already are, so no request
  /// changes.
  String get provider {
    if (providerId == ImageGenProvider.custom) return ImageGenProvider.custom;
    final official = ImageGenProvider.officialFor(apiType);
    final live = _read(apiType);
    if (official == null ||
        live.useSameEndpoint ||
        !ImageGenProvider.isOfficialEndpoint(apiType, live.endpoint)) {
      return ImageGenProvider.custom;
    }
    return official;
  }

  bool get isCustomProvider => provider == ImageGenProvider.custom;

  String get serviceId => _serviceId(provider, apiType);

  static String customServiceId(ImageGenApiType protocol) =>
      '$_customPrefix${protocol.name}';

  /// Every service a plugin preset can be pointed at.
  static List<String> get allServiceIds => [
    for (final provider in ImageGenProvider.all)
      if (provider != ImageGenProvider.custom) provider,
    for (final protocol in ImageGenProvider.customProtocols)
      customServiceId(protocol),
  ];

  static String _serviceId(String provider, ImageGenApiType protocol) =>
      provider == ImageGenProvider.custom ? customServiceId(protocol) : provider;

  static ImageGenApiType? _customProtocolOf(String serviceId) {
    if (!serviceId.startsWith(_customPrefix)) return null;
    final name = serviceId.substring(_customPrefix.length);
    return ImageGenApiType.values.where((t) => t.name == name).firstOrNull;
  }

  /// The label of a service, [customLabel] being the translated "Custom".
  /// Null for an unknown id.
  static String? serviceLabel(String serviceId, String customLabel) {
    final protocol = _customProtocolOf(serviceId);
    if (protocol != null) return '$customLabel · ${protocol.label}';
    return ImageGenProvider.labels[serviceId];
  }

  /// These settings with [provider] in use. Custom comes back on the protocol
  /// it was left on.
  ImageGenSettings withProvider(String provider) {
    if (provider == this.provider) return this;
    if (provider != ImageGenProvider.custom) return withService(provider);
    final last = _remembered.connections.keys
        .where((id) => _customProtocolOf(id) != null)
        .lastOrNull;
    return withService(last ?? customServiceId(ImageGenApiType.openai));
  }

  /// These settings with the custom provider speaking [protocol].
  ImageGenSettings withCustomProtocol(ImageGenApiType protocol) =>
      withService(customServiceId(protocol));

  /// These settings with [serviceId] in use; unchanged for an unknown one.
  ImageGenSettings withService(String serviceId) {
    final customProtocol = _customProtocolOf(serviceId);
    final protocol = customProtocol ?? ImageGenProvider.protocolOf(serviceId);
    if (protocol == null || serviceId == this.serviceId) return this;
    final from = _remembered;
    final connection = customProtocol == null
        ? from._officialConnection(serviceId, protocol)
        : from._customConnection(protocol);
    return from
        .copyWith(
          apiType: protocol,
          providerId: customProtocol == null ? serviceId : ImageGenProvider.custom,
        )
        ._write(protocol, connection);
  }

  /// The service a plugin preset names, or null when there is none.
  ///
  /// Presets saved before providers existed name a bare protocol. Some of
  /// those names are provider ids now, so such a name means the provider when
  /// it is set up and the user's own server when only that one is.
  String? serviceIdFor(String name) {
    if (_customProtocolOf(name) != null) return name;
    final protocol =
        ImageGenProvider.protocolOf(name) ??
        ImageGenApiType.values.where((t) => t.name == name).firstOrNull;
    if (protocol == null) return null;
    final custom = customServiceId(protocol);
    final official = ImageGenProvider.officialFor(protocol);
    if (official == null) return custom;
    final known = _remembered.connections;
    if (official != name) {
      return known.containsKey(official) && !known.containsKey(custom)
          ? official
          : custom;
    }
    final officialKey = known[official]?.apiKey ?? '';
    final hasCustom = known[custom]?.endpoint.trim().isNotEmpty ?? false;
    return officialKey.isEmpty && hasCustom ? custom : official;
  }

  /// These settings with the connection in use put away under its service,
  /// last in the map: the order says which custom protocol was used last.
  ImageGenSettings get _remembered {
    final current = serviceId;
    final saved = connections.isEmpty ? _untracked : connections;
    return copyWith(
      connections: {
        for (final MapEntry(:key, :value) in saved.entries)
          if (key != current) key: value,
        current: _read(apiType),
      },
    );
  }

  /// The connections of the protocols not in use, for settings that never
  /// switched services before.
  Map<String, ImageGenConnection> get _untracked {
    final result = <String, ImageGenConnection>{};
    for (final protocol in const [
      ImageGenApiType.openai,
      ImageGenApiType.gemini,
      ImageGenApiType.xai,
      ImageGenApiType.openrouter,
      ImageGenApiType.electronhub,
      ImageGenApiType.novelai,
    ]) {
      // OpenAI and Gemini used to share one set of fields; it belongs to
      // whichever is in use, and to OpenAI while neither is.
      if (protocol == ImageGenApiType.gemini ||
          protocol == ImageGenApiType.openai &&
              apiType == ImageGenApiType.gemini) {
        continue;
      }
      final other = copyWith(providerId: '', apiType: protocol);
      final connection = other._read(protocol);
      if (connection.isBlank) continue;
      result[other.serviceId] = connection;
    }
    return result;
  }

  ImageGenConnection _officialConnection(
    String provider,
    ImageGenApiType protocol,
  ) {
    var connection = connections[provider];
    if (connection == null) {
      // The same service may have been set up by hand under Custom.
      final custom = connections[customServiceId(protocol)];
      if (custom != null &&
          !custom.useSameEndpoint &&
          ImageGenProvider.isOfficialEndpoint(protocol, custom.endpoint)) {
        connection = custom;
      }
    }
    final model = connection?.model ?? '';
    return ImageGenConnection(
      endpoint: switch (protocol) {
        ImageGenApiType.openai => OpenAIConstants.defaultEndpoint,
        ImageGenApiType.gemini => GeminiConstants.defaultEndpoint,
        _ => '',
      },
      apiKey: connection?.apiKey ?? '',
      model: model.isEmpty ? ImageGenProvider._defaultModel(provider) : model,
    );
  }

  ImageGenConnection _customConnection(ImageGenApiType protocol) {
    final known = connections[customServiceId(protocol)];
    if (known != null && !known.isBlank) return known;

    final sharesFields =
        protocol == ImageGenApiType.openai ||
        protocol == ImageGenApiType.gemini;
    // A new protocol starts on the address in use, so that correcting the
    // protocol of a proxy does not mean typing it all again.
    if (isCustomProvider && ImageGenProvider.officialFor(apiType) != null) {
      final current = _read(apiType);
      if (!current.isBlank && (sharesFields || !current.useSameEndpoint)) {
        final sameModels =
            sharesFields &&
            (apiType == ImageGenApiType.openai ||
                apiType == ImageGenApiType.gemini);
        return sameModels ? current : current.copyWith(model: '');
      }
    }
    if (sharesFields) {
      final sibling =
          connections[customServiceId(
            protocol == ImageGenApiType.openai
                ? ImageGenApiType.gemini
                : ImageGenApiType.openai,
          )];
      if (sibling != null && !sibling.isBlank) return sibling;
    }
    return ImageGenConnection(useSameEndpoint: sharesFields);
  }

  /// The connection [protocol] is using. Empty for the protocols only one
  /// service speaks: their fields are never handed to another one.
  ImageGenConnection _read(ImageGenApiType protocol) => switch (protocol) {
    ImageGenApiType.openai || ImageGenApiType.gemini => ImageGenConnection(
      endpoint: customEndpoint,
      apiKey: customApiKey,
      model: customModel,
      useSameEndpoint: useSameEndpoint,
      googleKeyHeader: geminiGoogleKeyHeader,
    ),
    ImageGenApiType.xai => ImageGenConnection(
      endpoint: xai.endpoint,
      apiKey: xai.apiKey,
      model: xai.model,
    ),
    ImageGenApiType.openrouter => ImageGenConnection(
      endpoint: openrouter.endpoint,
      apiKey: openrouter.apiKey,
      model: openrouter.model,
    ),
    ImageGenApiType.electronhub => ImageGenConnection(
      endpoint: electronhub.endpoint,
      apiKey: electronhub.apiKey,
      model: electronhub.model,
    ),
    ImageGenApiType.novelai => ImageGenConnection(
      endpoint: novelai.endpoint,
      apiKey: novelai.apiKey,
      model: novelai.model,
    ),
    ImageGenApiType.naistera ||
    ImageGenApiType.routmy ||
    ImageGenApiType.tensorart ||
    ImageGenApiType.a1111 ||
    ImageGenApiType.comfyui => const ImageGenConnection(),
  };

  /// Puts [c] in use for [protocol]. An empty model keeps the one picked
  /// there, except for OpenAI and Gemini, which take an empty field.
  ImageGenSettings _write(ImageGenApiType protocol, ImageGenConnection c) {
    String modelOr(String current) => c.model.isEmpty ? current : c.model;
    return switch (protocol) {
      ImageGenApiType.openai || ImageGenApiType.gemini => copyWith(
        customEndpoint: c.endpoint,
        customApiKey: c.apiKey,
        customModel: c.model,
        useSameEndpoint: c.useSameEndpoint,
        geminiGoogleKeyHeader: c.googleKeyHeader,
      ),
      ImageGenApiType.xai => copyWith(
        xai: xai.copyWith(
          endpoint: c.endpoint,
          apiKey: c.apiKey,
          model: modelOr(xai.model),
        ),
      ),
      ImageGenApiType.openrouter => copyWith(
        openrouter: openrouter.copyWith(
          endpoint: c.endpoint,
          apiKey: c.apiKey,
          model: modelOr(openrouter.model),
        ),
      ),
      ImageGenApiType.electronhub => copyWith(
        electronhub: electronhub.copyWith(
          endpoint: c.endpoint,
          apiKey: c.apiKey,
          model: modelOr(electronhub.model),
        ),
      ),
      ImageGenApiType.novelai => copyWith(
        novelai: novelai.copyWith(
          endpoint: c.endpoint,
          apiKey: c.apiKey,
          model: modelOr(novelai.model),
        ),
      ),
      ImageGenApiType.naistera ||
      ImageGenApiType.routmy ||
      ImageGenApiType.tensorart ||
      ImageGenApiType.a1111 ||
      ImageGenApiType.comfyui => this,
    };
  }
}
