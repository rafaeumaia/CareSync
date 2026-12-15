import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../core/notifications/time_zones.dart';
import '../../../core/utils/date_formatters.dart';
import 'relatorio.dart';

/// Ordem da lista de relatórios gerados, pela data e hora de geração
/// (`generated_at`), nunca pelo período que o relatório cobre.
enum OrdemRelatorios {
  maisRecentes('De mais recentes a mais antigos', 'Mais recentes'),
  maisAntigos('De mais antigos a mais recentes', 'Mais antigos');

  const OrdemRelatorios(this.label, this.shortLabel);

  /// Texto da opção em "Classificar por".
  final String label;

  /// Texto do botão de filtro.
  final String shortLabel;
}

/// Opções de "Filtrar por data".
enum TipoPeriodoRelatorios {
  todas('Todas as datas'),
  ultimos7Dias('Últimos 7 dias'),
  ultimos30Dias('Últimos 30 dias'),
  ultimos12Meses('Últimos 12 meses'),
  intervalo('Intervalo de datas');

  const TipoPeriodoRelatorios(this.label);

  final String label;
}

/// Filtro de período sobre o dia de geração dos relatórios. Os dias são os
/// da pessoa cuidada (fuso dela), como o "hoje" do resto do app; todos os
/// limites são inclusivos.
@immutable
class PeriodoRelatorios {
  const PeriodoRelatorios._(this.tipo, [this.inicio, this.fim]);

  static const todas = PeriodoRelatorios._(TipoPeriodoRelatorios.todas);
  static const ultimos7Dias = PeriodoRelatorios._(
    TipoPeriodoRelatorios.ultimos7Dias,
  );
  static const ultimos30Dias = PeriodoRelatorios._(
    TipoPeriodoRelatorios.ultimos30Dias,
  );
  static const ultimos12Meses = PeriodoRelatorios._(
    TipoPeriodoRelatorios.ultimos12Meses,
  );

  /// Intervalo de [inicio] a [fim] (só as datas). Use
  /// [validarIntervaloRelatorios] antes: aqui só se exige a ordem.
  factory PeriodoRelatorios.intervalo(DateTime inicio, DateTime fim) {
    final a = _dia(inicio);
    final b = _dia(fim);
    if (a.isAfter(b)) {
      throw ArgumentError('A data de início é posterior à de término.');
    }
    return PeriodoRelatorios._(TipoPeriodoRelatorios.intervalo, a, b);
  }

  /// As opções fixas de "Filtrar por data", na ordem do bottom sheet.
  static const fixos = [todas, ultimos7Dias, ultimos30Dias, ultimos12Meses];

  final TipoPeriodoRelatorios tipo;

  /// Só em [TipoPeriodoRelatorios.intervalo].
  final DateTime? inicio;
  final DateTime? fim;

  bool get isTodas => tipo == TipoPeriodoRelatorios.todas;

