import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/features/medicacoes/data/medicacao_repository.dart';
import 'package:caresync/features/medicacoes/domain/medicacao.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';

/// Medicamentos de demonstração da Maria (os do protótipo, com horários).
const demoMedicacoesMaria = [
  Medicacao(
    id: 1,
    name: 'Losartana',
    dosage: '50mg',
    frequency: FrequenciaMedicacao.diariamente,
    schedules: [HorarioMedicacao(id: 11, time: '08:00')],
  ),
  Medicacao(
    id: 2,
    name: 'Metformina',
    dosage: '850mg',
    frequency: FrequenciaMedicacao.duasVezesAoDia,
    schedules: [
      HorarioMedicacao(id: 21, time: '08:00'),
      HorarioMedicacao(id: 22, time: '20:00'),
    ],
  ),
  Medicacao(
    id: 3,
    name: 'Sinvastatina',
    dosage: '20mg',
    frequency: FrequenciaMedicacao.diariamente,
    schedules: [HorarioMedicacao(id: 31, time: '21:00')],
  ),
];

/// Medicamentos de demonstração do José.
const demoMedicacoesJose = [
  Medicacao(
    id: 101,
    name: 'Cálcio + Vitamina D',
    dosage: '600mg',
    frequency: FrequenciaMedicacao.diariamente,
    schedules: [HorarioMedicacao(id: 1011, time: '12:00')],
  ),
  Medicacao(
    id: 102,
    name: 'Paracetamol',
    dosage: '750mg',
    frequency: FrequenciaMedicacao.quandoNecessario,
  ),
];

class _Intake {
  _Intake(this.tomada, this.pacienteId);

  final TomadaMedicacao tomada;
  final String pacienteId;
}

/// [MedicacaoRepository] em memória no lugar da API, com as mesmas regras
/// do backend: doses de hoje por horário (semanais só no dia da semana;
/// sem horário, uma dose sem horário), tomada idempotente, desfazer apaga,
/// desativar não apaga e `me/medications` traz todas as pessoas.
/// Registra as chamadas e permite simular falhas e esperas (`on*`).
class FakeMedicacaoRepository implements MedicacaoRepository {
  FakeMedicacaoRepository({
    Map<String, List<Medicacao>>? medicacoes,
    Map<String, String>? pessoas,
    Map<String, String>? timezones,
    DateTime Function()? today,
  }) : _today = today ?? DateTime.now,
       _pessoas = {...?pessoas},
       timezones = {...?timezones},
       _medicacoes = {
         for (final MapEntry(:key, :value) in (medicacoes ?? const {}).entries)
           key: [...value],
       };

  /// Maria (Losartana já tomada hoje) e José, com os medicamentos de
  /// demonstração.
  factory FakeMedicacaoRepository.demo({DateTime Function()? today}) {
    final repo = FakeMedicacaoRepository(
      today: today,
      pessoas: const {
        PacientesMock.mariaId: 'Maria da Silva Santos',
        PacientesMock.joseId: 'José Pereira Lima',
      },
      medicacoes: const {
        PacientesMock.mariaId: demoMedicacoesMaria,
        PacientesMock.joseId: demoMedicacoesJose,
      },
    );
    repo.seedIntake(PacientesMock.mariaId, 1, scheduleId: 11);
    return repo;
  }

  final DateTime Function() _today;
  final Map<String, String> _pessoas;

  /// Fuso de cada pessoa em `me/medications` (sem entrada: não informado).
  final Map<String, String> timezones;
  final Map<String, List<Medicacao>> _medicacoes;
  final _intakes = <_Intake>[];
  var _nextId = 5000;

  /// Chamadas feitas, ex.: `list p true`, `today p`, `intake p 2 21`.
  final calls = <String>[];

  Future<void> Function(String pacienteId)? onList;
  Future<void> Function(String pacienteId)? onToday;
  Future<void> Function()? onWrite;
  Future<void> Function()? onAccount;

  DateTime get _day {
    final now = _today();
    return DateTime(now.year, now.month, now.day);
  }

  List<Medicacao> _of(String pacienteId) =>
      _medicacoes.putIfAbsent(pacienteId, () => []);

  /// Todos os medicamentos (ativos e desativados) da pessoa.
  List<Medicacao> of(String pacienteId) => List.unmodifiable(_of(pacienteId));

  List<TomadaMedicacao> intakesOf(String pacienteId) => [
    for (final i in _intakes)
      if (i.pacienteId == pacienteId) i.tomada,
  ];

