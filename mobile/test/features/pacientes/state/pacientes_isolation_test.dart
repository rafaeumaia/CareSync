import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/notifications/local_notification_gateway.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/features/alimentacao/state/alimentacao_providers.dart';
import 'package:caresync/features/consultas/domain/consulta.dart';
import 'package:caresync/features/consultas/state/consultas_providers.dart';
import 'package:caresync/features/dashboard/state/dashboard_providers.dart';
import 'package:caresync/features/indicadores/domain/indicador.dart';
import 'package:caresync/features/indicadores/state/indicadores_providers.dart';
import 'package:caresync/features/medicacoes/domain/medicacao.dart';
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
import '../../../helpers/fake_pdf.dart';
import '../../../helpers/fake_session.dart';

final _today = DateTime(2026, 11, 30);
final _now = DateTime(2026, 11, 30, 14, 5);

/// App inteiro em memória, com a Maria (A) ativa ao começar.
(ProviderContainer, FakeNotificationGateway) _container() {
  final gateway = FakeNotificationGateway();
  final container = ProviderContainer(
    overrides: [
      currentDateProvider.overrideWithValue(_today),
      clockProvider.overrideWithValue(() => _now),
      localNotificationGatewayProvider.overrideWithValue(gateway),
      signedIn(),
    ],
  );
  addTearDown(container.dispose);
  return (container, gateway);
}

void _select(ProviderContainer c, String id) =>
    c.read(pacienteAtivoIdProvider.notifier).select(id);

