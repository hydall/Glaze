import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';

/// Returns a short, human-readable error string.
///
/// DioExceptions are translated to HTTP status codes or network descriptions.
/// The status line always carries the HTTP description ("HTTP 404 - Not
/// Found"); a provider error body (OpenAI / Anthropic / Gemini shape) is
/// appended on its own line instead of replacing it, so the user sees
///
///     HTTP 404 - Not Found
///     Unknown page - v1beta/v1
///
/// instead of the full Dio verbose dump.
String formatError(Object err) {
  if (err is DioException) {
    if (err.type == DioExceptionType.cancel) {
      return 'error_request_cancelled'.tr();
    }

    final response = err.response;
    if (response != null) return _formatHttpError(response);

    return switch (err.type) {
      DioExceptionType.connectionTimeout => 'error_connection_timed_out'.tr(),
      DioExceptionType.receiveTimeout => _receiveTimeoutMessage(err),
      DioExceptionType.sendTimeout => 'error_upload_timed_out'.tr(),
      DioExceptionType.connectionError =>
        'error_connection_failed_check_network'.tr(),
      DioExceptionType.badCertificate => 'error_ssl_certificate'.tr(),
      _ => err.message ?? 'error_request_failed'.tr(),
    };
  }
  return err.toString();
}

/// Names how long the server stayed silent, so the reader can tell a stalled
/// connection from a slow model — the bare "took too long" read as the model
/// thinking hard, when no byte at all had arrived for the whole window.
String _receiveTimeoutMessage(DioException err) {
  final seconds = err.requestOptions.receiveTimeout?.inSeconds ?? 0;
  if (seconds <= 0) return 'error_server_too_long'.tr();
  return 'error_server_silent'.tr(namedArgs: {'seconds': '$seconds'});
}

/// One line describing [err] for the diagnostic log: the Dio failure kind,
/// status and timeout rather than the localized text, and never the request
/// URL or headers, which can carry a key.
String describeErrorForLog(Object err) {
  if (err is DioException) {
    final parts = <String>['dio:${err.type.name}'];
    final status = err.response?.statusCode;
    if (status != null) parts.add('status=$status');
    if (err.type == DioExceptionType.receiveTimeout) {
      final timeout = err.requestOptions.receiveTimeout;
      if (timeout != null) parts.add('timeout=${timeout.inSeconds}s');
    }
    final inner = err.error;
    if (inner != null) parts.add('cause=${_clipForLog('$inner')}');
    return parts.join(' ');
  }
  return '${err.runtimeType}: ${_clipForLog('$err')}';
}

String _clipForLog(String text) {
  final oneLine = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return oneLine.length <= 200 ? oneLine : '${oneLine.substring(0, 200)}…';
}

/// Decodes an error body left as a byte stream by `ResponseType.stream`.
Future<DioException> decodeStreamingError(DioException err) async {
  final response = err.response;
  final body = response?.data;
  if (response == null || body is! ResponseBody) return err;

  late final String text;
  try {
    text = await utf8.decodeStream(body.stream).then((value) => value.trim());
  } on Object {
    return err;
  }
  if (text.isEmpty) return err;

  dynamic data = text;
  try {
    data = jsonDecode(text);
  } on FormatException {
    // Some OpenAI-compatible providers return useful plain-text errors.
  }
  return DioException(
    requestOptions: err.requestOptions,
    response: Response<dynamic>(
      data: data,
      headers: response.headers,
      requestOptions: response.requestOptions,
      statusCode: response.statusCode,
      statusMessage: response.statusMessage,
      isRedirect: response.isRedirect,
      redirects: response.redirects,
      extra: response.extra,
    ),
    type: err.type,
    error: err.error,
    stackTrace: err.stackTrace,
    message: err.message,
  );
}

/// Decodes an error body left as raw bytes by `ResponseType.bytes`.
///
/// Providers whose success payload is binary ask for the response as bytes —
/// NovelAI answers with a ZIP, ComfyUI with an image — so a provider that
/// rejects the request with a 4xx/5xx JSON body delivers that body as
/// `List<int>` too. `_extractApiMessage` reads strings and maps, not byte
/// lists, so without this the reason is dropped and the reader only sees
/// "HTTP 400 - Bad Request" with no provider description.
Future<DioException> decodeByteError(DioException err) async {
  final response = err.response;
  final body = response?.data;
  if (response == null || body is! List<int>) return err;

  late final String text;
  try {
    text = utf8.decode(body).trim();
  } on Object {
    return err;
  }
  if (text.isEmpty) return err;

  dynamic data = text;
  try {
    data = jsonDecode(text);
  } on FormatException {
    // Plain-text error bodies still reach `_proseMessage`.
  }
  return DioException(
    requestOptions: err.requestOptions,
    response: Response<dynamic>(
      data: data,
      headers: response.headers,
      requestOptions: response.requestOptions,
      statusCode: response.statusCode,
      statusMessage: response.statusMessage,
      isRedirect: response.isRedirect,
      redirects: response.redirects,
      extra: response.extra,
    ),
    type: err.type,
    error: err.error,
    stackTrace: err.stackTrace,
    message: err.message,
  );
}

