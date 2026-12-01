import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/api/api_providers.dart';
import '../../../core/session/current_user.dart';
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
      state = user == null ? const Unauthenticated() : Authenticated(user);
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
    state = Authenticated(user);
  }

  /// Sai: encerra no servidor quando possível e sempre limpa a sessão local.
  /// Os dados em memória da conta são descartados com ela
  /// ([sessionAccountIdProvider]).
  Future<void> logout() async {
    try {
      await _repository.logout();
    } finally {
      state = const Unauthenticated();
    }
  }

  /// A API recusou a renovação da sessão (os tokens já foram apagados).
  void sessionExpired() {
    if (state is! Unauthenticated) state = const Unauthenticated();
  }
}
