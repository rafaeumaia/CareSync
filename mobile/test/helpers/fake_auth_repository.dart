import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/features/auth/data/auth_repository.dart';
import 'package:caresync/features/auth/domain/signup.dart';

import 'fake_session.dart';

/// [AuthRepository] sem API: cada operação pode ser trocada por teste.
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({this.user = testUser, this.restored});

  /// Conta devolvida por login e `getMe`.
  CurrentUser user;

  /// Conta devolvida por `restoreSession` (`null` = sem sessão salva).
  CurrentUser? restored;

  final logins = <({String email, String password})>[];
  final signUps = <SignupRequest>[];
  var logouts = 0;

  Future<CurrentUser> Function()? onLogin;
  Future<void> Function()? onSignUp;
  Future<CurrentUser?> Function()? onRestore;

  /// Simula o logout no servidor (ex.: lançar uma falha).
  Future<void> Function()? onLogout;

  @override
  Future<CurrentUser> login({
    required String email,
    required String password,
  }) async {
    logins.add((email: email, password: password));
    return onLogin != null ? await onLogin!() : user;
  }

  @override
  Future<void> signUp(SignupRequest request) async {
    signUps.add(request);
    await onSignUp?.call();
  }

  @override
  Future<CurrentUser> getMe() async => user;

  @override
  Future<CurrentUser?> restoreSession() async =>
      onRestore != null ? await onRestore!() : restored;

  @override
  Future<void> logout() async {
    logouts++;
    await onLogout?.call();
  }
}
