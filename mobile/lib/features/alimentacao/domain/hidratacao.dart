/// Um registro de água (na API: `HydrationRecord`), por exemplo um toque em
/// "+200ml".
class RegistroAgua {
  const RegistroAgua({
    required this.id,
    required this.amountMl,
    required this.recordedAt,
  });

  final int id;
  final int amountMl;
  final DateTime recordedAt;
}

/// Hidratação do dia (PROJECT_SPEC.md, seção 12 — `RegistroHidratacao` e
/// `MetaHidratacao`): os registros de hoje e a meta diária, em ml.
class Hidratacao {
  const Hidratacao({
    required this.intakeMl,
    required this.goalMl,
    this.registros = const [],
  });

  /// A partir dos registros do dia: o total exibido é a soma, sem passar
  /// da meta, como no protótipo (`Math.min(waterIntake + amount,
  /// waterGoal)`); os registros guardam o que foi realmente registrado.
  factory Hidratacao.fromRegistros({
    required int goalMl,
    required List<RegistroAgua> registros,
  }) {
    final consumed = registros.fold(0, (sum, r) => sum + r.amountMl);
    return Hidratacao(
      intakeMl: consumed.clamp(0, goalMl < 0 ? 0 : goalMl),
      goalMl: goalMl,
      registros: List.unmodifiable(registros),
    );
  }

  /// Total exibido (limitado à meta).
  final int intakeMl;
  final int goalMl;
  final List<RegistroAgua> registros;

  /// Fração da meta atingida, de 0 a 1.
  double get progress => goalMl <= 0 ? 0 : (intakeMl / goalMl).clamp(0, 1);

  /// Percentual exibido (`Math.round((waterIntake / waterGoal) * 100)`).
  int get percent => (progress * 100).round();
}

/// Quantidades dos botões de registro de água, na ordem do protótipo.
const quantidadesAguaMl = [200, 300, 500];