/// Builds "HTTP <code> - <description>" and appends the provider message on a
/// second line when the body carries one.
String _formatHttpError(Response<dynamic> response) {
  final code = response.statusCode;
  final known = code != null ? _defaultHttpMessage(code) : null;
  final description = known ?? _statusMessage(response);
  final status = code?.toString() ?? '?';
  final header =
      (description != null ? 'HTTP $status - $description' : 'HTTP $status') +
      _redirectHint(code, response);

  final hint = _rejectedImagesHint(code, response.requestOptions);
  final apiMsg = _extractApiMessage(response.data);
  if (apiMsg == null) return '$header$hint';
  // Providers that just echo the status text add nothing to the header.
  if (description != null &&
      apiMsg.toLowerCase() == description.toLowerCase()) {
    return '$header$hint';
  }
  return '$header\n$apiMsg$hint';
}

/// The line that turns a bare `HTTP 400 - Bad Request` into something the
/// user can act on when the request carried a picture.
///
/// Nothing tells Glaze whether the selected model is multimodal, so the
/// attachments in a chat's history are serialized for whatever model is
/// active — switch to one that does not take images and the provider rejects
/// the whole request, naming nothing the reader recognises. The rejection is
/// the only evidence there is, so the hint is offered as a possibility, and
/// only when the request that failed actually held an image.
String _rejectedImagesHint(int? code, RequestOptions options) {
  if (code != 400 && code != 415 && code != 422) return '';
  if (!_carriesImagePart(options.data)) return '';
  return '\n${'error_images_maybe_unsupported'.tr()}';
}

/// Whether a request body holds an image part, in any of the shapes the
/// transports build: OpenAI `image_url`, the Responses API's `input_image`,
/// Anthropic's `image`, or Gemini's `inline_data`.
///
/// Depth-limited because this runs on the error path of a body that may be
/// megabytes of base64, and must not become the reason an error is slow.
bool _carriesImagePart(Object? data, [int depth = 0]) {
  if (depth > 6) return false;
  if (data is Map) {
    final type = data['type'];
    if (type == 'image_url' || type == 'input_image' || type == 'image') {
      return true;
    }
    if (data.containsKey('inline_data') || data.containsKey('inlineData')) {
      return true;
    }
    for (final value in data.values) {
      if (_carriesImagePart(value, depth + 1)) return true;
    }
    return false;
  }
  if (data is List) {
    for (final value in data) {
      if (_carriesImagePart(value, depth + 1)) return true;
    }
    return false;
  }
  // A body handed to Dio already encoded. Searching the text is cruder than
  // walking the structure, but the markers are distinctive enough and the
  // alternative is decoding the whole thing to answer one question.
  if (data is String) {
    return data.contains('"image_url"') ||
        data.contains('"input_image"') ||
        data.contains('"inline_data"') ||
        data.contains('"inlineData"') ||
        data.contains('"type":"image"') ||
        data.contains('"type": "image"');
  }
  return false;
}

/// Names the endpoint as the thing to fix when the server answered with a
/// redirect, and quotes where it points.
///
/// A redirect is not an error, but it reaches this function as one: dart:io
/// follows 301/302/307/308 for a GET and refuses to for a POST, which every
/// completion request is. So a base URL that is missing the provider's API
/// path — `https://llm.chutes.ai` where the server wants
/// `https://llm.chutes.ai/v1` — surfaced as a bare `HTTP 308` naming nothing,
/// and the reporter had no way to tell it from the server being down.
///
/// The `Location` header is the answer the server actually gave, so it is
/// quoted rather than guessed at. LLM transports already follow a 307/308 that
/// stays on the same server (`SameOriginRedirectInterceptor`); what reaches
/// here is a 301/302, a redirect to another host — which must not receive the
/// account's API key — or one that kept redirecting.
String _redirectHint(int? code, Response<dynamic> response) {
  if (code != 301 && code != 302 && code != 307 && code != 308) return '';
  final hint = '\n${'error_endpoint_redirect'.tr()}';
  final location = response.headers.value('location')?.trim();
  if (location == null || location.isEmpty) return hint;
  return '$hint\n→ $location';
}

/// The server-supplied reason phrase, when it is not blank.
String? _statusMessage(Response<dynamic> response) {
  final message = response.statusMessage?.trim();
  return (message == null || message.isEmpty) ? null : message;
}

