import 'package:flutter/foundation.dart';

import '../../../core/notifications/local_notification_gateway.dart';
import '../domain/medicacao.dart';
import '../domain/medicacao_reminder.dart';

/// Agenda e cancela os lembretes locais das medicações (um por horário).
///
/// Não depende da API: recebe os medicamentos já buscados (ver
/// `MedicacaoReminderSync`), então pode ser testado só com o gateway.
class MedicacaoReminderScheduler {
  MedicacaoReminderScheduler(this._gateway, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static const channel = NotificationChannel(
    id: 'medicacoes_lembretes',
    name: 'Lembretes de medicação',
    description: 'Avisos nos horários programados das medicações.',
  );

  final LocalNotificationGateway _gateway;
  final DateTime Function() _clock;

  /// Sincronizações em sequência (nunca intercaladas).
  Future<void> _queue = Future.value();

  var _permissionRequested = false;

  /// Pede a permissão de notificações uma vez por execução do app (o
  /// sistema também não repete o pedido depois de recusado). Recusar não
  /// afeta os medicamentos: os lembretes só não aparecem.
  Future<void> requestPermissions() {
    if (_permissionRequested) return Future.value();
    _permissionRequested = true;
    return _guard(_gateway.requestPermissions);
  }

  /// Deixa o aparelho com exatamente os lembretes de [medicacoes]: cancela
  /// lembretes de medicação que não correspondem a nenhum horário atual
  /// (horário removido, medicamento desativado, outra conta, versões
  /// anteriores do app) e (re)agenda os atuais, cada um com o id estável do
  /// horário — sincronizar de novo substitui, nunca duplica.
  ///
  /// [isCurrent] é conferido já na vez desta sincronização na fila: se a
  /// sessão acabou enquanto ela esperava (ex.: logout com [cancelAll] já
  /// enfileirado), nada é agendado.
  Future<void> sync(
    List<MedicacaoDaConta> medicacoes, {
    bool Function()? isCurrent,
  }) => _enqueue(() async {
    if (isCurrent != null && !isCurrent()) return;
    final now = _clock();
    final reminders = {
      for (final item in medicacoes)
        for (final r in planMedicacaoReminders(item, now: now))
          r.notificationId: r,
    };
    for (final p in await _gateway.pending()) {
      final isMedicacao =
          p.payload?.startsWith(medicacaoReminderPayloadPrefix) ?? false;
      if (isMedicacao && !reminders.containsKey(p.id)) {
        await _gateway.cancel(p.id);
      }
    }
    for (final r in reminders.values) {
      await _gateway.cancel(r.notificationId);
      await _gateway.schedule(
        ScheduledNotification(
          id: r.notificationId,
          channel: channel,
          title: r.title,
          body: r.body,
          firstOccurrence: r.firstOccurrence,
          repeat: switch (r.recurrence) {
            ReminderRecurrence.daily => NotificationRepeat.daily,
            ReminderRecurrence.weekly => NotificationRepeat.weekly,
          },
          payload: r.payload,
        ),
      );
    }
  });

  /// Cancela todos os lembretes do medicamento [medicacao] (ex.: logo após
  /// desativá-lo, mesmo antes da próxima sincronização).
  Future<void> cancelFor(Medicacao medicacao) => _enqueue(() async {
    final prefix = medicacaoReminderPayloadPrefixFor(medicacao.id);
    for (final s in medicacao.schedules) {
      if (s.id case final id?) {
        await _gateway.cancel(medicacaoNotificationId(id));
      }
    }
    for (final p in await _gateway.pending()) {
      if (p.payload?.startsWith(prefix) ?? false) await _gateway.cancel(p.id);
    }
  });

  /// Cancela todos os lembretes de medicação do aparelho (de qualquer
  /// pessoa ou conta), identificados pelo prefixo do `payload`; as
  /// notificações de outras features ficam. Não depende da API: usado ao
  /// sair da conta. Entra na fila, depois de uma sincronização em andamento.
  Future<void> cancelAll() => _enqueue(() async {
    for (final p in await _gateway.pending()) {
      if (p.payload?.startsWith(medicacaoReminderPayloadPrefix) ?? false) {
        await _gateway.cancel(p.id);
      }
    }
  });

  Future<void> _enqueue(Future<void> Function() action) =>
      _queue = _queue.then((_) => _guard(action));

  /// Falhas de notificação nunca interrompem o uso das medicações.
  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      // Só o tipo: a mensagem do plugin pode trazer o texto do lembrete.
      debugPrint('Lembretes de medicação: falha (${error.runtimeType}).');
    }
  }
}
