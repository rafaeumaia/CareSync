import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Resposta JSON falsa.
ResponseBody jsonResponse(int status, [Object? body]) =>
    ResponseBody.fromString(
      jsonEncode(body ?? const {}),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

/// Adaptador HTTP do Dio sem rede: registra cada requisição e responde com
/// [handler] (que pode lançar `DioException` para simular falhas de rede).
class FakeHttpAdapter implements HttpClientAdapter {
  FakeHttpAdapter(this.handler);

  Future<ResponseBody> Function(RequestOptions request) handler;
  final requests = <RequestOptions>[];

  /// `Authorization` de cada envio, copiado na hora (o Dio reaproveita o
  /// mesmo `RequestOptions` ao repetir uma requisição).
  final sentAuthorizations = <({String path, String? authorization})>[];

  /// Os `Authorization` enviados para [path], na ordem.
  List<String?> authorizationsTo(String path) => [
    for (final s in sentAuthorizations)
      if (s.path == path) s.authorization,
  ];

  /// Requisições para [path] (ex.: `auth/refresh/`).
  List<RequestOptions> to(String path) => [
    for (final r in requests)
      if (r.path == path) r,
  ];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    sentAuthorizations.add((
      path: options.path,
      authorization: options.headers['Authorization'] as String?,
    ));
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

/// Falha de rede (sem resposta do servidor).
Never offline(RequestOptions request) => throw DioException(
  requestOptions: request,
  type: DioExceptionType.connectionError,
);