  int _indexOf(String pacienteId, int id) {
    final index = _of(pacienteId).indexWhere((m) => m.id == id);
    if (index < 0) throw const NotFoundException();
    return index;
  }

  Medicacao _replace(String pacienteId, Medicacao m) =>
      _of(pacienteId)[_indexOf(pacienteId, m.id)] = m;

  static Medicacao _copy(
    Medicacao m, {
    String? name,
    String? dosage,
    FrequenciaMedicacao? frequency,
    bool? isActive,
    List<HorarioMedicacao>? schedules,
  }) => Medicacao(
    id: m.id,
    name: name ?? m.name,
    dosage: dosage ?? m.dosage,
    frequency: frequency ?? m.frequency,
    isActive: isActive ?? m.isActive,
    schedules: (schedules ?? m.schedules).toList()..sort(compareHorarios),
  );

  /// Registra uma tomada de hoje sem passar pela API (dados iniciais ou
  /// "outro cuidador").
  TomadaMedicacao seedIntake(
    String pacienteId,
    int medicacaoId, {
    int? scheduleId,
  }) {
    final m = _of(pacienteId)[_indexOf(pacienteId, medicacaoId)];
    final schedule = scheduleId == null
        ? null
        : m.schedules.firstWhere((s) => s.id == scheduleId);
    final tomada = TomadaMedicacao(
      id: _nextId++,
      medicationId: medicacaoId,
      scheduleId: scheduleId,
      date: _day,
      scheduledTime: schedule?.time,
      takenAt: DateTime.now(),
    );
    _intakes.add(_Intake(tomada, pacienteId));
    return tomada;
  }

  /// Apaga uma tomada sem passar pela API ("outro cuidador desfez").
  void removeIntake(int intakeId) =>
      _intakes.removeWhere((i) => i.tomada.id == intakeId);

  @override
  Future<List<Medicacao>> list(String pacienteId) async {
    calls.add('list $pacienteId');
    await onList?.call(pacienteId);
    return [
      for (final m in _of(pacienteId))
        if (m.isActive) m,
    ];
  }

  @override
  Future<DosesDeHoje> today(String pacienteId) async {
    calls.add('today $pacienteId');
    await onToday?.call(pacienteId);
    final day = _day;
    final todays = [
      for (final i in _intakes)
        if (i.pacienteId == pacienteId && i.tomada.date == day) i.tomada,
    ];
    final byMedication = <int, List<DoseMedicacao>>{};
    for (final m in _of(pacienteId)) {
      if (!m.isActive) continue;
      final byTime = {
        for (final t in todays)
          if (t.medicationId == m.id) t.scheduledTime: t,
      };
      final doses = <DoseMedicacao>[
        for (final s in m.schedules)
          if (s.weekday == null || s.weekday == day.weekday)
            DoseMedicacao(
              scheduleId: s.id,
              time: s.time,
              intake: byTime.remove(s.time),
            ),
        if (m.schedules.isEmpty) DoseMedicacao(intake: byTime.remove(null)),
      ];
      // Tomadas de hoje sem horário correspondente continuam aparecendo.
      for (final t in byTime.values) {
        doses.add(
          DoseMedicacao(
            scheduleId: t.scheduleId,
            time: t.scheduledTime,
            intake: t,
          ),
        );
      }
      doses.sort((a, b) {
        if (a.time == null) return b.time == null ? 0 : -1;
        if (b.time == null) return 1;
        return a.time!.compareTo(b.time!);
      });
      byMedication[m.id] = doses;
    }
    return DosesDeHoje(date: day, byMedication: byMedication);
  }

  @override
  Future<Medicacao> create(String pacienteId, MedicacaoDraft draft) async {
    calls.add('create $pacienteId');
    await onWrite?.call();
    for (final s in draft.schedules) {
      if ((s.weekday != null) != draft.frequency.isWeekly) {
        throw const ValidationException(
          fieldErrors: {
            'schedules': ['Dia da semana incompatível com a frequência.'],
          },
        );
      }
    }
    final m = Medicacao(
      id: _nextId++,
      name: draft.name,
      dosage: draft.dosage,
      frequency: draft.frequency,
      schedules: [
        for (final s in draft.schedules)
          HorarioMedicacao(id: _nextId++, weekday: s.weekday, time: s.time),
      ]..sort(compareHorarios),
    );
    _of(pacienteId).add(m);
    return m;
  }

