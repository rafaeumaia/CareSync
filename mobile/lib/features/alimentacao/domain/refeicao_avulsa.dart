import 'refeicao.dart';

/// Refeição registrada fora do plano do dia, pelo "Adicionar Refeição" (na
/// API: `FoodRecord` sem `meal_plan_item`).
class RefeicaoAvulsa {
  const RefeicaoAvulsa({
    required this.id,
    required this.name,
    required this.date,
    required this.time,
    required this.description,
    this.tipo,
  });

  final int id;
  final String name;

  /// Opcional: o formulário do app não tem tipo.
  final TipoRefeicao? tipo;

  /// Dia da refeição (sem horário).
  final DateTime date;

  /// Horário `HH:mm`, ou vazio se não informado.
  final String time;
  final String description;
}

/// Dados do formulário "Adicionar Refeição".
class RefeicaoAvulsaDraft {
  const RefeicaoAvulsaDraft({
    required this.name,
    required this.date,
    required this.time,
    required this.description,
    this.tipo,
  });

  final String name;
  final TipoRefeicao? tipo;
  final DateTime date;
  final String time;
  final String description;
}
