import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/theme/app_theme.dart';
import 'package:caresync/features/indicadores/data/indicadores_repository.dart';
import 'package:caresync/features/indicadores/domain/indicador.dart';
import 'package:caresync/features/indicadores/presentation/indicadores_screen.dart';
import 'package:caresync/features/indicadores/presentation/widgets/indicator_card.dart';
import 'package:caresync/features/indicadores/state/indicadores_providers.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_session.dart';

/// Quinta-feira, 22/10/2026, 10:00. Medições de exemplo da Maria (ids):
/// pressão 1–7 (7 = hoje, 126/80), glicemia 8–14 (14 = hoje, 109),
/// temperatura 15 (36.5) e peso 16 (72.5). José: pressão 101–104 e peso 105.
final _today = DateTime(2026, 10, 22);
final _now = DateTime(2026, 10, 22, 10);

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
        clockProvider.overrideWithValue(() => _now),
        if (!scoped)
          indicadoresRepositoryProvider.overrideWithValue(
            InMemoryIndicadoresRepository(today: _today),
          ),
      ],
      child: MaterialApp.router(
        theme: theme ?? AppTheme.light,
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: GoRouter(
          initialLocation: RoutePaths.indicadores,
          routes: [
            GoRoute(
              path: RoutePaths.indicadores,
              builder: (context, state) =>
                  const Scaffold(body: IndicadoresScreen()),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(IndicadoresScreen)),
  );
}

/// Os diálogos do design system são widgets privados.
Finder _byTypeName(String name) =>
    find.byWidgetPredicate((w) => w.runtimeType.toString() == name);

/// O diálogo aberto por último (a edição fica sobre a lista de registros).
Finder _topDialog() => _byTypeName('_AppDialog').last;

Finder _inTopDialog(Finder finder) =>
    find.descendant(of: _topDialog(), matching: finder);

Future<void> _waitToasts(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

String? _cardValue(WidgetTester tester, IndicatorType type) => tester
    .widget<IndicatorCard>(
      find.byWidgetPredicate((w) => w is IndicatorCard && w.type == type),
    )
    .latest
    ?.formattedValue;

List<List<double>> _chartYs(WidgetTester tester, IndicatorType type) => [
  for (final bar
      in tester
          .widget<LineChart>(
            find.descendant(
              of: find.byKey(ValueKey('grafico-${type.name}')),
              matching: find.byType(LineChart),
            ),
          )
          .data
          .lineBarsData)
    [for (final s in bar.spots) s.y],
];

Future<void> _openRecords(WidgetTester tester, IndicatorType type) async {
  // O rótulo do card também inclui o nome, o valor e a unidade.
  await tester.tap(
    find.bySemanticsLabel(RegExp('^Ver registros de ${type.label}')),
  );
  await tester.pumpAndSettle();
}

Future<void> _openEdit(WidgetTester tester, int id) async {
  await tester.tap(find.byKey(ValueKey('editar-indicador-$id')));
  await tester.pumpAndSettle();
}

Finder _field(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(TextField),
);

String _fieldText(WidgetTester tester, String key) =>
    tester.widget<TextField>(_field(key)).controller!.text;

Future<void> _save(WidgetTester tester) async {
  final button = _inTopDialog(find.text('Salvar Alterações'));
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _closeTopDialog(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Fechar').last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Tocar no card abre os registros do indicador', (tester) async {
    await _pump(tester);
    await _openRecords(tester, IndicatorType.glucose);

    expect(find.text('Registros de Glicemia'), findsOneWidget);
    // Mais recente primeiro: 109 (hoje) ... 110 (6 dias atrás).
    final rows = tester
        .widgetList<Widget>(
          find.byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith(
                  'registro-indicador-',
                ),
          ),
        )
        .map((w) => (w.key! as ValueKey<String>).value)
        .toList();
    expect(rows.first, 'registro-indicador-14');
    expect(rows.last, 'registro-indicador-8');
    expect(find.text('109 mg/dL'), findsOneWidget);
    expect(find.text('22/10/2026 às 08:00'), findsOneWidget);
  });

  testWidgets('Edição abre preenchida e com o tipo fixo', (tester) async {
    await _pump(tester);
    await _openRecords(tester, IndicatorType.pressure);
    await _openEdit(tester, 7);

    expect(find.text('Editar Indicador'), findsOneWidget);
    expect(_fieldText(tester, 'campo-sistolica'), '126');
    expect(_fieldText(tester, 'campo-diastolica'), '80');
    expect(_inTopDialog(find.text('22/10/2026 08:00')), findsOneWidget);
    expect(_inTopDialog(find.text('Salvar Alterações')), findsOneWidget);

    // Só o tipo da medição, sem as outras opções.
    expect(_inTopDialog(_byTypeName('_IndicatorOption')), findsOneWidget);
    expect(
      find.bySemanticsLabel('Tipo: Pressão Arterial (não pode ser alterado)'),
      findsOneWidget,
    );
    expect(_inTopDialog(find.text('Glicemia')), findsNothing);
    // Tocar no tipo não faz nada.
    await tester.tap(find.byKey(const ValueKey('tipo-fixo')));
    await tester.pumpAndSettle();
    expect(_fieldText(tester, 'campo-sistolica'), '126');
  });

  for (final (type, id, keys, newTexts, card, ys) in [
    (
      IndicatorType.pressure,
      7,
      ['campo-sistolica', 'campo-diastolica'],
      ['135', '88'],
      '135/88',
      [135.0, 88.0],
    ),
    (IndicatorType.glucose, 14, ['campo-valor'], ['99'], '99', [99.0]),
    (IndicatorType.temperature, 15, ['campo-valor'], ['37,1'], '37.1', [37.1]),
    (IndicatorType.weight, 16, ['campo-valor'], ['71.8'], '71.8', [71.8]),
  ]) {
    testWidgets('Editar ${type.label} atualiza lista, card e gráfico', (
      tester,
    ) async {
      final container = await _pump(tester);
      await _openRecords(tester, type);
      await _openEdit(tester, id);
      for (var i = 0; i < keys.length; i++) {
        await tester.enterText(_field(keys[i]), newTexts[i]);
      }
      await _save(tester);

      expect(find.text('Editar Indicador'), findsNothing);
      expect(find.text('Medição atualizada com sucesso!'), findsOneWidget);
      // A lista de registros (ainda aberta) já mostra o valor novo.
      expect(find.text('$card ${type.unit}'), findsOneWidget);
      expect(_cardValue(tester, type), card);
      final saved = container
          .read(indicadoresProvider)
          .value!
          .firstWhere((r) => r.id == id);
      expect(saved.type, type);
      expect(saved.recordedAt, DateTime(2026, 10, 22, 8)); // mantida
      expect(saved.value, ys.first);
      expect(saved.diastolic, ys.length > 1 ? ys[1] : null);

      await _closeTopDialog(tester);
      final chart = _chartYs(tester, type);
      for (var i = 0; i < ys.length; i++) {
        expect(chart[i].last, ys[i]);
      }
      await _waitToasts(tester);
    });
  }

  testWidgets('Editar a data e hora reordena a medição', (tester) async {
    final container = await _pump(tester);
    await _openRecords(tester, IndicatorType.temperature);
    await _openEdit(tester, 15);

    await tester.tap(_inTopDialog(find.text('22/10/2026 08:00')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('20'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK')); // horário: mantém 08:00
    await tester.pumpAndSettle();
    expect(_inTopDialog(find.text('20/10/2026 08:00')), findsOneWidget);
    await _save(tester);

    final saved = container
        .read(indicadoresProvider)
        .value!
        .firstWhere((r) => r.id == 15);
    expect(saved.recordedAt, DateTime(2026, 10, 20, 8));
    expect(saved.value, 36.5);
    expect(find.text('20/10/2026 às 08:00'), findsOneWidget);
    await _waitToasts(tester);
  });

  testWidgets('Edição valida como o cadastro e não salva com erro', (
    tester,
  ) async {
    final container = await _pump(tester);
    await _openRecords(tester, IndicatorType.weight);
    await _openEdit(tester, 16);
    await tester.enterText(_field('campo-valor'), 'abc');
    await _save(tester);

    expect(find.text('Digite um número válido.'), findsOneWidget);
    expect(find.text('Editar Indicador'), findsOneWidget);
    expect(
      container
          .read(indicadoresProvider)
          .value!
          .firstWhere((r) => r.id == 16)
          .value,
      72.5,
    );
  });

  testWidgets('Fechar a edição não salva nada', (tester) async {
    final container = await _pump(tester);
    await _openRecords(tester, IndicatorType.glucose);
    await _openEdit(tester, 14);
    await tester.enterText(_field('campo-valor'), '200');

    await _closeTopDialog(tester);

    expect(find.text('Editar Indicador'), findsNothing);
    expect(find.text('Registros de Glicemia'), findsOneWidget);
    expect(find.text('109 mg/dL'), findsOneWidget);
    expect(_cardValue(tester, IndicatorType.glucose), '109');
    expect(
      container
          .read(indicadoresProvider)
          .value!
          .firstWhere((r) => r.id == 14)
          .value,
      109,
    );
    // Reabrir mostra o valor salvo, não o descartado.
    await _openEdit(tester, 14);
    expect(_fieldText(tester, 'campo-valor'), '109');
  });

  testWidgets('Excluir pede confirmação; cancelar mantém a medição', (
    tester,
  ) async {
    final container = await _pump(tester);
    await _openRecords(tester, IndicatorType.glucose);
    await tester.tap(find.byKey(const ValueKey('excluir-indicador-14')));
    await tester.pumpAndSettle();

    expect(find.text('Excluir esta medição?'), findsOneWidget);
    expect(
      find.textContaining('Glicemia: 109 mg/dL, em 22/10/2026 às 08:00'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    expect(find.text('Excluir esta medição?'), findsNothing);
    expect(find.byKey(const ValueKey('registro-indicador-14')), findsOneWidget);
    expect(container.read(indicadoresProvider).value, hasLength(16));
    expect(_cardValue(tester, IndicatorType.glucose), '109');
  });

  testWidgets('Confirmar exclusão remove da lista, do card e do gráfico', (
    tester,
  ) async {
    final container = await _pump(tester);
    await _openRecords(tester, IndicatorType.glucose);
    await tester.tap(find.byKey(const ValueKey('excluir-indicador-14')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir'));
    await tester.pumpAndSettle();

    expect(find.text('Medição excluída com sucesso!'), findsOneWidget);
    expect(find.byKey(const ValueKey('registro-indicador-14')), findsNothing);
    expect(container.read(indicadoresProvider).value, hasLength(15));
    // O card passa a mostrar a medição anterior (107, de ontem).
    expect(_cardValue(tester, IndicatorType.glucose), '107');

    await _closeTopDialog(tester);
    expect(_chartYs(tester, IndicatorType.glucose).single, hasLength(6));
    await _waitToasts(tester);
  });

  testWidgets('Excluir a única medição deixa o card com "--"', (tester) async {
    await _pump(tester);
    await _openRecords(tester, IndicatorType.weight);
    await tester.tap(find.byKey(const ValueKey('excluir-indicador-16')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir'));
    await tester.pumpAndSettle();

    expect(find.text('Nenhuma medição registrada.'), findsOneWidget);
    expect(_cardValue(tester, IndicatorType.weight), isNull);
    await _waitToasts(tester);
  });

  testWidgets('Trocar a pessoa cuidada mantém as medições isoladas', (
    tester,
  ) async {
    final container = await _pump(tester, scoped: true);

    // Maria: corrige a glicemia de hoje.
    await _openRecords(tester, IndicatorType.glucose);
    await _openEdit(tester, 14);
    await tester.enterText(_field('campo-valor'), '101');
    await _save(tester);
    await _closeTopDialog(tester);
    await _waitToasts(tester);
    expect(_cardValue(tester, IndicatorType.glucose), '101');

    // José: não tem glicemia; exclui o peso dele.
    container
        .read(pacienteAtivoIdProvider.notifier)
        .select(PacientesMock.joseId);
    await tester.pumpAndSettle();
    expect(_cardValue(tester, IndicatorType.glucose), isNull);
    expect(_cardValue(tester, IndicatorType.weight), '81');
    await _openRecords(tester, IndicatorType.glucose);
    expect(find.text('Nenhuma medição registrada.'), findsOneWidget);
    await _closeTopDialog(tester);
    await _openRecords(tester, IndicatorType.weight);
    expect(find.byKey(const ValueKey('registro-indicador-16')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('excluir-indicador-105')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir'));
    await tester.pumpAndSettle();
    await _closeTopDialog(tester);
    await _waitToasts(tester);
    expect(_cardValue(tester, IndicatorType.weight), isNull);

    // De volta à Maria: a edição dela continua e o peso dela não foi tocado.
    container
        .read(pacienteAtivoIdProvider.notifier)
        .select(PacientesMock.mariaId);
    await tester.pumpAndSettle();
    expect(_cardValue(tester, IndicatorType.glucose), '101');
    expect(_cardValue(tester, IndicatorType.weight), '72.5');
  });

  testWidgets('Tema escuro e tela pequena: registros e edição sem overflow', (
    tester,
  ) async {
    await _pump(tester, size: const Size(320, 568), theme: AppTheme.dark);
    await _openRecords(tester, IndicatorType.pressure);
    expect(tester.takeException(), isNull);
    await _openEdit(tester, 7);
    expect(tester.takeException(), isNull);
    await _closeTopDialog(tester);
    await tester.tap(find.byKey(const ValueKey('excluir-indicador-7')));
    await tester.pumpAndSettle();
    expect(find.text('Excluir esta medição?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
