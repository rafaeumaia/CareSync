import '../../../core/utils/phone_input_formatter.dart';

/// Contato de emergência da pessoa cuidada (na API, `EmergencyContact`, em
/// `/care-recipients/{id}/emergency-contacts/`).
class ContatoEmergencia {
  const ContatoEmergencia({
    required this.id,
    required this.name,
    required this.phone,
    this.relationship = '',
    this.position = 0,
  });

  factory ContatoEmergencia.fromJson(Map<String, dynamic> json) =>
      ContatoEmergencia(
        id: json['id'] as int,
        name: json['name'] as String? ?? '',
        relationship: json['relationship'] as String? ?? '',
        phone: json['phone'] as String? ?? '',
        position: json['position'] as int? ?? 0,
      );

  final int id;
  final String name;

  /// Parentesco (opcional), ex.: "Filho".
  final String relationship;

  /// Só os dígitos, com DDD (10 ou 11), como a API guarda.
  final String phone;

  /// Ordem na lista (a API já devolve os contatos nessa ordem).
  final int position;

  /// Nome com o parentesco, como no protótipo ("João Silva (Filho)").
  String get displayName =>
      relationship.trim().isEmpty ? name : '$name (${relationship.trim()})';

  /// Telefone com a máscara, ex.: "(11) 98765-4321".
  String get formattedPhone => BrazilianPhoneInputFormatter.format(phone);

  /// Só os dígitos, para o link `tel:`.
  String get phoneDigits => phone.replaceAll(RegExp(r'\D'), '');
}

/// Dados de um contato de emergência ao cadastrar ou editar.
class ContatoEmergenciaDraft {
  const ContatoEmergenciaDraft({
    required this.name,
    required this.relationship,
    required this.phone,
  });

  final String name;
  final String relationship;

  /// Só os dígitos.
  final String phone;

  Map<String, dynamic> toJson() => {
    'name': name,
    'relationship': relationship,
    'phone': phone,
  };
}

/// Papel de quem cuida em relação à pessoa cuidada (os mesmos tipos do
/// cadastro; na API, `CareRole`).
enum PapelCuidado { profissional, familiar, responsavel }

/// Pessoa cuidada (idoso/paciente; na API, `CareRecipient`). Consultas,
/// medicamentos, indicadores, alimentação e relatórios pertencem a uma
/// pessoa cuidada. Os contatos de emergência vêm à parte
/// ([ContatoEmergencia]).
class Paciente {
  const Paciente({
    required this.id,
    required this.name,
    required this.birthDate,
    this.address = '',
    this.conditions = const [],
    this.observations = '',
    this.dailyWaterGoalMl = 2000,
    this.timezone = 'America/Sao_Paulo',
    this.archivedAt,
    this.myRole,
    this.canManage = true,
  });

  factory Paciente.fromJson(Map<String, dynamic> json) => Paciente(
    id: json['id'] as String,
    name: json['full_name'] as String? ?? '',
    birthDate: _parseDate(json['birth_date'] as String?),
    address: json['address'] as String? ?? '',
    conditions: [
      for (final c in json['conditions'] as List? ?? const []) c as String,
    ],
    observations: json['medical_notes'] as String? ?? '',
    dailyWaterGoalMl: json['daily_water_goal_ml'] as int? ?? 2000,
    timezone: json['timezone'] as String? ?? 'America/Sao_Paulo',
    archivedAt: switch (json['archived_at']) {
      final String value => DateTime.parse(value),
      _ => null,
    },
    myRole: PapelCuidado.values.asNameMap()[json['my_role']],
    canManage: json['can_manage'] as bool? ?? false,
  );

  /// UUID da API, em texto.
  final String id;
  final String name;

  /// Data de nascimento (sem horário); nula se não informada.
  final DateTime? birthDate;
  final String address;
  final List<String> conditions;

  /// Observações médicas (`medical_notes`).
  final String observations;

  /// Meta diária de água (ml).
  final int dailyWaterGoalMl;

  /// Fuso horário da pessoa (IANA), usado pela API para "hoje".
  final String timezone;

  /// Quando foi arquivada; nula se ativa.
  final DateTime? archivedAt;

  /// Papel da conta logada em relação à pessoa.
  final PapelCuidado? myRole;

  /// Se a conta logada pode alterar a pessoa e os contatos.
  final bool canManage;

