import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:caresync/core/notifications/local_notification_gateway.dart';
import 'package:caresync/core/pdf/pdf_file_exporter.dart';
import 'package:caresync/core/pdf/pdf_preview_screen.dart';
import 'package:caresync/core/router/app_router.dart';
import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/theme/app_colors.dart';
import 'package:caresync/core/theme/app_theme.dart';
import 'package:caresync/core/widgets/app_badge.dart';
import 'package:caresync/core/widgets/app_button.dart';
import 'package:caresync/core/widgets/app_checkbox.dart';
import 'package:caresync/core/widgets/app_segmented_tabs.dart';
import 'package:caresync/core/widgets/bottom_nav_shell.dart';
import 'package:caresync/features/relatorios/data/health_report_data_source.dart';
import 'package:caresync/features/relatorios/domain/health_report.dart';
import 'package:caresync/features/relatorios/domain/relatorio.dart';
import 'package:caresync/features/relatorios/presentation/relatorios_screen.dart';
import 'package:caresync/features/relatorios/presentation/widgets/relatorio_card.dart';
import 'package:caresync/features/relatorios/state/relatorios_providers.dart';
import 'package:caresync/main.dart';

import '../../../helpers/fake_notification_gateway.dart';
import '../../../helpers/fake_pdf.dart';

import '../../../helpers/fake_session.dart';

final _today = DateTime(2026, 11, 10);
final _now = DateTime(2026, 11, 10, 14, 5);

class _FailingDataSource implements HealthReportDataSource {
  @override
  Future<HealthReportData> load(HealthReportRequest request) async =>
      throw Exception('falha');
}

