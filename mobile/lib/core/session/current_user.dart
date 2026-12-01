import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/domain/auth_state.dart';
import '../../features/auth/state/auth_providers.dart';

/// Tipo de perfil escolhido no cadastro (PROJECT_SPEC.md, seção 12 —
/// `User.tipo`), na ordem do protótipo (`SignupScreen.tsx`). Os nomes são os
/// valores de `user_type` da API.
enum TipoUsuario { profissional, familiar, responsavel }

/// Conta do usuário logado (PROJECT_SPEC.md, seção 12 — `User`): quem usa o
/// app (cuidador ou familiar). Os dados de saúde pertencem às pessoas
/// cuidadas vinculadas a esta conta, não a ela.
class CurrentUser {
  const CurrentUser({
    required this.id,
    required this.name,
    required this.email,
    required this.tipo,
    this.phone = '',
    this.notificationCount = 0,
  });

  /// A conta de `GET /auth/me/`. `user_type` vazio (ex.: conta criada pelo
  /// admin) vira [TipoUsuario.familiar], só como padrão de exibição.
  factory CurrentUser.fromJson(Map<String, dynamic> json) => CurrentUser(
    id: json['id'] as String,
    name: json['full_name'] as String? ?? '',
    email: json['email'] as String? ?? '',
    phone: json['phone'] as String? ?? '',
    tipo:
        TipoUsuario.values.asNameMap()[json['user_type']] ??
        TipoUsuario.familiar,
  );

  /// Sem sessão. Nunca aparece nas telas privadas (o roteador leva ao
  /// login); serve de valor neutro para os providers.
  static const signedOut = CurrentUser(
    id: '',
    name: '',
    email: '',
    tipo: TipoUsuario.familiar,
  );

  final String id;
  final String name;
  final String email;
  final TipoUsuario tipo;

  /// Só dígitos (DDD + número); vazio se não informado.
  final String phone;

  /// Ainda não há notificações na API: sempre 0 (sino sem indicador).
  final int notificationCount;
}

/// Usuário logado (da sessão real; [CurrentUser.signedOut] sem sessão).
final currentUserProvider = Provider<CurrentUser>((ref) {
  final state = ref.watch(authControllerProvider);
  return state is Authenticated ? state.user : CurrentUser.signedOut;
});

/// Id da conta logada (`null` sem sessão). Os dados guardados em memória
/// (pessoas cuidadas e as features ainda não ligadas à API) dependem dele:
/// trocar de conta descarta tudo o que era da conta anterior.
final sessionAccountIdProvider = Provider<String?>((ref) {
  final state = ref.watch(authControllerProvider);
  return state is Authenticated ? state.user.id : null;
});

/// Data de hoje (sem horário), sobrescrevível em testes.
final currentDateProvider = Provider<DateTime>((ref) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
});

/// Relógio do app (data e hora atuais), sobrescrevível em testes.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);
