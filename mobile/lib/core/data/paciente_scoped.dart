import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../session/current_user.dart';

/// Repositórios de uma feature separados por pessoa cuidada: cada pessoa
/// tem o seu (criado na primeira vez em que é pedido) e os dados nunca se
/// misturam.
///
/// Equivale às rotas por pessoa da futura API Django (ex.:
/// `/pessoas-cuidadas/{id}/consultas/`): a implementação HTTP receberá o id
/// da mesma forma.
class PacienteScoped<R> {
  PacienteScoped(this._create);

  final R Function(String pacienteId) _create;
  final _byPaciente = <String, R>{};

  /// O repositório da pessoa [pacienteId].
  R of(String pacienteId) =>
      _byPaciente.putIfAbsent(pacienteId, () => _create(pacienteId));
}

/// Um [PacienteScoped] da conta logada: trocar de conta (logout e login de
/// outra) cria um armazenamento novo, e os dados em memória da conta
/// anterior deixam de existir para o app.
PacienteScoped<R> accountScopedStore<R>(
  Ref ref,
  R Function(String pacienteId) create,
) {
  ref.watch(sessionAccountIdProvider);
  return PacienteScoped(create);
}
