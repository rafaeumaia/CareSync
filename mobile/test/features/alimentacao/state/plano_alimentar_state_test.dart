import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/features/alimentacao/domain/alimentacao_hoje.dart';
import 'package:caresync/features/alimentacao/domain/refeicao.dart';
import 'package:caresync/features/alimentacao/state/alimentacao_providers.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_alimentacao_repository.dart';
import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_session.dart';

const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;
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
  // Como a tela com o diálogo aberto: hoje e o plano vivos.
  c.listen(alimentacaoHojeProvider, (_, _) {});
  c.listen(planoAlimentarProvider, (_, _) {});
  await pumpEventQueue();
  return (c, repo);
}

List<ItemPlanoAlimentar>? _plano(ProviderContainer c) =>
    c.read(planoAlimentarProvider).value;

AlimentacaoHoje _hoje(ProviderContainer c) =>
    c.read(alimentacaoHojeProvider).requireValue!;

PlanoAlimentarNotifier _notifier(ProviderContainer c) =>
    c.read(planoAlimentarProvider.notifier);

void _select(ProviderContainer c, String id) =>
    c.read(pacienteAtivoIdProvider.notifier).select(id);

const _ceia = ItemPlanoDraft(
  tipo: TipoRefeicao.lanche,
  name: 'Ceia',
  time: '21:00',
  description: 'Chá + torrada',
);

