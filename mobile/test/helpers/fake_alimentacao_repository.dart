import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/features/alimentacao/data/alimentacao_repository.dart';
import 'package:caresync/features/alimentacao/domain/alimentacao_hoje.dart';
import 'package:caresync/features/alimentacao/domain/hidratacao.dart';
import 'package:caresync/features/alimentacao/domain/refeicao.dart';

import 'pacientes_mock.dart';

/// Dados de Alimentação de uma pessoa cuidada no [FakeAlimentacaoRepository].
class FakeNutricao {
  FakeNutricao({
    List<ItemPlanoAlimentar>? plano,
    List<RegistroRefeicao>? refeicoes,
    List<RegistroAgua>? agua,
    this.goalMl = 2000,
  }) : plano = [...?plano],
       refeicoes = [...?refeicoes],
       agua = [...?agua];

  final List<ItemPlanoAlimentar> plano;
  final List<RegistroRefeicao> refeicoes;
  final List<RegistroAgua> agua;
  int goalMl;
}

ItemPlanoAlimentar _item(
  int id,
  TipoRefeicao tipo,
  String name,
  String time,
  String description,
) => ItemPlanoAlimentar(
  id: id,
  tipo: tipo,
  name: name,
  time: time,
  description: description,
  position: id,
);

RegistroRefeicao _confirmacao(ItemPlanoAlimentar item, int id, DateTime day) =>
    RegistroRefeicao(
      id: id,
      mealPlanItemId: item.id,
      date: day,
      time: item.time,
      tipo: item.tipo,
      name: item.name,
      description: item.description,
    );

/// Maria, com os dados do protótipo e "hoje" = [today]:
/// - plano: café (1), almoço (2), lanche (3) e jantar (4);
/// - hoje: café e almoço confirmados; nos dias anteriores da semana, as 4
///   refeições confirmadas (semana: completo até ontem, hoje parcial);
/// - água: 500 + 400 + 300 = 1200 ml de 2000 ml.
FakeNutricao demoNutricaoMaria(DateTime today) {
  final day = DateTime(today.year, today.month, today.day);
  final plano = [
    _item(
      1,
      TipoRefeicao.cafeDaManha,
      'Café da manhã',
      '07:00',
      'Leite + pão integral + fruta',
    ),
    _item(
      2,
      TipoRefeicao.almoco,
      'Almoço',
      '12:00',
      'Arroz + feijão + frango + salada',
    ),
    _item(3, TipoRefeicao.lanche, 'Lanche', '15:00', 'Iogurte + castanhas'),
    _item(4, TipoRefeicao.jantar, 'Jantar', '19:00', 'Sopa leve + legumes'),
  ];
  var id = 100;
  final monday = DateTime(day.year, day.month, day.day - (day.weekday - 1));
  return FakeNutricao(
    plano: plano,
    refeicoes: [
      for (
        var d = monday;
        d.isBefore(day);
        d = DateTime(d.year, d.month, d.day + 1)
      )
        for (final item in plano) _confirmacao(item, ++id, d),
      _confirmacao(plano[0], ++id, day),
      _confirmacao(plano[1], ++id, day),
    ],
    agua: [
      for (final (i, ml) in [500, 400, 300].indexed)
        RegistroAgua(
          id: 1 + i,
          amountMl: ml,
          recordedAt: DateTime(day.year, day.month, day.day, 8 + i),
        ),
    ],
  );
}

/// José: plano com café (11), almoço (12) e jantar (13); café confirmado
/// hoje; 600 ml de água (300 + 300) de 1500 ml.
FakeNutricao demoNutricaoJose(DateTime today) {
  final day = DateTime(today.year, today.month, today.day);
  final plano = [
    _item(
      11,
      TipoRefeicao.cafeDaManha,
      'Café da manhã',
      '08:00',
      'Mingau de aveia + banana',
    ),
    _item(12, TipoRefeicao.almoco, 'Almoço', '12:30', 'Peixe + purê + legumes'),
    _item(13, TipoRefeicao.jantar, 'Jantar', '19:30', 'Sopa de legumes'),
  ];
  return FakeNutricao(
    plano: plano,
    refeicoes: [_confirmacao(plano[0], 500, day)],
    agua: [
      RegistroAgua(
        id: 51,
        amountMl: 300,
        recordedAt: DateTime(day.year, day.month, day.day, 9),
      ),
      RegistroAgua(
        id: 52,
        amountMl: 300,
        recordedAt: DateTime(day.year, day.month, day.day, 11),
      ),
    ],
    goalMl: 1500,
  );
}

