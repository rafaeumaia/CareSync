import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/features/alimentacao/domain/alimentacao_hoje.dart';
import 'package:caresync/features/alimentacao/domain/planejamento_semanal.dart';
import 'package:caresync/features/alimentacao/domain/refeicao.dart';
import 'package:caresync/features/alimentacao/state/alimentacao_providers.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_alimentacao_repository.dart';
import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_session.dart';

const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;

/// Quinta-feira.
final _today = DateTime(2026, 10, 22);

Future<(ProviderContainer, FakeAlimentacaoRepository)> _setup({
  FakeAlimentacaoRepository? alimentacao,
  FakePacienteRepository? pacientes,
}) async {
  final repo = alimentacao ?? FakeAlimentacaoRepository.demo(today: _today);
  final c = ProviderContainer(
    overrides: [
      currentDateProvider.overrideWithValue(_today),
      ...signedInWith(alimentacao: repo, pacientes: pacientes),
    ],
  );
  addTearDown(c.dispose);
  await c.read(pacientesProvider.future);
  return (c, repo);
}

/// Mantém os dados vivos (como a tela) e devolve o valor carregado.
Future<AlimentacaoHoje?> _watch(ProviderContainer c) async {
  c.listen(alimentacaoHojeProvider, (_, _) {});
  await pumpEventQueue();
  return c.read(alimentacaoHojeProvider).requireValue;
}

AlimentacaoHoje _value(ProviderContainer c) =>
    c.read(alimentacaoHojeProvider).requireValue!;

AlimentacaoHojeNotifier _notifier(ProviderContainer c) =>
    c.read(alimentacaoHojeProvider.notifier);

void _select(ProviderContainer c, String id) =>
    c.read(pacienteAtivoIdProvider.notifier).select(id);

