import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/medicacoes/state/medicacoes_providers.dart';

/// Limpeza local de uma feature ao sair da conta (ex.: notificações
/// agendadas no aparelho). Não deve depender da API.
typedef LogoutCleanup = Future<void> Function();

/// O que precisa ser apagado do aparelho no logout, antes de encerrar a
/// sessão. A autenticação só conhece esta lista; cada feature entra aqui
/// com o seu próprio método de limpeza.
final logoutCleanupsProvider = Provider<List<LogoutCleanup>>(
  (ref) => [
    // Lembretes de medicação: todos, pelo prefixo, sem consultar a API.
    ref.watch(medicacaoReminderSchedulerProvider).cancelAll,
  ],
);

/// Executa [cleanups] em ordem. A falha de uma limpeza não impede as
/// outras nem o logout.
Future<void> runLogoutCleanups(List<LogoutCleanup> cleanups) async {
  for (final cleanup in cleanups) {
    try {
      await cleanup();
    } on Object catch (error) {
      debugPrint('Logout: limpeza local falhou (${error.runtimeType}).');
    }
  }
}
