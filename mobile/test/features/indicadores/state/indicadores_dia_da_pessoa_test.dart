import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/notifications/time_zones.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/features/indicadores/domain/indicador.dart';
import 'package:caresync/features/indicadores/state/indicadores_providers.dart';
import 'package:caresync/features/pacientes/domain/paciente.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_indicadores_repository.dart';
import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_session.dart';

/// "Hoje" dos períodos de Indicadores: o dia da pessoa cuidada no fuso
/// dela, nunca o do aparelho. Todos os instantes são UTC e o "dia do
/// aparelho" é simulado por `currentDateProvider`: nada depende do fuso da
/// máquina que roda os testes.

Paciente _pessoa(String id, String timezone) =>
    Paciente(id: id, name: id, birthDate: DateTime(1945), timezone: timezone);

/// 04/12/2026 01:30 UTC = 03/12 22:30 em São Paulo = 04/12 10:30 em Tóquio.
final _virada = DateTime.utc(2026, 12, 4, 1, 30);

/// Conta com [pessoas] (a primeira começa ativa), relógio em [now] e o
/// aparelho no dia [deviceDay].
Future<(ProviderContainer, FakeIndicadoresRepository)> _setup({
  required List<Paciente> pessoas,
  required DateTime now,
  required DateTime deviceDay,
}) async {
  final repo = FakeIndicadoresRepository();
  final c = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(() => now),
      currentDateProvider.overrideWithValue(deviceDay),
      ...signedInWith(
        indicadores: repo,
        pacientes: FakePacienteRepository(pacientes: pessoas),
      ),
    ],
  );
  addTearDown(c.dispose);
  await c.read(pacientesProvider.future);
  return (c, repo);
}

/// Carrega o período como a tela (ouvindo) e devolve o `list` pedido.
Future<String> _listFor(
  ProviderContainer c,
  FakeIndicadoresRepository repo,
  ChartPeriod period,
) async {
  final sub = c.listen(indicadoresProvider(period), (_, _) {});
  addTearDown(sub.close);
  await c.read(indicadoresProvider(period).future);
  return repo.calls.last;
}

void main() {
  group('Indicadores: período no dia da pessoa', () {
    test('7 dias, pessoa e aparelho no mesmo dia', () async {
      final (c, repo) = await _setup(
        pessoas: [_pessoa('sp', 'America/Sao_Paulo')],
        now: DateTime.utc(2026, 12, 3, 15), // 12:00 em São Paulo
        deviceDay: DateTime(2026, 12, 3),
      );
      expect(
        await _listFor(c, repo, ChartPeriod.week),
        'list sp from=2026-11-27 to=2026-12-03',
      );
    });

    test('7 dias, aparelho (Tóquio) já em 04/12 e a pessoa (São Paulo) '
        'ainda em 03/12: termina em 03/12', () async {
      final (c, repo) = await _setup(
        pessoas: [_pessoa('sp', 'America/Sao_Paulo')],
        now: _virada,
        deviceDay: DateTime(2026, 12, 4),
      );
      expect(c.read(pacienteHojeProvider), DateTime(2026, 12, 3));
      expect(
        await _listFor(c, repo, ChartPeriod.week),
        'list sp from=2026-11-27 to=2026-12-03',
      );
    });

    test('30 dias = hoje da pessoa + 29 anteriores', () async {
      final (c, repo) = await _setup(
        pessoas: [_pessoa('sp', 'America/Sao_Paulo')],
        now: _virada,
        deviceDay: DateTime(2026, 12, 4),
      );
      expect(
        await _listFor(c, repo, ChartPeriod.month),
        'list sp from=2026-11-04 to=2026-12-03',
      );
    });

    test('90 dias = hoje da pessoa + 89 anteriores', () async {
      final (c, repo) = await _setup(
        pessoas: [_pessoa('sp', 'America/Sao_Paulo')],
        now: _virada,
        deviceDay: DateTime(2026, 12, 4),
      );
      expect(
        await _listFor(c, repo, ChartPeriod.quarter),
        'list sp from=2026-09-05 to=2026-12-03',
      );
    });

    test('trocar para uma pessoa em outro fuso recalcula o período', () async {
      final (c, repo) = await _setup(
        pessoas: [
          _pessoa('sp', 'America/Sao_Paulo'),
          _pessoa('toquio', 'Asia/Tokyo'),
        ],
        now: _virada,
        deviceDay: DateTime(2026, 12, 3),
      );
      final sub = c.listen(indicadoresProvider(ChartPeriod.week), (_, _) {});
      addTearDown(sub.close);
      await c.read(indicadoresProvider(ChartPeriod.week).future);
      expect(repo.calls.last, 'list sp from=2026-11-27 to=2026-12-03');

      c.read(pacienteAtivoIdProvider.notifier).select('toquio');
      await c.read(indicadoresProvider(ChartPeriod.week).future);
      expect(c.read(pacienteHojeProvider), DateTime(2026, 12, 4));
      expect(repo.calls.last, 'list toquio from=2026-11-28 to=2026-12-04');

      c.read(pacienteAtivoIdProvider.notifier).select('sp');
      await c.read(indicadoresProvider(ChartPeriod.week).future);
      expect(repo.calls.last, 'list sp from=2026-11-27 to=2026-12-03');
    });

    test('horário de verão pelas regras IANA, sem deslocamento fixo', () async {
      // 01/11/2026 04:30 UTC = 00:30 EDT (-04:00) em Nova York: já é 01/11.
      // Com -05:00 fixo seria 31/10 23:30.
      final (c, repo) = await _setup(
        pessoas: [_pessoa('ny', 'America/New_York')],
        now: DateTime.utc(2026, 11, 1, 4, 30),
        deviceDay: DateTime(2026, 11, 1),
      );
      expect(
        await _listFor(c, repo, ChartPeriod.week),
        'list ny from=2026-10-26 to=2026-11-01',
      );
      // 08/03/2026 04:30 UTC = 07/03 23:30 EST (-05:00), antes do horário de
      // verão; com -04:00 fixo seria 08/03 00:30.
      expect(
        localDayIn('America/New_York', DateTime.utc(2026, 3, 8, 4, 30)),
        DateTime(2026, 3, 7),
      );
      // São Paulo não tem horário de verão: sempre -03:00.
      expect(
        localDayIn('America/Sao_Paulo', DateTime.utc(2027, 1, 11, 2, 59)),
        DateTime(2027, 1, 10),
      );
    });
  });

  group('Fallback do dia da pessoa', () {
    test('fuso vazio ou desconhecido: dia do aparelho, sem quebrar', () async {
      for (final timezone in ['', 'Marte/Olympus']) {
        final (c, repo) = await _setup(
          pessoas: [_pessoa('p', timezone)],
          now: _virada,
          deviceDay: DateTime(2026, 12, 4),
        );
        expect(c.read(pacienteHojeProvider), DateTime(2026, 12, 4));
        expect(
          await _listFor(c, repo, ChartPeriod.week),
          'list p from=2026-11-28 to=2026-12-04',
        );
      }
    });

    test('sem pessoa ativa: dia do aparelho', () async {
      final (c, _) = await _setup(
        pessoas: const [],
        now: _virada,
        deviceDay: DateTime(2026, 12, 4),
      );
      expect(c.read(pacienteHojeProvider), DateTime(2026, 12, 4));
    });
  });
}
