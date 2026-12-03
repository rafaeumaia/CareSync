import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/notifications/local_notification_gateway.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/features/alimentacao/domain/alimentacao_hoje.dart';
import 'package:caresync/features/alimentacao/state/alimentacao_providers.dart';
import 'package:caresync/features/consultas/domain/consulta.dart';
import 'package:caresync/features/consultas/state/consultas_providers.dart';
import 'package:caresync/features/dashboard/domain/dashboard_summary.dart';
import 'package:caresync/features/dashboard/state/dashboard_providers.dart';
import 'package:caresync/features/indicadores/domain/indicador.dart';
import 'package:caresync/features/indicadores/state/indicadores_providers.dart';
import 'package:caresync/features/medicacoes/domain/medicacao_reminder.dart';
import 'package:caresync/features/medicacoes/state/medicacoes_providers.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/domain/paciente.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';
import 'package:caresync/features/relatorios/data/health_report_content.dart';
import 'package:caresync/features/relatorios/data/health_report_data_source.dart';
import 'package:caresync/features/relatorios/domain/health_report.dart';
import 'package:caresync/features/relatorios/state/relatorios_providers.dart';

import '../../../helpers/fake_notification_gateway.dart';
import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_pdf.dart';
import '../../../helpers/fake_session.dart';

final _today = DateTime(2026, 11, 30);
final _now = DateTime(2026, 11, 30, 14, 5);

/// App inteiro em memória, com a Maria (A) ativa ao começar (a lista de
/// pessoas já carregada).
Future<(ProviderContainer, FakeNotificationGateway)> _container() async {
  final gateway = FakeNotificationGateway();
  final container = ProviderContainer(
    overrides: [
      currentDateProvider.overrideWithValue(_today),
      clockProvider.overrideWithValue(() => _now),
      localNotificationGatewayProvider.overrideWithValue(gateway),
      ...signedIn(),
    ],
  );
  addTearDown(container.dispose);
  await container.read(pacientesProvider.future);
  return (container, gateway);
}

/// Consultas das duas abas da pessoa ativa (mantidas vivas durante a
/// leitura).
Future<List<Consulta>> _consultas(ProviderContainer c) async => [
  for (final aba in ConsultasAba.values) ...await _keepAlive(c, aba),
];

Future<List<Consulta>> _keepAlive(ProviderContainer c, ConsultasAba aba) {
  final sub = c.listen(consultasProvider(aba), (_, _) {});
  return c.read(consultasProvider(aba).future).whenComplete(sub.close);
}

/// Medicamentos da pessoa ativa (mantidos vivos durante a leitura).
Future<MedicacoesView> _medicacoes(ProviderContainer c) {
  final sub = c.listen(medicacoesProvider, (_, _) {});
  return c.read(medicacoesProvider.future).whenComplete(sub.close);
}

/// Indicadores dos últimos 7 dias da pessoa ativa (mantidos vivos durante
/// a leitura).
Future<List<IndicatorRecord>> _indicadores(ProviderContainer c) {
  final provider = indicadoresProvider(ChartPeriod.week);
  final sub = c.listen(provider, (_, _) {});
  return c.read(provider.future).whenComplete(sub.close);
}

/// Alimentação de hoje da pessoa ativa (mantida viva durante a leitura).
Future<AlimentacaoHoje> _alimentacao(ProviderContainer c) async {
  final sub = c.listen(alimentacaoHojeProvider, (_, _) {});
  try {
    final AlimentacaoHoje? hoje = await c.read(alimentacaoHojeProvider.future);
    return hoje!;
  } finally {
    sub.close();
  }
}

Future<DashboardSummary> _dashboard(ProviderContainer c) async {
  final sub = c.listen(dashboardSummaryProvider, (_, _) {});
  try {
    final DashboardSummary? resumo = await c.read(
      dashboardSummaryProvider.future,
    );
    return resumo!;
  } finally {
    sub.close();
  }
}

