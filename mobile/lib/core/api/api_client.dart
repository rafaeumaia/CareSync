import 'dart:convert';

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

  /// Baixa um arquivo autenticado (ex.: PDF) e devolve os bytes. [accept]
  /// é o tipo esperado; respostas de erro (JSON) viram [ApiException] como
  /// nos demais métodos. Nunca registra o conteúdo nem cabeçalhos.
  Future<Uint8List> getBytes(String path, {String accept = '*/*'}) async {
    try {
      final response = await dio.get<List<int>>(
        path,
        options: Options(
          responseType: ResponseType.bytes,
          headers: {'Accept': '$accept, application/json'},
          extra: const {AuthExtra.public: false},
        ),
      );
      final data = response.data ?? const <int>[];
      return data is Uint8List ? data : Uint8List.fromList(data);
    } on DioException catch (error) {
      throw ApiException.fromDio(_decodeErrorBody(error));
    }
  }

  /// O corpo de um erro de download chega em bytes: vira JSON (se for) para
  /// a tradução padrão ler `detail` e os erros de campo.
  static DioException _decodeErrorBody(DioException error) {
    final response = error.response;
    final data = response?.data;
    if (response != null && data is List<int>) {
      try {
        response.data = jsonDecode(utf8.decode(data));
      } on FormatException {
        response.data = null;
      }
    }
    return error;
  }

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
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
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
