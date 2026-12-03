import 'alimentacao_hoje.dart';
import 'refeicao.dart';

/// Situação de um dia no "Planejamento Semanal".
enum StatusDiaPlanejamento { completo, parcial, incompleto }

/// Um dia do "Planejamento Semanal" (`weeklyCalendar` do protótipo).
class DiaPlanejamento {
  const DiaPlanejamento({required this.label, required this.status});

  /// Abreviação do dia da semana (ex.: "Seg").
  final String label;
  final StatusDiaPlanejamento status;
}

const _labels = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];

/// Segunda-feira da semana de [day].
DateTime inicioDaSemana(DateTime day) =>
    DateTime(day.year, day.month, day.day - (day.weekday - 1));

/// Os 7 dias (segunda a domingo) da semana de hoje, calculados só com dados
/// reais, contando as refeições confirmadas do plano ativo atual
/// ([hoje].refeicoes):
/// - hoje: as refeições de hoje (`completed` da API);
/// - dias anteriores da semana: os registros de [anteriores] ligados a um
///   item do plano ativo (cada item conta uma vez por dia);
/// - dias seguintes: ainda sem refeições.
///
/// Todas confirmadas: completo; algumas: parcial; nenhuma (ou plano vazio):
/// incompleto. Refeições avulsas não contam (não fazem parte do plano).
List<DiaPlanejamento> planejamentoSemanal({
  required AlimentacaoHoje hoje,
  required List<RegistroRefeicao> anteriores,
}) {
  final plano = {for (final r in hoje.refeicoes) r.id};
  final today = hoje.date;
  final monday = inicioDaSemana(today);

  StatusDiaPlanejamento status(int confirmadas) {
    if (plano.isEmpty || confirmadas == 0) {
      return StatusDiaPlanejamento.incompleto;
    }
    return confirmadas >= plano.length
        ? StatusDiaPlanejamento.completo
        : StatusDiaPlanejamento.parcial;
  }

  return [
    for (var i = 0; i < 7; i++)
      () {
        final day = DateTime(monday.year, monday.month, monday.day + i);
        final int confirmadas;
        if (day == today) {
          confirmadas = hoje.refeicoes.where((r) => r.completed).length;
        } else if (day.isBefore(today)) {
          confirmadas = {
            for (final r in anteriores)
              if (r.date == day && plano.contains(r.mealPlanItemId))
                r.mealPlanItemId,
          }.length;
        } else {
          confirmadas = 0;
        }
        return DiaPlanejamento(label: _labels[i], status: status(confirmadas));
      }(),
  ];
}
