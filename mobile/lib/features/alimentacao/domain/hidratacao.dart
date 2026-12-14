/// Um registro de água (na API: `HydrationRecord`), por exemplo um toque em
/// "+200ml". A fonte de verdade da hidratação são estes registros.
class RegistroAgua {
  const RegistroAgua({
    required this.id,
    required this.amountMl,
    required this.recordedAt,
  });

  factory RegistroAgua.fromJson(Map<String, dynamic> json) => RegistroAgua(
    id: json['id'] as int,
    amountMl: json['amount_ml'] as int,
    recordedAt: DateTime.parse(json['recorded_at'] as String).toLocal(),
  );

  final int id;
  final int amountMl;
  final DateTime recordedAt;
}

/// Hidratação de hoje (`hydration` de `nutrition/today/`): a meta da pessoa
/// cuidada (`daily_water_goal_ml`), o total real, quanto falta e o
/// percentual, como a API devolve.
class Hidratacao {
  const Hidratacao({
    required this.goalMl,
    required this.consumedMl,
    required this.remainingMl,
    required this.progressPercent,
    this.registros = const [],
  });

  factory Hidratacao.fromJson(Map<String, dynamic> json) => Hidratacao(
    goalMl: json['goal_ml'] as int,
    consumedMl: json['consumed_ml'] as int,
    remainingMl: json['remaining_ml'] as int,
    progressPercent: json['progress_percent'] as int,
    registros: List.unmodifiable([
      for (final r in json['records'] as List)
        RegistroAgua.fromJson(r as Map<String, dynamic>),
    ]),
  );

  /// Com a mesma regra da API (`hydration_for_day`), para mostrar na hora
  /// uma alteração local antes da confirmação: total real (pode passar da
  /// meta), restante nunca negativo e percentual arredondado meio para
  /// cima, limitado a 100.
  factory Hidratacao.fromRegistros({
    required int goalMl,
    required List<RegistroAgua> registros,
  }) {
    final consumed = registros.fold(0, (sum, r) => sum + r.amountMl);
    final remaining = goalMl - consumed;
    final percent = goalMl <= 0 ? 0 : (consumed * 200 + goalMl) ~/ (2 * goalMl);
    return Hidratacao(
      goalMl: goalMl,
      consumedMl: consumed,
      remainingMl: remaining < 0 ? 0 : remaining,
      progressPercent: percent > 100 ? 100 : percent,
      registros: List.unmodifiable(registros),
    );
  }

  /// Meta diária (ml).
  final int goalMl;

  /// Total real de hoje (pode passar da meta).
  final int consumedMl;

  /// Quanto falta para a meta (nunca negativo).
  final int remainingMl;

  /// Percentual da meta, de 0 a 100.
  final int progressPercent;
  final List<RegistroAgua> registros;

  /// Fração da barra, de 0 a 1.
  double get progress => (progressPercent / 100).clamp(0, 1).toDouble();

  /// O registro mais recente de hoje (o do "Desfazer último registro"), ou
  /// nulo sem registros.
  RegistroAgua? get ultimoRegistro {
    RegistroAgua? last;
    for (final r in registros) {
      if (last == null ||
          r.recordedAt.isAfter(last.recordedAt) ||
          (r.recordedAt == last.recordedAt && r.id > last.id)) {
        last = r;
      }
    }
    return last;
  }

  /// Os registros de hoje, do mais recente para o mais antigo.
  List<RegistroAgua> get registrosRecentesPrimeiro =>
      [...registros]..sort((a, b) {
        final byTime = b.recordedAt.compareTo(a.recordedAt);
        return byTime != 0 ? byTime : b.id.compareTo(a.id);
      });

  /// A mesma hidratação com outra meta (os registros não mudam).
  Hidratacao withGoal(int goalMl) =>
      Hidratacao.fromRegistros(goalMl: goalMl, registros: registros);

  Hidratacao withRegistro(RegistroAgua registro) => Hidratacao.fromRegistros(
    goalMl: goalMl,
    registros: [...registros, registro],
  );

  Hidratacao withoutRegistro(int registroId) => Hidratacao.fromRegistros(
    goalMl: goalMl,
    registros: [
      for (final r in registros)
        if (r.id != registroId) r,
    ],
  );
}

/// Quantidades dos botões de registro de água, na ordem do protótipo.
const quantidadesAguaMl = [200, 300, 500];