void _select(ProviderContainer c, String id) =>
    c.read(pacienteAtivoIdProvider.notifier).select(id);

const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Conta e pessoas cuidadas', () {
    test('A conta vê as duas pessoas vinculadas; Maria começa ativa', () async {
      final (c, _) = await _container();
      final pacientes = await c.read(pacientesProvider.future);
      expect(pacientes.map((p) => p.name), [
        'Maria da Silva Santos',
        'José Pereira Lima',
      ]);
      expect(c.read(pacienteAtivoIdProvider), _maria);
      expect(c.read(pacienteAtivoProvider)!.name, 'Maria da Silva Santos');

      _select(c, _jose);
      expect(c.read(pacienteAtivoProvider)!.name, 'José Pereira Lima');
    });

    test('Cadastrar pessoa: vinculada à conta, sem dados inventados', () async {
      final (c, _) = await _container();
      await c.read(pacientesProvider.future);
      final nova = await c
          .read(pacientesProvider.notifier)
          .add(
            PacienteDraft(
              name: 'Helena Costa',
              birthDate: DateTime(1950, 5, 1),
            ),
          );

      expect(c.read(pacientesProvider).value!.map((p) => p.id), [
        _maria,
        _jose,
        nova.id,
      ]);
      expect(nova.ageOn(_today), 76);
      expect(nova.address, isEmpty);
      expect(nova.conditions, isEmpty);
      expect(await c.read(contatosEmergenciaProvider(nova.id).future), isEmpty);

      // Sem dados de saúde até que sejam registrados.
      _select(c, nova.id);
      expect(await _consultas(c), isEmpty);
      expect((await _medicacoes(c)).medicacoes, isEmpty);
      expect(await _indicadores(c), isEmpty);
      expect((await _alimentacao(c)).refeicoes, isEmpty);
      expect((await _alimentacao(c)).hidratacao.consumedMl, 0);
      expect(await c.read(relatoriosProvider.future), isEmpty);
      final resumo = await _dashboard(c);
      expect(resumo.pessoa.id, nova.id);
      expect(resumo.tarefas, isEmpty);
      expect(resumo.proximaConsulta, isNull);
    });

    test('Editar o perfil de uma pessoa não altera a outra', () async {
      final (c, _) = await _container();
      await c.read(pacientesProvider.future);
      _select(c, _jose);
      await c
          .read(pacientesProvider.notifier)
          .save(
            _jose,
            const PacienteUpdate(
              name: 'José P. Lima',
              birthDate: null,
              address: 'Rua Nova, 1',
              observations: '',
            ),
          );

      expect(c.read(pacienteAtivoProvider)!.name, 'José P. Lima');
      _select(c, _maria);
      final maria = c.read(pacienteAtivoProvider)!;
      expect(maria.name, 'Maria da Silva Santos');
      expect(maria.address, 'Rua das Flores, 123 - Centro');
      expect(maria.birthDate, DateTime(1947, 3, 15));
    });
  });

  group('Dados separados por pessoa', () {
    test('Consultas', () async {
      final (c, _) = await _container();
      List<String> doctors(List<Consulta> l) => [for (final x in l) x.doctor];

      expect(doctors(await _consultas(c)), [
        'Dr. Carlos Silva',
        'Dra. Maria Santos',
      ]);
      _select(c, _jose);
      final jose = await _consultas(c);
      expect(doctors(jose), ['Dr. Paulo Mendes']);

      // Nova consulta do José não aparece para a Maria.
      await c
          .read(consultasActionsProvider)
          .create(
            ConsultaDraft(
              doctor: 'Dra. Lúcia Prado',
              specialty: 'Fisioterapia',
              date: DateTime(2026, 12, 20),
              time: '10:00',
              location: 'Clínica',
              notes: '',
            ),
          );
      _select(c, _maria);
      final maria = doctors(await _consultas(c));
      expect(maria, isNot(contains('Dra. Lúcia Prado')));
      expect(maria, isNot(contains('Dr. Paulo Mendes')));
      _select(c, _jose);
      expect(doctors(await _consultas(c)), contains('Dra. Lúcia Prado'));
    });

    test('Medicamentos (e lembretes de todas as pessoas)', () async {
      final (c, gateway) = await _container();
      List<String> names(MedicacoesView v) => [
        for (final x in v.medicacoes) x.name,
      ];

      expect(names(await _medicacoes(c)), [
        'Losartana',
        'Metformina',
        'Sinvastatina',
      ]);
      _select(c, _jose);
      final sub = c.listen(medicacoesProvider, (_, _) {});
      addTearDown(sub.close);
      final jose = await c.read(medicacoesProvider.future);
      expect(names(jose), ['Cálcio + Vitamina D', 'Paracetamol']);

      // Marcar como tomado no José não muda a Maria.
      final calcio = jose.medicacoes.first;
      await c
          .read(medicacoesProvider.notifier)
          .markTaken(calcio, jose.dosesOf(calcio.id)!.single);
      _select(c, _maria);
      final maria = await _medicacoes(c);
      expect(names(maria), isNot(contains('Cálcio + Vitamina D')));
      expect(maria.dosesOf(1)!.single.taken, isTrue); // já tomada (demo)
      expect(maria.dosesOf(2)!.map((d) => d.taken), [false, false]);

      // Os lembretes são da conta inteira, não só da pessoa ativa.
      await c.read(medicacaoReminderSyncProvider).sync();
      expect(
        gateway.scheduled.keys,
        unorderedEquals([
          for (final id in [11, 21, 22, 31, 1011]) medicacaoNotificationId(id),
        ]),
      );
    });

    test('Indicadores', () async {
      final (c, _) = await _container();
      final maria = await _indicadores(c);
      expect(
        latestRecord(maria, IndicatorType.pressure)!.formattedValue,
        '126/80',
      );
      expect(latestRecord(maria, IndicatorType.glucose), isNotNull);

      _select(c, _jose);
      final jose = await _indicadores(c);
      expect(
        latestRecord(jose, IndicatorType.pressure)!.formattedValue,
        '121/77',
      );
      expect(latestRecord(jose, IndicatorType.glucose), isNull);
      expect(latestRecord(jose, IndicatorType.weight)!.formattedValue, '81');
      expect(
        jose
            .map((r) => r.id)
            .toSet()
            .intersection(maria.map((r) => r.id).toSet()),
        isEmpty,
      );
    });

    test('Alimentação e hidratação', () async {
      final (c, _) = await _container();
      final sub = c.listen(alimentacaoHojeProvider, (_, _) {});
      final maria = (await c.read(alimentacaoHojeProvider.future))!;
      expect(maria.refeicoes.length, 4);
      expect(maria.hidratacao.consumedMl, 1200);
      await c.read(alimentacaoHojeProvider.notifier).adicionarAgua(300);
      sub.close();

      _select(c, _jose);
      final refeicoes = (await _alimentacao(c)).refeicoes;
      expect(refeicoes.map((r) => r.description), [
        'Mingau de aveia + banana',
        'Peixe + purê + legumes',
        'Sopa de legumes',
      ]);
      expect((await _alimentacao(c)).hidratacao.consumedMl, 600);

      // A água registrada para a Maria continua só dela.
      _select(c, _maria);
      expect((await _alimentacao(c)).hidratacao.consumedMl, 1500);
    });

    test('Início (resumo do dia)', () async {
      final (c, _) = await _container();
      final maria = await _dashboard(c);
      expect(maria.pessoa.id, _maria);
      expect(maria.tarefas.first.title, 'Losartana 50mg');
      _select(c, _jose);
      final jose = await _dashboard(c);
      expect(jose.pessoa.id, _jose);
      expect(jose.tarefas.map((t) => t.title), ['Cálcio + Vitamina D']);
    });
  });

  group('Relatórios', () {
    test('O PDF usa só os dados e a identificação da pessoa ativa', () async {
      final (c, _) = await _container();
      // Até o fim de dezembro, para incluir a consulta agendada do José.
      final request = HealthReportRequest(
        period: ReportPeriod(
          start: DateTime(2026, 11, 1),
          end: DateTime(2026, 12, 31),
        ),
        secoes: SecaoRelatorio.values.toSet(),
      );

      _select(c, _jose);
      final data = await c.read(healthReportDataSourceProvider).load(request);
      expect(data.patient!.name, 'José Pereira Lima');
      expect(data.patient!.details['Condições de saúde'], 'Artrose');
      expect(data.medicacoes!.medicacoes.map((m) => m.name), [
        'Cálcio + Vitamina D',
        'Paracetamol',
      ]);
      expect(data.consultas!.agendadas.map((x) => x.doctor), [
        'Dr. Paulo Mendes',
      ]);
      expect(data.consultas!.realizadas, isEmpty);
      expect(
        data.alimentacao!.value!.map((r) => r.description),
        isNot(contains('Leite + pão integral + fruta')),
      );
      expect(data.hidratacao!.value!.consumedMl, 600);
      expect(
        data.indicadores!.any((r) => r.type == IndicatorType.glucose),
        isFalse,
      );
      final rows = HealthReportContent.identification(data);
      expect(rows.first, ('Paciente', 'José Pereira Lima'));
      expect(
        rows.any((r) => r.$2.contains('Maria')),
        isFalse,
        reason: 'nada da Maria na identificação',
      );

      // Gerado de verdade e guardado só na lista do José.
      final report = await c
          .read(relatoriosProvider.notifier)
          .generate(request);
      expect(isPdf(report.pdf.bytes), isTrue);
      expect(c.read(relatoriosProvider).value, hasLength(1));
      _select(c, _maria);
      expect(await c.read(relatoriosProvider.future), isEmpty);
    });

    test('Identificação: campos vazios omitidos; sem nome, nada', () {
      final patient = reportPatientFrom(
        const Paciente(
          id: 'x',
          name: '  Helena  ',
          birthDate: null,
          address: '   ',
          conditions: ['', 'Asma'],
          observations: '',
        ),
        _today,
        contacts: const [ContatoEmergencia(id: 9, name: '', phone: '')],
      )!;
      expect(patient.name, 'Helena');
      expect(patient.details, {'Condições de saúde': 'Asma'});

      expect(
        reportPatientFrom(
          Paciente(
            id: 'y',
            name: ' ',
            birthDate: DateTime(1950),
            address: 'Rua',
            conditions: const [],
            observations: '',
          ),
          _today,
        ),
        isNull,
      );

      final maria = reportPatientFrom(
        demoMaria,
        _today,
        contacts: demoContatosMaria,
      )!;
      expect(maria.details, {
        'Idade': '79 anos',
        'Data de nascimento': '15/03/1947',
        'Endereço': 'Rua das Flores, 123 - Centro',
        'Condições de saúde': 'Hipertensão, Diabetes tipo 2',
        'Contatos de emergência':
            'João Silva (Filho) — (11) 98765-4321\n'
            'Ana Santos (Filha) — (11) 98765-1234',
        'Observações médicas':
            'Alergia a dipirona. Prefere medicamentos pela manhã.',
      });
    });

    test('Idade completa pela data de nascimento', () {
      Paciente born(DateTime? date) => Paciente(
        id: 'z',
        name: 'X',
        birthDate: date,
        address: '',
        conditions: const [],
        observations: '',
      );
      expect(born(DateTime(1947, 3, 15)).ageOn(_today), 79);
      expect(born(DateTime(1947, 11, 30)).ageOn(_today), 79);
      expect(born(DateTime(1947, 12, 1)).ageOn(_today), 78);
      expect(born(null).ageOn(_today), isNull);
    });
  });
}
