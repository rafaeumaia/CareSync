import 'dart:async';

import 'package:dio/dio.dart';

import '../storage/token_storage.dart';
import 'api_exception.dart';

/// Chaves de `RequestOptions.extra` usadas pela autenticação.
abstract final class AuthExtra {
  /// Requisição pública (login, cadastro, refresh, textos legais): sem
  /// `Authorization` e sem refresh automático.
  static const public = 'caresync.public';
  static const _retried = 'caresync.retried';
  static const _sentAccess = 'caresync.sent_access';
}

enum _RefreshResult { refreshed, expired, offline }

/// Envia `Authorization: Bearer <access>` e, quando uma requisição
/// autenticada volta com 401, renova o token e a repete **uma vez**.
///
/// - Um único refresh por vez (single-flight): requisições que recebem 401
///   ao mesmo tempo esperam o mesmo refresh e repetem com o token novo.
/// - Se o token já foi renovado por outra requisição (o 401 veio com um
///   token antigo), só repete, sem novo refresh.
/// - O refresh token novo (rotação) sempre substitui o anterior.
/// - Refresh recusado ou ausente: apaga os tokens, avisa
///   [onSessionExpired] e todas as requisições falham com
///   [SessionExpiredException]. Sem conexão no refresh, a sessão é mantida
///   e a requisição falha com [NetworkException].
/// - A sessão mudou durante o refresh (logout, ou login de outra conta): o
///   resultado é descartado. Os tokens novos não são gravados (a sessão
///   encerrada não "ressuscita") e a sessão atual não é apagada nem
///   encerrada; a requisição antiga falha com [SessionExpiredException].
class AuthInterceptor extends Interceptor {
  AuthInterceptor({
    required this._dio,
    required this._storage,
    required this.onSessionExpired,
    this.refreshPath = 'auth/refresh/',
  });

  final Dio _dio;
  final TokenStorage _storage;
  final String refreshPath;
  final void Function() onSessionExpired;

  Future<_RefreshResult>? _refreshing;

  static bool _isPublic(RequestOptions options) =>
      options.extra[AuthExtra.public] == true;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (!_isPublic(options)) {
      final access = await _storage.readAccessToken();
      if (access != null) {
        options.headers['Authorization'] = 'Bearer $access';
      }
      options.extra[AuthExtra._sentAccess] = access;
    }
    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    if (err.response?.statusCode != 401 ||
        _isPublic(options) ||
        options.extra[AuthExtra._retried] == true) {
      handler.next(err);
      return;
    }

    final sent = options.extra[AuthExtra._sentAccess];
    final current = await _storage.readAccessToken();
    final result = current != null && current != sent
        ? _RefreshResult
              .refreshed // outra requisição já renovou
        : await _refreshOnce();

    switch (result) {
      case _RefreshResult.expired:
        handler.reject(_withError(err, const SessionExpiredException()));
      case _RefreshResult.offline:
        handler.reject(_withError(err, const NetworkException()));
      case _RefreshResult.refreshed:
        options.extra[AuthExtra._retried] = true;
        try {
          handler.resolve(await _dio.fetch<dynamic>(options));
        } on DioException catch (retryError) {
          handler.reject(retryError);
        }
    }
  }

  Future<_RefreshResult> _refreshOnce() =>
      _refreshing ??= _refresh().whenComplete(() => _refreshing = null);

  Future<_RefreshResult> _refresh() async {
    final refresh = await _storage.readRefreshToken();
    if (refresh == null) return await _expire();
    // A sessão que pediu o refresh ainda é a do aparelho?
    Future<bool> sameSession() async =>
        await _storage.readRefreshToken() == refresh;
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        refreshPath,
        data: {'refresh': refresh},
        options: Options(extra: {AuthExtra.public: true}),
      );
      if (!await sameSession()) return _RefreshResult.expired;
      final body = response.data ?? const {};
      final access = body['access'];
      if (access is! String) return await _expire();
      // Rotação: o refresh novo substitui o usado (que vai para a blacklist).
      final rotated = body['refresh'];
      await _storage.saveTokens(
        AuthTokens(
          access: access,
          refresh: rotated is String ? rotated : refresh,
        ),
      );
      return _RefreshResult.refreshed;
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status == 400 || status == 401) {
        // Refresh recusado depois de um logout já é o fim daquela sessão:
        // nada a apagar nem a avisar (poderia ser a sessão de outra conta).
        if (!await sameSession()) return _RefreshResult.expired;
        return await _expire();
      }
      return _RefreshResult.offline;
    }
  }

  Future<_RefreshResult> _expire() async {
    await _storage.clear();
    onSessionExpired();
    return _RefreshResult.expired;
  }

  static DioException _withError(DioException original, ApiException error) =>
      original.copyWith(error: error);
}
