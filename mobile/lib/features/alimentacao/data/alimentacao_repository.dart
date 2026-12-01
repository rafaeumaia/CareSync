import '../../pacientes/data/paciente_repository.dart';
import '../domain/hidratacao.dart';
import '../domain/planejamento_semanal.dart';
import '../domain/refeicao.dart';
import '../domain/refeicao_avulsa.dart';

/// Contrato de acesso às refeições, à hidratação e ao planejamento semanal.
///
/// Hoje implementado em memória por [InMemoryAlimentacaoRepository]; a
/// implementação definitiva consumirá a API Django (CLAUDE.md), sem banco
/// local como fonte principal.
abstract interface class AlimentacaoRepository {
  Future<List<Refeicao>> fetchRefeicoes();
  Future<Refeicao> setRefeicaoCompleted(String id, {required bool completed});

  /// Refeições avulsas de hoje (na API: `food-records` de hoje sem
  /// `meal_plan_item`).
  Future<List<RefeicaoAvulsa>> fetchRefeicoesAvulsas();

  /// Registra uma refeição avulsa. Na API: `POST .../nutrition/food-records/`.
  Future<RefeicaoAvulsa> addRefeicaoAvulsa(RefeicaoAvulsaDraft draft);

  /// Registros de água de hoje e a meta.
  Future<Hidratacao> fetchHidratacao();

  /// Registra [amountMl] de água e devolve o registro criado. Na API:
  /// `POST .../nutrition/hydration/`.
  Future<RegistroAgua> addAgua(int amountMl);

  /// Remove um registro de água (ex.: "Desfazer"). Na API:
  /// `DELETE .../nutrition/hydration/{id}/`.
  Future<void> removeAgua(int registroId);
  Future<List<DiaPlanejamento>> fetchPlanejamentoSemanal();
}

/// Repositório em memória, iniciado com os dados fixos do protótipo
/// (`AlimentacaoScreen.tsx`). Os dados duram enquanto o app estiver aberto.
class InMemoryAlimentacaoRepository implements AlimentacaoRepository {
  /// [aguaMl]: registros de água iniciais de hoje (um por item).
  InMemoryAlimentacaoRepository({
    List<Refeicao>? refeicoes,
    List<int>? aguaMl,
    this.goalMl = 2000,
    List<DiaPlanejamento>? planejamento,
    DateTime Function()? clock,
  }) : _refeicoes = [...(refeicoes ?? seedRefeicoes)],
       _planejamento = [...(planejamento ?? seedPlanejamento)],
       _clock = clock ?? DateTime.now {
    for (final amount in aguaMl ?? seedAguaMl) {
      _agua.add(
        RegistroAgua(id: _nextId++, amountMl: amount, recordedAt: _clock()),
      );
    }
  }

