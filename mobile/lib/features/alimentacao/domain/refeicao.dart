/// Tipo da refeição (na API: `meal_type`), que define o ícone do card
/// (`Coffee`, `Sun`, `Sandwich`, `Moon` no protótipo).
enum TipoRefeicao {
  cafeDaManha('cafe_da_manha', 'Café da manhã'),
  almoco('almoco', 'Almoço'),
  lanche('lanche', 'Lanche'),
  jantar('jantar', 'Jantar');

  const TipoRefeicao(this.apiValue, this.label);

  final String apiValue;

  /// Nome exibido (o mesmo da API).
  final String label;

  /// Tipo da API; vazio ou nulo (refeição avulsa sem tipo) vira `null`. Um
  /// valor desconhecido é erro de contrato.
  static TipoRefeicao? fromApi(Object? value) {
    if (value == null || value == '') return null;
    for (final tipo in values) {
      if (tipo.apiValue == value) return tipo;
    }
    throw FormatException('Tipo de refeição desconhecido: $value');
  }
}

/// Item do plano alimentar (na API: `MealPlanItem`): uma refeição que se
/// repete todo dia. É planejamento, não histórico.
class ItemPlanoAlimentar {
  const ItemPlanoAlimentar({
    required this.id,
    required this.tipo,
    required this.name,
    required this.time,
    required this.description,
    this.position = 0,
    this.isActive = true,
  });

  factory ItemPlanoAlimentar.fromJson(Map<String, dynamic> json) =>
      ItemPlanoAlimentar(
        id: json['id'] as int,
        tipo:
            TipoRefeicao.fromApi(json['meal_type']) ??
            (throw const FormatException('Item do plano sem tipo')),
        name: json['name'] as String,
        time: (json['time'] as String?) ?? '',
        description: (json['description'] as String?) ?? '',
        position: (json['position'] as int?) ?? 0,
        isActive: (json['is_active'] as bool?) ?? true,
      );

  final int id;
  final TipoRefeicao tipo;
  final String name;

  /// Horário `HH:mm`, ou vazio se o plano não tem horário.
  final String time;
  final String description;
  final int position;
  final bool isActive;
}

/// Dados do formulário de um item do plano alimentar (criar ou editar),
/// só com os campos de `MealPlanItem`. Sem `position`: a API põe o item
/// novo no fim do plano.
class ItemPlanoDraft {
  const ItemPlanoDraft({
    required this.tipo,
    required this.name,
    this.time = '',
    this.description = '',
  });

  final TipoRefeicao tipo;
  final String name;

  /// Horário `HH:mm`, ou vazio (sem horário).
  final String time;
  final String description;

  Map<String, dynamic> toJson() => {
    'meal_type': tipo.apiValue,
    'name': name,
    'time': time.isEmpty ? null : time,
    'description': description,
  };

  /// Só os campos que mudaram em relação a [original] (vazio: nada a
  /// salvar).
  Map<String, dynamic> patchFrom(ItemPlanoAlimentar original) => {
    if (tipo != original.tipo) 'meal_type': tipo.apiValue,
    if (name != original.name) 'name': name,
    if (time != original.time) 'time': time.isEmpty ? null : time,
    if (description != original.description) 'description': description,
  };
}

/// Refeição registrada num dia (na API: `FoodRecord`): a confirmação de uma
/// refeição planejada ([mealPlanItemId]) ou uma refeição avulsa. Guarda uma
/// cópia dos dados do plano: mudar o plano não muda o histórico.
class RegistroRefeicao {
  const RegistroRefeicao({
    required this.id,
    required this.date,
    required this.name,
    this.mealPlanItemId,
    this.time = '',
    this.tipo,
    this.description = '',
  });

  factory RegistroRefeicao.fromJson(Map<String, dynamic> json) =>
      RegistroRefeicao(
        id: json['id'] as int,
        mealPlanItemId: json['meal_plan_item'] as int?,
        date: parseApiDay(json['date'] as String),
        time: (json['time'] as String?) ?? '',
        tipo: TipoRefeicao.fromApi(json['meal_type']),
        name: json['name'] as String,
        description: (json['description'] as String?) ?? '',
      );

  final int id;

  /// Item do plano confirmado; nulo em refeição avulsa (ou se o item foi
  /// excluído do plano).
  final int? mealPlanItemId;

  /// Dia da refeição, no fuso da pessoa cuidada.
  final DateTime date;

  /// Horário `HH:mm`, ou vazio se não informado.
  final String time;

  /// Opcional: o formulário do app não tem tipo.
  final TipoRefeicao? tipo;
  final String name;
  final String description;
}

/// Refeição planejada de hoje (`meals` de `nutrition/today/`): o item do
/// plano e, se já foi feita, o registro dela. [completed] vem da API (existe
/// um registro do item hoje), nunca de um booleano local.
class Refeicao {
  const Refeicao({required this.item, this.registro});

  final ItemPlanoAlimentar item;

  /// Registro de hoje deste item; nulo enquanto pendente.
  final RegistroRefeicao? registro;

  int get id => item.id;
  String get name => item.name;
  String get time => item.time;
  TipoRefeicao get tipo => item.tipo;
  String get description => item.description;
  bool get completed => registro != null;

  Refeicao withRegistro(RegistroRefeicao? registro) =>
      Refeicao(item: item, registro: registro);
}

/// Dados do formulário "Adicionar Refeição" (refeição avulsa). O dia não é
/// enviado: a API usa hoje no fuso da pessoa cuidada.
class RefeicaoAvulsaDraft {
  const RefeicaoAvulsaDraft({
    required this.name,
    this.time = '',
    this.description = '',
  });

  final String name;

  /// Horário `HH:mm`, ou vazio.
  final String time;
  final String description;

  Map<String, dynamic> toJson() => {
    'name': name,
    if (time.isNotEmpty) 'time': time,
    if (description.isNotEmpty) 'description': description,
  };

  /// Só os campos que mudaram em relação a [original] (vazio: nada a
  /// salvar). Horário vazio apaga o horário.
  Map<String, dynamic> patchFrom(RegistroRefeicao original) => {
    if (name != original.name) 'name': name,
    if (time != original.time) 'time': time.isEmpty ? null : time,
    if (description != original.description) 'description': description,
  };
}

/// Dia `AAAA-MM-DD` da API (sem horário nem fuso).
DateTime parseApiDay(String value) {
  final parts = value.split('-');
  if (parts.length != 3) throw FormatException('Data inválida: $value');
  return DateTime(
    int.parse(parts[0]),
    int.parse(parts[1]),
    int.parse(parts[2]),
  );
}
