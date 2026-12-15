import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/theme/app_scroll_behavior.dart';
import 'package:caresync/core/theme/app_theme.dart';

Widget _app(Widget home, {ScrollBehavior? behavior}) => MaterialApp(
  theme: AppTheme.light,
  scrollBehavior: behavior ?? const AppScrollBehavior(),
  home: Scaffold(body: home),
);

Widget _lista() => ListView.builder(
  key: const Key('lista'),
  itemCount: 40,
  itemBuilder: (_, i) => SizedBox(height: 80, child: Text('Item $i')),
);

void main() {
  testWidgets(
    'Sem indicador de overscroll',
    (tester) async {
      await tester.pumpWidget(_app(_lista()));
      expect(find.byType(StretchingOverscrollIndicator), findsNothing);
      expect(find.byType(GlowingOverscrollIndicator), findsNothing);

      // Puxar além do topo não estica o conteúdo.
      final antes = tester.getSize(find.text('Item 0'));
      final gesto = await tester.startGesture(
        tester.getCenter(find.byKey(const Key('lista'))),
      );
      await gesto.moveBy(const Offset(0, 300));
      await tester.pump();
      expect(tester.getSize(find.text('Item 0')), antes);
      final transformado = find.ancestor(
        of: find.text('Item 0'),
        matching: find.byType(Transform),
      );
      for (final t in tester.widgetList<Transform>(transformado)) {
        expect(t.transform.getMaxScaleOnAxis(), 1.0);
      }
      await gesto.up();
      await tester.pumpAndSettle();

      // A rolagem continua normal até o fim da lista.
      await tester.fling(
        find.byKey(const Key('lista')),
        const Offset(0, -20000),
        5000,
      );
      await tester.pumpAndSettle();
      expect(find.text('Item 39'), findsOneWidget);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('Confirma a causa: o padrão do Material 3 estica no Android', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(_lista(), behavior: const MaterialScrollBehavior()),
    );
    expect(find.byType(StretchingOverscrollIndicator), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Pull-to-refresh continua funcionando', (tester) async {
    var atualizacoes = 0;
    await tester.pumpWidget(
      _app(
        RefreshIndicator(
          onRefresh: () async => atualizacoes++,
          child: _lista(),
        ),
      ),
    );

    await tester.fling(
      find.byKey(const Key('lista')),
      const Offset(0, 300),
      1000,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(atualizacoes, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