/// [AlimentacaoRepository] em memória no lugar da API, com as regras dela:
/// "hoje" fixo ([today], o dia no fuso da pessoa), `completed` derivado dos
/// registros, confirmação idempotente, total real de água, restante nunca
/// negativo e percentual limitado a 100, filtros de dia. Registra as
/// chamadas e permite simular falhas e esperas (`on*`).
class FakeAlimentacaoRepository implements AlimentacaoRepository {
  FakeAlimentacaoRepository({
    required DateTime today,
    Map<String, FakeNutricao>? pessoas,
    DateTime Function()? clock,
  }) : hoje = DateTime(today.year, today.month, today.day),
       _pessoas = {...?pessoas},
       _clock =
           clock ?? (() => DateTime(today.year, today.month, today.day, 10));

  /// Maria e José com os dados de demonstração.
  factory FakeAlimentacaoRepository.demo({required DateTime today}) =>
      FakeAlimentacaoRepository(
        today: today,
        pessoas: {
          PacientesMock.mariaId: demoNutricaoMaria(today),
          PacientesMock.joseId: demoNutricaoJose(today),
        },
      );

  /// "Hoje" no fuso da pessoa (o `date` de `today/`).
  final DateTime hoje;
  final Map<String, FakeNutricao> _pessoas;
  final DateTime Function() _clock;
  var _nextId = 1000;

  /// Ex.: `today p`, `food-records p from=2026-10-19 to=2026-10-21`,
  /// `confirm p 3`, `create-food p`, `add-water p 200`, `delete-water p 7`.
  final calls = <String>[];

  /// Corpo de cada refeição avulsa criada.
  final foodBodies = <Map<String, dynamic>>[];

  Future<void> Function(String pacienteId)? onToday;
  Future<void> Function(String pacienteId)? onFoodRecords;
  Future<void> Function(String pacienteId)? onMealPlan;

  /// Corpo de cada criação/edição de item do plano.
  final planBodies = <Map<String, dynamic>>[];
  Future<void> Function()? onWrite;

  FakeNutricao of(String pacienteId) =>
      _pessoas.putIfAbsent(pacienteId, FakeNutricao.new);

  /// Remove sem passar pela API ("outro cuidador excluiu").
  void removeWaterDirectly(String pacienteId, int id) =>
      of(pacienteId).agua.removeWhere((r) => r.id == id);

