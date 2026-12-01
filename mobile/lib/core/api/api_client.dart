import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../storage/token_storage.dart';
import 'api_config.dart';
import 'api_exception.dart';
import 'auth_interceptor.dart';

/// Cliente HTTP único da API Django: URL base, JSON, timeouts e
/// autenticação (Bearer + refresh automático). Toda falha sai como
/// [ApiException]; nenhuma tela vê `DioException`.
///
/// Os repositórios das features recebem este cliente; nenhum outro `Dio` é
/// criado no app.
class ApiClient {
  ApiClient({
    required TokenStorage tokenStorage,
    required void Function() onSessionExpired,
    String baseUrl = ApiConfig.baseUrl,
    HttpClientAdapter? adapter,
  }) : dio = Dio(
         BaseOptions(
           baseUrl: baseUrl,
           connectTimeout: ApiConfig.connectTimeout,
           sendTimeout: ApiConfig.sendTimeout,
           receiveTimeout: ApiConfig.receiveTimeout,
           contentType: Headers.jsonContentType,
           responseType: ResponseType.json,
           headers: const {'Accept': 'application/json'},
         ),
       ) {
    if (adapter != null) dio.httpClientAdapter = adapter;
    dio.interceptors.add(
      AuthInterceptor(
        dio: dio,
        storage: tokenStorage,
        onSessionExpired: onSessionExpired,
      ),
    );
    if (kDebugMode) dio.interceptors.add(const _SafeLogInterceptor());
  }

  /// Exposto para casos especiais (ex.: download de arquivos); prefira os
  /// métodos abaixo.
  final Dio dio;

  static Options _options({bool public = false}) =>
      Options(extra: {AuthExtra.public: public});

  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? query,
    bool public = false,
  }) => _send(
    () => dio.get<dynamic>(
      path,
      queryParameters: query,
      options: _options(public: public),
    ),
  );

  Future<dynamic> post(String path, {Object? data, bool public = false}) =>
      _send(
        () => dio.post<dynamic>(
          path,
          data: data,
          options: _options(public: public),
        ),
      );

  Future<dynamic> patch(String path, {Object? data}) =>
      _send(() => dio.patch<dynamic>(path, data: data, options: _options()));

  Future<dynamic> delete(String path) =>
      _send(() => dio.delete<dynamic>(path, options: _options()));

  static Future<dynamic> _send(
    Future<Response<dynamic>> Function() request,
  ) async {
    try {
      return (await request()).data;
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    }
  }
}

/// Log mínimo em debug: método, caminho e status. Nunca cabeçalhos
/// (Authorization), corpo (senhas, tokens) nem query.
class _SafeLogInterceptor extends Interceptor {
  const _SafeLogInterceptor();

  @override
  void onResponse(Response<dynamic> response, ResponseInterceptorHandler handler) {
    debugPrint(
      '[api] ${response.requestOptions.method} '
      '${response.requestOptions.path} → ${response.statusCode}',
    );
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    debugPrint(
      '[api] ${err.requestOptions.method} ${err.requestOptions.path} → '
      '${err.response?.statusCode ?? err.type.name}',
    );
    handler.next(err);
  }
}
