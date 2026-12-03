import 'hidratacao.dart';
import 'refeicao.dart';

/// Tudo o que a tela de Alimentação mostra para hoje, como a API devolve em
/// `nutrition/today/`. "Hoje" ([date]) é o dia no fuso da pessoa cuidada.
class AlimentacaoHoje {
  const AlimentacaoHoje({
    required this.date,
    required this.refeicoes,
    required this.outrosRegistros,
    required this.hidratacao,
  });

  factory AlimentacaoHoje.fromJson(Map<String, dynamic> json) =>
      AlimentacaoHoje(
        date: parseApiDay(json['date'] as String),
        refeicoes: List.unmodifiable([
          for (final m in json['meals'] as List)
            _refeicao(m as Map<String, dynamic>),
        ]),
        outrosRegistros: List.unmodifiable([
          for (final r in json['other_food_records'] as List)
            RegistroRefeicao.fromJson(r as Map<String, dynamic>),
        ]),
        hidratacao: Hidratacao.fromJson(
          json['hydration'] as Map<String, dynamic>,
        ),
      );

  static Refeicao _refeicao(Map<String, dynamic> json) {
    final record = json['food_record'] as Map<String, dynamic>?;
    final refeicao = Refeicao(
      item: ItemPlanoAlimentar.fromJson(
        json['plan_item'] as Map<String, dynamic>,
      ),
      registro: record == null ? null : RegistroRefeicao.fromJson(record),
    );
    if (refeicao.completed != (json['completed'] as bool)) {
      throw const FormatException('completed não combina com food_record');
    }
    return refeicao;
  }

  final DateTime date;

  /// Refeições planejadas ativas, na ordem do plano.
  final List<Refeicao> refeicoes;

  /// Refeições de hoje fora do plano ativo (avulsas ou de itens
  /// desativados/excluídos).
  final List<RegistroRefeicao> outrosRegistros;
  final Hidratacao hidratacao;

  AlimentacaoHoje copyWith({
    List<Refeicao>? refeicoes,
    List<RegistroRefeicao>? outrosRegistros,
    Hidratacao? hidratacao,
  }) => AlimentacaoHoje(
    date: date,
    refeicoes: refeicoes ?? this.refeicoes,
    outrosRegistros: outrosRegistros ?? this.outrosRegistros,
    hidratacao: hidratacao ?? this.hidratacao,
  );
}
