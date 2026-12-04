import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../../core/api/api_exception.dart';
import '../../../core/api/api_providers.dart';
import '../../../core/notifications/local_notification_gateway.dart';
import '../../../core/session/current_user.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../data/medicacao_reminder_scheduler.dart';
import '../data/medicacao_repository.dart';
import '../domain/medicacao.dart';

/// Medicamentos pela API.
final medicacaoRepositoryProvider = Provider<MedicacaoRepository>(
  (ref) => ApiMedicacaoRepository(ref.watch(apiClientProvider)),
);

/// Lembretes locais das medicações.
final medicacaoReminderSchedulerProvider = Provider<MedicacaoReminderScheduler>(
  (ref) =>
      MedicacaoReminderScheduler(ref.watch(localNotificationGatewayProvider)),
);

// Lembretes ---------------------------------------------------------------

/// Sincroniza os lembretes locais com a API (`me/medications/`): os
/// medicamentos ativos de todas as pessoas cuidadas (não arquivadas) da
/// conta. Sem polling: ver [medicacaoReminderAutoSyncProvider] e
/// [medicacaoReminderLifecycleSyncProvider] para quando roda.
final medicacaoReminderSyncProvider = Provider<MedicacaoReminderSync>(
  MedicacaoReminderSync.new,
);

/// O fluxo único dos lembretes de medicação da conta:
/// - [sync]: busca `me/medications/` e reconcilia (cria, atualiza, cancela
///   obsoletos; nunca toca em outras features). Idempotente;
/// - [endSession]: cancela todos ao encerrar a sessão (logout ou expiração),
///   sem rede.
class MedicacaoReminderSync {
  MedicacaoReminderSync(this._ref);

  final Ref _ref;

  /// Sincronização em andamento (single-flight).
  Future<void>? _running;

  /// Pedida de novo enquanto uma rodava: roda mais uma vez ao terminar
  /// (pode ter havido uma alteração depois da busca em andamento).
  var _again = false;

  /// Muda a cada sessão encerrada: um resultado buscado antes disso nunca
  /// é agendado depois.
  var _generation = 0;

  /// Última sincronização concluída com resposta da API.
  DateTime? lastSuccess;

  /// Pedidos simultâneos compartilham a mesma execução: uma única busca e
  /// uma única reconciliação. Com [afterChange] (pedido logo depois de
  /// alterar medicamentos ou pessoas), se uma busca já estava em andamento
  /// ela pode ter saído antes da alteração: roda mais uma vez ao terminar.
  ///
  /// Sem sessão, não faz nada. Falha da API (sem conexão, timeout, sessão
  /// expirada) mantém os lembretes atuais: só uma resposta válida pode
  /// cancelar lembretes. Uma resposta que chega depois da troca ou do fim
  /// da sessão é descartada.
  Future<void> sync({bool afterChange = false}) {
    if (_running case final running?) {
      if (afterChange) _again = true;
      return running;
    }
    return _running = _loop().whenComplete(() => _running = null);
  }

  Future<void> _loop() async {
    do {
      _again = false;
      await _syncOnce();
    } while (_again);
  }

  Future<void> _syncOnce() async {
    final accountId = _ref.read(sessionAccountIdProvider);
    if (accountId == null) return;
    final generation = _generation;
    bool isCurrent() =>
        _generation == generation &&
        _ref.read(sessionAccountIdProvider) == accountId;
    final repository = _ref.read(medicacaoRepositoryProvider);
    final scheduler = _ref.read(medicacaoReminderSchedulerProvider);
    final clock = _ref.read(clockProvider);
    final List<MedicacaoDaConta> medicacoes;
    try {
      medicacoes = await repository.listForAccount();
    } on Object catch (error) {
      debugPrint(
        'Lembretes de medicação: sem sincronizar (${error.runtimeType}).',
      );
      return;
    }
    if (!isCurrent()) return;
    lastSuccess = clock();
    await scheduler.sync(medicacoes, isCurrent: isCurrent);
  }

  /// Fim da sessão (logout manual, sessão expirada, sessão salva inválida):
  /// descarta sincronizações em andamento e cancela todos os lembretes de
  /// medicação do aparelho, pelo `payload` (as outras features ficam). Não
  /// usa a rede.
  Future<void> endSession() {
    _generation++;
    _again = false;
    lastSuccess = null;
    return _ref.read(medicacaoReminderSchedulerProvider).cancelAll();
  }
}

