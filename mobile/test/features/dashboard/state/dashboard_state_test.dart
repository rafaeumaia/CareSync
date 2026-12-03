import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/features/dashboard/domain/dashboard_summary.dart';
import 'package:caresync/features/dashboard/state/dashboard_providers.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_dashboard_repository.dart';
import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_session.dart';

const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;

Future<(ProviderContainer, FakeDashboardRepository)> _setup({
  FakeDashboardRepository? dashboard,
  FakePacienteRepository? pacientes,
  Future<void> Function(String)? onToday,
}) async {
  final repo = dashboard ?? FakeDashboardRepository.demo();
  repo.onToday = onToday;
  final c = ProviderContainer(
    overrides: [
      currentDateProvider.overrideWithValue(DateTime(2026, 10, 22)),
      ...signedInWith(dashboard: repo, pacientes: pacientes),
    ],
  );
  addTearDown(c.dispose);
  await c.read(pacientesProvider.future);
  // Como a Home aberta: o resumo fica vivo.
  c.listen(dashboardSummaryProvider, (_, _) {});
  return (c, repo);
}

AsyncValue<DashboardSummary?> _state(ProviderContainer c) =>
    c.read(dashboardSummaryProvider);

void _select(ProviderContainer c, String id) =>
    c.read(pacienteAtivoIdProvider.notifier).select(id);

DashboardNotifier _notifier(ProviderContainer c) =>
    c.read(dashboardSummaryProvider.notifier);

void main() {
  test('21 22 carregando e depois o resumo da pessoa ativa', () async {
    final (c, repo) = await _setup();
    expect(_state(c), isA<AsyncLoading>());
    await pumpEventQueue();
    final r = _state(c).requireValue!;
    expect(r.pessoa.id, _maria);
    expect(r.medicacoes.count, 2);
    expect(repo.calls, ['today $_maria']);
  });

  test('23 erro e "Tentar novamente"', () async {
    var falha = true;
    final (c, repo) = await _setup(
      onToday: (_) async {
        if (falha) throw const NetworkException();
      },
    );
    await pumpEventQueue();
    expect(_state(c).error, isA<NetworkException>());
    falha = false;
    _notifier(c).reload();
    await pumpEventQueue();
    expect(_state(c).requireValue!.pessoa.id, _maria);
    expect(repo.calls, hasLength(2));
  });

  test('24 sem pessoa ativa: null e nenhum pedido', () async {
    final (c, repo) = await _setup(
      pacientes: FakePacienteRepository(pacientes: const []),
    );
    await pumpEventQueue();
    expect(_state(c).requireValue, isNull);
    await _notifier(c).refresh();
    expect(repo.calls, isEmpty);
  });

  test(
    '25 26 30 troca de pessoa: resposta atrasada da Maria ignorada',
    () async {
      final gate = Completer<void>();
      final (c, repo) = await _setup(
        onToday: (pid) async {
          if (pid == _maria) await gate.future;
        },
      );
      _select(c, _jose);
      await pumpEventQueue();
      expect(_state(c).requireValue!.pessoa.id, _jose);
      gate.complete();
      await pumpEventQueue();
      expect(_state(c).requireValue!.pessoa.id, _jose);
      expect(_state(c).requireValue!.tarefas.map((t) => t.title), [
        'Cálcio + Vitamina D',
      ]);
      expect(repo.calls, ['today $_maria', 'today $_jose']);
    },
  );

  test('refresh pendente da Maria não sobrescreve o José', () async {
    final (c, repo) = await _setup();
    await pumpEventQueue();
    final gate = Completer<void>();
    repo.onToday = (pid) async {
      if (pid == _maria) await gate.future;
    };
    final pending = _notifier(c).refresh();
    _select(c, _jose);
    await pumpEventQueue();
    gate.complete();
    await pending;
    await pumpEventQueue();
    expect(_state(c).requireValue!.pessoa.id, _jose);
  });

  test('27 28 refresh silencioso traz os dados novos do servidor', () async {
    final (c, repo) = await _setup();
    await pumpEventQueue();
    // Uma dose foi marcada em Medicamentos (outra tela).
    repo.pessoas[_maria] = dashboardJson(
      doses: [
        doseJson(intakeId: 31),
        doseJson(schedule: 11, time: '20:00', intakeId: 40),
      ],
    );
    final states = <AsyncValue<DashboardSummary?>>[];
    c.listen(dashboardSummaryProvider, (_, next) => states.add(next));
    await _notifier(c).refresh();
    expect(states.whereType<AsyncLoading>(), isEmpty);
    final m = _state(c).requireValue!.medicacoes;
    expect((m.dosesTotal, m.dosesTaken), (2, 2));
  });

  test('refresh com falha mantém os dados', () async {
    final (c, repo) = await _setup();
    await pumpEventQueue();
    repo.onToday = (_) async => throw const TimeoutApiException();
    await _notifier(c).refresh();
    expect(_state(c).requireValue!.pessoa.id, _maria);
  });

  test(
    '29 pessoa sem dados: resumo vazio, sem conteúdo de demonstração',
    () async {
      final (c, _) = await _setup(
        dashboard: FakeDashboardRepository(pessoas: {_maria: dashboardJson()}),
      );
      await pumpEventQueue();
      final r = _state(c).requireValue!;
      expect(r.tarefas, isEmpty);
      expect(r.proximaConsulta, isNull);
      expect(r.medicacoes.count, 0);
    },
  );

  test('404: pessoa indisponível reconcilia a lista de pessoas', () async {
    final pacientes = FakePacienteRepository.demo();
    final (c, _) = await _setup(
      pacientes: pacientes,
      dashboard: FakeDashboardRepository(pessoas: {}),
    );
    final antes = pacientes.calls.where((x) => x == 'list').length;
    await pumpEventQueue();
    expect(_state(c).error, isA<NotFoundException>());
    await pumpEventQueue();
    expect(
      pacientes.calls.where((x) => x == 'list').length,
      greaterThan(antes),
    );
  });
}
