import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/router/app_router.dart';
import 'core/storage/active_care_recipient_store.dart';
import 'core/theme/app_scroll_behavior.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_mode_provider.dart';
import 'features/medicacoes/state/medicacoes_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ProviderScope(
      overrides: [
        activeCareRecipientStoreProvider.overrideWithValue(
          await _activeCareRecipientStore(),
        ),
      ],
      child: const CareSyncApp(),
    ),
  );
}

/// A pessoa cuidada ativa fica nas preferências do aparelho, carregadas uma
/// vez aqui. Sem elas, a escolha vale só até fechar o app.
Future<ActiveCareRecipientStore> _activeCareRecipientStore() async {
  try {
    return SharedPreferencesActiveCareRecipientStore(
      await SharedPreferencesWithCache.create(
        cacheOptions: const SharedPreferencesWithCacheOptions(),
      ),
    );
  } on Object catch (error) {
    debugPrint('Preferências indisponíveis (${error.runtimeType}).');
    return InMemoryActiveCareRecipientStore();
  }
}

class CareSyncApp extends ConsumerWidget {
  const CareSyncApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(themeModeProvider);
    // Lembretes de medicação conferidos com a API ao entrar em uma conta,
    // quando as pessoas cuidadas mudam e ao voltar ao primeiro plano.
    ref.watch(medicacaoReminderAutoSyncProvider);
    ref.watch(medicacaoReminderLifecycleSyncProvider);

    return MaterialApp.router(
      title: 'CareSync',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      routerConfig: router,
      // Sem o efeito de esticar o conteúdo nos limites da rolagem.
      scrollBehavior: const AppScrollBehavior(),
      // Seletores de data/horário e textos do sistema em português.
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
    );
  }
}
