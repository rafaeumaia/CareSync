import '../../alimentacao/domain/hidratacao.dart';
import '../../alimentacao/domain/refeicao.dart' show TipoRefeicao, parseApiDay;
import '../../consultas/domain/consulta.dart' show ConsultaStatus;
import '../../indicadores/domain/indicador.dart';
import '../../medicacoes/domain/medicacao.dart' show FrequenciaMedicacao;

/// Resumo de hoje do Início (`GET care-recipients/{uuid}/today/`), como a
/// API devolve: uma chamada com todas as áreas. "Hoje" ([date]) é o dia no
/// fuso da pessoa cuidada.
class DashboardSummary {
  const DashboardSummary({
    required this.date,
    required this.pessoa,
    required this.proximaConsulta,
    required this.consultasHoje,
    required this.medicacoes,
    required this.nutricao,
    required this.hidratacao,
    required this.indicadores,
  });

  factory DashboardSummary.fromJson(Map<String, dynamic> json) {
    final appointments = json['appointments'] as Map<String, dynamic>;
    final hydration = json['hydration'] as Map<String, dynamic>;
    final indicators = json['indicators'] as Map<String, dynamic>;
    final next = appointments['next'] as Map<String, dynamic>?;
    return DashboardSummary(
      date: parseApiDay(json['date'] as String),
      pessoa: DashboardPessoa.fromJson(
        json['care_recipient'] as Map<String, dynamic>,
      ),
      proximaConsulta: next == null ? null : ProximaConsulta.fromJson(next),
      consultasHoje: List.unmodifiable([
        for (final a in appointments['today'] as List)
          ConsultaResumo.fromJson(a as Map<String, dynamic>),
      ]),
      medicacoes: MedicacoesHoje.fromJson(
        json['medications'] as Map<String, dynamic>,
      ),
      nutricao: NutricaoHoje.fromJson(
        json['nutrition'] as Map<String, dynamic>,
      ),
      hidratacao: Hidratacao(
        goalMl: hydration['goal_ml'] as int,
        consumedMl: hydration['consumed_ml'] as int,
        remainingMl: hydration['remaining_ml'] as int,
        progressPercent: hydration['progress_percent'] as int,
      ),
      indicadores: Map.unmodifiable({
        for (final type in IndicatorType.values)
          type: switch (indicators[type.apiValue]) {
            null => null,
            // O bloco não repete o tipo: ele é a chave.
            final Map<String, dynamic> latest => IndicatorRecord.fromJson({
              ...latest,
              'type': type.apiValue,
            }),
            _ => throw FormatException('Indicador inválido: ${type.apiValue}'),
          },
      }),
    );
  }

  final DateTime date;
  final DashboardPessoa pessoa;

  /// Próxima consulta agendada de hoje em diante (calculada pela API); nula
  /// se não houver.
  final ProximaConsulta? proximaConsulta;

  /// Consultas de hoje, em qualquer situação, por horário.
  final List<ConsultaResumo> consultasHoje;
  final MedicacoesHoje medicacoes;
  final NutricaoHoje nutricao;

  /// Meta, total real, restante e percentual (mesma regra de
  /// `nutrition/today/`), sem os registros.
  final Hidratacao hidratacao;

  /// Última medição de cada tipo (nula se não houver), sem interpretação.
  final Map<IndicatorType, IndicatorRecord?> indicadores;

