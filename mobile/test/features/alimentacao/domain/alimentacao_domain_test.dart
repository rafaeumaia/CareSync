import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/features/alimentacao/domain/alimentacao_hoje.dart';
import 'package:caresync/features/alimentacao/domain/hidratacao.dart';
import 'package:caresync/features/alimentacao/domain/planejamento_semanal.dart';
import 'package:caresync/features/alimentacao/domain/refeicao.dart';

RegistroAgua _agua(int id, int ml) =>
    RegistroAgua(id: id, amountMl: ml, recordedAt: DateTime(2026, 12, 1, 8));

ItemPlanoAlimentar _item(int id) => ItemPlanoAlimentar(
  id: id,
  tipo: TipoRefeicao.almoco,
  name: 'Item $id',
  time: '',
  description: '',
);

RegistroRefeicao _registro(int id, DateTime date, {int? item}) =>
    RegistroRefeicao(id: id, date: date, name: 'R$id', mealPlanItemId: item);

AlimentacaoHoje _hoje(
  DateTime date, {
  List<int> plano = const [1, 2],
  Set<int> feitas = const {},
  List<RegistroRefeicao> outros = const [],
}) => AlimentacaoHoje(
  date: date,
  refeicoes: [
    for (final id in plano)
      Refeicao(
        item: _item(id),
        registro: feitas.contains(id)
            ? _registro(900 + id, date, item: id)
            : null,
      ),
  ],
  outrosRegistros: outros,
  hidratacao: Hidratacao.fromRegistros(goalMl: 2000, registros: const []),
);

List<StatusDiaPlanejamento> _status(List<DiaPlanejamento> dias) => [
  for (final d in dias) d.status,
];

const _c = StatusDiaPlanejamento.completo;
const _p = StatusDiaPlanejamento.parcial;
const _i = StatusDiaPlanejamento.incompleto;

void main() {
  group('Hidratação (mesma regra da API)', () {
    test('percentual arredondado meio para cima, como a API', () {
      final h = Hidratacao.fromRegistros(
        goalMl: 2000,
        registros: [_agua(1, 1250)],
      );
      expect(h.consumedMl, 1250);
      expect(h.remainingMl, 750);
      expect(h.progressPercent, 63); // 62,5%
    });

    test('exato na meta e acima: total real, restante 0, máximo 100%', () {
      final exato = Hidratacao.fromRegistros(
        goalMl: 1500,
        registros: [_agua(1, 1000), _agua(2, 500)],
      );
      expect((exato.remainingMl, exato.progressPercent), (0, 100));
      final acima = Hidratacao.fromRegistros(
        goalMl: 2000,
        registros: [_agua(1, 2000), _agua(2, 600)],
      );
      expect(acima.consumedMl, 2600);
      expect(acima.remainingMl, 0);
      expect(acima.progressPercent, 100);
      expect(acima.progress, 1);
    });

    test('incluir e remover um registro pelo id', () {
      final base = Hidratacao.fromRegistros(
        goalMl: 2000,
        registros: [_agua(1, 200), _agua(2, 200)],
      );
      final mais = base.withRegistro(_agua(3, 200));
      expect(mais.consumedMl, 600);
      final menos = mais.withoutRegistro(2);
      expect(menos.registros.map((r) => r.id), [1, 3]);
      expect(menos.consumedMl, 400);
      expect(menos.progressPercent, 20);
    });
  });

  group('Planejamento semanal', () {
    // Quinta-feira, 22/10/2026; segunda = 19/10.
    final quinta = DateTime(2026, 10, 22);

    test('dias anteriores pelos registros; hoje pelo completed', () {
      final dias = planejamentoSemanal(
        hoje: _hoje(quinta, feitas: {1}),
        anteriores: [
          _registro(1, DateTime(2026, 10, 19), item: 1),
          _registro(2, DateTime(2026, 10, 19), item: 2),
          _registro(3, DateTime(2026, 10, 20), item: 2),
        ],
      );
      expect(dias.map((d) => d.label), [
        'Seg',
        'Ter',
        'Qua',
        'Qui',
        'Sex',
        'Sáb',
        'Dom',
      ]);
      expect(_status(dias), [_c, _p, _i, _p, _i, _i, _i]);
    });

    test('avulsas e itens fora do plano ativo não contam', () {
      final dias = planejamentoSemanal(
        hoje: _hoje(quinta),
        anteriores: [
          _registro(1, DateTime(2026, 10, 19)), // avulsa
          _registro(2, DateTime(2026, 10, 19), item: 99), // saiu do plano
          _registro(3, DateTime(2026, 10, 20), item: 1),
          _registro(4, DateTime(2026, 10, 20), item: 1), // repetido
        ],
      );
      expect(_status(dias).take(2), [_i, _p]);
    });

    test('plano vazio: todos incompletos', () {
      final dias = planejamentoSemanal(
        hoje: _hoje(quinta, plano: const []),
        anteriores: [_registro(1, DateTime(2026, 10, 19))],
      );
      expect(_status(dias), List.filled(7, _i));
    });

    test('semana entre meses e domingo como hoje', () {
      final domingo = DateTime(2026, 11, 1);
      expect(inicioDaSemana(domingo), DateTime(2026, 10, 26));
      final dias = planejamentoSemanal(
        hoje: _hoje(domingo, feitas: {1, 2}),
        anteriores: [_registro(1, DateTime(2026, 10, 31), item: 1)],
      );
      expect(_status(dias), [_i, _i, _i, _i, _i, _p, _c]);
    });
  });
}