  static DateTime _dia(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Primeiro e último dia aceitos, relativos a [hoje]; nulo em "Todas as
  /// datas". "Últimos 7 dias" vai de hoje − 6 até hoje (como o período
  /// padrão da geração); "Últimos 12 meses", do dia seguinte ao mesmo dia
  /// de um ano antes até hoje.
  (DateTime, DateTime)? limites(DateTime hoje) {
    final h = _dia(hoje);
    return switch (tipo) {
      TipoPeriodoRelatorios.todas => null,
      TipoPeriodoRelatorios.ultimos7Dias => (
        DateTime(h.year, h.month, h.day - 6),
        h,
      ),
      TipoPeriodoRelatorios.ultimos30Dias => (
        DateTime(h.year, h.month, h.day - 29),
        h,
      ),
      TipoPeriodoRelatorios.ultimos12Meses => (_umAnoAntes(h), h),
      TipoPeriodoRelatorios.intervalo => (inicio!, fim!),
    };
  }

  static DateTime _umAnoAntes(DateTime h) {
    // 29/02 → 28/02 do ano anterior (sem "transbordar" para março).
    final ano = h.year - 1;
    final ultimoDia = DateTime(ano, h.month + 1, 0).day;
    return DateTime(ano, h.month, math.min(h.day, ultimoDia) + 1);
  }

  /// Se o dia [dia] está no período (relativo a [hoje]).
  bool inclui(DateTime dia, DateTime hoje) {
    final l = limites(hoje);
    if (l == null) return true;
    final d = _dia(dia);
    return !d.isBefore(l.$1) && !d.isAfter(l.$2);
  }

  /// Texto do botão de filtro: o nome da opção ou o intervalo
  /// ("01/12 a 14/12/2026"; com anos diferentes, "20/12/2025 a
  /// 10/01/2026"; um dia só, "14/12/2026").
  String get rotulo {
    if (tipo != TipoPeriodoRelatorios.intervalo) return tipo.label;
    final a = inicio!;
    final b = fim!;
    if (a == b) return formatDdMmYyyy(b);
    if (a.year == b.year) return '${formatDdMm(a)} a ${formatDdMmYyyy(b)}';
    return '${formatDdMmYyyy(a)} a ${formatDdMmYyyy(b)}';
  }

  /// Descrição para leitores de tela ("de 01/12/2026 a 14/12/2026").
  String get descricao => tipo == TipoPeriodoRelatorios.intervalo
      ? 'de ${formatDdMmYyyy(inicio!)} a ${formatDdMmYyyy(fim!)}'
      : tipo.label;

  @override
  bool operator ==(Object other) =>
      other is PeriodoRelatorios &&
      other.tipo == tipo &&
      other.inicio == inicio &&
      other.fim == fim;

  @override
  int get hashCode => Object.hash(tipo, inicio, fim);
}

/// Erro do intervalo personalizado, ou nulo se ele é válido: as duas datas
/// escolhidas, nenhuma depois de [hoje] e o início não posterior ao
/// término.
String? validarIntervaloRelatorios(
  DateTime? inicio,
  DateTime? fim,
  DateTime hoje,
) {
  if (inicio == null || fim == null) return 'Escolha as duas datas.';
  final h = DateTime(hoje.year, hoje.month, hoje.day);
  if (inicio.isAfter(h) || fim.isAfter(h)) {
    return 'Escolha datas até hoje.';
  }
  if (inicio.isAfter(fim)) {
    return 'A data de início não pode ser posterior à de término.';
  }
  return null;
}

/// O dia de geração de [relatorio] no fuso [timezone] da pessoa cuidada
/// (o do aparelho, se o fuso for desconhecido).
DateTime diaDeGeracao(RelatorioGerado relatorio, String? timezone) {
  final g = relatorio.generatedAt;
  return localDayIn(timezone, g) ?? DateTime(g.year, g.month, g.day);
}

/// Classificação e período da lista de relatórios gerados. Não têm relação
/// com o período e as seções escolhidos ao gerar um relatório.
@immutable
class FiltrosRelatorios {
  const FiltrosRelatorios({
    this.ordem = OrdemRelatorios.maisRecentes,
    this.periodo = PeriodoRelatorios.todas,
  });

  final OrdemRelatorios ordem;
  final PeriodoRelatorios periodo;

  /// Sem filtro: mais recentes primeiro e todas as datas.
  bool get isPadrao => ordem == OrdemRelatorios.maisRecentes && periodo.isTodas;

  FiltrosRelatorios copyWith({
    OrdemRelatorios? ordem,
    PeriodoRelatorios? periodo,
  }) => FiltrosRelatorios(
    ordem: ordem ?? this.ordem,
    periodo: periodo ?? this.periodo,
  );

  /// Os relatórios de [relatorios] (a lista completa da pessoa) gerados no
  /// período, na ordem escolhida: por `generated_at` e, no empate, pelo id
  /// (como o backend ordena).
  List<RelatorioGerado> aplicar(
    Iterable<RelatorioGerado> relatorios, {
    required DateTime hoje,
    String? timezone,
  }) {
    final result = [
      for (final r in relatorios)
        if (periodo.inclui(diaDeGeracao(r, timezone), hoje)) r,
    ];
    int crescente(RelatorioGerado a, RelatorioGerado b) {
      final c = a.generatedAt.compareTo(b.generatedAt);
      return c != 0 ? c : a.id.compareTo(b.id);
    }

    result.sort(
      ordem == OrdemRelatorios.maisAntigos
          ? crescente
          : (a, b) => crescente(b, a),
    );
    return result;
  }

  @override
  bool operator ==(Object other) =>
      other is FiltrosRelatorios &&
      other.ordem == ordem &&
      other.periodo == periodo;

  @override
  int get hashCode => Object.hash(ordem, periodo);
}