  /// Tarefas de hoje do card "Tarefas do Dia", só com dados reais: as doses
  /// de hoje ("tomado" da API), as refeições planejadas de hoje (confirmada
  /// = concluída) e as consultas de hoje que não foram canceladas
  /// (concluída = realizada), por horário — sem horário primeiro, como as
  /// doses na API. Cada tarefa leva a referência do registro de origem: a
  /// conclusão usa os mesmos endpoints de Medicamentos, Alimentação e
  /// Consultas (não há um sistema de tarefas à parte).
  List<DashboardTask> get tarefas {
    final tasks = <DashboardTask>[
      for (final (i, d) in medicacoes.doses.indexed)
        DashboardTask(
          key: 'dose-$i',
          title: '${d.name} ${d.dosage}'.trim(),
          time: d.time,
          type: DashboardTaskType.medication,
          done: d.taken,
          dose: d,
        ),
      for (final m in nutricao.meals)
        DashboardTask(
          key: 'refeicao-${m.planItemId}',
          title: m.name,
          time: m.time,
          type: DashboardTaskType.meal,
          done: m.completed,
          refeicao: m,
        ),
      for (final c in consultasHoje)
        if (c.status != ConsultaStatus.cancelada)
          DashboardTask(
            key: 'consulta-${c.id}',
            title: 'Consulta – ${c.doctor}',
            time: c.time,
            type: DashboardTaskType.appointment,
            done: c.status == ConsultaStatus.realizada,
            consulta: c,
          ),
    ];
    final indexed = tasks.indexed.toList()
      ..sort((a, b) {
        final byTime = (a.$2.time ?? '').compareTo(b.$2.time ?? '');
        return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
      });
    return [for (final (_, t) in indexed) t];
  }

  DashboardSummary _copyWith({
    List<ConsultaResumo>? consultasHoje,
    MedicacoesHoje? medicacoes,
    NutricaoHoje? nutricao,
  }) => DashboardSummary(
    date: date,
    pessoa: pessoa,
    proximaConsulta: proximaConsulta,
    consultasHoje: consultasHoje ?? this.consultasHoje,
    medicacoes: medicacoes ?? this.medicacoes,
    nutricao: nutricao ?? this.nutricao,
    hidratacao: hidratacao,
    indicadores: indicadores,
  );

  /// A dose [dose] tomada ([intakeId]) ou pendente (nulo), com os
  /// contadores recalculados. As outras doses não mudam.
  DashboardSummary withDose(DoseResumo dose, {int? intakeId}) {
    final doses = [
      for (final d in medicacoes.doses)
        d.medicationId == dose.medicationId && d.scheduleId == dose.scheduleId
            ? d.withIntake(intakeId)
            : d,
    ];
    return _copyWith(
      medicacoes: MedicacoesHoje(
        count: medicacoes.count,
        dosesTotal: medicacoes.dosesTotal,
        dosesTaken: doses.where((d) => d.taken).length,
        doses: List.unmodifiable(doses),
      ),
    );
  }

  /// A refeição planejada [planItemId] confirmada ([foodRecordId]) ou
  /// pendente (nulo), com o contador recalculado.
  DashboardSummary withRefeicao(int planItemId, {int? foodRecordId}) {
    final meals = [
      for (final m in nutricao.meals)
        m.planItemId == planItemId ? m.withFoodRecord(foodRecordId) : m,
    ];
    return _copyWith(
      nutricao: NutricaoHoje(
        mealsTotal: nutricao.mealsTotal,
        mealsCompleted: meals.where((m) => m.completed).length,
        meals: List.unmodifiable(meals),
        outros: nutricao.outros,
      ),
    );
  }

  /// A consulta de hoje [id] com a situação [status].
  DashboardSummary withConsultaStatus(int id, ConsultaStatus status) =>
      _copyWith(
        consultasHoje: List.unmodifiable([
          for (final c in consultasHoje) c.id == id ? c.withStatus(status) : c,
        ]),
      );
}

/// A pessoa cuidada do resumo.
class DashboardPessoa {
  const DashboardPessoa({
    required this.id,
    required this.fullName,
    required this.timezone,
    required this.isArchived,
  });

  factory DashboardPessoa.fromJson(Map<String, dynamic> json) =>
      DashboardPessoa(
        id: json['id'] as String,
        fullName: json['full_name'] as String,
        timezone: json['timezone'] as String,
        isArchived: json['is_archived'] as bool,
      );

  final String id;
  final String fullName;
  final String timezone;
  final bool isArchived;
}

/// Consulta resumida do Início.
class ConsultaResumo {
  const ConsultaResumo({
    required this.id,
    required this.date,
    required this.time,
    required this.doctor,
    required this.specialty,
    required this.location,
    required this.status,
  });

