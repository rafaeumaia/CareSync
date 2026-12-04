import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/api/api_providers.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../data/indicadores_repository.dart';
import '../domain/indicador.dart';

/// Indicadores pela API.
final indicadoresRepositoryProvider = Provider<IndicadoresRepository>(
  (ref) => ApiIndicadoresRepository(ref.watch(apiClientProvider)),
);

/// Medições da pessoa cuidada ativa no período (7/30/90 dias, terminando
/// hoje): só o período é pedido à API (`from`/`to`).
///
/// Cada pessoa + período é um estado próprio: trocar a pessoa recria o
/// notifier (respostas atrasadas da anterior são descartadas) e cada
/// período é um item da família (a resposta de um período nunca aparece em
/// outro). Liberado quando a tela não o observa mais. Sem pessoa ativa, a
/// lista é vazia e nada é pedido à API.
final indicadoresProvider = AsyncNotifierProvider.autoDispose
    .family<IndicadoresNotifier, List<IndicatorRecord>, ChartPeriod>(
      IndicadoresNotifier.new,
      retry: _semRepeticao,
    );

Duration? _semRepeticao(int retryCount, Object error) => null;

/// Alteração pedida sem pessoa cuidada ativa (a tela impede isso antes).
class SemPacienteAtivoException implements Exception {
  const SemPacienteAtivoException();

  static const message =
      'Cadastre ou selecione uma pessoa cuidada para registrar indicadores.';

  @override
  String toString() => message;
}

/// A medição foi excluída por outra pessoa (404 ao editar ou excluir).
const medicaoIndisponivelMessage =
    'Esta medição não está mais disponível. A lista foi atualizada.';

class IndicadoresNotifier extends AsyncNotifier<List<IndicatorRecord>> {
  IndicadoresNotifier(this.period);

  final ChartPeriod period;

  /// Pessoa e "hoje" desta lista (fixos: mudar recria o notifier).
  String? _pacienteId;
  DateTime? _today;

  /// Muda a cada alteração local, para uma confirmação antiga da API não
  /// sobrescrever uma alteração mais nova.
  var _version = 0;

  @override
  Future<List<IndicatorRecord>> build() {
    final pacienteId = ref.watch(pacienteAtivoIdProvider);
    // Dia da pessoa cuidada (fuso dela), não o do aparelho.
    final today = ref.watch(pacienteHojeProvider);
    _pacienteId = pacienteId;
    _today = today;
    if (pacienteId == null) return Future.value(const []);
    return _load(ref.watch(indicadoresRepositoryProvider), pacienteId, today);
  }

  Future<List<IndicatorRecord>> _load(
    IndicadoresRepository repository,
    String pacienteId,
    DateTime today,
  ) => repository.list(
    pacienteId,
    from: period.start(today),
    to: DateTime(today.year, today.month, today.day),
  );

  /// Busca de novo (ex.: "Tentar novamente").
  void reload() => ref.invalidateSelf();

  bool _isCurrent(String pacienteId) =>
      ref.mounted &&
      _pacienteId == pacienteId &&
      ref.read(pacienteAtivoIdProvider) == pacienteId;

  String _pacienteAtivo() =>
      ref.read(pacienteAtivoIdProvider) ??
      (throw const SemPacienteAtivoException());

  /// Se a medição cai neste período (dias locais, de `start` a hoje).
  bool _inPeriod(IndicatorRecord record) {
    final today = _today!;
    final day = DateTime(
      record.measuredAt.year,
      record.measuredAt.month,
      record.measuredAt.day,
    );
    return !day.isBefore(period.start(today)) &&
        !day.isAfter(DateTime(today.year, today.month, today.day));
  }

  /// Aplica uma alteração local (se a lista ainda for de [pacienteId]) e
  /// confirma com a API em seguida.
  void _apply(
    String pacienteId,
    IndicadoresRepository repository,
    List<IndicatorRecord> Function(List<IndicatorRecord> records) change,
  ) {
    if (!_isCurrent(pacienteId)) return;
    final current = state.value;
    if (current != null) {
      _version++;
      state = AsyncData(change(current));
    }
    unawaited(_confirmWithApi(pacienteId, repository));
  }

  /// Confirma a lista com a API, sem indicador de carregamento. Falha (ex.:
  /// sem conexão) mantém a lista local.
  Future<void> _confirmWithApi(
    String pacienteId,
    IndicadoresRepository repository,
  ) async {
    if (!_isCurrent(pacienteId)) return;
    final version = ++_version;
    try {
      final fresh = await _load(repository, pacienteId, _today!);
      if (_isCurrent(pacienteId) && version == _version) {
        state = AsyncData(fresh);
      }
    } on Object {
      // A lista local continua valendo.
    }
  }

  List<IndicatorRecord> _without(List<IndicatorRecord> records, int id) => [
    for (final r in records)
      if (r.id != id) r,
  ];

  /// Registra uma medição; cards e gráficos mudam na hora (se ela cair no
  /// período).
  Future<IndicatorRecord> add(IndicatorRecordDraft draft) async {
    final pacienteId = _pacienteAtivo();
    final repository = ref.read(indicadoresRepositoryProvider);
    final created = await repository.create(pacienteId, draft);
    _apply(
      pacienteId,
      repository,
      (records) => [...records, if (_inPeriod(created)) created],
    );
    return created;
  }

  /// Corrige [original] (mesmo tipo): só o que mudou é enviado. Devolve
  /// `false` se não havia nada a salvar. Se outra pessoa já excluiu a
  /// medição (404), ela sai da lista e o erro é repassado.
  Future<bool> edit(
    IndicatorRecord original,
    IndicatorRecordDraft draft,
  ) async {
    final pacienteId = _pacienteAtivo();
    final repository = ref.read(indicadoresRepositoryProvider);
    final fields = draft.patchFrom(original);
    if (fields.isEmpty) return false;
    final IndicatorRecord updated;
    try {
      updated = await repository.update(pacienteId, original.id, fields);
    } on NotFoundException {
      _apply(pacienteId, repository, (r) => _without(r, original.id));
      rethrow;
    }
    _apply(
      pacienteId,
      repository,
      (records) => [
        ..._without(records, original.id),
        if (_inPeriod(updated)) updated,
      ],
    );
    return true;
  }

  /// Exclui a medição. Se outra pessoa já a excluiu (404), ela sai da lista
  /// do mesmo jeito e o erro é repassado (a tela avisa).
  Future<void> delete(IndicatorRecord record) async {
    final pacienteId = _pacienteAtivo();
    final repository = ref.read(indicadoresRepositoryProvider);
    try {
      await repository.delete(pacienteId, record.id);
    } on NotFoundException {
      _apply(pacienteId, repository, (r) => _without(r, record.id));
      rethrow;
    }
    _apply(pacienteId, repository, (r) => _without(r, record.id));
  }
}
