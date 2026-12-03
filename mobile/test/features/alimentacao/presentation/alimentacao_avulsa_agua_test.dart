import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/theme/app_theme.dart';
import 'package:caresync/core/widgets/app_progress_bar.dart';
import 'package:caresync/features/alimentacao/data/alimentacao_repository.dart';
import 'package:caresync/features/alimentacao/domain/refeicao_avulsa.dart';
import 'package:caresync/features/alimentacao/presentation/alimentacao_screen.dart';
import 'package:caresync/features/alimentacao/presentation/widgets/alimentacao_cards.dart';
import 'package:caresync/features/alimentacao/state/alimentacao_providers.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_session.dart';

final _today = DateTime(2026, 12, 1);

/// [scoped] `true` usa um repositório por pessoa cuidada (troca de pessoa).
Future<ProviderContainer> _pump(
  WidgetTester tester, {
  bool scoped = false,
  Size size = const Size(390, 844),
  ThemeData? theme,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...signedIn(),
        currentDateProvider.overrideWithValue(_today),
        if (!scoped)
          alimentacaoRepositoryProvider.overrideWithValue(
            InMemoryAlimentacaoRepository(),
          ),
      ],
      child: MaterialApp.router(
        theme: theme ?? AppTheme.light,
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: GoRouter(
          initialLocation: RoutePaths.alimentacao,
          routes: [
            GoRoute(
              path: RoutePaths.alimentacao,
              builder: (context, state) => const AlimentacaoScreen(),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(AlimentacaoScreen)),
  );
}

Future<void> _waitToasts(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

double _progress(WidgetTester tester) => tester
    .widget<AppProgressBar>(
      find.byWidgetPredicate(
        (w) => w is AppProgressBar && w.semanticLabel == 'Hidratação',
      ),
    )
    .value;

Future<void> _openAdd(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Adicionar refeição'));
  await tester.pumpAndSettle();
}

Future<void> _fillAndAdd(
  WidgetTester tester, {
  required String name,
  String? description,
  bool pickTime = false,
}) async {
  await tester.enterText(
    find.widgetWithText(TextField, 'Ex: Lanche da tarde'),
    name,
  );
  if (description != null) {
    await tester.enterText(
      find.widgetWithText(TextField, 'O que foi consumido...'),
      description,
    );
  }
  if (pickTime) {
    await tester.tap(find.text('--:--'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.text('Adicionar'));
  await tester.pumpAndSettle();
}

List<RefeicaoAvulsa> _avulsas(ProviderContainer c) =>
    c.read(refeicoesAvulsasProvider).value!;

void main() {
  group('Adicionar Refeição', () {
    testWidgets('Cria o registro e mostra em "Refeições do Dia"', (
      tester,
    ) async {
      final container = await _pump(tester);
      await _openAdd(tester);
      await _fillAndAdd(
        tester,
        name: '  Lanche da tarde ',
        description: 'Banana com aveia',
      );

      final saved = _avulsas(container).single;
      expect(saved.name, 'Lanche da tarde');
      expect(saved.description, 'Banana com aveia');
      expect(saved.date, _today);
      expect(saved.time, '');
      expect(saved.tipo, isNull);

      final item = find.byKey(ValueKey('refeicao-avulsa-${saved.id}'));
      expect(item, findsOneWidget);
      expect(
        find.descendant(of: item, matching: find.text('Lanche da tarde')),
        findsOneWidget,
      );
      // Já feita: estilo de confirmada, sem "Confirmar refeição".
      expect(
        find.descendant(of: item, matching: find.text('Confirmar refeição')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: item,
          matching: find.bySemanticsLabel('Confirmada'),
        ),
        findsOneWidget,
      );
      await _waitToasts(tester);
    });

    testWidgets('Com horário, o horário aparece no item', (tester) async {
      final container = await _pump(tester);
      await _openAdd(tester);
      await _fillAndAdd(tester, name: 'Ceia', pickTime: true);
      final saved = _avulsas(container).single;
      expect(saved.time, matches(RegExp(r'^\d{2}:\d{2}$')));
      expect(
        find.descendant(
          of: find.byKey(ValueKey('refeicao-avulsa-${saved.id}')),
          matching: find.text(saved.time),
        ),
        findsOneWidget,
      );
      await _waitToasts(tester);
    });

    testWidgets('Sem nome mostra erro e não registra', (tester) async {
      final container = await _pump(tester);
      await _openAdd(tester);
      await _fillAndAdd(tester, name: '   ');

      expect(find.text('Informe o nome da refeição.'), findsOneWidget);
      expect(find.text('Adicionar Refeição'), findsOneWidget);
      expect(_avulsas(container), isEmpty);

      // Digitar limpa o erro.
      await tester.enterText(
        find.widgetWithText(TextField, 'Ex: Lanche da tarde'),
        'C',
      );
      await tester.pump();
      expect(find.text('Informe o nome da refeição.'), findsNothing);
    });

    testWidgets('Fechar sem adicionar não registra nada', (tester) async {
      final container = await _pump(tester);
      await _openAdd(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Ex: Lanche da tarde'),
        'Ceia',
      );
      await tester.tap(find.bySemanticsLabel('Fechar'));
      await tester.pumpAndSettle();

      expect(find.text('Adicionar Refeição'), findsNothing);
      expect(_avulsas(container), isEmpty);
      expect(find.byType(RefeicaoItem), findsNWidgets(4));
      expect(find.text('Refeição adicionada!'), findsNothing);
    });

    testWidgets('Várias refeições ficam na ordem em que foram adicionadas', (
      tester,
    ) async {
      final container = await _pump(tester);
      for (final name in ['Ceia', 'Lanche extra']) {
        await _openAdd(tester);
        await _fillAndAdd(tester, name: name);
        await _waitToasts(tester);
      }
      expect(_avulsas(container).map((r) => r.name), ['Ceia', 'Lanche extra']);
      expect(find.byType(RefeicaoItem), findsNWidgets(6));
    });
  });

  group('Água: registros e Desfazer', () {
    testWidgets('Cada toque cria um registro e soma no total', (tester) async {
      final container = await _pump(tester);
      final before = container.read(hidratacaoProvider).value!.registros;
      expect(before.map((r) => r.amountMl), [500, 400, 300]); // 1200 ml

      await _tapVisible(tester, find.text('+200ml'));
      final after = container.read(hidratacaoProvider).value!;
      expect(after.registros, hasLength(4));
      expect(after.registros.last.amountMl, 200);
      expect(find.text('1400ml / 2000ml'), findsOneWidget);
      expect(find.text('Desfazer'), findsOneWidget);
      await _waitToasts(tester);
    });

    testWidgets('Desfazer remove só aquele registro e restaura o progresso', (
      tester,
    ) async {
      final container = await _pump(tester);
      await _tapVisible(tester, find.text('+200ml'));
      await _waitToasts(tester);
      await _tapVisible(tester, find.text('+300ml'));
      expect(find.text('1700ml / 2000ml'), findsOneWidget);
      expect(_progress(tester), closeTo(0.85, 1e-9));

      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();

      // Só o +300 sai; o +200 anterior e os iniciais continuam.
      final registros = container.read(hidratacaoProvider).value!.registros;
      expect(registros.map((r) => r.amountMl), [500, 400, 300, 200]);
      expect(find.text('1400ml / 2000ml'), findsOneWidget);
      expect(find.text('70%'), findsOneWidget);
      expect(_progress(tester), closeTo(0.7, 1e-9));
      // O toast fecha ao desfazer.
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Desfazer'), findsNothing);
      await _waitToasts(tester);
    });

    testWidgets('Desfazer depois de passar da meta volta ao total anterior', (
      tester,
    ) async {
      final container = await _pump(tester);
      await _tapVisible(tester, find.text('+500ml'));
      await _waitToasts(tester);
      expect(find.text('1700ml / 2000ml'), findsOneWidget);

      await _tapVisible(tester, find.text('+500ml'));
      expect(find.text('2000ml / 2000ml'), findsOneWidget); // travado na meta
      expect(
        container
            .read(hidratacaoProvider)
            .value!
            .registros
            .fold(0, (s, r) => s + r.amountMl),
        2200,
      );

      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();
      expect(find.text('1700ml / 2000ml'), findsOneWidget);
      expect(find.text('85%'), findsOneWidget);
      await _waitToasts(tester);
    });

    testWidgets('Sem tocar em Desfazer, o registro continua', (tester) async {
      final container = await _pump(tester);
      await _tapVisible(tester, find.text('+300ml'));
      await _waitToasts(tester);

      expect(find.text('Desfazer'), findsNothing);
      expect(find.text('1500ml / 2000ml'), findsOneWidget);
      expect(container.read(hidratacaoProvider).value!.registros, hasLength(4));
    });

    testWidgets('Registros iguais seguidos são independentes', (tester) async {
      final container = await _pump(tester);
      await _tapVisible(tester, find.text('+200ml'));
      await _waitToasts(tester);
      await _tapVisible(tester, find.text('+200ml'));
      final ids = [
        for (final r in container.read(hidratacaoProvider).value!.registros)
          r.id,
      ];
      expect(ids.toSet(), hasLength(ids.length)); // ids distintos

      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();
      final remaining = container.read(hidratacaoProvider).value!.registros;
      expect(remaining.map((r) => r.id), ids.sublist(0, ids.length - 1));
      expect(find.text('1400ml / 2000ml'), findsOneWidget);
      await _waitToasts(tester);
    });
  });

  testWidgets('Maria e José: refeições e água não se misturam', (tester) async {
    final container = await _pump(tester, scoped: true);

    // Maria: uma refeição avulsa e +200 ml.
    await _openAdd(tester);
    await _fillAndAdd(tester, name: 'Ceia da Maria');
    await _waitToasts(tester);
    await _tapVisible(tester, find.text('+200ml'));
    await _waitToasts(tester);
    expect(find.text('1400ml / 2000ml'), findsOneWidget);

    // José: nada da Maria; registra +300 e desfaz.
    container
        .read(pacienteAtivoIdProvider.notifier)
        .select(PacientesMock.joseId);
    await tester.pumpAndSettle();
    expect(find.text('Ceia da Maria'), findsNothing);
    expect(_avulsas(container), isEmpty);
    expect(find.text('600ml / 2000ml'), findsOneWidget);
    await _tapVisible(tester, find.text('+300ml'));
    expect(find.text('900ml / 2000ml'), findsOneWidget);
    await tester.tap(find.text('Desfazer'));
    await tester.pumpAndSettle();
    expect(find.text('600ml / 2000ml'), findsOneWidget);
    await _waitToasts(tester);

    // De volta à Maria: tudo dela continua.
    container
        .read(pacienteAtivoIdProvider.notifier)
        .select(PacientesMock.mariaId);
    await tester.pumpAndSettle();
    expect(find.text('Ceia da Maria'), findsOneWidget);
    expect(find.text('1400ml / 2000ml'), findsOneWidget);
  });

  testWidgets('Desfazer depois de trocar de pessoa apaga na pessoa certa', (
    tester,
  ) async {
    final container = await _pump(tester, scoped: true);
    await _tapVisible(tester, find.text('+500ml')); // Maria: 1700
    // Troca para o José com o toast da Maria ainda na tela.
    container
        .read(pacienteAtivoIdProvider.notifier)
        .select(PacientesMock.joseId);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Desfazer'));
    await tester.pumpAndSettle();

    // O José não perde nada; o registro desfeito era da Maria.
    expect(find.text('600ml / 2000ml'), findsOneWidget);
    container
        .read(pacienteAtivoIdProvider.notifier)
        .select(PacientesMock.mariaId);
    await tester.pumpAndSettle();
    expect(find.text('1200ml / 2000ml'), findsOneWidget);
    await _waitToasts(tester);
  });

  testWidgets(
    'Tema escuro e tela pequena: refeição avulsa e toast sem overflow',
    (tester) async {
      await _pump(tester, size: const Size(320, 568), theme: AppTheme.dark);
      await _openAdd(tester);
      expect(tester.takeException(), isNull);
      await _fillAndAdd(
        tester,
        name: 'Lanche com um nome bem comprido para a tela pequena',
        description: 'Descrição também longa para testar a quebra de linha',
      );
      await _tapVisible(tester, find.text('+200ml'));
      expect(find.text('Desfazer'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _waitToasts(tester);
    },
  );
}
