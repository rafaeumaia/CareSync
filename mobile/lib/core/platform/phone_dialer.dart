import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Abre o discador do aparelho com um número (o link `tel:` do protótipo).
/// Substituível nos testes.
abstract interface class PhoneDialer {
  /// Retorna `false` se o aparelho não conseguiu abrir o discador.
  Future<bool> dial(String phoneDigits);
}

/// Implementação com `url_launcher`: abre o discador com o número já
/// digitado (a ligação só começa quando o usuário confirma).
class UrlLauncherPhoneDialer implements PhoneDialer {
  const UrlLauncherPhoneDialer();

  @override
  Future<bool> dial(String phoneDigits) =>
      launchUrl(Uri(scheme: 'tel', path: phoneDigits));
}

final phoneDialerProvider = Provider<PhoneDialer>(
  (ref) => const UrlLauncherPhoneDialer(),
);
