import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/state/auth_providers.dart';
import '../storage/token_storage.dart';
import 'api_client.dart';

/// Armazenamento dos tokens (seguro do aparelho; em memória nos testes).
final tokenStorageProvider = Provider<TokenStorage>(
  (ref) => SecureTokenStorage(),
);

/// O cliente HTTP único da API. Quando a sessão expira (refresh recusado),
/// avisa a sessão, e o roteador leva ao login.
final apiClientProvider = Provider<ApiClient>(
  (ref) => ApiClient(
    tokenStorage: ref.watch(tokenStorageProvider),
    // Mesma limpeza local do logout (lembretes, pessoa ativa), sem rede.
    onSessionExpired: () =>
        unawaited(ref.read(authControllerProvider.notifier).sessionExpired()),
  ),
);