String? _defaultHttpMessage(int code) {
  final key = switch (code) {
    301 => 'error_http_301',
    302 => 'error_http_302',
    307 => 'error_http_307',
    308 => 'error_http_308',
    400 => 'error_http_400',
    401 => 'error_http_401',
    402 => 'error_http_402',
    403 => 'error_http_403',
    404 => 'error_http_404',
    405 => 'error_http_405',
    408 => 'error_http_408',
    409 => 'error_http_409',
    413 => 'error_http_413',
    422 => 'error_http_422',
    429 => 'error_http_429',
    451 => 'error_http_451',
    500 => 'error_http_500',
    502 => 'error_http_502',
    503 => 'error_http_503',
    504 => 'error_http_504',
    522 => 'error_http_522',
    524 => 'error_http_524',
    529 => 'error_http_529',
    _ => null,
  };
  return key?.tr();
}

/// The longest provider message worth showing. The string lands in a modal
/// dialog, in a toast, and on one line of a memory card; past this length it
/// stops being a message and starts being a document.
const _maxApiMessageChars = 300;

/// Tries to pull a human-readable message out of common API error shapes.
/// Returns null if nothing useful is found.
///
/// A body that arrived as text is decoded before the shapes below are tried.
/// Dio parses JSON only when the request asked for it, and the catalog client
/// asks for `ResponseType.plain` (its hosts answer HTML as readily as JSON) —
/// so a server's `{"error":{"message":...}}` reached here as a String, none of
/// the shape-aware branches ever ran, and the whole body went to the reader
/// verbatim. That is how a DataCat 403 came out as `HTTP 403:` followed by its
/// entire Turnstile blob, over a dialog the size of the screen.
String? _extractApiMessage(dynamic data) {
  if (data is String) {
    final decoded = _jsonBody(data);
    return decoded == null ? _proseMessage(data) : _extractApiMessage(decoded);
  }
  // Gemini and several proxies wrap the error object in a single-element array.
  if (data is List) {
    for (final entry in data) {
      final message = _extractApiMessage(entry);
      if (message != null) return message;
    }
    return null;
  }
  if (data is! Map) return null;
  // OpenAI / Anthropic / Gemini: {"error": {"message": "..."}}
  final error = data['error'];
  if (error is String && error.trim().isNotEmpty) return _clamp(error);
  if (error is Map) {
    final msg = error['message'];
    if (msg is String && msg.trim().isNotEmpty) return _clamp(msg);
  }
  // Fallback: top-level {"message": "..."} — Meilisearch, Janny and most
  // OpenAI-compatible proxies answer in this shape.
  final msg = data['message'];
  if (msg is String && msg.trim().isNotEmpty) return _clamp(msg);
  final detail = data['detail'];
  if (detail is String && detail.trim().isNotEmpty) return _clamp(detail);
  final validation = _validationMessage(detail);
  if (validation != null) return validation;
  // A JSON object in none of the known shapes describes the failure to a
  // machine, not to a person — server instance ids, challenge configs, lease
  // flags. The localized status description says more than any of it, so
  // nothing is added to it.
  return null;
}

/// How many refused fields are named before the rest are left out.
const _maxValidationErrors = 3;

/// The refused fields of a FastAPI validation error, one per line.
///
/// A 422 from such a server (Naistera among them) carries a list:
/// `{"detail": [{"loc": ["body", "prompt"], "msg": "Field required"}]}`.
/// Only `loc` and `msg` are read. Each entry may also echo the refused value
/// as `input`, which can be the whole prompt or a base64 picture.
String? _validationMessage(Object? detail) {
  if (detail is! List) return null;
  final lines = <String>{};
  for (final entry in detail) {
    if (entry is! Map) continue;
    final msg = entry['msg'];
    if (msg is! String || msg.trim().isEmpty) continue;
    final loc = entry['loc'];
    // The leading "body" names the part of the request, not a field.
    final path = loc is List
        ? (loc.isNotEmpty && loc.first == 'body' ? loc.skip(1) : loc).join('.')
        : '';
    lines.add(path.isEmpty ? msg.trim() : '$path: ${msg.trim()}');
    if (lines.length == _maxValidationErrors) break;
  }
  return lines.isEmpty ? null : _clamp(lines.join('\n'));
}

/// [body] decoded, when it is a JSON object or array.
///
/// Returns null for anything else, including a bare JSON string, so the
/// caller's recursion is one level deep at most.
Object? _jsonBody(String body) {
  final text = body.trimLeft();
  if (!text.startsWith('{') && !text.startsWith('[')) return null;
  try {
    final decoded = jsonDecode(text);
    return (decoded is Map || decoded is List) ? decoded : null;
  } on FormatException {
    return null;
  }
}

/// A plain-text body, when it reads like something a person wrote.
///
/// Bare prose is worth showing: several OpenAI-compatible providers answer
/// with nothing else. A block page is not — Cloudflare and friends answer with
/// kilobytes of markup, and the first 300 characters of it are a `<head>`.
String? _proseMessage(String body) {
  final text = body.trim();
  if (text.isEmpty || text.startsWith('<')) return null;
  return _clamp(text);
}

String _clamp(String message) {
  final text = message.trim();
  if (text.length <= _maxApiMessageChars) return text;
  return '${text.substring(0, _maxApiMessageChars).trimRight()}…';
}
