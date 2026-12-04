import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/features/indicadores/domain/indicador.dart';
import 'package:caresync/features/indicadores/state/indicadores_providers.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_indicadores_repository.dart';
import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_session.dart';
import '../../../helpers/pacientes_mock.dart';

const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;

final _today = DateTime(2026, 10, 22);

Future<(ProviderContainer, FakeIndicadoresRepository)> _setup({
  FakeIndicadoresRepository? indicadores,
  FakePacienteRepository? pacientes,
}) async {
  final repo = indicadores ?? FakeIndicadoresRepository.demo(today: _today);
  final c = ProviderContainer(
    overrides: [
      currentDateProvider.overrideWithValue(_today),
      // 10:00 de 22/10 em São Paulo (fuso das pessoas de demonstração),
      // como instante UTC: não depende do fuso da máquina dos testes.
      clockProvider.overrideWithValue(() => DateTime.utc(2026, 10, 22, 13)),
      ...signedInWith(indicadores: repo, pacientes: pacientes),
    ],
  );
  addTearDown(c.dispose);
  await c.read(pacientesProvider.future);
  return (c, repo);
}

/// Mantém o período vivo (como a tela) e devolve o valor carregado.
Future<List<IndicatorRecord>> _watch(
  ProviderContainer c, [
  ChartPeriod period = ChartPeriod.week,
]) async {
  c.listen(indicadoresProvider(period), (_, _) {});
  await pumpEventQueue();
  return c.read(indicadoresProvider(period)).requireValue;
}

List<IndicatorRecord> _value(
  ProviderContainer c, [
  ChartPeriod period = ChartPeriod.week,
]) => c.read(indicadoresProvider(period)).requireValue;

IndicadoresNotifier _notifier(
  ProviderContainer c, [
  ChartPeriod period = ChartPeriod.week,
]) => c.read(indicadoresProvider(period).notifier);

Set<int> _ids(List<IndicatorRecord> l) => {for (final r in l) r.id};

void _select(ProviderContainer c, String id) =>
    c.read(pacienteAtivoIdProvider.notifier).select(id);

IndicatorRecordDraft _glucose(DateTime at, double value) =>
    IndicatorRecordDraft(
      type: IndicatorType.glucose,
      measuredAt: at,
      value: value,
    );

