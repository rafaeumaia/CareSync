/// Configuração central da API Django.
///
/// A URL base vem de `--dart-define=API_BASE_URL=...` (ou
/// `--dart-define-from-file`); sem ela, usa o servidor de desenvolvimento
/// visto pelo emulador Android (`10.0.2.2` é o computador). Exemplos:
///
/// ```sh
/// # Emulador Android (padrão)
/// flutter run
/// # Simulador iOS ou desktop
/// flutter run --dart-define=API_BASE_URL=http://localhost:8000/api/v1/
/// # Aparelho físico na mesma rede
/// flutter run --dart-define=API_BASE_URL=http://192.168.0.10:8000/api/v1/
/// # Produção (sempre HTTPS)
/// flutter build apk --dart-define=API_BASE_URL=https://api.caresync.app/api/v1/
/// ```
abstract final class ApiConfig {
  static const baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000/api/v1/',
  );

  static const connectTimeout = Duration(seconds: 10);
  static const sendTimeout = Duration(seconds: 20);

  /// Generoso para respostas maiores (ex.: download de PDF).
  static const receiveTimeout = Duration(seconds: 30);
}
