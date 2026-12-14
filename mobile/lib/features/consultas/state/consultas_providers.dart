import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/api/api_providers.dart';
import '../../../core/session/current_user.dart';
import '../../pacientes/state/pacientes_providers.dart';
import '../data/consulta_repository.dart';
import '../domain/consulta.dart';

/// Consultas pela API.
final consultaRepositoryProvider = Provider<ConsultaRepository>(
  (ref) => ApiConsultaRepository(ref.watch(apiClientProvider)),
);

/// As abas da tela, cada uma com o filtro `upcoming` da API.
enum ConsultasAba {
  proximas(upcoming: true),
  passadas(upcoming: false);

  const ConsultasAba({required this.upcoming});

  final bool upcoming;
}

/// Consultas de uma aba, da pessoa cuidada ativa, na ordem da API. Cada aba
/// só é buscada quando é aberta e é liberada ao sair da tela (a próxima
/// abertura busca de novo).
///
/// Trocar a pessoa ativa refaz a busca e descarta a resposta pendente da
/// pessoa anterior (o notifier é recriado). Sem pessoa ativa (lista de
/// pessoas carregando, ou conta sem pessoas), a lista é vazia e nada é
/// pedido à API.
final consultasProvider = AsyncNotifierProvider.autoDispose
    .family<ConsultasNotifier, List<Consulta>, ConsultasAba>(
      ConsultasNotifier.new,
      retry: _semRepeticao,
    );

/// Falhas aparecem na hora, com "Tentar novamente".
Duration? _semRepeticao(int retryCount, Object error) => null;

class ConsultasNotifier extends AsyncNotifier<List<Consulta>> {
  ConsultasNotifier(this.aba);

  final ConsultasAba aba;

  /// Pessoa desta lista (fixa: trocar a pessoa recria o notifier).
  String? _pacienteId;

  /// Muda a cada alteração local, para uma confirmação antiga da API não
  /// sobrescrever uma alteração mais nova.
  var _version = 0;

  @override
  Future<List<Consulta>> build() async {
    final pacienteId = ref.watch(pacienteAtivoIdProvider);
    _pacienteId = pacienteId;
    if (pacienteId == null) return const [];
    return ref
        .watch(consultaRepositoryProvider)
        .list(pacienteId, upcoming: aba.upcoming);
  }

  /// Busca de novo (ex.: "Tentar novamente" depois de uma falha).
  void reload() => ref.invalidateSelf();

  /// Esta lista ainda é a da pessoa ativa [pacienteId]. Depois de uma troca
  /// de pessoa, o notifier antigo pode continuar montado até a próxima
  /// leitura; por isso a pessoa ativa também é conferida.
  bool _isCurrent(String pacienteId) =>
      ref.mounted &&
      _pacienteId == pacienteId &&
      ref.read(pacienteAtivoIdProvider) == pacienteId;

  /// Aplica na lista uma consulta salva ([saved], que entra ou sai desta aba
  /// pela data) ou removida ([removedId]) da pessoa [pacienteId], e depois
  /// confirma a lista com a API, sem indicador de carregamento. Lista ainda
  /// carregando ou com erro é buscada de novo.
  void _applyChange(
    String pacienteId, {
    required DateTime today,
    Consulta? saved,
    int? removedId,
  }) {
    if (!_isCurrent(pacienteId)) return;
    final current = state;
    if (current is! AsyncData<List<Consulta>>) {
      ref.invalidateSelf();
      return;
    }
    final id = saved?.id ?? removedId;
    final next = [
      for (final c in current.value)
        if (c.id != id) c,
      if (saved != null && saved.isUpcoming(today) == aba.upcoming) saved,
    ]..sort(compareConsultas);
    state = AsyncData(next);
    _confirmWithApi(pacienteId);
  }

  Future<void> _confirmWithApi(String pacienteId) async {
    final version = ++_version;
    try {
      final fresh = await ref
          .read(consultaRepositoryProvider)
          .list(pacienteId, upcoming: aba.upcoming);
      if (_isCurrent(pacienteId) && version == _version && state.hasValue) {
        state = AsyncData(fresh);
      }
    } on Object {
      // Sem confirmação (ex.: sem conexão): a lista local continua valendo.
    }
  }
}

/// Alterações de consultas da pessoa ativa. Lançam `ApiException`; com
/// erro, as listas não mudam (exceto 404: a consulta some das listas, que
/// são buscadas de novo, para não ficar um item que já não existe).
final consultasActionsProvider = Provider<ConsultasActions>(
  ConsultasActions.new,
);

/// Pedida uma alteração de consulta sem pessoa cuidada ativa (a tela impede
/// isso antes).
class SemPacienteAtivoException implements Exception {
  const SemPacienteAtivoException();

  static const message =
      'Cadastre ou selecione uma pessoa cuidada para adicionar consultas.';

  @override
  String toString() => message;
}

class ConsultasActions {
  ConsultasActions(this._ref);

  final Ref _ref;

  ConsultaRepository get _repository => _ref.read(consultaRepositoryProvider);

  String _pacienteAtivo() =>
      _ref.read(pacienteAtivoIdProvider) ??
      (throw const SemPacienteAtivoException());

  Future<Consulta> create(ConsultaDraft draft) async {
    final pacienteId = _pacienteAtivo();
    final created = await _repository.create(pacienteId, draft);
    _apply(pacienteId, saved: created);
    return created;
  }

  /// Envia só os campos alterados em relação a [original]; sem alteração,
  /// nada é enviado.
  Future<Consulta> edit(Consulta original, ConsultaDraft draft) {
    final patch = ConsultaPatch.between(original, draft);
    if (patch.isEmpty) return Future.value(original);
    return _save(
      original.id,
      (pacienteId) => _repository.update(pacienteId, original.id, patch),
    );
  }

  Future<Consulta> setStatus(Consulta consulta, ConsultaStatus status) =>
      setStatusById(consulta.id, status);

  /// Muda só a situação da consulta [id] (ex.: pela tela inicial, que tem
  /// só o resumo dela). As abas abertas são atualizadas como em [setStatus].
  Future<Consulta> setStatusById(int id, ConsultaStatus status) =>
      _save(id, (pacienteId) => _repository.setStatus(pacienteId, id, status));

  Future<void> delete(Consulta consulta) async {
    final pacienteId = _pacienteAtivo();
    try {
      await _repository.delete(pacienteId, consulta.id);
    } on NotFoundException {
      _apply(pacienteId, removedId: consulta.id);
      rethrow;
    }
    _apply(pacienteId, removedId: consulta.id);
  }

  Future<Consulta> _save(
    int id,
    Future<Consulta> Function(String pacienteId) request,
  ) async {
    final pacienteId = _pacienteAtivo();
    try {
      final saved = await request(pacienteId);
      _apply(pacienteId, saved: saved);
      return saved;
    } on NotFoundException {
      _apply(pacienteId, removedId: id);
      rethrow;
    }
  }

  /// Atualiza as abas abertas, se a pessoa ainda for a ativa (uma resposta
  /// que chega depois da troca de pessoa não toca a lista da nova pessoa).
  void _apply(String pacienteId, {Consulta? saved, int? removedId}) {
    if (_ref.read(pacienteAtivoIdProvider) != pacienteId) return;
    final today = _ref.read(currentDateProvider);
    for (final aba in ConsultasAba.values) {
      final provider = consultasProvider(aba);
      if (!_ref.exists(provider)) continue;
      _ref
          .read(provider.notifier)
          ._applyChange(
            pacienteId,
            today: today,
            saved: saved,
            removedId: removedId,
          );
    }
  }
}