void main() {
  group('Carregamento', () {
    test('20 loading inicial, depois os dados', () async {
      final gate = Completer<void>();
      final repo = FakeIndicadoresRepository.demo(today: _today)
        ..onList = (_, _) => gate.future;
      final (c, _) = await _setup(indicadores: repo);
      c.listen(indicadoresProvider(ChartPeriod.week), (_, _) {});
      await pumpEventQueue();
      expect(c.read(indicadoresProvider(ChartPeriod.week)).isLoading, isTrue);
      gate.complete();
      await pumpEventQueue();
      expect(_value(c), hasLength(16));
    });

    test('21 vazio', () async {
      final (c, _) = await _setup(indicadores: FakeIndicadoresRepository());
      expect(await _watch(c), isEmpty);
    });

    test('22 erro e nova tentativa', () async {
      var fail = true;
      final repo = FakeIndicadoresRepository.demo(today: _today)
        ..onList = (_, _) async {
          if (fail) throw const TimeoutApiException();
        };
      final (c, _) = await _setup(indicadores: repo);
      c.listen(indicadoresProvider(ChartPeriod.week), (_, _) {});
      await pumpEventQueue();
      expect(
        c.read(indicadoresProvider(ChartPeriod.week)).error,
        isA<TimeoutApiException>(),
      );
      fail = false;
      _notifier(c).reload();
      await pumpEventQueue();
      expect(_value(c), hasLength(16));
    });

    test(
      '23 sem pessoa ativa: vazio, sem requisição; registrar bloqueado',
      () async {
        final (c, repo) = await _setup(
          pacientes: FakePacienteRepository(pacientes: const []),
        );
        expect(await _watch(c), isEmpty);
        expect(repo.calls, isEmpty);
        await expectLater(
          _notifier(c).add(_glucose(DateTime(2026, 10, 22, 8), 100)),
          throwsA(isA<SemPacienteAtivoException>()),
        );
        expect(repo.calls, isEmpty);
      },
    );

    test('24 pessoa ativa carrega o período dela', () async {
      final (c, repo) = await _setup();
      final records = await _watch(c);
      expect(repo.calls, ['list $_maria from=2026-10-16 to=2026-10-22']);
      expect(
        latestRecord(records, IndicatorType.pressure)!.formattedValue,
        '126/80',
      );
    });
  });

  group('Pessoa e período', () {
    test('25 trocar de pessoa busca só os dados da nova', () async {
      final (c, repo) = await _setup();
      final maria = await _watch(c);
      _select(c, _jose);
      await pumpEventQueue();
      final jose = _value(c);
      expect(repo.calls.last, 'list $_jose from=2026-10-16 to=2026-10-22');
      expect(_ids(jose).intersection(_ids(maria)), isEmpty);
      expect(latestRecord(jose, IndicatorType.glucose), isNull);
    });

    test('26 resposta atrasada da pessoa anterior é ignorada', () async {
      final mariaGate = Completer<void>();
      final repo = FakeIndicadoresRepository.demo(today: _today)
        ..onList = (pid, _) async {
          if (pid == _maria) await mariaGate.future;
        };
      final (c, _) = await _setup(indicadores: repo);
      c.listen(indicadoresProvider(ChartPeriod.week), (_, _) {});
      await pumpEventQueue();
      _select(c, _jose);
      await pumpEventQueue();
      final jose = _ids(_value(c));
      mariaGate.complete();
      await pumpEventQueue();
      expect(_ids(_value(c)), jose);
      expect(jose, everyElement(greaterThan(100)));
    });

    test('26b mutation iniciada na Maria não altera o José', () async {
      final (c, repo) = await _setup();
      await _watch(c);
      final gate = Completer<void>();
      repo.onWrite = () => gate.future;
      final pending = _notifier(c).add(_glucose(DateTime(2026, 10, 22, 9), 99));
      _select(c, _jose);
      await pumpEventQueue();
      gate.complete();
      final created = await pending;
      await pumpEventQueue();
      expect(_ids(_value(c)), isNot(contains(created.id)));
      expect(repo.of(_maria).map((r) => r.id), contains(created.id));
    });

    test('27-29 períodos de 7, 30 e 90 dias pedem só o necessário', () async {
      final (c, repo) = await _setup();
      final week = await _watch(c, ChartPeriod.week);
      final month = await _watch(c, ChartPeriod.month);
      final quarter = await _watch(c, ChartPeriod.quarter);
      expect(repo.calls, [
        'list $_maria from=2026-10-16 to=2026-10-22',
        'list $_maria from=2026-09-23 to=2026-10-22',
        'list $_maria from=2026-07-25 to=2026-10-22',
      ]);
      // 41: só os dados do período (pressão de 20 dias e peso de 60 dias).
      expect(_ids(week), isNot(contains(17)));
      expect(_ids(month), containsAll([17]));
      expect(_ids(month), isNot(contains(18)));
      expect(_ids(quarter), containsAll([17, 18]));
      expect(latestRecord(quarter, IndicatorType.weight)!.value, 72.5);
    });

    test(
      '30 troca rápida 7 → 30 → 90: a resposta antiga não aparece',
      () async {
        final gates = <DateTime?, Completer<void>>{};
        final repo = FakeIndicadoresRepository.demo(today: _today)
          ..onList = (_, from) => (gates[from] = Completer<void>()).future;
        final (c, _) = await _setup(indicadores: repo);

        // A tela observa só o período atual.
        var sub = c.listen(indicadoresProvider(ChartPeriod.week), (_, _) {});
        await pumpEventQueue();
        sub.close();
        sub = c.listen(indicadoresProvider(ChartPeriod.month), (_, _) {});
        await pumpEventQueue();
        sub.close();
        c.listen(indicadoresProvider(ChartPeriod.quarter), (_, _) {});
        await pumpEventQueue();

        // 90 dias chega primeiro; 7 e 30 chegam atrasados.
        gates[ChartPeriod.quarter.start(_today)]!.complete();
        await pumpEventQueue();
        final quarter = _ids(_value(c, ChartPeriod.quarter));
        gates[ChartPeriod.week.start(_today)]!.complete();
        gates[ChartPeriod.month.start(_today)]!.complete();
        await pumpEventQueue();
        expect(_ids(_value(c, ChartPeriod.quarter)), quarter);
        expect(quarter, containsAll([17, 18]));
      },
    );
  });

  group('Alterações', () {
    test('31 criar entra na lista (no período) e é confirmado', () async {
      final (c, repo) = await _setup();
      await _watch(c);
      final created = await _notifier(c)
          .add(_glucose(DateTime(2026, 10, 22, 9), 99.5));
      expect(_ids(_value(c)), contains(created.id));
      expect(repo.bodies.single, containsPair('value', 99.5));
      // Fora do período: salvo, mas não entra nos gráficos de 7 dias.
      final old = await _notifier(c).add(_glucose(DateTime(2026, 9, 1, 9), 90));
      await pumpEventQueue();
      expect(_ids(_value(c)), isNot(contains(old.id)));
    });

    test('32 editar atualiza a lista', () async {
      final (c, repo) = await _setup();
      final records = await _watch(c);
      final latest = latestRecord(records, IndicatorType.pressure)!;
      final changed = await _notifier(c).edit(
        latest,
        IndicatorRecordDraft(
          type: IndicatorType.pressure,
          measuredAt: latest.measuredAt,
          systolic: 124,
          diastolic: 79,
        ),
      );
      expect(changed, isTrue);
      expect(
        repo.calls,
        contains('update $_maria ${latest.id} systolic,diastolic'),
      );
      expect(repo.bodies.last, {'systolic': 124.0, 'diastolic': 79.0});
      expect(
        latestRecord(_value(c), IndicatorType.pressure)!.formattedValue,
        '124/79',
      );

      // Sem mudanças: nada é enviado.
      final calls = repo.calls.length;
      final again = await _notifier(c).edit(
        latestRecord(_value(c), IndicatorType.pressure)!,
        IndicatorRecordDraft(
          type: IndicatorType.pressure,
          measuredAt: latest.measuredAt,
          systolic: 124,
          diastolic: 79,
        ),
      );
      expect(again, isFalse);
      await pumpEventQueue();
      expect(
        repo.calls.skip(calls).where((x) => x.startsWith('update')),
        isEmpty,
      );
    });

    test('32b editar a data para fora do período tira dos gráficos', () async {
      final (c, _) = await _setup();
      final records = await _watch(c);
      final temp = latestRecord(records, IndicatorType.temperature)!;
      await _notifier(c).edit(
        temp,
        IndicatorRecordDraft(
          type: IndicatorType.temperature,
          measuredAt: DateTime(2026, 9, 1, 8),
          value: 36.5,
        ),
      );
      expect(latestRecord(_value(c), IndicatorType.temperature), isNull);
    });

    test('33 excluir tira da lista na hora', () async {
      final (c, repo) = await _setup();
      final records = await _watch(c);
      final latest = latestRecord(records, IndicatorType.glucose)!;
      await _notifier(c).delete(latest);
      expect(_ids(_value(c)), isNot(contains(latest.id)));
      expect(repo.calls, contains('delete $_maria ${latest.id}'));
      // O "último" passa a ser o anterior.
      expect(latestRecord(_value(c), IndicatorType.glucose)!.value, 107);
    });

    test('34 falha preserva o estado', () async {
      final (c, repo) = await _setup();
      final before = await _watch(c);
      repo.onWrite = () async => throw const ServerException();
      final latest = latestRecord(before, IndicatorType.glucose)!;
      await expectLater(
        _notifier(c).delete(latest),
        throwsA(isA<ServerException>()),
      );
      await expectLater(
        _notifier(c).add(_glucose(DateTime(2026, 10, 22, 9), 1)),
        throwsA(isA<ServerException>()),
      );
      await pumpEventQueue();
      expect(_ids(_value(c)), _ids(before));
    });

    test(
      '35 404 (outro cuidador excluiu): sai da lista e reconcilia',
      () async {
        final (c, repo) = await _setup();
        final records = await _watch(c);
        final temp = latestRecord(records, IndicatorType.temperature)!;
        final weight = latestRecord(records, IndicatorType.weight)!;
        repo
          ..removeDirectly(_maria, temp.id)
          ..removeDirectly(_maria, weight.id);

        await expectLater(
          _notifier(c).delete(temp),
          throwsA(isA<NotFoundException>()),
        );
        expect(_ids(_value(c)), isNot(contains(temp.id)));

        await expectLater(
          _notifier(c).edit(
            weight,
            IndicatorRecordDraft(
              type: IndicatorType.weight,
              measuredAt: weight.measuredAt,
              value: 71,
            ),
          ),
          throwsA(isA<NotFoundException>()),
        );
        await pumpEventQueue();
        expect(_ids(_value(c)), isNot(contains(weight.id)));
        expect(_value(c), hasLength(14));
      },
    );

    test(
      '409 (pessoa arquivada): mensagem do servidor, lista intacta',
      () async {
        final (c, repo) = await _setup();
        final before = await _watch(c);
        repo.onWrite = () async => throw const ConflictException(
          'Pessoa cuidada arquivada não pode ser alterada.',
        );
        await expectLater(
          _notifier(c).add(_glucose(DateTime(2026, 10, 22, 9), 100)),
          throwsA(
            isA<ConflictException>().having(
              userMessageFor,
              'mensagem',
              'Pessoa cuidada arquivada não pode ser alterada.',
            ),
          ),
        );
        expect(_ids(_value(c)), _ids(before));
      },
    );
  });
}
