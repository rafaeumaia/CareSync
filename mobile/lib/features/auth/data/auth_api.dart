import '../../../core/api/api_client.dart';
import '../../../core/session/current_user.dart';
import '../../../core/storage/token_storage.dart';
import '../domain/documento_legal.dart';

/// Texto legal vigente (`GET /legal/{kind}/`).
class LegalDocumentDto {
  const LegalDocumentDto({required this.version, required this.content});

  final String version;
  final String content;
}

/// Chamadas dos endpoints de autenticação da API, com os campos exatos do
/// backend. Sem regra de sessão (isso é do [AuthRepository]).
class AuthApi {
  const AuthApi(this._client);

  final ApiClient _client;

  /// `POST auth/login/` → `{access, refresh}`.
  Future<AuthTokens> login({
    required String email,
    required String password,
  }) async {
    final body = await _client.post(
      'auth/login/',
      data: {'email': email, 'password': password},
      public: true,
    ) as Map<String, dynamic>;
    return AuthTokens(
      access: body['access'] as String,
      refresh: body['refresh'] as String,
    );
  }

  /// `POST auth/register/`: cria a conta (não devolve tokens; o app segue
  /// para o login).
  Future<void> register({
    required String fullName,
    required String email,
    required String phone,
    required TipoUsuario userType,
    required String password,
    required String termsVersion,
  }) async {
    await _client.post(
      'auth/register/',
      data: {
        'full_name': fullName,
        'email': email,
        'phone': phone,
        'user_type': userType.name,
        'password': password,
        'accepted_terms': true,
        'terms_version': termsVersion,
      },
      public: true,
    );
  }

  /// `GET auth/me/`.
  Future<CurrentUser> me() async => CurrentUser.fromJson(
    await _client.get('auth/me/') as Map<String, dynamic>,
  );

  /// `POST auth/logout/` com o refresh token da sessão (vai para a
  /// blacklist).
  Future<void> logout(String refresh) =>
      _client.post('auth/logout/', data: {'refresh': refresh});

  /// `GET legal/{termos|privacidade}/`.
  Future<LegalDocumentDto> legalDocument(DocumentoLegal documento) async {
    final kind = switch (documento) {
      DocumentoLegal.termosDeUso => 'termos',
      DocumentoLegal.politicaDePrivacidade => 'privacidade',
    };
    final body =
        await _client.get('legal/$kind/', public: true) as Map<String, dynamic>;
    return LegalDocumentDto(
      version: body['version'] as String,
      content: body['content'] as String,
    );
  }
}
