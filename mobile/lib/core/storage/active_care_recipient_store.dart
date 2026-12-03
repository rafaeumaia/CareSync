import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Preferência local do aparelho: a última pessoa cuidada escolhida por
/// cada conta. Guarda só o id (UUID), nunca os dados da pessoa; não é
/// segredo, por isso não usa o armazenamento seguro.
///
/// A chave inclui o id da conta, então uma conta nunca herda a escolha de
/// outra no mesmo aparelho. A leitura é síncrona (preferências carregadas
/// ao abrir o app), para a pessoa ativa sair certa de primeira.
abstract interface class ActiveCareRecipientStore {
  String? read(String accountId);
  Future<void> write(String accountId, String careRecipientId);
  Future<void> clear(String accountId);
}

/// Definido em `main()` com as preferências do aparelho já carregadas.
final activeCareRecipientStoreProvider = Provider<ActiveCareRecipientStore>(
  (ref) => throw UnimplementedError(
    'activeCareRecipientStoreProvider precisa ser definido no ProviderScope.',
  ),
);

/// [ActiveCareRecipientStore] em `shared_preferences` (com cache em
/// memória, carregado por [SharedPreferencesWithCache.create]).
class SharedPreferencesActiveCareRecipientStore
    implements ActiveCareRecipientStore {
  const SharedPreferencesActiveCareRecipientStore(this._prefs);

  final SharedPreferencesWithCache _prefs;

  static String _key(String accountId) =>
      'caresync.active_care_recipient.$accountId';

  @override
  String? read(String accountId) => _prefs.getString(_key(accountId));

  @override
  Future<void> write(String accountId, String careRecipientId) =>
      _prefs.setString(_key(accountId), careRecipientId);

  @override
  Future<void> clear(String accountId) => _prefs.remove(_key(accountId));
}

/// [ActiveCareRecipientStore] em memória: testes, ou o aparelho sem
/// preferências disponíveis (a escolha vale só até fechar o app).
class InMemoryActiveCareRecipientStore implements ActiveCareRecipientStore {
  InMemoryActiveCareRecipientStore([Map<String, String>? initial])
    : values = {...?initial};

  final Map<String, String> values;

  @override
  String? read(String accountId) => values[accountId];

  @override
  Future<void> write(String accountId, String careRecipientId) async =>
      values[accountId] = careRecipientId;

  @override
  Future<void> clear(String accountId) async => values.remove(accountId);
}