  factory ConsultaResumo.fromJson(Map<String, dynamic> json) => ConsultaResumo(
    id: json['id'] as int,
    date: parseApiDay(json['date'] as String),
    time: json['time'] as String?,
    doctor: json['doctor'] as String,
    specialty: json['specialty'] as String,
    location: json['location'] as String,
    status: ConsultaStatus.fromApi(json['status'] as String),
  );

  final int id;
  final DateTime date;

  /// `HH:mm`, ou nulo (sem horário).
  final String? time;
  final String doctor;
  final String specialty;
  final String location;
  final ConsultaStatus status;

  ConsultaResumo withStatus(ConsultaStatus status) => ConsultaResumo(
    id: id,
    date: date,
    time: time,
    doctor: doctor,
    specialty: specialty,
    location: location,
    status: status,
  );
}

/// Próxima consulta, com os dias até ela (0 = hoje), contados pela API.
class ProximaConsulta extends ConsultaResumo {
  const ProximaConsulta({
    required super.id,
    required super.date,
    required super.time,
    required super.doctor,
    required super.specialty,
    required super.location,
    required super.status,
    required this.daysUntil,
  });

  factory ProximaConsulta.fromJson(Map<String, dynamic> json) {
    final c = ConsultaResumo.fromJson(json);
    return ProximaConsulta(
      id: c.id,
      date: c.date,
      time: c.time,
      doctor: c.doctor,
      specialty: c.specialty,
      location: c.location,
      status: c.status,
      daysUntil: json['days_until'] as int,
    );
  }

  final int daysUntil;
}

/// Medicamentos de hoje: contadores e doses, como a API calcula.
class MedicacoesHoje {
  const MedicacoesHoje({
    required this.count,
    required this.dosesTotal,
    required this.dosesTaken,
    required this.doses,
  });

  factory MedicacoesHoje.fromJson(Map<String, dynamic> json) => MedicacoesHoje(
    count: json['count'] as int,
    dosesTotal: json['doses_total'] as int,
    dosesTaken: json['doses_taken'] as int,
    doses: List.unmodifiable([
      for (final d in json['doses'] as List)
        DoseResumo.fromJson(d as Map<String, dynamic>),
    ]),
  );

  /// Medicamentos com dose hoje ("Medicações: N hoje").
  final int count;
  final int dosesTotal;
  final int dosesTaken;

  /// Doses de hoje por horário (sem horário primeiro).
  final List<DoseResumo> doses;
}

/// Uma dose de hoje.
class DoseResumo {
  const DoseResumo({
    required this.medicationId,
    required this.name,
    required this.dosage,
    required this.frequency,
    required this.scheduleId,
    required this.time,
    required this.taken,
    this.intakeId,
    this.takenAt,
  });

  factory DoseResumo.fromJson(Map<String, dynamic> json) {
    final intake = json['intake'] as Map<String, dynamic>?;
    final taken = json['taken'] as bool;
    if (taken != (intake != null)) {
      throw const FormatException('taken não combina com intake');
    }
    return DoseResumo(
      medicationId: json['medication_id'] as int,
      name: json['name'] as String,
      dosage: json['dosage'] as String,
      frequency: FrequenciaMedicacao.fromApi(json['frequency'] as String),
      scheduleId: json['schedule'] as int?,
      time: json['time'] as String?,
      taken: taken,
      intakeId: intake?['id'] as int?,
      takenAt: intake == null
          ? null
          : DateTime.parse(intake['taken_at'] as String).toLocal(),
    );
  }

  final int medicationId;
  final String name;
  final String dosage;
  final FrequenciaMedicacao frequency;

  /// Horário de origem; nulo: dose sem horário.
  final int? scheduleId;

  /// `HH:mm`, ou nulo (sem horário).
  final String? time;

  /// "Tomado" (existe a tomada na API).
  final bool taken;
  final int? intakeId;
  final DateTime? takenAt;

