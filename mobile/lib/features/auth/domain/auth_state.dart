import '../../../core/session/current_user.dart';

/// Estado da sessão, que o roteador observa.
sealed class AuthState {
  const AuthState();
}

/// Ao abrir o app: conferindo os tokens salvos (fica na Splash).
final class AuthRestoring extends AuthState {
  const AuthRestoring();
}

final class Unauthenticated extends AuthState {
  const Unauthenticated();
}

final class Authenticated extends AuthState {
  const Authenticated(this.user);

  final CurrentUser user;
}
