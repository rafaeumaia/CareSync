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
