import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

var _loaded = false;

/// Carrega a base de fusos IANA do pacote `timezone` (uma vez por execução).
void ensureTimeZoneDatabase() {
  if (_loaded) return;
  tz_data.initializeTimeZones();
  _loaded = true;
}

/// O fuso IANA [name] (ex.: `America/Sao_Paulo`), com as regras de horário
/// de verão da base do pacote `timezone` — nunca um deslocamento fixo.
/// `null` se vazio ou desconhecido.
tz.Location? timeZoneLocation(String? name) {
  if (name == null || name.trim().isEmpty) return null;
  ensureTimeZoneDatabase();
  try {
    return tz.getLocation(name.trim());
  } on tz.LocationNotFoundException {
    return null;
  }
}

/// O dia (só a data, sem horário) do instante [instant] no fuso IANA
/// [timeZone], pelas regras da base `timezone` (horário de verão incluído;
/// nunca um deslocamento fixo). `null` se o fuso for vazio ou desconhecido:
/// quem chama decide o fallback.
DateTime? localDayIn(String? timeZone, DateTime instant) {
  final location = timeZoneLocation(timeZone);
  if (location == null) return null;
  final local = tz.TZDateTime.from(instant, location);
  return DateTime(local.year, local.month, local.day);
}
