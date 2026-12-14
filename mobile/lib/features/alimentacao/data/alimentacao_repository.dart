import '../../../core/api/api_client.dart';
import '../../pacientes/domain/paciente.dart' show formatApiDate;
import '../domain/alimentacao_hoje.dart';
import '../domain/hidratacao.dart';
import '../domain/refeicao.dart';

/// Alimentação e hidratação de uma pessoa cuidada ([pacienteId] é o UUID
/// dela na API).
abstract interface class AlimentacaoRepository {
  /// Refeições planejadas de hoje (com `completed`), outras refeições de
  /// hoje e a hidratação com a meta. "Hoje" é o dia no fuso da pessoa.
  Future<AlimentacaoHoje> today(String pacienteId);

  /// Plano alimentar (só os itens ativos, ou só os desativados).
  Future<List<ItemPlanoAlimentar>> listMealPlan(
    String pacienteId, {
    bool active = true,
  });

  /// Adiciona um item ao fim do plano.
  Future<ItemPlanoAlimentar> createMealPlanItem(
    String pacienteId,
    ItemPlanoDraft draft,
  );

  /// Edita um item do plano ([fields] já no formato da API). Os registros
  /// já feitos não mudam (guardam uma cópia).
  Future<ItemPlanoAlimentar> updateMealPlanItem(
    String pacienteId,
    int id,
    Map<String, dynamic> fields,
  );

  /// Exclui um item do plano. Os registros já feitos a partir dele
  /// continuam no histórico (com `meal_plan_item` vazio).
  Future<void> deleteMealPlanItem(String pacienteId, int id);

  /// Histórico de refeições, das mais recentes para as mais antigas. [date],
  /// [from] e [to] (inclusivos) são dias no fuso da pessoa.
  Future<List<RegistroRefeicao>> listFoodRecords(
    String pacienteId, {
    DateTime? date,
    DateTime? from,
    DateTime? to,
  });

  /// Confirma a refeição planejada de hoje ("Confirmar refeição"): cria o
  /// registro dela (ou devolve o existente, se já foi confirmada).
  Future<RegistroRefeicao> confirmMeal(String pacienteId, int planItemId);

  /// Registra uma refeição avulsa de hoje ("Adicionar Refeição").
  Future<RegistroRefeicao> createFoodRecord(
    String pacienteId,
    RefeicaoAvulsaDraft draft,
  );

  /// Corrige um registro de refeição ([fields] já no formato da API: nome,
  /// horário, descrição). O item do plano e o dia não mudam.
  Future<RegistroRefeicao> updateFoodRecord(
    String pacienteId,
    int id,
    Map<String, dynamic> fields,
  );

  /// Apaga um registro de refeição: desfaz a confirmação de uma refeição
  /// planejada (o item do plano continua) ou exclui uma avulsa.
  Future<void> deleteFoodRecord(String pacienteId, int id);

  /// Registra [amountMl] de água agora e devolve o registro criado.
  Future<RegistroAgua> addHydration(String pacienteId, int amountMl);

  /// Remove um registro de água ("Desfazer" ou exclusão no histórico).
  Future<void> deleteHydration(String pacienteId, int registroId);
}

/// [AlimentacaoRepository] pela API Django:
/// `care-recipients/{uuid}/nutrition/` (`today/`, `meal-plan/`,
/// `food-records/` e `hydration/`).
class ApiAlimentacaoRepository implements AlimentacaoRepository {
  const ApiAlimentacaoRepository(this._client);

  final ApiClient _client;

  static String _base(String pacienteId) =>
      'care-recipients/$pacienteId/nutrition/';

  static RegistroRefeicao _foodRecord(dynamic json) =>
      RegistroRefeicao.fromJson(json as Map<String, dynamic>);

  @override
  Future<AlimentacaoHoje> today(String pacienteId) async =>
      AlimentacaoHoje.fromJson(
        await _client.get('${_base(pacienteId)}today/') as Map<String, dynamic>,
      );

  @override
  Future<List<ItemPlanoAlimentar>> listMealPlan(
    String pacienteId, {
    bool active = true,
  }) async => [
    for (final item in await _client.get(
      '${_base(pacienteId)}meal-plan/',
      query: {'active': active ? 'true' : 'false'},
    ) as List)
      ItemPlanoAlimentar.fromJson(item as Map<String, dynamic>),
  ];

  static ItemPlanoAlimentar _planItem(dynamic json) =>
      ItemPlanoAlimentar.fromJson(json as Map<String, dynamic>);

  @override
  Future<ItemPlanoAlimentar> createMealPlanItem(
    String pacienteId,
    ItemPlanoDraft draft,
  ) async => _planItem(
    await _client.post('${_base(pacienteId)}meal-plan/', data: draft.toJson()),
  );

  @override
  Future<ItemPlanoAlimentar> updateMealPlanItem(
    String pacienteId,
    int id,
    Map<String, dynamic> fields,
  ) async => _planItem(
    await _client.patch('${_base(pacienteId)}meal-plan/$id/', data: fields),
  );

  @override
  Future<void> deleteMealPlanItem(String pacienteId, int id) =>
      _client.delete('${_base(pacienteId)}meal-plan/$id/');

  @override
  Future<List<RegistroRefeicao>> listFoodRecords(
    String pacienteId, {
    DateTime? date,
    DateTime? from,
    DateTime? to,
  }) async => [
    for (final item in await _client.get(
      '${_base(pacienteId)}food-records/',
      query: {
        if (date != null) 'date': formatApiDate(date),
        if (from != null) 'from': formatApiDate(from),
        if (to != null) 'to': formatApiDate(to),
      },
    ) as List)
      _foodRecord(item),
  ];

  @override
  Future<RegistroRefeicao> confirmMeal(
    String pacienteId,
    int planItemId,
  ) async => _foodRecord(
    await _client.post(
      '${_base(pacienteId)}food-records/',
      data: {'meal_plan_item': planItemId},
    ),
  );

  @override
  Future<RegistroRefeicao> createFoodRecord(
    String pacienteId,
    RefeicaoAvulsaDraft draft,
  ) async => _foodRecord(
    await _client.post(
      '${_base(pacienteId)}food-records/',
      data: draft.toJson(),
    ),
  );

  @override
  Future<RegistroRefeicao> updateFoodRecord(
    String pacienteId,
    int id,
    Map<String, dynamic> fields,
  ) async => _foodRecord(
    await _client.patch('${_base(pacienteId)}food-records/$id/', data: fields),
  );

  @override
  Future<void> deleteFoodRecord(String pacienteId, int id) =>
      _client.delete('${_base(pacienteId)}food-records/$id/');

  @override
  Future<RegistroAgua> addHydration(String pacienteId, int amountMl) async =>
      RegistroAgua.fromJson(
        await _client.post(
          '${_base(pacienteId)}hydration/',
          data: {'amount_ml': amountMl},
        ) as Map<String, dynamic>,
      );

  @override
  Future<void> deleteHydration(String pacienteId, int registroId) =>
      _client.delete('${_base(pacienteId)}hydration/$registroId/');
}
