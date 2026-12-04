import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/medicacoes/state/medicacoes_providers.dart';

/// Limpeza local de uma feature ao sair da conta (ex.: notificações
/// agendadas no aparelho). Não deve depender da API.
typedef LogoutCleanup = Future<void> Function();

/// O que precisa ser apagado do aparelho quando a sessão termina, por
/// qualquer caminho: logout manual (com ou sem rede), sessão expirada
/// (refresh recusado) ou sessão salva inválida ao abrir o app. A
/// autenticação só conhece esta lista; cada feature entra aqui com o seu
/// próprio método de limpeza (sem dependência de Auth nas features).
final logoutCleanupsProvider = Provider<List<LogoutCleanup>>(
  (ref) => [
    // Lembretes de medicação: todos, pelo payload, sem consultar a API; e
    // sincronizações em andamento descartadas.
    ref.watch(medicacaoReminderSyncProvider).endSession,
  ],
);

/// Executa [cleanups] em ordem. A falha de uma limpeza não impede as
/// outras nem o logout.
Future<void> runLogoutCleanups(List<LogoutCleanup> cleanups) async {
  for (final cleanup in cleanups) {
    try {
      await cleanup();
    } on Object catch (error) {
      debugPrint('Fim da sessão: limpeza local falhou (${error.runtimeType}).');
    }
  }
}
