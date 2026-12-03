import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/features/consultas/domain/consulta.dart';
import 'package:caresync/features/consultas/state/consultas_providers.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_consulta_repository.dart';
import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_session.dart';

const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;

/// Entre as duas consultas da Maria (25/10 e 28/10/2025).
final _today = DateTime(2025, 10, 26);

final _proximas = consultasProvider(ConsultasAba.proximas);
final _passadas = consultasProvider(ConsultasAba.passadas);

Future<(ProviderContainer, FakeConsultaRepository)> _container({
  FakeConsultaRepository? consultas,
  FakePacienteRepository? pacientes,
  bool waitPacientes = true,
}) async {
  final repo = consultas ?? FakeConsultaRepository.demo(today: () => _today);
  final c = ProviderContainer(
    overrides: [
      currentDateProvider.overrideWithValue(_today),
      ...signedInWith(consultas: repo, pacientes: pacientes),
    ],
  );
  addTearDown(c.dispose);
  if (waitPacientes) await c.read(pacientesProvider.future);
  return (c, repo);
}

/// Mantém a aba viva (como a tela) e devolve o valor carregado.
Future<List<Consulta>> _watch(ProviderContainer c, ConsultasAba aba) async {
  final provider = consultasProvider(aba);
  c.listen(provider, (_, _) {});
  await pumpEventQueue();
  return c.read(provider).requireValue;
}

List<String> _doctors(List<Consulta>? list) => [
  for (final c in list ?? const <Consulta>[]) c.doctor,
];

ConsultaDraft _draft(DateTime date, {String doctor = 'Dra. Nova'}) =>
    ConsultaDraft(
      doctor: doctor,
      specialty: 'Clínica',
      date: date,
      time: '',
      location: '',
      notes: '',
    );