  /// A mesma dose tomada ([intakeId]) ou pendente (nulo).
  DoseResumo withIntake(int? intakeId) => DoseResumo(
    medicationId: medicationId,
    name: name,
    dosage: dosage,
    frequency: frequency,
    scheduleId: scheduleId,
    time: time,
    taken: intakeId != null,
    intakeId: intakeId,
    takenAt: intakeId == null ? null : (takenAt ?? DateTime.now()),
  );
}

/// Alimentação de hoje (resumo).
class NutricaoHoje {
  const NutricaoHoje({
    required this.mealsTotal,
    required this.mealsCompleted,
    required this.meals,
    required this.outros,
  });

  factory NutricaoHoje.fromJson(Map<String, dynamic> json) => NutricaoHoje(
    mealsTotal: json['meals_total'] as int,
    mealsCompleted: json['meals_completed'] as int,
    meals: List.unmodifiable([
      for (final m in json['meals'] as List)
        RefeicaoResumo.fromJson(m as Map<String, dynamic>),
    ]),
    outros: List.unmodifiable([
      for (final r in json['other_food_records'] as List)
        OutraRefeicaoResumo.fromJson(r as Map<String, dynamic>),
    ]),
  );

  final int mealsTotal;
  final int mealsCompleted;

  /// Refeições planejadas ativas, na ordem.
  final List<RefeicaoResumo> meals;

  /// Refeições de hoje fora do plano ativo.
  final List<OutraRefeicaoResumo> outros;
}

class RefeicaoResumo {
  const RefeicaoResumo({
    required this.planItemId,
    required this.name,
    required this.tipo,
    required this.time,
    required this.completed,
    this.foodRecordId,
  });

  factory RefeicaoResumo.fromJson(Map<String, dynamic> json) {
    final foodRecordId = json['food_record_id'] as int?;
    final completed = json['completed'] as bool;
    if (completed != (foodRecordId != null)) {
      throw const FormatException('completed não combina com food_record_id');
    }
    return RefeicaoResumo(
      planItemId: json['plan_item_id'] as int,
      name: json['name'] as String,
      tipo:
          TipoRefeicao.fromApi(json['meal_type']) ??
          (throw const FormatException('Refeição planejada sem tipo')),
      time: json['time'] as String?,
      completed: completed,
      foodRecordId: foodRecordId,
    );
  }

  final int planItemId;
  final String name;
  final TipoRefeicao tipo;
  final String? time;
  final bool completed;
  final int? foodRecordId;

  /// A mesma refeição confirmada ([foodRecordId]) ou pendente (nulo).
  RefeicaoResumo withFoodRecord(int? foodRecordId) => RefeicaoResumo(
    planItemId: planItemId,
    name: name,
    tipo: tipo,
    time: time,
    completed: foodRecordId != null,
    foodRecordId: foodRecordId,
  );
}

class OutraRefeicaoResumo {
  const OutraRefeicaoResumo({
    required this.id,
    required this.name,
    required this.tipo,
    required this.time,
  });

  factory OutraRefeicaoResumo.fromJson(Map<String, dynamic> json) =>
      OutraRefeicaoResumo(
        id: json['id'] as int,
        name: json['name'] as String,
        tipo: TipoRefeicao.fromApi(json['meal_type']),
        time: json['time'] as String?,
      );

  final int id;
  final String name;

  /// Nulo em refeição avulsa sem tipo.
  final TipoRefeicao? tipo;
  final String? time;
}

/// Tipo de uma tarefa do dia, que define ícone e cor no card.
enum DashboardTaskType { medication, meal, appointment }

/// Item do card "Tarefas do Dia".
class DashboardTask {
  const DashboardTask({
    required this.key,
    required this.title,
    required this.time,
    required this.type,
    required this.done,
    this.dose,
    this.refeicao,
    this.consulta,
  });

  /// Identifica a tarefa na lista (ex.: `dose-0`, `refeicao-2`,
  /// `consulta-7`).
  final String key;
  final String title;

  /// `HH:mm`, ou nulo (sem horário).
  final String? time;
  final DashboardTaskType type;
  final bool done;

  /// O registro de origem, conforme [type].
  final DoseResumo? dose;
  final RefeicaoResumo? refeicao;
  final ConsultaResumo? consulta;
}
