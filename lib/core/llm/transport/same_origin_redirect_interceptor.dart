import 'package:dio/dio.dart';

/// Follows a 307/308 redirect of an LLM request when it stays on the same
/// server, re-sending the same method, headers and body.
///
/// dart:io follows redirects only for GET and HEAD, so a completion POST that
/// a proxy answers with `308 Permanent Redirect` used to fail outright. Some
/// proxies (Lorebary's custom-proxy paths, for one) answer every request on a
/// path with a 308 to its canonical spelling, and other clients — browsers'
/// `fetch` among them — follow it, so the endpoint "works everywhere but
/// Glaze".
///
/// Only 307 and 308 are followed: they promise the request may be repeated
/// unchanged. A 301/302 on a POST is left to surface as an error, since
/// clients turn those into a GET, which no completion API answers.
///
/// Only same-origin targets are followed (same host and port, same scheme or
/// an http→https upgrade): the request carries the account's API key, and a
/// redirect to another host must never receive it. Anything else surfaces as
/// before, with the `Location` quoted in the error.
class SameOriginRedirectInterceptor extends Interceptor {
  SameOriginRedirectInterceptor(this._dio, {this.maxRedirects = 5});

  final Dio _dio;
  final int maxRedirects;

  static const _hopsKey = 'glaze.sameOriginRedirectHops';

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final target = redirectTarget(err);
    if (target == null) return handler.next(err);
    final options = err.requestOptions;
    final hops = (options.extra[_hopsKey] as int?) ?? 0;
    if (hops >= maxRedirects) return handler.next(err);

    _discardBody(err.response);
    try {
      final response = await _dio.fetch<dynamic>(
        options.copyWith(
          path: target.toString(),
          baseUrl: '',
          queryParameters: <String, dynamic>{},
          extra: {...options.extra, _hopsKey: hops + 1},
        ),
      );
      handler.resolve(response);
    } on DioException catch (e) {
      handler.next(e);
    }
  }

  /// The URL to repeat [err]'s request at, or null when it must not be
  /// followed.
  static Uri? redirectTarget(DioException err) {
    if (err.type != DioExceptionType.badResponse) return null;
    final response = err.response;
    final code = response?.statusCode;
    if (code != 307 && code != 308) return null;
    final location = response!.headers.value('location')?.trim();
    if (location == null || location.isEmpty) return null;
    final from = err.requestOptions.uri;
    final Uri to;
    try {
      to = from.resolve(location);
    } on FormatException {
      return null;
    }
    if (!isSameOrigin(from, to)) return null;
    if (to == from) return null;
    return to;
  }

  /// Whether [to] is the same server as [from]: same host and port, with the
  /// scheme unchanged or upgraded from http to https.
  static bool isSameOrigin(Uri from, Uri to) {
    if (to.host.isEmpty) return false;
    if (from.host.toLowerCase() != to.host.toLowerCase()) return false;
    final fromScheme = from.scheme.toLowerCase();
    final toScheme = to.scheme.toLowerCase();
    if (fromScheme == toScheme) return from.port == to.port;
    // http → https on the same host, default ports only.
    return fromScheme == 'http' &&
        toScheme == 'https' &&
        from.port == 80 &&
        to.port == 443;
  }

  /// A streamed redirect body is never read; cancel it so the connection is
  /// released.
  static void _discardBody(Response<dynamic>? response) {
    final data = response?.data;
    if (data is ResponseBody) {
      data.stream.listen(null, onError: (_) {}).cancel();
    }
  }
}

/// A Dio for LLM requests: the given timeouts, plus same-origin 307/308
/// redirect following ([SameOriginRedirectInterceptor]).
Dio createLlmDio({
  Duration connectTimeout = const Duration(seconds: 30),
  Duration sendTimeout = const Duration(seconds: 60),
  required Duration receiveTimeout,
}) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: connectTimeout,
      sendTimeout: sendTimeout,
      receiveTimeout: receiveTimeout,
    ),
  );
  dio.interceptors.add(SameOriginRedirectInterceptor(dio));
  return dio;
}
