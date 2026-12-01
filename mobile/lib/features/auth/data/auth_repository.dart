import '../../../core/api/api_exception.dart';
import '../../../core/session/current_user.dart';
import '../../../core/storage/token_storage.dart';
import '../domain/documento_legal.dart';
import '../domain/signup.dart';
import 'auth_api.dart';

/// Contrato de autenticação e sessão.
abstract interface class AuthRepository {
  /// Entra com e-mail e senha: guarda os tokens e devolve a conta. Lança
  /// [ApiException] (ex.: [UnauthorizedException] com a mensagem da API
  /// para credenciais inválidas, [NetworkException]).
  Future<CurrentUser> login({required String email, required String password});

  /// Cadastra a conta (sem entrar: o app leva ao login). Lança
  /// [SignupFailure].
  Future<void> signUp(SignupRequest request);

  /// A conta da sessão atual.
  Future<CurrentUser> getMe();

  /// Ao abrir o app: a conta, se os tokens salvos ainda valem (renovando o
  /// access se preciso), ou `null` (tokens apagados). Sem conexão, lança
  /// [NetworkException]/[TimeoutApiException] e mantém os tokens.
  Future<CurrentUser?> restoreSession();

  /// Encerra a sessão no servidor (blacklist do refresh) e apaga os tokens
  /// do aparelho, mesmo se a chamada falhar.
  Future<void> logout();
}

/// Autenticação pela API Django.
class ApiAuthRepository implements AuthRepository {
  ApiAuthRepository({required this._api, required this._storage});

  final AuthApi _api;
  final TokenStorage _storage;

  @override
  Future<CurrentUser> login({
    required String email,
    required String password,
  }) async {
    final tokens = await _api.login(email: email.trim(), password: password);
    await _storage.saveTokens(tokens);
    try {
      return await _api.me();
    } on Object {
      await _storage.clear(); // sessão pela metade não fica salva
      rethrow;
    }
  }

  @override
  Future<void> signUp(SignupRequest request) async {
    try {
      // O cadastro registra o aceite da versão vigente dos termos.
      final terms = await _api.legalDocument(DocumentoLegal.termosDeUso);
      await _api.register(
        fullName: request.name,
        email: request.email,
        phone: request.phone,
        userType: request.tipo,
        password: request.password,
        termsVersion: terms.version,
      );
    } on NotFoundException {
      throw const SignupFailure(SignupFailureReason.termsUnavailable);
    } on ValidationException catch (error) {
      throw _signupFailure(error);
    } on NetworkException {
      throw const SignupFailure(SignupFailureReason.network);
    } on TimeoutApiException {
      throw const SignupFailure(SignupFailureReason.network);
    } on ApiException {
      throw const SignupFailure(SignupFailureReason.unknown);
    }
  }

  /// Campos da API → campos do formulário.
  static const _formFields = {
    'full_name': 'name',
    'email': 'email',
    'phone': 'phone',
    'password': 'password',
  };

  static SignupFailure _signupFailure(ValidationException error) {
    if (error.fieldErrors.containsKey('email')) {
      return const SignupFailure(SignupFailureReason.emailAlreadyRegistered);
    }
    if (error.fieldErrors.containsKey('terms_version') ||
        error.fieldErrors.containsKey('accepted_terms')) {
      return const SignupFailure(SignupFailureReason.termsUnavailable);
    }
    final fields = <String, String>{
      for (final MapEntry(:key, :value) in error.fieldErrors.entries)
        if (_formFields[key] case final field? when value.isNotEmpty)
          field: value.first,
    };
    return fields.isEmpty
        ? const SignupFailure(SignupFailureReason.unknown)
        : SignupFailure(SignupFailureReason.validation, fieldErrors: fields);
  }

  @override
  Future<CurrentUser> getMe() => _api.me();

  @override
  Future<CurrentUser?> restoreSession() async {
    final access = await _storage.readAccessToken();
    final refresh = await _storage.readRefreshToken();
    if (access == null && refresh == null) return null;
    try {
      // Access expirado: o interceptor renova com o refresh e repete.
      return await _api.me();
    } on UnauthorizedException {
      await _storage.clear();
      return null;
    }
  }

  @override
  Future<void> logout() async {
    try {
      final refresh = await _storage.readRefreshToken();
      if (refresh == null) return;
      try {
        await _api.logout(refresh);
      } on ValidationException {
        // O access expirou e o interceptor renovou a sessão no caminho
        // (rotação): encerra o refresh novo, senão ele continuaria válido.
        final rotated = await _storage.readRefreshToken();
        if (rotated != null && rotated != refresh) await _api.logout(rotated);
      }
    } on ApiException {
      // Sem rede ou sessão já encerrada: a sessão local termina mesmo assim.
    } finally {
      await _storage.clear();
    }
  }
}