  /// Dados iniciais de cada pessoa cuidada fictícia: os do protótipo para a
  /// Maria, outros para o José e nenhum registro para pessoas novas (só a
  /// meta de água padrão do app).
  factory InMemoryAlimentacaoRepository.forPaciente(
    String pacienteId,
  ) => switch (pacienteId) {
    PacientesMock.mariaId => InMemoryAlimentacaoRepository(),
    PacientesMock.joseId => InMemoryAlimentacaoRepository(
      refeicoes: seedRefeicoesJose,
      aguaMl: const [300, 300],
      planejamento: seedPlanejamentoJose,
    ),
    _ => InMemoryAlimentacaoRepository(
      refeicoes: const [],
      aguaMl: const [],
      planejamento: [
        for (final d in const ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'])
          DiaPlanejamento(label: d, status: StatusDiaPlanejamento.incompleto),
      ],
    ),
  };

  static const seedRefeicoesJose = [
    Refeicao(
      id: 'breakfast',
      name: 'Café da manhã',
      time: '08:00',
      tipo: TipoRefeicao.cafeDaManha,
      description: 'Mingau de aveia + banana',
      completed: true,
    ),
    Refeicao(
      id: 'lunch',
      name: 'Almoço',
      time: '12:30',
      tipo: TipoRefeicao.almoco,
      description: 'Peixe + purê + legumes',
      completed: false,
    ),
    Refeicao(
      id: 'dinner',
      name: 'Jantar',
      time: '19:30',
      tipo: TipoRefeicao.jantar,
      description: 'Sopa de legumes',
      completed: false,
    ),
  ];

  static const seedPlanejamentoJose = [
    DiaPlanejamento(label: 'Seg', status: StatusDiaPlanejamento.completo),
    DiaPlanejamento(label: 'Ter', status: StatusDiaPlanejamento.parcial),
    DiaPlanejamento(label: 'Qua', status: StatusDiaPlanejamento.parcial),
    DiaPlanejamento(label: 'Qui', status: StatusDiaPlanejamento.incompleto),
    DiaPlanejamento(label: 'Sex', status: StatusDiaPlanejamento.incompleto),
    DiaPlanejamento(label: 'Sáb', status: StatusDiaPlanejamento.incompleto),
    DiaPlanejamento(label: 'Dom', status: StatusDiaPlanejamento.incompleto),
  ];

  static const seedRefeicoes = [
    Refeicao(
      id: 'breakfast',
      name: 'Café da manhã',
      time: '07:00',
      tipo: TipoRefeicao.cafeDaManha,
      description: 'Leite + pão integral + fruta',
      completed: true,
    ),
    Refeicao(
      id: 'lunch',
      name: 'Almoço',
      time: '12:00',
      tipo: TipoRefeicao.almoco,
      description: 'Arroz + feijão + frango + salada',
      completed: true,
    ),
    Refeicao(
      id: 'snack',
      name: 'Lanche',
      time: '15:00',
      tipo: TipoRefeicao.lanche,
      description: 'Iogurte + castanhas',
      completed: false,
    ),
    Refeicao(
      id: 'dinner',
      name: 'Jantar',
      time: '19:00',
      tipo: TipoRefeicao.jantar,
      description: 'Sopa leve + legumes',
      completed: false,
    ),
  ];

  /// 1200 ml de água hoje, como no protótipo (`waterIntake` inicial).
  static const seedAguaMl = [500, 400, 300];

  static const seedPlanejamento = [
    DiaPlanejamento(label: 'Seg', status: StatusDiaPlanejamento.completo),
    DiaPlanejamento(label: 'Ter', status: StatusDiaPlanejamento.completo),
    DiaPlanejamento(label: 'Qua', status: StatusDiaPlanejamento.completo),
    DiaPlanejamento(label: 'Qui', status: StatusDiaPlanejamento.parcial),
    DiaPlanejamento(label: 'Sex', status: StatusDiaPlanejamento.incompleto),
    DiaPlanejamento(label: 'Sáb', status: StatusDiaPlanejamento.incompleto),
    DiaPlanejamento(label: 'Dom', status: StatusDiaPlanejamento.incompleto),
  ];

  final List<Refeicao> _refeicoes;

  /// Meta diária de água (na API: `daily_water_goal_ml` da pessoa).
  final int goalMl;
  final _agua = <RegistroAgua>[];
  final _avulsas = <RefeicaoAvulsa>[];
  final List<DiaPlanejamento> _planejamento;
  final DateTime Function() _clock;
  int _nextId = 1;

  @override
  Future<List<Refeicao>> fetchRefeicoes() async =>
      List.unmodifiable(_refeicoes);

  @override
  Future<Refeicao> setRefeicaoCompleted(
    String id, {
    required bool completed,
  }) async {
    final index = _refeicoes.indexWhere((r) => r.id == id);
    if (index < 0) throw StateError('Refeição $id não encontrada');
    final updated = _refeicoes[index].copyWith(completed: completed);
    _refeicoes[index] = updated;
    return updated;
  }

  @override
  Future<List<RefeicaoAvulsa>> fetchRefeicoesAvulsas() async =>
      List.unmodifiable(_avulsas);

  @override
  Future<RefeicaoAvulsa> addRefeicaoAvulsa(RefeicaoAvulsaDraft draft) async {
    final refeicao = RefeicaoAvulsa(
      id: _nextId++,
      name: draft.name,
      tipo: draft.tipo,
      date: draft.date,
      time: draft.time,
      description: draft.description,
    );
    _avulsas.add(refeicao);
    return refeicao;
  }

  @override
  Future<Hidratacao> fetchHidratacao() async =>
      Hidratacao.fromRegistros(goalMl: goalMl, registros: _agua);

  @override
  Future<RegistroAgua> addAgua(int amountMl) async {
    if (amountMl <= 0) {
      throw ArgumentError.value(amountMl, 'amountMl', 'deve ser positivo');
    }
    final registro = RegistroAgua(
      id: _nextId++,
      amountMl: amountMl,
      recordedAt: _clock(),
    );
    _agua.add(registro);
    return registro;
  }

  @override
  Future<void> removeAgua(int registroId) async =>
      _agua.removeWhere((r) => r.id == registroId);

  @override
  Future<List<DiaPlanejamento>> fetchPlanejamentoSemanal() async =>
      List.unmodifiable(_planejamento);
}
