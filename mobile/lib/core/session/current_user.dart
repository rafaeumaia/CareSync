import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Tipo de perfil escolhido no cadastro (PROJECT_SPEC.md, seção 12 —
/// `User.tipo`), na ordem do protótipo (`SignupScreen.tsx`).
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
    required this.notificationCount,
  });

  final String id;
  final String name;
  final String email;
  final TipoUsuario tipo;
  final int notificationCount;
}

/// Usuário logado. Enquanto não há autenticação real (API Django), usa o
/// nome e as notificações do protótipo, passados ao `Header` de cada tela
/// (`userName="Gustavo Werneck"`, `notificationCount={3}`); id, e-mail e
/// tipo são fictícios.
final currentUserProvider = Provider<CurrentUser>(
  (ref) => const CurrentUser(
    id: 'usuario-1',
    name: 'Gustavo Werneck',
    email: 'gustavo.werneck@exemplo.com',
    tipo: TipoUsuario.familiar,
    notificationCount: 3,
  ),
);

/// Data de hoje (sem horário), sobrescrevível em testes.
final currentDateProvider = Provider<DateTime>((ref) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
});

/// Relógio do app (data e hora atuais), sobrescrevível em testes.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);