void main() {
  group('Carregamento', () {
    test('loading e depois os dados de hoje da pessoa ativa', () async {
      final gate = Completer<void>();
      final repo = FakeAlimentacaoRepository.demo(today: _today)
        ..onToday = (_) => gate.future;
      final (c, _) = await _setup(alimentacao: repo);
      c.listen(alimentacaoHojeProvider, (_, _) {});
      await pumpEventQueue();
      expect(c.read(alimentacaoHojeProvider).isLoading, isTrue);
      gate.complete();
      await pumpEventQueue();

      final hoje = _value(c);
      expect(hoje.date, _today);
      expect(hoje.refeicoes.map((r) => (r.name, r.completed)), [
        ('Café da manhã', true),
        ('Almoço', true),
        ('Lanche', false),
        ('Jantar', false),
      ]);
      expect(hoje.hidratacao.consumedMl, 1200);
      expect(repo.calls, ['today $_maria']);
    });

    test('pessoa sem dados: listas vazias e meta da pessoa', () async {
      final repo = FakeAlimentacaoRepository(
        today: _today,
        pessoas: {_maria: FakeNutricao(goalMl: 1800)},
      );
      final (c, _) = await _setup(alimentacao: repo);
      final hoje = (await _watch(c))!;
      expect(hoje.refeicoes, isEmpty);
      expect(hoje.outrosRegistros, isEmpty);
      expect(hoje.hidratacao.consumedMl, 0);
      expect(hoje.hidratacao.remainingMl, 1800);
      expect(hoje.hidratacao.progressPercent, 0);
    });

    test('erro e "Tentar novamente"', () async {
      var fail = true;
      final repo = FakeAlimentacaoRepository.demo(today: _today)
        ..onToday = (_) async {
          if (fail) throw const ServerException();
        };
      final (c, _) = await _setup(alimentacao: repo);
      c.listen(alimentacaoHojeProvider, (_, _) {});
      await pumpEventQueue();
      expect(c.read(alimentacaoHojeProvider).error, isA<ServerException>());

      fail = false;
      _notifier(c).reload();
      await pumpEventQueue();
      expect(_value(c).hidratacao.consumedMl, 1200);
    });

    test(
      'sem pessoa ativa: null, nada pedido, alterações bloqueadas',
      () async {
        final (c, repo) = await _setup(
          pacientes: FakePacienteRepository(pacientes: const []),
        );
        expect(await _watch(c), isNull);
        expect(c.read(registrosDaSemanaProvider.future), completion(isNull));
        await pumpEventQueue();
        expect(repo.calls, isEmpty);
        await expectLater(
          _notifier(c).adicionarAgua(200),
          throwsA(isA<SemPacienteAtivoException>()),
        );
        await expectLater(
          _notifier(c).adicionarRefeicao(const RefeicaoAvulsaDraft(name: 'X')),
          throwsA(isA<SemPacienteAtivoException>()),
        );
        expect(repo.calls, isEmpty);
      },
    );
  });

  group('Troca de pessoa', () {
    test('Maria → José: nada da Maria; resposta atrasada ignorada', () async {
      final (c, repo) = await _setup();
      await _watch(c);
      final mariaGate = Completer<void>();
      repo.onToday = (pid) async {
        if (pid == _maria) await mariaGate.future;
      };
      _notifier(c).reload(); // Maria pendente
      await pumpEventQueue();
      _select(c, _jose);
      // Logo após a troca: carregando (a tela só mostra `AsyncData`).
      expect(c.read(alimentacaoHojeProvider), isA<AsyncLoading>());
      await pumpEventQueue();
      expect(_value(c).hidratacao.consumedMl, 600);

      mariaGate.complete();
      await pumpEventQueue();
      expect(_value(c).hidratacao.consumedMl, 600);
      expect(_value(c).refeicoes.map((r) => r.id), [11, 12, 13]);
    });

    test('água começada na Maria não muda o José', () async {
      final (c, repo) = await _setup();
      await _watch(c);
      final gate = Completer<void>();
      repo.onWrite = () => gate.future;
      final pending = _notifier(c).adicionarAgua(500);
      await pumpEventQueue();
      _select(c, _jose);
      await pumpEventQueue();
      repo.onWrite = null;
      gate.complete();
      final added = await pending;

      expect(added.pacienteId, _maria);
      expect(_value(c).hidratacao.consumedMl, 600); // José intacto
      expect(repo.of(_maria).agua.last.amountMl, 500);
      expect(repo.of(_jose).agua, hasLength(2));
    });
  });

  group('Refeições', () {
    test('confirmar: POST com o item; completed vem do registro', () async {
      final (c, repo) = await _setup();
      await _watch(c);
      final lanche = _value(c).refeicoes[2];
      final updated = await _notifier(c).confirmar(lanche);

      expect(updated!.completed, isTrue);
      expect(updated.registro!.mealPlanItemId, 3);
      expect(repo.calls, contains('confirm $_maria 3'));
      expect(_value(c).refeicoes[2].completed, isTrue);
      await pumpEventQueue();
      expect(repo.calls.last, 'today $_maria'); // reconciliado
      expect(_value(c).refeicoes[2].completed, isTrue);
    });

    test('confirmar duas vezes ao mesmo tempo: um só pedido', () async {
      final (c, repo) = await _setup();
      await _watch(c);
      final lanche = _value(c).refeicoes[2];
      final results = await Future.wait([
        _notifier(c).confirmar(lanche),
        _notifier(c).confirmar(lanche),
      ]);
      expect(results.whereType<Refeicao>(), hasLength(1));
      expect(repo.calls.where((x) => x.startsWith('confirm')), hasLength(1));
    });

    test('item que saiu do plano: erro e reconciliação', () async {
      final (c, repo) = await _setup();
      await _watch(c);
      final jantar = _value(c).refeicoes[3];
      repo.of(_maria).plano.removeWhere((i) => i.id == 4);
      await expectLater(
        _notifier(c).confirmar(jantar),
        throwsA(isA<ValidationException>()),
      );
      await pumpEventQueue();
      expect(_value(c).refeicoes.map((r) => r.id), [1, 2, 3]);
    });

    test('refeição avulsa: aparece na hora e fica no servidor', () async {
      final (c, repo) = await _setup();
      await _watch(c);
      await _notifier(c).adicionarRefeicao(
        const RefeicaoAvulsaDraft(name: 'Ceia', time: '21:00'),
      );
      expect(_value(c).outrosRegistros.single.name, 'Ceia');
      expect(repo.of(_maria).refeicoes.last.name, 'Ceia');
      expect(
        repo.of(_jose).refeicoes.map((r) => r.name),
        isNot(contains('Ceia')),
      );
      await pumpEventQueue();
      expect(_value(c).outrosRegistros.single.time, '21:00');
    });

    test('falha ao registrar (409): nada muda', () async {
      final (c, repo) = await _setup();
      await _watch(c);
      repo.onWrite = () async => throw const ConflictException(
        'Pessoa cuidada arquivada não pode ser alterada.',
      );
      await expectLater(
        _notifier(c).adicionarRefeicao(const RefeicaoAvulsaDraft(name: 'Ceia')),
        throwsA(isA<ConflictException>()),
      );
      expect(_value(c).outrosRegistros, isEmpty);
    });
  });

  group('Hidratação', () {
    test('cada adição é um registro; total, restante e % na hora', () async {
      final (c, repo) = await _setup();
      await _watch(c);
      final a = await _notifier(c).adicionarAgua(200);
      final b = await _notifier(c).adicionarAgua(200);

      expect(a.registro.id, isNot(b.registro.id));
      final h = _value(c).hidratacao;
      expect(h.consumedMl, 1600);
      expect(h.remainingMl, 400);
      expect(h.progressPercent, 80);
      expect(h.registros, hasLength(5));
      expect(
        repo.calls.where((x) => x == 'add-water $_maria 200'),
        hasLength(2),
      );
    });

    test('acima da meta: total real, restante 0 e 100%', () async {
      final (c, _) = await _setup();
      await _watch(c);
      await _notifier(c).adicionarAgua(500);
      await _notifier(c).adicionarAgua(500);
      final h = _value(c).hidratacao;
      expect(h.consumedMl, 2200);
      expect(h.remainingMl, 0);
      expect(h.progressPercent, 100);
      expect(h.progress, 1);
      await pumpEventQueue();
      expect(_value(c).hidratacao.consumedMl, 2200); // confirmado
    });

    test('Desfazer apaga exatamente o registro criado', () async {
      final (c, repo) = await _setup();
      await _watch(c);
      final primeiro = await _notifier(c).adicionarAgua(300);
      final segundo = await _notifier(c).adicionarAgua(300);
      final result = await _notifier(c).desfazerAgua(primeiro);

      expect(result, DesfazerAgua.desfeito);
      expect(
        repo.calls,
        contains('delete-water $_maria ${primeiro.registro.id}'),
      );
      final ids = _value(c).hidratacao.registros.map((r) => r.id);
      expect(ids, isNot(contains(primeiro.registro.id)));
      expect(ids, contains(segundo.registro.id));
      expect(_value(c).hidratacao.consumedMl, 1500);
    });

    test('Desfazer com 404 (outro cuidador removeu): reconcilia', () async {
      final (c, repo) = await _setup();
      await _watch(c);
      final added = await _notifier(c).adicionarAgua(300);
      await pumpEventQueue();
      repo.removeWaterDirectly(_maria, added.registro.id);
      repo.removeWaterDirectly(_maria, 1); // e outro, também por fora

      final result = await _notifier(c).desfazerAgua(added);
      expect(result, DesfazerAgua.jaRemovido);
      await pumpEventQueue();
      expect(_value(c).hidratacao.consumedMl, 700); // 400 + 300 do servidor
    });

    test('Desfazer com outra falha: não finge que desfez', () async {
      final (c, repo) = await _setup();
      await _watch(c);
      final added = await _notifier(c).adicionarAgua(300);
      await pumpEventQueue();
      repo.onWrite = () async => throw const NetworkException();
      await expectLater(
        _notifier(c).desfazerAgua(added),
        throwsA(isA<NetworkException>()),
      );
      expect(_value(c).hidratacao.consumedMl, 1500);
      expect(
        repo.of(_maria).agua.map((r) => r.id),
        contains(added.registro.id),
      );
    });

    test('Desfazer da Maria depois de trocar para o José', () async {
      final (c, repo) = await _setup();
      await _watch(c);
      final added = await _notifier(c).adicionarAgua(500);
      _select(c, _jose);
      await pumpEventQueue();
      expect(_value(c).hidratacao.consumedMl, 600);

      await _notifier(c).desfazerAgua(added);
      await pumpEventQueue();
      expect(repo.calls, contains('delete-water $_maria ${added.registro.id}'));
      expect(_value(c).hidratacao.consumedMl, 600);
      expect(repo.of(_jose).agua, hasLength(2));
      expect(repo.of(_maria).agua.map((r) => r.amountMl), [500, 400, 300]);
    });

    test('falha ao adicionar água: nada muda', () async {
      final (c, repo) = await _setup();
      await _watch(c);
      repo.onWrite = () async => throw const TimeoutApiException();
      await expectLater(
        _notifier(c).adicionarAgua(200),
        throwsA(isA<TimeoutApiException>()),
      );
      expect(_value(c).hidratacao.consumedMl, 1200);
    });
  });

  group('Planejamento semanal', () {
    test('busca só os dias anteriores da semana (from/to) e calcula', () async {
      final (c, repo) = await _setup();
      await _watch(c);
      c.listen(planejamentoSemanalProvider, (_, _) {});
      await pumpEventQueue();
      expect(
        repo.calls,
        contains('food-records $_maria from=2026-10-19 to=2026-10-21'),
      );
      expect(c.read(planejamentoSemanalProvider)!.map((d) => d.status), [
        StatusDiaPlanejamento.completo,
        StatusDiaPlanejamento.completo,
        StatusDiaPlanejamento.completo,
        StatusDiaPlanejamento.parcial, // hoje: 2 de 4
        StatusDiaPlanejamento.incompleto,
        StatusDiaPlanejamento.incompleto,
        StatusDiaPlanejamento.incompleto,
      ]);

      // Confirmar o resto de hoje deixa o dia completo, sem buscar de novo.
      final calls = repo.calls.where((x) => x.startsWith('food')).length;
      for (final r in _value(c).refeicoes.where((r) => !r.completed).toList()) {
        await _notifier(c).confirmar(r);
      }
      await pumpEventQueue();
      expect(
        c.read(planejamentoSemanalProvider)![3].status,
        StatusDiaPlanejamento.completo,
      );
      expect(repo.calls.where((x) => x.startsWith('food')), hasLength(calls));
    });
  });
}
