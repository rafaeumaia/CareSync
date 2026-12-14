import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/features/alimentacao/domain/hidratacao.dart';
import 'package:caresync/features/alimentacao/domain/refeicao.dart';
import 'package:caresync/features/pacientes/domain/paciente.dart';

void main() {
  group('normalizarCondicoes', () {
    test('tira espaços, vazias e repetidas (sem diferenciar caixa)', () {
      expect(
        normalizarCondicoes([
          '  Artrose ',
          '',
          '   ',
          'artrose',
          'Doença  de   Parkinson',
          'DOENÇA DE PARKINSON',
          'Hipertensão',
        ]),
        ['Artrose', 'Doença de Parkinson', 'Hipertensão'],
      );
    });

    test('lista vazia continua vazia', () {
      expect(normalizarCondicoes(const []), isEmpty);
    });
  });

  group('MetaAgua', () {
    test('valida os limites da API', () {
      expect(MetaAgua.validar(''), 'Informe a meta em ml.');
      expect(MetaAgua.validar('abc'), 'Informe a meta em ml.');
      expect(MetaAgua.validar('249'), isNotNull);
      expect(MetaAgua.validar('10001'), isNotNull);
      expect(MetaAgua.validar('250'), isNull);
      expect(MetaAgua.validar(' 10000 '), isNull);
    });

    test('litros com vírgula e sem zeros à direita', () {
      expect(MetaAgua.formatarLitros(2000), '2L');
      expect(MetaAgua.formatarLitros(1500), '1,5L');
      expect(MetaAgua.formatarLitros(1750), '1,75L');
      expect(MetaAgua.formatarMl(2500), '2500ml (2,5L)');
      expect(MetaAgua.formatarMl(800), '800ml');
    });
  });

  group('PacienteUpdate', () {
    test('só envia condições e meta quando informadas', () {
      final base = PacienteUpdate(
        name: 'Maria',
        birthDate: DateTime(1947, 3, 15),
        address: '',
        observations: '',
      );
      expect(base.toJson().containsKey('conditions'), isFalse);
      expect(base.toJson().containsKey('daily_water_goal_ml'), isFalse);

      final full = PacienteUpdate(
        name: 'Maria',
        birthDate: null,
        address: '',
        observations: '',
        conditions: const [],
        dailyWaterGoalMl: 1500,
      );
      expect(full.toJson()['conditions'], isEmpty);
      expect(full.toJson()['daily_water_goal_ml'], 1500);
    });
  });

  group('Hidratacao', () {
    final registros = [
      RegistroAgua(id: 1, amountMl: 500, recordedAt: DateTime(2026, 12, 1, 8)),
      RegistroAgua(id: 3, amountMl: 300, recordedAt: DateTime(2026, 12, 1, 9)),
      RegistroAgua(id: 2, amountMl: 200, recordedAt: DateTime(2026, 12, 1, 9)),
    ];
    final h = Hidratacao.fromRegistros(goalMl: 2000, registros: registros);

    test('último registro: o mais recente (empate: o de maior id)', () {
      expect(h.ultimoRegistro!.id, 3);
      expect(h.registrosRecentesPrimeiro.map((r) => r.id), [3, 2, 1]);
      expect(
        Hidratacao.fromRegistros(
          goalMl: 2000,
          registros: const [],
        ).ultimoRegistro,
        isNull,
      );
    });

    test('trocar a meta recalcula sem mexer nos registros', () {
      final nova = h.withGoal(800);
      expect(nova.consumedMl, 1000);
      expect(nova.remainingMl, 0);
      expect(nova.progressPercent, 100);
      expect(nova.registros, hasLength(3));
    });
  });

  test('RefeicaoAvulsaDraft.patchFrom envia só o que mudou', () {
    final original = RegistroRefeicao(
      id: 9,
      date: DateTime(2026, 12, 1),
      name: 'Ceia',
      time: '21:00',
    );
    expect(
      const RefeicaoAvulsaDraft(
        name: 'Ceia',
        time: '21:00',
      ).patchFrom(original),
      isEmpty,
    );
    expect(
      const RefeicaoAvulsaDraft(
        name: 'Chá',
        description: 'Camomila',
      ).patchFrom(original),
      {'name': 'Chá', 'time': null, 'description': 'Camomila'},
    );
  });
}
