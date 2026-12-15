import 'package:flutter/material.dart';

/// Comportamento de rolagem do app inteiro.
///
/// Com Material 3, o Flutter usa no Android o [StretchingOverscrollIndicator],
/// que estica verticalmente cards, textos e ícones ao chegar no topo ou no fim
/// da lista. Aqui o indicador de overscroll é removido: a física de rolagem
/// continua a padrão de cada plataforma (clamping no Android, bouncing no iOS)
/// e o pull-to-refresh ([RefreshIndicator]) segue funcionando, pois depende
/// das notificações de rolagem, não do indicador.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}