/// Sincroniza os lembretes ao entrar na conta (login ou sessão restaurada),
/// a cada troca de conta e quando as pessoas cuidadas da conta mudam de um
/// jeito que afeta os lembretes (pessoa arquivada ou nova, fuso alterado).
/// Observado pelo app.
final medicacaoReminderAutoSyncProvider = Provider<void>((ref) {
  if (ref.watch(sessionAccountIdProvider) == null) return;
  final sync = ref.read(medicacaoReminderSyncProvider);
  unawaited(Future(sync.sync));

  Set<String>? pessoas;
  ref.listen(pacientesProvider, (_, next) {
    if (next.isLoading || !next.hasValue) return;
    final current = {
      for (final p in next.requireValue) '${p.id} ${p.timezone}',
    };
    final changed = pessoas != null && !setEquals(pessoas, current);
    pessoas = current;
    if (changed) unawaited(sync.sync(afterChange: true));
  }, fireImmediately: true);
});

/// Ao voltar ao primeiro plano, confere os lembretes com a API (outro
/// cuidador pode ter alterado medicamentos em outro aparelho). Sem polling:
/// só no retorno, e no máximo uma vez a cada [resumeInterval] desde a
/// última sincronização bem-sucedida (o diálogo de permissão, por exemplo,
/// também tira e devolve o app ao primeiro plano). Observado pelo app.
final medicacaoReminderLifecycleSyncProvider = Provider<void>((ref) {
  final listener = AppLifecycleListener(
    onResume: () => unawaited(syncOnResume(ref.read)),
  );
  ref.onDispose(listener.dispose);
});

const resumeInterval = Duration(minutes: 5);

/// Leitura de providers (`ref.read` ou `container.read`).
typedef ProviderReader = T Function<T>(ProviderListenable<T> provider);

/// O que o retorno ao primeiro plano faz (separado para testes).
Future<void> syncOnResume(ProviderReader read) async {
  if (read(sessionAccountIdProvider) == null) return;
  final sync = read(medicacaoReminderSyncProvider);
  final last = sync.lastSuccess;
  final now = read(clockProvider)();
  if (last != null && now.difference(last) < resumeInterval) return;
  await sync.sync();
}

// Medicamentos da pessoa ativa ----------------------------------------------

/// Medicamentos ativos da pessoa e as doses de hoje: uma única fonte para a
/// tela (lista e "tomado" vêm juntos da API, nunca de um booleano local).
class MedicacoesView {
  const MedicacoesView({
    required this.medicacoes,
    required this.doses,
    this.date,
  });

  static const empty = MedicacoesView(medicacoes: [], doses: {});

  final List<Medicacao> medicacoes;

  /// Doses de hoje por medicamento. Sem entrada: ainda não confirmadas
  /// pela API (ex.: medicamento recém-cadastrado).
  final Map<int, List<DoseMedicacao>> doses;

  /// "Hoje" segundo a API (fuso da pessoa).
  final DateTime? date;

  List<DoseMedicacao>? dosesOf(int medicacaoId) => doses[medicacaoId];

  MedicacoesView copyWith({
    List<Medicacao>? medicacoes,
    Map<int, List<DoseMedicacao>>? doses,
  }) => MedicacoesView(
    medicacoes: medicacoes ?? this.medicacoes,
    doses: doses ?? this.doses,
    date: date,
  );
}

/// Medicamentos da pessoa cuidada ativa, com as doses de hoje. Liberado ao
/// sair da tela (a próxima abertura busca de novo).
///
/// Trocar a pessoa ativa refaz a busca e descarta respostas pendentes da
/// anterior (o notifier é recriado). Sem pessoa ativa, a lista é vazia e
/// nada é pedido à API.
final medicacoesProvider =
    AsyncNotifierProvider.autoDispose<MedicacoesNotifier, MedicacoesView>(
      MedicacoesNotifier.new,
      retry: _semRepeticao,
    );

Duration? _semRepeticao(int retryCount, Object error) => null;

/// Alteração pedida sem pessoa cuidada ativa (a tela impede isso antes).
class SemPacienteAtivoException implements Exception {
  const SemPacienteAtivoException();

  static const message =
      'Cadastre ou selecione uma pessoa cuidada para adicionar medicações.';

  @override
  String toString() => message;
}

/// Mensagens de reconciliação (outro cuidador mudou os dados antes).
const medicacaoIndisponivelMessage =
    'Este medicamento não está mais disponível. A lista foi atualizada.';
const doseJaDesmarcadaMessage =
    'Esta dose já tinha sido desmarcada. A lista foi atualizada.';

