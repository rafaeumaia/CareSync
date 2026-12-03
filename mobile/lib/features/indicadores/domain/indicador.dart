import '../../pacientes/domain/paciente.dart' show formatApiDate;

/// Tipos de indicador de saúde do protótipo (`IndicadoresScreen.tsx`), com
/// os mesmos valores da API (`type`).
enum IndicatorType {
  pressure('pressure', 'Pressão Arterial', 'mmHg'),
  glucose('glucose', 'Glicemia', 'mg/dL'),
  temperature('temperature', 'Temperatura', '°C'),
  weight('weight', 'Peso', 'kg');

  const IndicatorType(this.apiValue, this.label, this.unit);

  final String apiValue;
  final String label;
  final String unit;

  /// Tipo vindo da API. Um valor desconhecido é erro de contrato.
  static IndicatorType fromApi(String value) {
    for (final t in values) {
      if (t.apiValue == value) return t;
    }
    throw FormatException('Tipo de indicador desconhecido.', value);
  }
}

/// Uma medição de um indicador, como a API a guarda:
/// - pressão arterial: [systolic] e [diastolic] (sem [value]);
/// - glicemia, temperatura e peso: [value] (sem sistólica/diastólica).
class IndicatorRecord {
  const IndicatorRecord({
    required this.id,
    required this.type,
    required this.measuredAt,
    this.value,
    this.systolic,
    this.diastolic,
  }) : assert(
         type == IndicatorType.pressure
             ? value == null && systolic != null && diastolic != null
             : value != null && systolic == null && diastolic == null,
         'Pressão usa sistólica e diastólica; os demais, valor.',
       );

  /// Formato da API (`HealthIndicatorSerializer`). Lança [FormatException]
  /// se o tipo for desconhecido ou os valores não combinarem com ele.
  factory IndicatorRecord.fromJson(Map<String, dynamic> json) {
    final type = IndicatorType.fromApi(json['type'] as String);
    final measuredAt = DateTime.parse(json['measured_at'] as String).toLocal();
    final value = parseApiDecimal(json['value']);
    final systolic = parseApiDecimal(json['systolic']);
    final diastolic = parseApiDecimal(json['diastolic']);
    final isPressure = type == IndicatorType.pressure;
    final valid = isPressure
        ? value == null && systolic != null && diastolic != null
        : value != null && systolic == null && diastolic == null;
    if (!valid) {
      throw FormatException(
        'Valores da medição não combinam com o tipo.',
        type.apiValue,
      );
    }
    return IndicatorRecord(
      id: json['id'] as int,
      type: type,
      measuredAt: measuredAt,
      value: value,
      systolic: systolic,
      diastolic: diastolic,
    );
  }

  final int id;
  final IndicatorType type;

  /// Momento da medição (`measured_at`), no horário local.
  final DateTime measuredAt;

  /// Glicemia, temperatura ou peso.
  final double? value;

  /// Pressão arterial.
  final double? systolic;
  final double? diastolic;

  /// Valor principal: a sistólica na pressão, o valor nos demais.
  double get mainValue => systolic ?? value!;

  /// Valor para exibição (ex.: "126/80", "36.5").
  String get formattedValue => type == IndicatorType.pressure
      ? '${formatMeasurement(systolic!)}/${formatMeasurement(diastolic!)}'
      : formatMeasurement(value!);
}

/// Número decimal da API (`DecimalField`, enviado como número; aceita
/// também texto numérico). `null` continua `null`; outro formato é erro.
double? parseApiDecimal(Object? json) => switch (json) {
  null => null,
  final num n => n.toDouble(),
  final String s =>
    double.tryParse(s) ?? (throw FormatException('Número inválido.', s)),
  _ => throw FormatException('Número inválido.', '$json'),
};

/// Data e hora para a API: ISO 8601 com o deslocamento do fuso local (ex.:
/// `2026-12-01T08:30:00-03:00`), para o servidor guardar o instante certo.
String formatApiDateTime(DateTime value) {
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  final offset = local.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final minutes = offset.inMinutes.abs();
  return '${formatApiDate(local)}T${two(local.hour)}:${two(local.minute)}:'
      '${two(local.second)}$sign${two(minutes ~/ 60)}:${two(minutes % 60)}';
}

/// Dados de uma medição para cadastrar ou editar, já validados.
class IndicatorRecordDraft {
  const IndicatorRecordDraft({
    required this.type,
    required this.measuredAt,
    this.value,
    this.systolic,
    this.diastolic,
  });

  final IndicatorType type;
  final DateTime measuredAt;
  final double? value;
  final double? systolic;
  final double? diastolic;

  Map<String, dynamic> _values() => type == IndicatorType.pressure
      ? {'systolic': systolic, 'diastolic': diastolic}
      : {'value': value};

  /// Corpo do cadastro.
  Map<String, dynamic> toJson() => {
    'type': type.apiValue,
    'measured_at': formatApiDateTime(measuredAt),
    ..._values(),
  };

  /// Corpo da edição: só o que mudou em relação a [original] (o tipo nunca
  /// é enviado). Vazio = nada a salvar.
  Map<String, dynamic> patchFrom(IndicatorRecord original) {
    final fields = <String, dynamic>{};
    if (!measuredAt.isAtSameMomentAs(original.measuredAt)) {
      fields['measured_at'] = formatApiDateTime(measuredAt);
    }
    final current = {
      'value': original.value,
      'systolic': original.systolic,
      'diastolic': original.diastolic,
    };
    for (final MapEntry(:key, :value) in _values().entries) {
      if (value != current[key]) fields[key] = value;
    }
    return fields;
  }
}

/// Períodos dos gráficos (e da busca na API).
enum ChartPeriod {
  week(7, '7 dias'),
  month(30, '30 dias'),
  quarter(90, '90 dias');

  const ChartPeriod(this.days, this.label);

  final int days;
  final String label;

  /// Primeiro dia do período que termina em [today] (inclui hoje).
  DateTime start(DateTime today) =>
      DateTime(today.year, today.month, today.day - (days - 1));
}

/// Número com até 2 casas decimais (a precisão da API) e ponto, sem zeros à
/// direita, como os valores do protótipo ("109", "36.5").
String formatMeasurement(double value) {
  var text = value.toStringAsFixed(2);
  if (text.contains('.')) {
    text = text
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }
  return text;
}

/// Ordem cronológica das medições: [IndicatorRecord.measuredAt] e, no
/// mesmo instante, o id (a mesma regra da API, invertida).
int compareByMeasuredAt(IndicatorRecord a, IndicatorRecord b) {
  final byTime = a.measuredAt.compareTo(b.measuredAt);
  return byTime != 0 ? byTime : a.id.compareTo(b.id);
}

/// Medição mais recente de [type] (por `measured_at`), ou `null`.
IndicatorRecord? latestRecord(
  Iterable<IndicatorRecord> records,
  IndicatorType type,
) {
  IndicatorRecord? latest;
  for (final r in records) {
    if (r.type != type) continue;
    if (latest == null || compareByMeasuredAt(r, latest) > 0) latest = r;
  }
  return latest;
}

/// Medições de [type] em ordem cronológica (para os gráficos). [records]
/// já são as do período, como vieram da API.
List<IndicatorRecord> recordsOfType(
  Iterable<IndicatorRecord> records,
  IndicatorType type,
) => [
  for (final r in records)
    if (r.type == type) r,
]..sort(compareByMeasuredAt);