void main() {
  test('lista o plano real da pessoa ativa', () async {
    final (c, repo) = await _setup();
    expect(repo.calls, contains('meal-plan $_maria active=true'));
    expect(_plano(c)!.map((i) => (i.name, i.tipo, i.time)), [
      ('Café da manhã', TipoRefeicao.cafeDaManha, '07:00'),
      ('Almoço', TipoRefeicao.almoco, '12:00'),
      ('Lanche', TipoRefeicao.lanche, '15:00'),
      ('Jantar', TipoRefeicao.jantar, '19:00'),
    ]);
  });

  test('plano vazio (pessoa nova)', () async {
    final (c, _) = await _setup(
      alimentacao: FakeAlimentacaoRepository(
        today: _today,
        pessoas: {_maria: FakeNutricao()},
      ),
    );
    expect(_plano(c), isEmpty);
    expect(_hoje(c).refeicoes, isEmpty);
  });

  test('sem pessoa ativa: null e nenhum pedido', () async {
    final (c, repo) = await _setup(
      pacientes: FakePacienteRepository(pacientes: const []),
    );
    expect(_plano(c), isNull);
    expect(repo.calls, isEmpty);
  });

  test('criar: entra no plano e, após today, em Refeições do Dia', () async {
    final (c, repo) = await _setup();
    final item = await _notifier(c).adicionar(_maria, _ceia);
    expect(_plano(c)!.last.id, item.id);
    expect(repo.calls, contains('create-plan $_maria lanche'));
    await pumpEventQueue();
    expect(repo.calls, contains('today $_maria'));
    final ceia = _hoje(c).refeicoes.last;
    expect((ceia.name, ceia.time, ceia.completed), ('Ceia', '21:00', false));
  });

  test('editar: today reflete; FoodRecord histórico não muda', () async {
    final (c, repo) = await _setup();
    final cafe = _plano(c)!.first;
    final historicoAntes = [
      for (final r in repo.of(_maria).refeicoes)
        if (r.mealPlanItemId == cafe.id) (r.id, r.name, r.description),
    ];
    final changed = await _notifier(c).editar(
      _maria,
      cafe,
      const ItemPlanoDraft(
        tipo: TipoRefeicao.cafeDaManha,
        name: 'Café reforçado',
        time: '07:30',
        description: 'Ovos + pão',
      ),
    );
    expect(changed, isTrue);
    expect(repo.calls, contains('update-plan $_maria 1 name,time,description'));
    await pumpEventQueue();
    expect(_plano(c)!.first.name, 'Café reforçado');
    final hoje = _hoje(c).refeicoes.first;
    expect(hoje.name, 'Café reforçado');
    // O registro de hoje (e os anteriores) guardam a cópia de quando foram
    // feitos.
    expect(hoje.registro!.name, 'Café da manhã');
    expect([
      for (final r in repo.of(_maria).refeicoes)
        if (r.mealPlanItemId == cafe.id) (r.id, r.name, r.description),
    ], historicoAntes);
  });

  test('editar sem mudanças: nenhum pedido', () async {
    final (c, repo) = await _setup();
    final cafe = _plano(c)!.first;
    final changed = await _notifier(c).editar(
      _maria,
      cafe,
      ItemPlanoDraft(
        tipo: cafe.tipo,
        name: cafe.name,
        time: cafe.time,
        description: cafe.description,
      ),
    );
    expect(changed, isFalse);
    expect(repo.calls.where((x) => x.startsWith('update-plan')), isEmpty);
  });

  test('remover: sai do plano e de today; histórico intacto', () async {
    final (c, repo) = await _setup();
    final almoco = _plano(c)![1]; // confirmado hoje
    final registros = repo.of(_maria).refeicoes.length;
    await _notifier(c).remover(_maria, almoco);
    expect(repo.calls, contains('delete-plan $_maria 2'));
    await pumpEventQueue();

    expect(_plano(c)!.map((i) => i.id), [1, 3, 4]);
    expect(_hoje(c).refeicoes.map((r) => r.id), [1, 3, 4]);
    // O almoço de hoje continua registrado (fora do plano).
    expect(_hoje(c).outrosRegistros.map((r) => r.name), ['Almoço']);
    expect(repo.of(_maria).refeicoes, hasLength(registros));
  });

  test('404 ao editar/remover: sai da lista e o erro é repassado', () async {
    final (c, repo) = await _setup();
    final lanche = _plano(c)![2];
    repo.of(_maria).plano.removeWhere((i) => i.id == lanche.id);
    await expectLater(
      _notifier(c).remover(_maria, lanche),
      throwsA(isA<NotFoundException>()),
    );
    expect(_plano(c)!.map((i) => i.id), isNot(contains(lanche.id)));
  });

  test('409 (pessoa arquivada): nada muda', () async {
    final (c, repo) = await _setup();
    repo.onWrite = () async =>
        throw const ConflictException('Pessoa cuidada arquivada.');
    await expectLater(
      _notifier(c).adicionar(_maria, _ceia),
      throwsA(isA<ConflictException>()),
    );
    expect(_plano(c), hasLength(4));
  });

  test('Maria → José: nada da Maria; resposta atrasada ignorada', () async {
    final (c, repo) = await _setup();
    final gate = Completer<void>();
    repo.onMealPlan = (pid) async {
      if (pid == _maria) await gate.future;
    };
    _notifier(c).reload();
    await pumpEventQueue();
    _select(c, _jose);
    await pumpEventQueue();
    expect(_plano(c)!.map((i) => i.id), [11, 12, 13]);
    gate.complete();
    await pumpEventQueue();
    expect(_plano(c)!.map((i) => i.id), [11, 12, 13]);
  });

  test('troca durante o envio: grava na Maria, José intacto', () async {
    final (c, repo) = await _setup();
    final gate = Completer<void>();
    repo.onWrite = () => gate.future;
    final pending = _notifier(c).adicionar(_maria, _ceia);
    await pumpEventQueue();
    _select(c, _jose);
    await pumpEventQueue();
    repo.onWrite = null;
    gate.complete();
    await pending;
    await pumpEventQueue();

    expect(repo.of(_maria).plano.map((i) => i.name), contains('Ceia'));
    expect(repo.of(_jose).plano.map((i) => i.name), isNot(contains('Ceia')));
    expect(_plano(c)!.map((i) => i.name), isNot(contains('Ceia')));
    expect(_hoje(c).refeicoes.map((r) => r.id), [11, 12, 13]);
  });
}