  bool get isArchived => archivedAt != null;

  /// Idade completa em [today]; nula sem data de nascimento.
  int? ageOn(DateTime today) {
    final birth = birthDate;
    if (birth == null) return null;
    var age = today.year - birth.year;
    final hadBirthday =
        today.month > birth.month ||
        (today.month == birth.month && today.day >= birth.day);
    if (!hadBirthday) age--;
    return age;
  }
}

/// Dados para cadastrar uma pessoa cuidada ("Adicionar pessoa cuidada").
class PacienteDraft {
  const PacienteDraft({
    required this.name,
    required this.birthDate,
    this.dailyWaterGoalMl = MetaAgua.padraoMl,
  });

  final String name;
  final DateTime birthDate;

  /// Meta diária de água (ml) da pessoa.
  final int dailyWaterGoalMl;

  Map<String, dynamic> toJson() => {
    'full_name': name,
    'birth_date': formatApiDate(birthDate),
    'daily_water_goal_ml': dailyWaterGoalMl,
  };
}

/// Campos editáveis no diálogo "Editar Perfil": os do protótipo e, além
/// dele (aprovado), as condições de saúde e a meta diária de água.
class PacienteUpdate {
  const PacienteUpdate({
    required this.name,
    required this.birthDate,
    required this.address,
    required this.observations,
    this.conditions,
    this.dailyWaterGoalMl,
  });

  final String name;
  final DateTime? birthDate;
  final String address;
  final String observations;

  /// Nulo: não altera. Já limpa ([normalizarCondicoes]); vazia apaga todas.
  final List<String>? conditions;

  /// Nulo: não altera.
  final int? dailyWaterGoalMl;

  Map<String, dynamic> toJson() => {
    'full_name': name,
    'birth_date': switch (birthDate) {
      final DateTime date => formatApiDate(date),
      null => null,
    },
    'address': address,
    'medical_notes': observations,
    'conditions': ?conditions,
    'daily_water_goal_ml': ?dailyWaterGoalMl,
  };
}

/// Condições de saúde como a API guarda: sem espaços sobrando, sem itens
/// vazios e sem repetição (ignorando maiúsculas/minúsculas), mantendo a
/// primeira grafia e a ordem. A lista é livre: não há doenças pré-definidas.
List<String> normalizarCondicoes(Iterable<String> condicoes) {
  final seen = <String>{};
  return [
    for (final c in condicoes)
      if (c.trim().split(RegExp(r'\s+')).join(' ') case final item
          when item.isNotEmpty && seen.add(item.toLowerCase()))
        item,
  ];
}

/// Limites da meta diária de água, os mesmos da API
/// (`CareRecipient.daily_water_goal_ml`). O app não sugere nem calcula uma
/// quantidade: quem cuida informa a meta orientada pelo profissional.
abstract final class MetaAgua {
  static const padraoMl = 2000;
  static const minMl = 250;
  static const maxMl = 10000;

  /// Orientação exibida junto ao campo.
  static const orientacao =
      'Defina a meta diária conforme orientação do profissional de saúde.';

  /// Valida o texto digitado (só dígitos). Devolve a mensagem de erro, ou
  /// `null` se for válido.
  static String? validar(String texto) {
    final value = int.tryParse(texto.trim());
    if (value == null) return 'Informe a meta em ml.';
    if (value < minMl || value > maxMl) {
      return 'A meta deve ficar entre ${minMl}ml e ${maxMl}ml.';
    }
    return null;
  }

  /// Como o card de Hidratação: "2000ml (2L)", "1500ml (1,5L)", "250ml".
  static String formatarMl(int ml) =>
      ml >= 1000 ? '${ml}ml (${formatarLitros(ml)})' : '${ml}ml';

  /// Litros com vírgula e sem zeros à direita: 2000 → "2L", 1750 → "1,75L".
  static String formatarLitros(int ml) {
    var text = (ml / 1000).toStringAsFixed(2);
    text = text.replaceFirst(RegExp(r'\.?0+$'), '');
    return '${text.replaceAll('.', ',')}L';
  }
}

/// Data no formato da API (`AAAA-MM-DD`).
String formatApiDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

DateTime? _parseDate(String? value) {
  if (value == null || value.isEmpty) return null;
  final parts = value.split('-').map(int.parse).toList();
  return DateTime(parts[0], parts[1], parts[2]);
}
