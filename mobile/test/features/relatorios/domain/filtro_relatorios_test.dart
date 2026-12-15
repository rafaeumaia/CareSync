import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/features/relatorios/domain/filtro_relatorios.dart';
import 'package:caresync/features/relatorios/domain/relatorio.dart';

import '../../../helpers/fake_reports_repository.dart';

const _sp = 'America/Sao_Paulo';
final _hoje = DateTime(2026, 12, 14);

/// Relatório gerado em [generatedAt] (ISO com fuso), cobrindo um período
/// antigo que não deve influenciar nada.
RelatorioGerado _r(int id, String generatedAt) => RelatorioGerado.fromJson(
  reportJson(
    id: id,
    generatedAt: generatedAt,
    periodStart: '2020-01-01',
    periodEnd: '2020-01-31',
  ),
);

List<int> _ids(
  FiltrosRelatorios f,
  List<RelatorioGerado> rs, {
  DateTime? hoje,
}) => [for (final r in f.aplicar(rs, hoje: hoje ?? _hoje, timezone: _sp)) r.id];

void main() {
  final relatorios = [
    _r(1, '2026-12-14T10:00:00-03:00'), // hoje
    _r(2, '2026-12-08T10:00:00-03:00'), // 6 dias atrás (último dos 7)
    _r(3, '2026-12-07T23:59:00-03:00'), // 7 dias atrás (fora dos 7)
    _r(4, '2026-11-15T00:00:00-03:00'), // 29 dias atrás (último dos 30)
    _r(5, '2026-11-14T12:00:00-03:00'), // 30 dias atrás (fora dos 30)
    _r(6, '2025-12-15T08:00:00-03:00'), // primeiro dia dos 12 meses
    _r(7, '2025-12-14T08:00:00-03:00'), // fora dos 12 meses
  ];

  group('Classificação', () {
    test('padrão: mais recentes primeiro, todas as datas', () {
      const f = FiltrosRelatorios();
      expect(f.isPadrao, isTrue);
      expect(f.ordem, OrdemRelatorios.maisRecentes);
      expect(f.periodo, PeriodoRelatorios.todas);
      expect(_ids(f, relatorios.reversed.toList()), [1, 2, 3, 4, 5, 6, 7]);
    });

    test('mais antigos primeiro', () {
      const f = FiltrosRelatorios(ordem: OrdemRelatorios.maisAntigos);
      expect(f.isPadrao, isFalse);
      expect(_ids(f, relatorios), [7, 6, 5, 4, 3, 2, 1]);
    });

    test('usa generated_at, não o período do relatório', () {
      final novoPeriodoAntigo = RelatorioGerado.fromJson(
        reportJson(
          id: 10,
          generatedAt: '2026-12-10T10:00:00-03:00',
          periodStart: '2019-01-01',
          periodEnd: '2019-01-31',
        ),
      );
      final antigoPeriodoNovo = RelatorioGerado.fromJson(
        reportJson(
          id: 11,
          generatedAt: '2026-12-01T10:00:00-03:00',
          periodStart: '2026-11-01',
          periodEnd: '2026-11-30',
        ),
      );
      expect(
        _ids(const FiltrosRelatorios(), [antigoPeriodoNovo, novoPeriodoAntigo]),
        [10, 11],
      );
    });

    test('mesmo instante: desempate pelo id, como o backend', () {
      final a = _r(20, '2026-12-10T10:00:00-03:00');
      final b = _r(21, '2026-12-10T10:00:00-03:00');
      expect(_ids(const FiltrosRelatorios(), [a, b]), [21, 20]);
      expect(
        _ids(const FiltrosRelatorios(ordem: OrdemRelatorios.maisAntigos), [
          b,
          a,
        ]),
        [20, 21],
      );
    });

    test('não altera a lista recebida', () {
      final lista = [...relatorios];
      const FiltrosRelatorios(ordem: OrdemRelatorios.maisAntigos)
          .aplicar(lista, hoje: _hoje, timezone: _sp);
      expect([for (final r in lista) r.id], [1, 2, 3, 4, 5, 6, 7]);
    });
  });

  group('Período (limites inclusivos)', () {
    test('todas as datas', () {
      expect(
        _ids(
          const FiltrosRelatorios(periodo: PeriodoRelatorios.todas),
          relatorios,
        ),
        hasLength(7),
      );
    });

    test('últimos 7 dias: hoje e os 6 anteriores', () {
      expect(
        _ids(
          const FiltrosRelatorios(periodo: PeriodoRelatorios.ultimos7Dias),
          relatorios,
        ),
        [1, 2],
      );
    });

    test('últimos 30 dias', () {
      expect(
        _ids(
          const FiltrosRelatorios(periodo: PeriodoRelatorios.ultimos30Dias),
          relatorios,
        ),
        [1, 2, 3, 4],
      );
    });

    test('últimos 12 meses', () {
      expect(
        _ids(
          const FiltrosRelatorios(periodo: PeriodoRelatorios.ultimos12Meses),
          relatorios,
        ),
        [1, 2, 3, 4, 5, 6],
      );
    });

    test('12 meses a partir de 29/02: começa em 01/03 do ano anterior', () {
      final l = PeriodoRelatorios.ultimos12Meses.limites(DateTime(2028, 2, 29));
      expect(l!.$1, DateTime(2027, 3, 1));
      expect(l.$2, DateTime(2028, 2, 29));
    });

    test('intervalo: início e término inclusivos', () {
      final f = FiltrosRelatorios(
        periodo: PeriodoRelatorios.intervalo(
          DateTime(2026, 11, 15),
          DateTime(2026, 12, 8),
        ),
      );
      expect(_ids(f, relatorios), [2, 3, 4]);
    });

    test('intervalo de um dia só', () {
      final f = FiltrosRelatorios(
        periodo: PeriodoRelatorios.intervalo(
          DateTime(2026, 12, 14, 23, 59),
          DateTime(2026, 12, 14),
        ),
      );
      expect(_ids(f, relatorios), [1]);
      expect(f.periodo.rotulo, '14/12/2026');
    });

    test('dia de geração no fuso da pessoa, não em UTC', () {
      // 01:30 UTC de 15/12 ainda é 14/12 em São Paulo.
      final r = _r(30, '2026-12-15T01:30:00Z');
      expect(diaDeGeracao(r, _sp), DateTime(2026, 12, 14));
      final f = FiltrosRelatorios(
        periodo: PeriodoRelatorios.intervalo(
          DateTime(2026, 12, 14),
          DateTime(2026, 12, 14),
        ),
      );
      expect(_ids(f, [r]), [30]);
    });

    test('combinação: últimos 30 dias, mais antigos primeiro', () {
      expect(
        _ids(
          const FiltrosRelatorios(
            ordem: OrdemRelatorios.maisAntigos,
            periodo: PeriodoRelatorios.ultimos30Dias,
          ),
          relatorios,
        ),
        [4, 3, 2, 1],
      );
    });

    test('"Todas as datas" tira só o período e mantém a ordem', () {
      const f = FiltrosRelatorios(
        ordem: OrdemRelatorios.maisAntigos,
        periodo: PeriodoRelatorios.ultimos7Dias,
      );
      final semPeriodo = f.copyWith(periodo: PeriodoRelatorios.todas);
      expect(semPeriodo.ordem, OrdemRelatorios.maisAntigos);
      expect(_ids(semPeriodo, relatorios), [7, 6, 5, 4, 3, 2, 1]);
    });
  });

  group('Intervalo: validação e rótulo', () {
    test('exige as duas datas', () {
      expect(validarIntervaloRelatorios(null, null, _hoje), isNotNull);
      expect(validarIntervaloRelatorios(_hoje, null, _hoje), isNotNull);
    });

    test('sem datas futuras', () {
      expect(
        validarIntervaloRelatorios(_hoje, DateTime(2026, 12, 15), _hoje),
        'Escolha datas até hoje.',
      );
    });

    test('início posterior ao término', () {
      expect(
        validarIntervaloRelatorios(
          DateTime(2026, 12, 10),
          DateTime(2026, 12, 9),
          _hoje,
        ),
        'A data de início não pode ser posterior à de término.',
      );
      expect(
        () => PeriodoRelatorios.intervalo(
          DateTime(2026, 12, 10),
          DateTime(2026, 12, 9),
        ),
        throwsArgumentError,
      );
    });

    test('válido: até hoje, inclusive', () {
      expect(
        validarIntervaloRelatorios(DateTime(2026, 12, 1), _hoje, _hoje),
        isNull,
      );
    });

    test('rótulos legíveis', () {
      expect(PeriodoRelatorios.ultimos30Dias.rotulo, 'Últimos 30 dias');
      expect(
        PeriodoRelatorios.intervalo(
          DateTime(2026, 12, 1),
          DateTime(2026, 12, 14),
        ).rotulo,
        '01/12 a 14/12/2026',
      );
      final anos = PeriodoRelatorios.intervalo(
        DateTime(2025, 12, 20),
        DateTime(2026, 1, 10),
      );
      expect(anos.rotulo, '20/12/2025 a 10/01/2026');
      expect(anos.descricao, 'de 20/12/2025 a 10/01/2026');
    });

    test('igualdade por valor', () {
      expect(
        PeriodoRelatorios.intervalo(DateTime(2026, 12, 1), _hoje),
        PeriodoRelatorios.intervalo(DateTime(2026, 12, 1, 8), _hoje),
      );
      expect(
        const FiltrosRelatorios(),
        const FiltrosRelatorios(periodo: PeriodoRelatorios.todas),
      );
    });
  });
}
