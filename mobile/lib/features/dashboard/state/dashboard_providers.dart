import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/api/api_providers.dart';
import '../../alimentacao/state/alimentacao_providers.dart';
import '../../consultas/domain/consulta.dart' show ConsultaStatus;
import '../../consultas/state/consultas_providers.dart';
import '../../medicacoes/state/medicacoes_providers.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../data/dashboard_repository.dart';
import '../domain/dashboard_summary.dart';

/// Resumo do Início pela API (`care-recipients/{uuid}/today/`).
final dashboardRepositoryProvider = Provider<DashboardRepository>(
  (ref) => ApiDashboardRepository(ref.watch(apiClientProvider)),
);

/// Resumo de hoje da pessoa cuidada ativa: uma chamada ao endpoint agregado
/// (a Home não chama Consultas, Medicamentos, Alimentação nem Indicadores).
///
/// `null`: sem pessoa ativa (nada é pedido à API). Trocar a pessoa recria o
/// notifier: respostas pendentes da anterior são descartadas. Sem cache
/// persistente: liberado quando a Home sai da árvore.
final dashboardSummaryProvider =
    AsyncNotifierProvider.autoDispose<DashboardNotifier, DashboardSummary?>(
      DashboardNotifier.new,
      retry: _semRepeticao,
    );

/// A pessoa cuidada do resumo não está mais disponível (404).
const pessoaIndisponivelMessage =
    'Esta pessoa cuidada não está mais disponível. A lista foi atualizada.';

Duration? _semRepeticao(int retryCount, Object error) => null;

/// A tarefa mudou no servidor antes (ex.: medicamento desativado ou
/// consulta excluída por outro cuidador): o resumo foi atualizado.
const tarefaIndisponivelMessage =
    'Esta tarefa não está mais disponível. O resumo foi atualizado.';

class DashboardNotifier extends AsyncNotifier<DashboardSummary?> {
  /// Pessoa destes dados (fixa: trocar a pessoa recria o notifier).
  String? _pacienteId;

  /// Muda a cada busca, para uma resposta antiga não sobrescrever a nova.
  var _version = 0;

  @override
  Future<DashboardSummary?> build() async {
    final pacienteId = ref.watch(pacienteAtivoIdProvider);
    _pacienteId = pacienteId;
    final version = ++_version;
    if (pacienteId == null) return null;
    try {
      return await ref.watch(dashboardRepositoryProvider).today(pacienteId);
    } on NotFoundException {
      // A pessoa deixou de estar disponível (ex.: vínculo removido): a lista
      // de pessoas é reconciliada, sem dashboard "fantasma".
      if (_isCurrent(pacienteId) && version == _version) {
        ref.read(pacientesProvider.notifier).reload();
      }
      rethrow;
    }
  }

  /// Tarefas com alteração em andamento ([DashboardTask.key]): toques
  /// repetidos não geram pedidos duplicados.
  final _pendingTasks = <String>{};

  /// Busca de novo com indicador de carregamento (ex.: "Tentar novamente").
  void reload() => ref.invalidateSelf();

  /// Marca [task] como feita, ou desfaz (se já estava feita), pelo mesmo
  /// endpoint da tela da área (não há um sistema de tarefas à parte):
  /// - dose: cria ou apaga a tomada (como em Medicamentos);
  /// - refeição planejada: cria ou apaga o registro de hoje (como em
  ///   Alimentação);
  /// - consulta: situação "realizada" ou de volta a "agendada" (como em
  ///   Consultas; cancelar continua só em Consultas).
  ///
  /// O card muda na hora e o resumo é confirmado com a API em seguida; as
  /// telas das áreas buscam de novo ao serem abertas. Devolve `false` se a
  /// tarefa já está sendo alterada. Com erro, nada muda e o erro é
  /// repassado (404: o resumo é buscado de novo).
  Future<bool> alternarTarefa(DashboardTask task) async {
    final pacienteId = _pacienteId;
    if (pacienteId == null || !_isCurrent(pacienteId)) return false;
    if (!_pendingTasks.add(task.key)) return false;
    try {
      final DashboardSummary Function(DashboardSummary) change;
      try {
        change = await _persistir(pacienteId, task);
      } on NotFoundException {
        unawaited(refresh());
        rethrow;
      }
      final current = state.value;
      if (_isCurrent(pacienteId) && current != null) {
        _version++;
        state = AsyncData(change(current));
      }
      _avisarOutrasTelas(task.type);
      unawaited(refresh());
      return true;
    } finally {
      _pendingTasks.remove(task.key);
    }
  }

