/// Contato de emergência da pessoa cuidada (PROJECT_SPEC.md, seção 12 —
/// `ContatoEmergencia`).
class ContatoEmergencia {
  const ContatoEmergencia({required this.name, required this.phone});

  /// Nome com o parentesco, como no protótipo ("João Silva (Filho)").
  final String name;
  final String phone;

  /// Só os dígitos, para o link `tel:`.
  String get phoneDigits => phone.replaceAll(RegExp(r'\D'), '');
}

/// Pessoa cuidada (idoso/paciente — PROJECT_SPEC.md, seção 12 — `Paciente`;
/// na futura API, `CareRecipient`). Consultas, medicamentos, indicadores,
/// alimentação e relatórios pertencem a uma pessoa cuidada.
class Paciente {
  const Paciente({
    required this.id,
    required this.name,
    required this.birthDate,
    required this.address,
    required this.conditions,
    required this.emergencyContacts,
    required this.observations,
    this.photoUrl,
  });

  final String id;
  final String name;

  /// Data de nascimento (sem horário); nula se não informada.
  final DateTime? birthDate;
  final String address;
  final List<String> conditions;
  final List<ContatoEmergencia> emergencyContacts;
  final String observations;

  /// Foto, quando houver (ainda não há envio de fotos; o avatar mostra as
  /// iniciais).
  final String? photoUrl;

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
  const PacienteDraft({required this.name, required this.birthDate});

  final String name;
  final DateTime birthDate;
}

/// Campos editáveis no diálogo "Editar Perfil" (os mesmos do protótipo).
class PacienteUpdate {
  const PacienteUpdate({
    required this.name,
    required this.birthDate,
    required this.address,
    required this.observations,
  });

  final String name;
  final DateTime? birthDate;
  final String address;
  final String observations;
}

/// Papel de quem cuida em relação à pessoa cuidada (os mesmos tipos do
/// cadastro).
enum PapelCuidado { profissional, familiar, responsavel }

/// Vínculo entre uma conta e uma pessoa cuidada (na futura API,
/// `CareRelationship`): uma conta pode cuidar de várias pessoas, e uma
/// pessoa pode ter vários cuidadores.
class VinculoCuidado {
  const VinculoCuidado({
    required this.userId,
    required this.pacienteId,
    required this.papel,
  });

  final String userId;
  final String pacienteId;
  final PapelCuidado papel;
}