void main() {
  group('Carregamento', () {
    test('14 pessoa ativa carrega cada aba com o filtro da API', () async {
      final (c, repo) = await _container();
      expect(_doctors(await _watch(c, ConsultasAba.proximas)), [
        'Dra. Maria Santos',
      ]);
      expect(repo.calls, ['list $_maria true']);

      expect(_doctors(await _watch(c, ConsultasAba.passadas)), [
        'Dr. Carlos Silva',
      ]);
      expect(repo.calls, ['list $_maria true', 'list $_maria false']);
    });

    test('15 sem pessoa ativa não faz request nem permite criar', () async {
      // Conta sem pessoas cuidadas.
      final (c, repo) = await _container(pacientes: FakePacienteRepository());
      expect(c.read(pacienteAtivoIdProvider), isNull);
      expect(await _watch(c, ConsultasAba.proximas), isEmpty);
      expect(await _watch(c, ConsultasAba.passadas), isEmpty);
      expect(repo.calls, isEmpty);
      await expectLater(
        c.read(consultasActionsProvider).create(_draft(DateTime(2026))),
        throwsA(isA<SemPacienteAtivoException>()),
      );
      expect(repo.calls, isEmpty);
    });

    test('15b lista de pessoas ainda carregando: nada é pedido', () async {
      final gate = Completer<void>();
      final pacientes = FakePacienteRepository.demo()
        ..onList = () => gate.future;
      final (c, repo) = await _container(
        pacientes: pacientes,
        waitPacientes: false,
      );
      c.listen(_proximas, (_, _) {});
      await pumpEventQueue();
      expect(c.read(pacienteAtivoIdProvider), isNull);
      expect(repo.calls, isEmpty);

      gate.complete();
      await pumpEventQueue();
      expect(_doctors(c.read(_proximas).value), ['Dra. Maria Santos']);
      expect(repo.calls, ['list $_maria true']);
    });

    test('16-17 trocar de pessoa recarrega, sem misturar dados', () async {
      final (c, repo) = await _container();
      await _watch(c, ConsultasAba.proximas);
      await _watch(c, ConsultasAba.passadas);

      c.read(pacienteAtivoIdProvider.notifier).select(_jose);
      // Durante a nova busca a lista anterior não é um AsyncData.
      expect(c.read(_proximas), isA<AsyncLoading<List<Consulta>>>());
      await pumpEventQueue();
      expect(_doctors(c.read(_proximas).value), ['Dr. Paulo Mendes']);
      expect(c.read(_passadas).value, isEmpty);
      expect(
        repo.calls,
        containsAll(['list $_jose true', 'list $_jose false']),
      );

      c.read(pacienteAtivoIdProvider.notifier).select(_maria);
      await pumpEventQueue();
      expect(_doctors(c.read(_proximas).value), ['Dra. Maria Santos']);
      expect(_doctors(c.read(_passadas).value), ['Dr. Carlos Silva']);
    });

    test('18 resposta atrasada da pessoa anterior não sobrescreve', () async {
      final mariaGate = Completer<void>();
      final repo = FakeConsultaRepository.demo(today: () => _today)
        ..onList = (id, _) async {
          if (id == _maria) await mariaGate.future;
        };
      final (c, _) = await _container(consultas: repo);
      c.listen(_proximas, (_, _) {});
      await pumpEventQueue();
      expect(c.read(_proximas).isLoading, isTrue);

      // Maria → José rápido; a resposta da Maria chega depois.
      c.read(pacienteAtivoIdProvider.notifier).select(_jose);
      await pumpEventQueue();
      expect(_doctors(c.read(_proximas).value), ['Dr. Paulo Mendes']);

      mariaGate.complete();
      await pumpEventQueue();
      expect(_doctors(c.read(_proximas).value), ['Dr. Paulo Mendes']);
    });

    test(
      '18b alteração da pessoa anterior que termina depois da troca',
      () async {
        final writeGate = Completer<void>();
        final (c, repo) = await _container();
        await _watch(c, ConsultasAba.proximas);
        repo.onWrite = () => writeGate.future;

        final pending = c
            .read(consultasActionsProvider)
            .create(_draft(DateTime(2025, 12, 1), doctor: 'Dr. da Maria'));
        c.read(pacienteAtivoIdProvider.notifier).select(_jose);
        await pumpEventQueue();
        writeGate.complete();
        await pending;
        await pumpEventQueue();

        // Salva para a Maria, sem aparecer na lista do José.
        expect(_doctors(c.read(_proximas).value), ['Dr. Paulo Mendes']);
        expect(_doctors(repo.of(_maria)), contains('Dr. da Maria'));
      },
    );

    test('19 erro e "Tentar novamente"', () async {
      final repo = FakeConsultaRepository.demo(today: () => _today)
        ..onList = (_, _) async => throw const NetworkException();
      final (c, _) = await _container(consultas: repo);
      c.listen(_proximas, (_, _) {});
      await pumpEventQueue();
      expect(c.read(_proximas), isA<AsyncError<List<Consulta>>>());
      expect(c.read(_proximas).error, isA<NetworkException>());

      repo.onList = null;
      c.read(_proximas.notifier).reload();
      expect(c.read(_proximas).isLoading, isTrue);
      await pumpEventQueue();
      expect(_doctors(c.read(_proximas).value), ['Dra. Maria Santos']);
    });
  });

  group('Alterações', () {
    test('20 criar põe na aba da data, na ordem da API', () async {
      final (c, repo) = await _container();
      await _watch(c, ConsultasAba.proximas);
      await _watch(c, ConsultasAba.passadas);
      final actions = c.read(consultasActionsProvider);

      await actions.create(_draft(DateTime(2025, 10, 27), doctor: 'Futura'));
      // Na hora, antes da confirmação da API.
      expect(_doctors(c.read(_proximas).value), [
        'Futura',
        'Dra. Maria Santos',
      ]);

      await actions.create(_draft(DateTime(2025, 10, 1), doctor: 'Antiga'));
      expect(_doctors(c.read(_passadas).value), ['Antiga', 'Dr. Carlos Silva']);
      expect(_doctors(c.read(_proximas).value), [
        'Futura',
        'Dra. Maria Santos',
      ]);

      await pumpEventQueue();
      // A lista confirmada pela API é a mesma.
      expect(_doctors(c.read(_proximas).value), [
        'Futura',
        'Dra. Maria Santos',
      ]);
      expect(repo.calls.where((x) => x.startsWith('create')), hasLength(2));
    });

    test('21 editar atualiza a consulta e preserva a situação', () async {
      final (c, repo) = await _container();
      final [original] = await _watch(c, ConsultasAba.proximas);
      final actions = c.read(consultasActionsProvider);
      final realizada = await actions.setStatus(
        original,
        ConsultaStatus.realizada,
      );

      await actions.edit(
        realizada,
        ConsultaDraft(
          doctor: 'Dra. Maria S. Santos',
          specialty: original.specialty,
          date: original.date,
          time: original.time,
          location: original.location,
          notes: '',
        ),
      );
      final edited = c.read(_proximas).requireValue.single;
      expect(edited.doctor, 'Dra. Maria S. Santos');
      expect(edited.status, ConsultaStatus.realizada);
      expect(repo.patches.last, {'doctor': 'Dra. Maria S. Santos'});
    });

    test('21b editar sem mudanças não envia nada', () async {
      final (c, repo) = await _container();
      final [original] = await _watch(c, ConsultasAba.proximas);
      await c
          .read(consultasActionsProvider)
          .edit(
            original,
            ConsultaDraft(
              doctor: original.doctor,
              specialty: original.specialty,
              date: original.date,
              time: original.time,
              location: original.location,
              notes: '',
            ),
          );
      expect(repo.patches, isEmpty);
    });

    test('22 editar a data move a consulta entre as abas', () async {
      final (c, _) = await _container();
      final [original] = await _watch(c, ConsultasAba.proximas);
      await _watch(c, ConsultasAba.passadas);

      await c
          .read(consultasActionsProvider)
          .edit(
            original,
            ConsultaDraft(
              doctor: original.doctor,
              specialty: original.specialty,
              date: DateTime(2025, 10, 20),
              time: original.time,
              location: original.location,
              notes: '',
            ),
          );
      expect(c.read(_proximas).value, isEmpty);
      expect(_doctors(c.read(_passadas).value), [
        'Dra. Maria Santos',
        'Dr. Carlos Silva',
      ]);
    });

    test('23 excluir remove; 404 também remove e recarrega', () async {
      final (c, repo) = await _container();
      final [_, carlos] = [
        ...await _watch(c, ConsultasAba.proximas),
        ...await _watch(c, ConsultasAba.passadas),
      ];
      final [maria] = c.read(_proximas).requireValue;
      final actions = c.read(consultasActionsProvider);

      await actions.delete(maria);
      expect(c.read(_proximas).value, isEmpty);
      expect(repo.calls, contains('delete $_maria 2'));

      // Outro cuidador já excluiu a consulta do Carlos: a API responde 404.
      await repo.delete(_maria, carlos.id);
      final listsBefore = repo.calls.where((x) => x.startsWith('list')).length;
      await expectLater(
        actions.delete(carlos),
        throwsA(isA<NotFoundException>()),
      );
      expect(c.read(_passadas).value, isEmpty);
      await pumpEventQueue();
      // A lista é confirmada com a API e continua sem o item.
      expect(
        repo.calls.where((x) => x.startsWith('list')).length,
        greaterThan(listsBefore),
      );
      expect(c.read(_passadas).value, isEmpty);
    });

    test('24 mudar a situação atualiza o card', () async {
      final (c, repo) = await _container();
      final [maria] = await _watch(c, ConsultasAba.proximas);
      await c
          .read(consultasActionsProvider)
          .setStatus(maria, ConsultaStatus.cancelada);
      final updated = c.read(_proximas).requireValue.single;
      expect(updated.status, ConsultaStatus.cancelada);
      expect(repo.patches.single, {'status': 'cancelada'});
    });

    test('25 falha de alteração preserva o estado anterior', () async {
      final (c, repo) = await _container();
      final [maria] = await _watch(c, ConsultasAba.proximas);
      final actions = c.read(consultasActionsProvider);
      repo.onWrite = () async => throw const ConflictException(
        'Pessoa cuidada arquivada não pode ser alterada.',
      );

      await expectLater(
        actions.setStatus(maria, ConsultaStatus.realizada),
        throwsA(isA<ConflictException>()),
      );
      await expectLater(
        actions.delete(maria),
        throwsA(isA<ConflictException>()),
      );
      await expectLater(
        actions.create(_draft(DateTime(2025, 11, 1))),
        throwsA(isA<ConflictException>()),
      );

      final [still] = c.read(_proximas).requireValue;
      expect(still.status, ConsultaStatus.agendada);
      expect(still.doctor, 'Dra. Maria Santos');
    });
  });
}