  Future<DashboardSummary Function(DashboardSummary)> _persistir(
    String pacienteId,
    DashboardTask task,
  ) async {
    switch (task.type) {
      case DashboardTaskType.medication:
        final dose = task.dose!;
        final repository = ref.read(medicacaoRepositoryProvider);
        if (dose.taken) {
          await repository.undoTaken(
            pacienteId,
            dose.medicationId,
            dose.intakeId!,
          );
          return (DashboardSummary s) => s.withDose(dose);
        }
        final intake = await repository.markTaken(
          pacienteId,
          dose.medicationId,
          scheduleId: dose.scheduleId,
        );
        return (DashboardSummary s) => s.withDose(dose, intakeId: intake.id);
      case DashboardTaskType.meal:
        final refeicao = task.refeicao!;
        final repository = ref.read(alimentacaoRepositoryProvider);
        if (refeicao.completed) {
          try {
            await repository.deleteFoodRecord(
              pacienteId,
              refeicao.foodRecordId!,
            );
          } on NotFoundException {
            // Já desfeita: o estado final é o mesmo.
          }
          return (DashboardSummary s) => s.withRefeicao(refeicao.planItemId);
        }
        final registro = await repository.confirmMeal(
          pacienteId,
          refeicao.planItemId,
        );
        return (DashboardSummary s) =>
            s.withRefeicao(refeicao.planItemId, foodRecordId: registro.id);
      case DashboardTaskType.appointment:
        final consulta = task.consulta!;
        final status = consulta.status == ConsultaStatus.realizada
            ? ConsultaStatus.agendada
            : ConsultaStatus.realizada;
        final saved = await ref
            .read(consultasActionsProvider)
            .setStatusById(consulta.id, status);
        return (DashboardSummary s) =>
            s.withConsultaStatus(consulta.id, saved.status);
    }
  }

  /// As telas das áreas que estiverem montadas buscam de novo (as que não
  /// estão buscam ao abrir): nunca ficam com um estado diferente do Início.
  void _avisarOutrasTelas(DashboardTaskType type) {
    switch (type) {
      case DashboardTaskType.medication:
        if (ref.exists(medicacoesProvider)) ref.invalidate(medicacoesProvider);
      case DashboardTaskType.meal:
        if (ref.exists(alimentacaoHojeProvider)) {
          ref.invalidate(alimentacaoHojeProvider);
        }
      case DashboardTaskType.appointment:
        // `ConsultasActions` já atualiza as abas abertas.
        break;
    }
  }

  bool _isCurrent(String pacienteId) =>
      ref.mounted &&
      _pacienteId == pacienteId &&
      ref.read(pacienteAtivoIdProvider) == pacienteId;

  /// Busca de novo sem indicador de carregamento (ex.: ao voltar ao Início
  /// depois de mudar dados em outra tela). Só aplica a resposta se ainda for
  /// da pessoa ativa e a mais recente; com erro, mantém os dados (ou, se a
  /// tela estava em erro, busca de novo com carregamento).
  Future<void> refresh() async {
    final pacienteId = _pacienteId;
    if (pacienteId == null || !_isCurrent(pacienteId)) return;
    if (state is! AsyncData) {
      if (!state.isLoading) reload();
      return;
    }
    final version = ++_version;
    try {
      final fresh = await ref
          .read(dashboardRepositoryProvider)
          .today(pacienteId);
      if (_isCurrent(pacienteId) && version == _version) {
        state = AsyncData(fresh);
      }
    } on Object {
      // Os dados atuais continuam valendo.
    }
  }
}

/// Data do aparelho, usada só como rótulo enquanto não há resumo (sem
/// pessoa ou carregando). Com resumo, o Início usa o `date` da API (fuso da
/// pessoa cuidada). Sobrescrevível em testes.
final todayProvider = Provider<DateTime>((ref) => DateTime.now());