class MedicacoesNotifier extends AsyncNotifier<MedicacoesView> {
  /// Pessoa desta lista (fixa: trocar a pessoa recria o notifier).
  String? _pacienteId;

  /// Muda a cada alteração local, para uma confirmação antiga da API não
  /// sobrescrever uma alteração mais nova.
  var _version = 0;

  /// Doses com marcação em andamento (`medicamento:dose`): toques
  /// repetidos não geram requisições duplicadas.
  final _pendingDoses = <String>{};

  @override
  Future<MedicacoesView> build() async {
    final pacienteId = ref.watch(pacienteAtivoIdProvider);
    _pacienteId = pacienteId;
    if (pacienteId == null) return MedicacoesView.empty;
    return _load(ref.watch(medicacaoRepositoryProvider), pacienteId);
  }

  static Future<MedicacoesView> _load(
    MedicacaoRepository repository,
    String pacienteId,
  ) async {
    final results = await Future.wait([
      repository.list(pacienteId),
      repository.today(pacienteId),
    ], eagerError: true);
    final today = results[1] as DosesDeHoje;
    return MedicacoesView(
      medicacoes: results[0] as List<Medicacao>,
      doses: today.byMedication,
      date: today.date,
    );
  }

  /// Busca de novo (ex.: "Tentar novamente").
  void reload() => ref.invalidateSelf();

  bool _isCurrent(String pacienteId) =>
      ref.mounted &&
      _pacienteId == pacienteId &&
      ref.read(pacienteAtivoIdProvider) == pacienteId;

  String _pacienteAtivo() =>
      ref.read(pacienteAtivoIdProvider) ??
      (throw const SemPacienteAtivoException());

  /// Aplica uma alteração local (se a lista ainda for de [pacienteId]).
  void _update(
    String pacienteId,
    MedicacoesView Function(MedicacoesView view) change,
  ) {
    if (!_isCurrent(pacienteId)) return;
    final current = state.value;
    if (current == null) return;
    _version++;
    state = AsyncData(change(current));
  }

  /// Confirma a lista com a API, sem indicador de carregamento. Falha (ex.:
  /// sem conexão) mantém a lista local.
  Future<void> _confirmWithApi(
    String pacienteId,
    MedicacaoRepository repository,
  ) async {
    if (!_isCurrent(pacienteId)) return;
    final version = ++_version;
    try {
      final fresh = await _load(repository, pacienteId);
      if (_isCurrent(pacienteId) && version == _version) {
        state = AsyncData(fresh);
      }
    } on Object {
      // A lista local continua valendo.
    }
  }

  /// Erros que indicam que os dados do servidor mudaram: a lista é buscada
  /// de novo para não ficar um estado que não existe mais.
  static bool _staleData(Object error) =>
      error is NotFoundException ||
      error is ConflictException ||
      error is ValidationException;