const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Conta e pessoas cuidadas', () {
    test('A conta vê as duas pessoas vinculadas; Maria começa ativa', () async {
      final (c, _) = _container();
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

    test('Vínculos: cada conta vê só as suas pessoas', () async {
      final repository = InMemoryPacienteRepository(
        vinculos: const [
          VinculoCuidado(
            userId: 'usuario-1',
            pacienteId: _maria,
            papel: PapelCuidado.familiar,
          ),
          VinculoCuidado(
            userId: 'usuario-2',
            pacienteId: _jose,
            papel: PapelCuidado.profissional,
          ),
        ],
      );
      expect((await repository.fetchForUser('usuario-1')).map((p) => p.id), [
        _maria,
      ]);
      expect((await repository.fetchForUser('usuario-2')).map((p) => p.id), [
        _jose,
      ]);
      expect(await repository.fetchForUser('outro'), isEmpty);
    });

    test('Cadastrar pessoa: vinculada à conta, sem dados inventados', () async {
      final (c, _) = _container();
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
      expect(nova.emergencyContacts, isEmpty);

      // Sem dados de saúde até que sejam registrados.
      _select(c, nova.id);
      expect(await c.read(consultasProvider.future), isEmpty);
      expect(await c.read(medicacoesProvider.future), isEmpty);
      expect(await c.read(indicadoresProvider.future), isEmpty);
      expect(await c.read(refeicoesProvider.future), isEmpty);
      expect((await c.read(hidratacaoProvider.future)).intakeMl, 0);
      expect(await c.read(relatoriosProvider.future), isEmpty);
      final resumo = await c.read(dashboardSummaryProvider.future);
      expect(resumo.tasks, isEmpty);
      expect(resumo.daysUntilNextAppointment, isNull);
    });

    test('Editar o perfil de uma pessoa não altera a outra', () async {
      final (c, _) = _container();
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
      final (c, _) = _container();
      List<String> doctors(List<Consulta> l) => [for (final x in l) x.doctor];

      expect(doctors(await c.read(consultasProvider.future)), [
        'Dr. Carlos Silva',
        'Dra. Maria Santos',
      ]);
      _select(c, _jose);
      final jose = await c.read(consultasProvider.future);
      expect(doctors(jose), ['Dr. Paulo Mendes']);

      // Nova consulta do José não aparece para a Maria.
      await c
          .read(consultasProvider.notifier)
          .add(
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
      final maria = doctors(await c.read(consultasProvider.future));
      expect(maria, isNot(contains('Dra. Lúcia Prado')));
      expect(maria, isNot(contains('Dr. Paulo Mendes')));
      _select(c, _jose);
      expect(
        doctors(await c.read(consultasProvider.future)),
        contains('Dra. Lúcia Prado'),
      );
    });

    test('Medicamentos (e lembretes de todas as pessoas)', () async {
      final (c, gateway) = _container();
      List<String> names(List<Medicacao> l) => [for (final x in l) x.name];

      expect(names(await c.read(medicacoesProvider.future)), [
        'Losartana',
        'Metformina',
        'Sinvastatina',
      ]);
      _select(c, _jose);
      expect(names(await c.read(medicacoesProvider.future)), [
        'Cálcio + Vitamina D',
        'Paracetamol',
      ]);

      // Marcar como tomado no José não muda a Maria.
      await c.read(medicacoesProvider.notifier).setTaken(101, taken: true);
      _select(c, _maria);
      final maria = await c.read(medicacoesProvider.future);
      expect(names(maria), isNot(contains('Cálcio + Vitamina D')));

      // Trocar de pessoa não cancela os lembretes da outra.
      await pumpEventQueue(times: 200);
      expect(
        gateway.scheduled.keys,
        containsAll([
          for (final id in [1, 2, 3, 101]) medicacaoNotificationId(id),
        ]),
      );
    });

    test('Indicadores', () async {
      final (c, _) = _container();
      final maria = await c.read(indicadoresProvider.future);
      expect(
        latestRecord(maria, IndicatorType.pressure)!.formattedValue,
        '126/80',
      );
      expect(latestRecord(maria, IndicatorType.glucose), isNotNull);

      _select(c, _jose);
      final jose = await c.read(indicadoresProvider.future);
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
      final (c, _) = _container();
      expect((await c.read(refeicoesProvider.future)).length, 4);
      expect((await c.read(hidratacaoProvider.future)).intakeMl, 1200);
      await c.read(hidratacaoProvider.notifier).addAgua(300);

      _select(c, _jose);
      final refeicoes = await c.read(refeicoesProvider.future);
      expect(refeicoes.map((r) => r.description), [
        'Mingau de aveia + banana',
        'Peixe + purê + legumes',
        'Sopa de legumes',
      ]);
      expect((await c.read(hidratacaoProvider.future)).intakeMl, 600);

      // A água registrada para a Maria continua só dela.
      _select(c, _maria);
      expect((await c.read(hidratacaoProvider.future)).intakeMl, 1500);
    });

    test('Início (resumo do dia)', () async {
      final (c, _) = _container();
      final maria = await c.read(dashboardSummaryProvider.future);
      expect(maria.tasks.first.title, 'Losartana 50mg');
      _select(c, _jose);
      final jose = await c.read(dashboardSummaryProvider.future);
      expect(jose.tasks.map((t) => t.title), [
        'Cálcio + Vitamina D',
        'Medir pressão',
      ]);
    });
  });

  group('Relatórios', () {
    test('O PDF usa só os dados e a identificação da pessoa ativa', () async {
      final (c, _) = _container();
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
      expect(data.hidratacao!.value!.intakeMl, 600);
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
          emergencyContacts: [ContatoEmergencia(name: '', phone: '')],
          observations: '',
        ),
        _today,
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
            emergencyContacts: const [],
            observations: '',
          ),
          _today,
        ),
        isNull,
      );

      final maria = reportPatientFrom(PacientesMock.maria, _today)!;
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
        emergencyContacts: const [],
        observations: '',
      );
      expect(born(DateTime(1947, 3, 15)).ageOn(_today), 79);
      expect(born(DateTime(1947, 11, 30)).ageOn(_today), 79);
      expect(born(DateTime(1947, 12, 1)).ageOn(_today), 78);
      expect(born(null).ageOn(_today), isNull);
    });
  });
}