  static String _day(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  @override
  Future<AlimentacaoHoje> today(String pacienteId) async {
    calls.add('today $pacienteId');
    await onToday?.call(pacienteId);
    final p = of(pacienteId);
    final doDia = [
      for (final r in p.refeicoes)
        if (r.date == hoje) r,
    ];
    final plano = [
      for (final item in p.plano)
        if (item.isActive) item,
    ]..sort((a, b) => a.position.compareTo(b.position));
    final ids = {for (final i in plano) i.id};
    return AlimentacaoHoje(
      date: hoje,
      refeicoes: [
        for (final item in plano)
          Refeicao(
            item: item,
            registro: doDia
                .where((r) => r.mealPlanItemId == item.id)
                .firstOrNull,
          ),
      ],
      outrosRegistros: [
        for (final r in doDia)
          if (!ids.contains(r.mealPlanItemId)) r,
      ],
      hidratacao: Hidratacao.fromRegistros(
        goalMl: p.goalMl,
        registros: [
          for (final r in p.agua)
            if (DateTime(
                  r.recordedAt.year,
                  r.recordedAt.month,
                  r.recordedAt.day,
                ) ==
                hoje)
              r,
        ],
      ),
    );
  }

  @override
  Future<List<ItemPlanoAlimentar>> listMealPlan(
    String pacienteId, {
    bool active = true,
  }) async {
    calls.add('meal-plan $pacienteId active=$active');
    await onMealPlan?.call(pacienteId);
    return [
      for (final item in of(pacienteId).plano)
        if (item.isActive == active) item,
    ];
  }

  ItemPlanoAlimentar _withFields(
    ItemPlanoAlimentar old,
    Map<String, dynamic> f, {
    int? id,
    int? position,
  }) => ItemPlanoAlimentar(
    id: id ?? old.id,
    tipo: f.containsKey('meal_type')
        ? TipoRefeicao.fromApi(f['meal_type'])!
        : old.tipo,
    name: f.containsKey('name') ? f['name'] as String : old.name,
    time: f.containsKey('time') ? (f['time'] as String?) ?? '' : old.time,
    description: f.containsKey('description')
        ? f['description'] as String
        : old.description,
    position: position ?? old.position,
    isActive: f.containsKey('is_active')
        ? f['is_active'] as bool
        : old.isActive,
  );

  static void _validate(Map<String, dynamic> f) {
    if (f.containsKey('name') && (f['name'] as String).trim().isEmpty) {
      throw const ValidationException(
        fieldErrors: {
          'name': ['Informe o nome da refeição.'],
        },
      );
    }
  }

  @override
  Future<ItemPlanoAlimentar> createMealPlanItem(
    String pacienteId,
    ItemPlanoDraft draft,
  ) async {
    calls.add('create-plan $pacienteId ${draft.tipo.apiValue}');
    final body = draft.toJson();
    planBodies.add(body);
    await onWrite?.call();
    _validate(body);
    final plano = of(pacienteId).plano;
    final last = plano.isEmpty
        ? -1
        : plano.map((i) => i.position).reduce((a, b) => a > b ? a : b);
    final item = _withFields(
      ItemPlanoAlimentar(
        id: 0,
        tipo: draft.tipo,
        name: '',
        time: '',
        description: '',
      ),
      body,
      id: _nextId++,
      position: last + 1,
    );
    plano.add(item);
    return item;
  }

  @override
  Future<ItemPlanoAlimentar> updateMealPlanItem(
    String pacienteId,
    int id,
    Map<String, dynamic> fields,
  ) async {
    calls.add('update-plan $pacienteId $id ${fields.keys.join(',')}');
    planBodies.add(fields);
    await onWrite?.call();
    _validate(fields);
    final plano = of(pacienteId).plano;
    final index = plano.indexWhere((i) => i.id == id);
    if (index < 0) throw const NotFoundException();
    // Os registros já feitos guardam uma cópia: não mudam.
    return plano[index] = _withFields(plano[index], fields);
  }

  @override
  Future<void> deleteMealPlanItem(String pacienteId, int id) async {
    calls.add('delete-plan $pacienteId $id');
    await onWrite?.call();
    final p = of(pacienteId);
    final before = p.plano.length;
    p.plano.removeWhere((i) => i.id == id);
    if (p.plano.length == before) throw const NotFoundException();
    // `on_delete=SET_NULL`: os registros continuam, sem o item.
    for (var i = 0; i < p.refeicoes.length; i++) {
      final r = p.refeicoes[i];
      if (r.mealPlanItemId == id) {
        p.refeicoes[i] = RegistroRefeicao(
          id: r.id,
          date: r.date,
          name: r.name,
          time: r.time,
          tipo: r.tipo,
          description: r.description,
        );
      }
    }
  }

  @override
  Future<List<RegistroRefeicao>> listFoodRecords(
    String pacienteId, {
    DateTime? date,
    DateTime? from,
    DateTime? to,
  }) async {
    calls.add(
      [
        'food-records $pacienteId',
        if (date != null) 'date=${_day(date)}',
        if (from != null) 'from=${_day(from)}',
        if (to != null) 'to=${_day(to)}',
      ].join(' '),
    );
    await onFoodRecords?.call(pacienteId);
    return [
      for (final r in of(pacienteId).refeicoes)
        if ((date == null || r.date == date) &&
            (from == null || !r.date.isBefore(from)) &&
            (to == null || !r.date.isAfter(to)))
          r,
    ]..sort((a, b) => b.date.compareTo(a.date));
  }

  @override
  Future<RegistroRefeicao> confirmMeal(
    String pacienteId,
    int planItemId,
  ) async {
    calls.add('confirm $pacienteId $planItemId');
    await onWrite?.call();
    final p = of(pacienteId);
    final item = p.plano.where((i) => i.id == planItemId).firstOrNull;
    if (item == null) {
      throw const ValidationException(
        fieldErrors: {
          'meal_plan_item': ['Refeição planejada não encontrada.'],
        },
      );
    }
    final existing = p.refeicoes
        .where((r) => r.mealPlanItemId == planItemId && r.date == hoje)
        .firstOrNull;
    if (existing != null) return existing;
    final record = _confirmacao(item, _nextId++, hoje);
    p.refeicoes.add(record);
    return record;
  }

  @override
  Future<RegistroRefeicao> createFoodRecord(
    String pacienteId,
    RefeicaoAvulsaDraft draft,
  ) async {
    calls.add('create-food $pacienteId');
    foodBodies.add(draft.toJson());
    await onWrite?.call();
    final record = RegistroRefeicao(
      id: _nextId++,
      date: hoje,
      name: draft.name,
      time: draft.time,
      description: draft.description,
    );
    of(pacienteId).refeicoes.add(record);
    return record;
  }

  @override
  Future<RegistroRefeicao> updateFoodRecord(
    String pacienteId,
    int id,
    Map<String, dynamic> fields,
  ) async {
    calls.add('update-food $pacienteId $id ${fields.keys.join(',')}');
    foodBodies.add(fields);
    await onWrite?.call();
    _validate(fields);
    final refeicoes = of(pacienteId).refeicoes;
    final index = refeicoes.indexWhere((r) => r.id == id);
    if (index < 0) throw const NotFoundException();
    final old = refeicoes[index];
    return refeicoes[index] = RegistroRefeicao(
      id: old.id,
      mealPlanItemId: old.mealPlanItemId,
      date: old.date,
      tipo: old.tipo,
      name: fields.containsKey('name') ? fields['name'] as String : old.name,
      time: fields.containsKey('time')
          ? (fields['time'] as String?) ?? ''
          : old.time,
      description: fields.containsKey('description')
          ? fields['description'] as String
          : old.description,
    );
  }

  @override
  Future<void> deleteFoodRecord(String pacienteId, int id) async {
    calls.add('delete-food $pacienteId $id');
    await onWrite?.call();
    final refeicoes = of(pacienteId).refeicoes;
    final before = refeicoes.length;
    refeicoes.removeWhere((r) => r.id == id);
    if (refeicoes.length == before) throw const NotFoundException();
  }

  /// Remove sem passar pela API ("outro cuidador desfez").
  void removeFoodDirectly(String pacienteId, int id) =>
      of(pacienteId).refeicoes.removeWhere((r) => r.id == id);

  @override
  Future<RegistroAgua> addHydration(String pacienteId, int amountMl) async {
    calls.add('add-water $pacienteId $amountMl');
    await onWrite?.call();
    final record = RegistroAgua(
      id: _nextId++,
      amountMl: amountMl,
      recordedAt: _clock(),
    );
    of(pacienteId).agua.add(record);
    return record;
  }

  @override
  Future<void> deleteHydration(String pacienteId, int registroId) async {
    calls.add('delete-water $pacienteId $registroId');
    await onWrite?.call();
    final agua = of(pacienteId).agua;
    final before = agua.length;
    agua.removeWhere((r) => r.id == registroId);
    if (agua.length == before) throw const NotFoundException();
  }
}