  Medicacao? _find(int id) {
    for (final m in state.value?.medicacoes ?? const <Medicacao>[]) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// Cadastra o medicamento com os horários (uma transação na API).
  Future<Medicacao> add(MedicacaoDraft draft) async {
    final pacienteId = _pacienteAtivo();
    final repository = ref.read(medicacaoRepositoryProvider);
    final reminders = ref.read(medicacaoReminderSyncProvider);
    final created = await repository.create(pacienteId, draft);
    _update(
      pacienteId,
      (view) => view.copyWith(medicacoes: [...view.medicacoes, created]),
    );
    unawaited(_confirmWithApi(pacienteId, repository));
    unawaited(reminders.sync(afterChange: true));
    return created;
  }

  /// Salva a edição de [original]. A API não tem uma operação única para
  /// isso; os passos são, em ordem previsível:
  /// 1. nome e dosagem (erros de campo antes de mexer nos horários);
  /// 2. remove os horários que saíram (o histórico de tomadas não muda);
  /// 3. frequência (a API só aceita quando os horários combinam com ela);
  /// 4. adiciona os horários novos.
  /// Depois, com sucesso ou falha, a lista é buscada de novo: a tela sempre
  /// mostra o que ficou salvo no servidor. Sem mudanças, nada é enviado e
  /// devolve `false`.
  Future<bool> edit(Medicacao original, MedicacaoDraft draft) async {
    final pacienteId = _pacienteAtivo();
    final repository = ref.read(medicacaoRepositoryProvider);
    final reminders = ref.read(medicacaoReminderSyncProvider);
    // Se uma tentativa anterior salvou parte, compara com o estado atual.
    final base = _find(original.id) ?? original;
    final id = base.id;
    final fields = {
      if (draft.name != base.name) 'name': draft.name,
      if (draft.dosage != base.dosage) 'dosage': draft.dosage,
    };
    final frequencyChanged = draft.frequency != base.frequency;
    final wanted = {for (final s in draft.schedules) s.key};
    final existing = {for (final s in base.schedules) s.key};
    final removed = [
      for (final s in base.schedules)
        if (!wanted.contains(s.key)) s,
    ];
    final added = [
      for (final s in draft.schedules)
        if (!existing.contains(s.key)) s,
    ];
    if (fields.isEmpty &&
        !frequencyChanged &&
        removed.isEmpty &&
        added.isEmpty) {
      return false;
    }

    try {
      if (fields.isNotEmpty) await repository.update(pacienteId, id, fields);
      for (final s in removed) {
        try {
          await repository.removeSchedule(pacienteId, id, s.id!);
        } on NotFoundException {
          // Já removido por outra pessoa: o objetivo foi atingido.
        }
      }
      if (frequencyChanged) {
        await repository.update(pacienteId, id, {
          'frequency': draft.frequency.apiValue,
        });
      }
      for (final s in added) {
        await repository.addSchedule(pacienteId, id, s);
      }
    } finally {
      await _confirmWithApi(pacienteId, repository);
      unawaited(reminders.sync(afterChange: true));
    }
    return true;
  }

  /// Desativa o medicamento (a API mantém o histórico): sai da lista e os
  /// lembretes dele são cancelados.
  Future<void> deactivate(Medicacao medicacao) async {
    final pacienteId = _pacienteAtivo();
    final repository = ref.read(medicacaoRepositoryProvider);
    final scheduler = ref.read(medicacaoReminderSchedulerProvider);
    final reminders = ref.read(medicacaoReminderSyncProvider);
    void removeLocally() => _update(
      pacienteId,
      (view) => view.copyWith(
        medicacoes: [
          for (final m in view.medicacoes)
            if (m.id != medicacao.id) m,
        ],
      ),
    );
    try {
      await repository.deactivate(pacienteId, medicacao.id);
    } on NotFoundException {
      removeLocally();
      unawaited(_confirmWithApi(pacienteId, repository));
      rethrow;
    }
    removeLocally();
    await scheduler.cancelFor(medicacao);
    unawaited(_confirmWithApi(pacienteId, repository));
    unawaited(reminders.sync(afterChange: true));
  }

  /// Marca [dose] de [medicacao] como tomada (cria a tomada na API).
  /// Devolve `false` se a dose já estava tomada ou já está sendo marcada.
  Future<bool> markTaken(Medicacao medicacao, DoseMedicacao dose) =>
      _changeDose(medicacao, dose, taken: true);

  /// Desfaz a tomada de [dose] (apaga o registro na API). Se outra pessoa já
  /// desfez (404), a lista é atualizada e o erro informa isso.
  Future<bool> undoTaken(Medicacao medicacao, DoseMedicacao dose) =>
      _changeDose(medicacao, dose, taken: false);

  Future<bool> _changeDose(
    Medicacao medicacao,
    DoseMedicacao dose, {
    required bool taken,
  }) async {
    if (dose.taken == taken) return false;
    final pacienteId = _pacienteAtivo();
    final key = '${medicacao.id}:${dose.key}';
    if (!_pendingDoses.add(key)) return false;
    final repository = ref.read(medicacaoRepositoryProvider);
    try {
      final TomadaMedicacao? intake;
      if (taken) {
        intake = await repository.markTaken(
          pacienteId,
          medicacao.id,
          scheduleId: dose.scheduleId,
        );
      } else {
        await repository.undoTaken(pacienteId, medicacao.id, dose.intake!.id);
        intake = null;
      }
      // Só esta dose muda; as outras doses do medicamento continuam iguais.
      _update(
        pacienteId,
        (view) => view.copyWith(
          doses: {
            ...view.doses,
            medicacao.id: [
              for (final d in view.doses[medicacao.id] ?? const [])
                d.sameDose(dose) ? d.withIntake(intake) : d,
            ],
          },
        ),
      );
      unawaited(_confirmWithApi(pacienteId, repository));
      return true;
    } on Object catch (error) {
      if (_staleData(error)) {
        unawaited(_confirmWithApi(pacienteId, repository));
      }
      rethrow;
    } finally {
      _pendingDoses.remove(key);
    }
  }
}
