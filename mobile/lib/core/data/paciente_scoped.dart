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