  @override
  Future<Medicacao> update(
    String pacienteId,
    int medicacaoId,
    Map<String, dynamic> fields,
  ) async {
    calls.add('update $pacienteId $medicacaoId ${fields.keys.join(',')}');
    await onWrite?.call();
    final m = _of(pacienteId)[_indexOf(pacienteId, medicacaoId)];
    final frequency = switch (fields['frequency']) {
      final String value => FrequenciaMedicacao.fromApi(value),
      _ => null,
    };
    if (frequency != null &&
        m.schedules.any((s) => (s.weekday != null) != frequency.isWeekly)) {
      throw const ValidationException(
        fieldErrors: {
          'frequency': ['Os horários atuais não combinam com essa frequência.'],
        },
      );
    }
    return _replace(
      pacienteId,
      _copy(
        m,
        name: fields['name'] as String?,
        dosage: fields['dosage'] as String?,
        frequency: frequency,
        isActive: fields['is_active'] as bool?,
      ),
    );
  }

  @override
  Future<HorarioMedicacao> addSchedule(
    String pacienteId,
    int medicacaoId,
    HorarioMedicacao schedule,
  ) async {
    calls.add('add-schedule $pacienteId $medicacaoId ${schedule.label}');
    await onWrite?.call();
    final m = _of(pacienteId)[_indexOf(pacienteId, medicacaoId)];
    if (m.schedules.any((s) => s.key == schedule.key)) {
      throw const ValidationException(
        fieldErrors: {
          'time': ['Este horário já existe para o medicamento.'],
        },
      );
    }
    final created = HorarioMedicacao(
      id: _nextId++,
      weekday: schedule.weekday,
      time: schedule.time,
    );
    _replace(pacienteId, _copy(m, schedules: [...m.schedules, created]));
    return created;
  }

  @override
  Future<void> removeSchedule(
    String pacienteId,
    int medicacaoId,
    int id,
  ) async {
    calls.add('remove-schedule $pacienteId $medicacaoId $id');
    await onWrite?.call();
    final m = _of(pacienteId)[_indexOf(pacienteId, medicacaoId)];
    if (!m.schedules.any((s) => s.id == id)) throw const NotFoundException();
    _replace(
      pacienteId,
      _copy(
        m,
        schedules: [
          for (final s in m.schedules)
            if (s.id != id) s,
        ],
      ),
    );
  }

  @override
  Future<void> deactivate(String pacienteId, int medicacaoId) async {
    calls.add('deactivate $pacienteId $medicacaoId');
    await onWrite?.call();
    final m = _of(pacienteId)[_indexOf(pacienteId, medicacaoId)];
    _replace(pacienteId, _copy(m, isActive: false));
  }

  @override
  Future<TomadaMedicacao> markTaken(
    String pacienteId,
    int medicacaoId, {
    int? scheduleId,
  }) async {
    calls.add('intake $pacienteId $medicacaoId $scheduleId');
    await onWrite?.call();
    final m = _of(pacienteId)[_indexOf(pacienteId, medicacaoId)];
    if (!m.isActive) {
      throw const ConflictException(
        'Medicamento desativado não aceita novas tomadas.',
      );
    }
    final schedule = scheduleId == null
        ? null
        : m.schedules.where((s) => s.id == scheduleId).firstOrNull;
    if (scheduleId != null && schedule == null) {
      throw const ValidationException(
        fieldErrors: {
          'schedule': ['Horário não encontrado neste medicamento.'],
        },
      );
    }
    for (final i in _intakes) {
      final t = i.tomada;
      if (t.medicationId == medicacaoId &&
          t.date == _day &&
          t.scheduledTime == schedule?.time) {
        return t; // Idempotente.
      }
    }
    return seedIntake(pacienteId, medicacaoId, scheduleId: scheduleId);
  }

  @override
  Future<void> undoTaken(
    String pacienteId,
    int medicacaoId,
    int intakeId,
  ) async {
    calls.add('undo $pacienteId $medicacaoId $intakeId');
    await onWrite?.call();
    final before = _intakes.length;
    _intakes.removeWhere(
      (i) =>
          i.pacienteId == pacienteId &&
          i.tomada.id == intakeId &&
          i.tomada.medicationId == medicacaoId,
    );
    if (_intakes.length == before) throw const NotFoundException();
  }

  @override
  Future<List<MedicacaoDaConta>> listForAccount() async {
    calls.add('account');
    await onAccount?.call();
    return [
      for (final MapEntry(key: pacienteId, value: list) in _medicacoes.entries)
        for (final m in list)
          if (m.isActive)
            MedicacaoDaConta(
              pacienteId: pacienteId,
              pacienteName: _pessoas[pacienteId] ?? '',
              pacienteTimezone: timezones[pacienteId],
              medicacao: m,
            ),
    ];
  }
}
