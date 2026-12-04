import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/api/api_providers.dart';
import '../../../core/session/current_user.dart';
import '../../../core/session/logout_cleanup.dart';
import '../../../core/storage/active_care_recipient_store.dart';
import '../data/auth_api.dart';
import '../data/auth_repository.dart';
import '../data/legal_documents_repository.dart';
import '../domain/auth_state.dart';

final authApiProvider = Provider<AuthApi>(
  (ref) => AuthApi(ref.watch(apiClientProvider)),
);

/// Autenticação pela API Django.
final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => ApiAuthRepository(
    api: ref.watch(authApiProvider),
    storage: ref.watch(tokenStorageProvider),
  ),
);

/// Texto dos termos de uso e da política de privacidade (versão vigente na
/// API).
final legalDocumentsRepositoryProvider = Provider<LegalDocumentsRepository>(
  (ref) => ApiLegalDocumentsRepository(ref.watch(authApiProvider)),
);

/// A sessão do app. Começa restaurando os tokens salvos ([AuthRestoring]);
/// o roteador decide as telas a partir deste estado.
final authControllerProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);

class AuthController extends Notifier<AuthState> {
  AuthRepository get _repository => ref.read(authRepositoryProvider);

  @override
  AuthState build() {
    unawaited(Future.microtask(_restore));
    return const AuthRestoring();
  }

  Future<void> _restore() async {
    try {
      final user = await _repository.restoreSession();
      if (user == null) {
        // Sem sessão salva válida (nunca entrou, ou tokens recusados/
        // apagados): nada de uma sessão anterior fica no aparelho.
        await _clearLocalSession(null);
        if (state is AuthRestoring) state = const Unauthenticated();
        return;
      }
      state = Authenticated(user);
    } on ApiException {
      // Sem conexão ao abrir: volta ao login, mas os tokens continuam
      // salvos (a próxima abertura com rede restaura a sessão).
      state = const Unauthenticated();
    } on Object catch (error) {
      // Ex.: armazenamento seguro indisponível. Nunca loga tokens.
      debugPrint('Sessão: não foi possível restaurar (${error.runtimeType}).');
      state = const Unauthenticated();
    }
  }

  /// Entra com e-mail e senha. Lança [ApiException] (a tela mostra a
  /// mensagem); com sucesso, o roteador leva ao Início.
  Future<void> login({required String email, required String password}) async {
    final user = await _repository.login(email: email, password: password);
    // Um login novo nunca herda lembretes de uma sessão anterior neste
    // aparelho (ex.: outra conta que ficou salva sem conexão ao abrir): a
    // conta que entrou sincroniza os dela logo em seguida.
    await runLogoutCleanups(ref.read(logoutCleanupsProvider));
    state = Authenticated(user);
  }

  String? get _accountId => switch (state) {
    Authenticated(:final user) => user.id,
    _ => null,
  };

  /// Sai: primeiro apaga do aparelho o que é local da conta
  /// ([_clearLocalSession]) — mesmo sem rede —, depois encerra no servidor
  /// quando possível e sempre limpa a sessão local. Os dados em memória da
  /// conta são descartados com ela ([sessionAccountIdProvider]).
  Future<void> logout() async {
    await _clearLocalSession(_accountId);
    try {
      await _repository.logout();
    } finally {
      state = const Unauthenticated();
    }
  }

  /// A API recusou a renovação da sessão (os tokens já foram apagados pelo
  /// interceptor): volta ao login na hora e faz a mesma limpeza local do
  /// logout, sem nenhuma chamada de rede.
  Future<void> sessionExpired() async {
    final accountId = _accountId;
    if (state is! Unauthenticated) state = const Unauthenticated();
    await _clearLocalSession(accountId);
  }

  /// Ponto único de limpeza local ao encerrar a sessão (logout, sessão
  /// expirada, sessão salva inválida): as limpezas das features
  /// ([logoutCleanupsProvider], ex.: todos os lembretes de medicação) e a
  /// pessoa cuidada escolhida pela conta [accountId] neste aparelho.
  /// Nenhuma falha aqui impede o fim da sessão.
  Future<void> _clearLocalSession(String? accountId) async {
    await runLogoutCleanups(ref.read(logoutCleanupsProvider));
    if (accountId != null) await _clearActiveCareRecipient(accountId);
  }

  Future<void> _clearActiveCareRecipient(String accountId) async {
    try {
      await ref.read(activeCareRecipientStoreProvider).clear(accountId);
    } on Object catch (error) {
      debugPrint(
        'Sessão: preferência local não apagada (${error.runtimeType}).',
      );
    }
  }
}