Future<(FakePdfExporter, ProviderContainer)> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  ThemeData? theme,
  bool failingDataSource = false,
}) async {
  final exporter = FakePdfExporter();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...signedIn(),
        pdfFileExporterProvider.overrideWithValue(exporter),
        pdfPageViewBuilderProvider.overrideWithValue(fakePdfPageView),
        clockProvider.overrideWithValue(() => _now),
        currentDateProvider.overrideWithValue(_today),
        if (failingDataSource)
          healthReportDataSourceProvider.overrideWithValue(
            _FailingDataSource(),
          ),
      ],
      child: MaterialApp.router(
        theme: theme ?? AppTheme.light,
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: GoRouter(
          initialLocation: RoutePaths.relatorios,
          routes: [
            GoRoute(
              path: RoutePaths.relatorios,
              builder: (context, state) => const RelatoriosScreen(),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(
    tester.element(find.byType(RelatoriosScreen)),
  );
  return (exporter, container);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder get _gerar => find.widgetWithText(AppButton, 'Gerar');

AppButton _gerarButton(WidgetTester tester) => tester.widget<AppButton>(_gerar);

Future<void> _openDialog(WidgetTester tester) async {
  final empty = find.text('Gerar primeiro relatório');
  await _tap(
    tester,
    empty.evaluate().isNotEmpty ? empty : find.text('Gerar relatório'),
  );
  expect(find.text('Conteúdo'), findsOneWidget);
}

Finder _checkbox(SecaoRelatorio secao) =>
    find.widgetWithText(AppCheckbox, secao.label);

/// Deixa marcadas só as [secoes].
Future<void> _onlySections(
  WidgetTester tester,
  Set<SecaoRelatorio> secoes,
) async {
  for (final secao in SecaoRelatorio.values) {
    final checked = tester.widget<AppCheckbox>(_checkbox(secao)).value;
    if (checked != secoes.contains(secao)) await _tap(tester, _checkbox(secao));
  }
}

/// Escolhe [day] no seletor de [label], [monthsAhead] meses à frente do
/// mês mostrado.
Future<void> _pickDate(
  WidgetTester tester,
  String label,
  int day, {
  int monthsAhead = 0,
}) async {
  await _tap(tester, find.bySemanticsLabel(label).last);
  final l10n = MaterialLocalizations.of(
    tester.element(find.byType(DatePickerDialog)),
  );
  for (var i = 0; i < monthsAhead; i++) {
    await tester.tap(find.byTooltip(l10n.nextMonthTooltip));
    await tester.pumpAndSettle();
  }
  await tester.tap(
    find.descendant(
      of: find.byType(DatePickerDialog),
      matching: find.text('$day'),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(l10n.okButtonLabel));
  await tester.pumpAndSettle();
}

Future<void> _closePreview(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Voltar'));
  await tester.pumpAndSettle();
  expect(find.byType(PdfPreviewScreen), findsNothing);
}

/// Gera pelo diálogo com as [secoes] (período padrão: últimos 30 dias) e
/// fecha a pré-visualização.
Future<void> _generate(WidgetTester tester, Set<SecaoRelatorio> secoes) async {
  await _openDialog(tester);
  await _onlySections(tester, secoes);
  await tapAndGenerate(tester, _gerar);
  expect(find.byType(PdfPreviewScreen), findsOneWidget);
  await _closePreview(tester);
}

List<int> _cardIds(WidgetTester tester) => [
  for (final card in tester.widgetList<RelatorioCard>(
    find.byType(RelatorioCard),
  ))
    card.relatorio.id,
];

Finder _inCard(int id, Finder finder) => find.descendant(
  of: find.byKey(ValueKey('relatorio-$id')),
  matching: finder,
);

void main() {
  testWidgets('Estado vazio: sem relatórios, com "Gerar primeiro relatório"', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.text('Nenhum relatório gerado ainda'), findsOneWidget);
    expect(find.text('Gerar primeiro relatório'), findsOneWidget);
    // Os exemplos do protótipo não aparecem como se fossem arquivos.
    expect(find.byType(RelatorioCard), findsNothing);
    expect(find.text('Relatório Completo de Saúde'), findsNothing);
    expect(find.text('Gerar relatório'), findsNothing);
    expect(find.text('Todos'), findsNothing);

    await _openDialog(tester);
    expect(find.text('Gerar relatório'), findsOneWidget); // título
  });

  testWidgets('Diálogo: período padrão, todas as seções e "Gerar" ativo', (
    tester,
  ) async {
    await _pump(tester);
    await _openDialog(tester);

    for (final text in [
      'Período',
      'Data inicial',
      '12/10/2026',
      'Data final',
      '10/11/2026',
      'Conteúdo',
      for (final s in SecaoRelatorio.values) s.label,
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    for (final s in SecaoRelatorio.values) {
      expect(tester.widget<AppCheckbox>(_checkbox(s)).value, isTrue);
    }
    expect(_gerarButton(tester).onPressed, isNotNull);
  });

  testWidgets('Sem nenhuma seção, "Gerar" fica desabilitado', (tester) async {
    final (_, container) = await _pump(tester);
    await _openDialog(tester);

    await _onlySections(tester, {});
    expect(_gerarButton(tester).onPressed, isNull);
    expect(find.text('Selecione pelo menos uma seção.'), findsOneWidget);
    await tester.tap(_gerar, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(PdfPreviewScreen), findsNothing);
    expect(container.read(relatoriosProvider).value, isEmpty);

    await _tap(tester, _checkbox(SecaoRelatorio.consultas));
    expect(_gerarButton(tester).onPressed, isNotNull);
    expect(find.text('Selecione pelo menos uma seção.'), findsNothing);
  });

  testWidgets('Período inválido desabilita "Gerar" até ser corrigido', (
    tester,
  ) async {
    await _pump(tester);
    await _openDialog(tester);

    // Início em 15/11, depois do fim (10/11).
    await _pickDate(tester, 'Data inicial', 15, monthsAhead: 1);
    expect(find.text('15/11/2026'), findsOneWidget);
    expect(
      find.text('A data final não pode ser anterior à data inicial.'),
      findsOneWidget,
    );
    expect(_gerarButton(tester).onPressed, isNull);

    await _pickDate(tester, 'Data final', 20);
    expect(find.text('20/11/2026'), findsOneWidget);
    expect(
      find.text('A data final não pode ser anterior à data inicial.'),
      findsNothing,
    );
    expect(_gerarButton(tester).onPressed, isNotNull);
  });

  testWidgets(
    'Gerar só Indicadores: pré-visualiza, salva, compartilha e lista',
    (tester) async {
      final (exporter, container) = await _pump(tester);
      await _openDialog(tester);
      await _onlySections(tester, {SecaoRelatorio.indicadores});

      await tapAndGenerate(tester, _gerar);

      // Diálogo fechado e pré-visualização aberta.
      expect(find.text('Conteúdo'), findsNothing);
      expect(find.byType(PdfPreviewScreen), findsOneWidget);
      expect(find.text('Relatório de Indicadores de Saúde'), findsOneWidget);
      const fileName = 'relatorio-de-indicadores-de-saude-2026-11-10.pdf';
      expect(find.text('Pré-visualização: $fileName'), findsOneWidget);

      final relatorio = container.read(relatoriosProvider).value!.single;
      expect(relatorio.secoes, {SecaoRelatorio.indicadores});
      expect(relatorio.period, ReportPeriod.lastDays(30, _today));

      await _tap(tester, find.byKey(const ValueKey('pdf-preview-save')));
      expect(exporter.saved.single.fileName, fileName);
      expect(isPdf(exporter.saved.single.bytes), isTrue);
      expect(
        find.text('Download concluído: Relatório de Indicadores de Saúde'),
        findsOneWidget,
      );
      await _tap(tester, find.byKey(const ValueKey('pdf-preview-share')));
      expect(exporter.shared.single, same(exporter.saved.single));
      expect(
        find.text('Compartilhando: Relatório de Indicadores de Saúde'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 5));

      await _closePreview(tester);
      expect(find.text('Nenhum relatório gerado ainda'), findsNothing);
      expect(find.text('Gerar relatório'), findsOneWidget);
      expect(_cardIds(tester), [relatorio.id]);
      final id = relatorio.id;
      expect(
        _inCard(id, find.text('Relatório de Indicadores de Saúde')),
        findsOneWidget,
      );
      expect(
        _inCard(id, find.widgetWithText(AppBadge, 'Indicadores de saúde')),
        findsOneWidget,
      );
      expect(_inCard(id, find.byType(AppBadge)), findsOneWidget);
      expect(
        _inCard(id, find.text('Período: 12/10/2026 a 10/11/2026')),
        findsOneWidget,
      );
      expect(
        _inCard(id, find.text('Gerado em 10/11/2026 às 14:05')),
        findsOneWidget,
      );
      expect(
        _inCard(id, find.text(formatFileSize(relatorio.sizeInBytes))),
        findsOneWidget,
      );
    },
  );

  testWidgets('Várias seções, mais recente primeiro e filtros', (tester) async {
    await _pump(tester);

    await _generate(tester, SecaoRelatorio.values.toSet());
    await _generate(tester, {
      SecaoRelatorio.alimentacao,
      SecaoRelatorio.hidratacao,
    });
    await _generate(tester, {
      SecaoRelatorio.consultas,
      SecaoRelatorio.medicacoes,
    });

    expect(_cardIds(tester), [3, 2, 1]);
    expect(
      _inCard(1, find.text('Relatório Completo de Saúde')),
      findsOneWidget,
    );
    expect(_inCard(2, find.text('Relatório de Saúde')), findsOneWidget);
    expect(_inCard(1, find.byType(AppBadge)), findsNWidgets(5));
    expect(_inCard(2, find.byType(AppBadge)), findsNWidgets(2));
    expect(_inCard(3, find.byType(AppBadge)), findsNWidgets(2));

    await _tap(tester, find.text('Saúde'));
    expect(_cardIds(tester), [3, 1]);

    await _tap(
      tester,
      find.descendant(
        of: find.byType(AppSegmentedTabs),
        matching: find.text('Alimentação'),
      ),
    );
    expect(_cardIds(tester), [2, 1]);

    await _tap(tester, find.text('Todos'));
    expect(_cardIds(tester), [3, 2, 1]);
  });

  testWidgets('Card: visualizar, baixar e compartilhar usam o PDF dele', (
    tester,
  ) async {
    final (exporter, container) = await _pump(tester);
    await _generate(tester, {SecaoRelatorio.consultas});
    await _generate(tester, {SecaoRelatorio.hidratacao});
    final notifier = container.read(relatoriosProvider.notifier);
    final pdf1 = (await tester.runAsync(() => notifier.pdfFor(1)))!;

    await _tap(tester, find.byKey(const ValueKey('view-relatorio-1')));
    expect(find.byType(PdfPreviewScreen), findsOneWidget);
    expect(find.text('Pré-visualização: ${pdf1.fileName}'), findsOneWidget);
    await _closePreview(tester);

    // Tocar no card também visualiza.
    await _tap(tester, _inCard(2, find.text('Relatório de Hidratação')));
    expect(find.byType(PdfPreviewScreen), findsOneWidget);
    await _closePreview(tester);

    await _tap(tester, find.byKey(const ValueKey('save-relatorio-1')));
    expect(exporter.saved.single, same(pdf1));
    expect(
      find.text('Download concluído: Relatório de Consultas'),
      findsOneWidget,
    );

    await _tap(tester, find.byKey(const ValueKey('share-relatorio-1')));
    expect(exporter.shared.single, same(pdf1));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // Cancelar não mostra toast; falhas mostram toast de erro.
    exporter.onSave = () async => false;
    await _tap(tester, find.byKey(const ValueKey('save-relatorio-2')));
    expect(find.textContaining('Download concluído'), findsNothing);
    exporter.onShare = () async => throw Exception('sem app');
    await _tap(tester, find.byKey(const ValueKey('share-relatorio-2')));
    expect(
      find.text('Não foi possível compartilhar o relatório. Tente novamente.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('Falha ao gerar: toast de erro e o diálogo continua aberto', (
    tester,
  ) async {
    final (_, container) = await _pump(tester, failingDataSource: true);
    await _openDialog(tester);

    await tapAndGenerate(tester, _gerar);

    expect(
      find.text('Não foi possível gerar o relatório. Tente novamente.'),
      findsOneWidget,
    );
    expect(find.byType(PdfPreviewScreen), findsNothing);
    expect(find.text('Conteúdo'), findsOneWidget);
    expect(_gerarButton(tester).loading, isFalse);
    expect(_gerarButton(tester).onPressed, isNotNull);
    expect(container.read(relatoriosProvider).value, isEmpty);
  });

  for (final (name, theme) in [
    ('claro', AppTheme.light),
    ('escuro', AppTheme.dark),
  ]) {
    testWidgets('Tema $name em tela pequena: sem overflow', (tester) async {
      await _pump(tester, size: const Size(320, 568), theme: theme);
      final colors = theme.extension<CareSyncColors>()!;
      expect(find.text('Nenhum relatório gerado ainda'), findsOneWidget);

      await _generate(tester, SecaoRelatorio.values.toSet());
      final card = tester.widget<AnimatedContainer>(
        find
            .descendant(
              of: find.byType(RelatorioCard),
              matching: find.byType(AnimatedContainer),
            )
            .first,
      );
      expect((card.decoration! as BoxDecoration).color, colors.card);

      await _tap(tester, find.byKey(const ValueKey('view-relatorio-1')));
      expect(find.byType(PdfPreviewScreen), findsOneWidget);
      await _closePreview(tester);
      await _tap(tester, find.text('Saúde'));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('App real: aba Relatórios ativa no BottomNav', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...signedIn(),
          localNotificationGatewayProvider.overrideWithValue(
            FakeNotificationGateway(),
          ),
        ],
        child: const CareSyncApp(),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CareSyncApp)),
    );
    container.read(appRouterProvider).go(RoutePaths.dashboard);
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(AppBottomNav),
        matching: find.text('Relatórios'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(RelatoriosScreen), findsOneWidget);
    expect(find.text('Nenhum relatório gerado ainda'), findsOneWidget);
    expect(
      tester.widget<AppBottomNav>(find.byType(AppBottomNav)).currentIndex,
      3,
    );
  });
}
