import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/theme/app_colors.dart';
import 'package:caresync/core/theme/app_theme.dart';
import 'package:caresync/core/widgets/app_button.dart';
import 'package:caresync/core/widgets/app_filter_button.dart';
import 'package:caresync/core/widgets/app_bottom_sheet.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';
import 'package:caresync/features/relatorios/domain/health_report.dart';
import 'package:caresync/features/relatorios/domain/relatorio.dart';
import 'package:caresync/features/relatorios/presentation/relatorios_screen.dart';
import 'package:caresync/features/relatorios/presentation/widgets/relatorio_card.dart';
import 'package:caresync/features/relatorios/state/relatorios_providers.dart';

import '../../../helpers/fake_reports_repository.dart';
import '../../../helpers/fake_session.dart';
import '../../../helpers/pacientes_mock.dart';

const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;
final _today = DateTime(2026, 11, 10);
final _now = DateTime(2026, 11, 10, 14, 5);

/// Relatório gerado ao meio-dia (UTC) de [day]: o mesmo dia em qualquer
/// fuso de teste razoável.
RelatorioGerado _report(int id, String day, {bool canDelete = true}) {
  final bytes = fakePdfBytes('r$id');
  return RelatorioGerado.fromJson(
    reportJson(
      id: id,
      generatedAt: '${day}T12:00:00Z',
      fileSize: bytes.length,
      sha256: sha256Of(bytes),
      canDelete: canDelete,
    ),
  );
}

/// Maria: hoje, 5 dias atrás, 21 dias, ~8 meses e mais de 1 ano.
/// José: um relatório de hoje.
FakeReportsRepository _repo() {
  final repo = FakeReportsRepository(clock: () => _now);
  for (final (id, day) in [
    (5, '2025-06-01'),
    (4, '2026-03-01'),
    (3, '2026-10-20'),
    (2, '2026-11-05'),
    (1, '2026-11-10'),
  ]) {
    repo.seed(_maria, _report(id, day), fakePdfBytes('r$id'));
  }
  repo.seed(_jose, _report(9, '2026-11-10'), fakePdfBytes('r9'));
  return repo;
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  FakeReportsRepository repo, {
  ThemeData? theme,
}) async {
  tester.view.physicalSize = const Size(390, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...signedInWith(reports: repo),
        currentDateProvider.overrideWithValue(_today),
        pacienteHojeProvider.overrideWithValue(_today),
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
  return ProviderScope.containerOf(
    tester.element(find.byType(RelatoriosScreen)),
  );
}

const _classificacao = ValueKey('filtro-classificacao');
const _periodo = ValueKey('filtro-periodo');

List<int> _ids(WidgetTester tester) => [
  for (final c in tester.widgetList<RelatorioCard>(find.byType(RelatorioCard)))
    c.relatorio.id,
];

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _key(WidgetTester tester, String key) =>
    _tap(tester, find.byKey(ValueKey(key)));

Future<void> _ordem(WidgetTester tester, String name) async {
  await _tap(tester, find.byKey(_classificacao));
  await _key(tester, 'ordem-$name');
}

Future<void> _periodoFixo(WidgetTester tester, String name) async {
  await _tap(tester, find.byKey(_periodo));
  await _key(tester, 'periodo-$name');
}

/// No seletor de calendário aberto, toca no dia [day] e confirma.
Future<void> _pickDay(WidgetTester tester, int day) async {
  await tester.tap(
    find.descendant(
      of: find.byType(DatePickerDialog),
      matching: find.text('$day'),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

AppButton _aplicar(WidgetTester tester) =>
    tester.widget<AppButton>(find.byKey(const ValueKey('intervalo-aplicar')));

String _label(WidgetTester tester, ValueKey<String> key) =>
    tester.widget<AppFilterButton>(find.byKey(key)).label;

bool _active(WidgetTester tester, ValueKey<String> key) =>
    tester.widget<AppFilterButton>(find.byKey(key)).active;

bool _selected(WidgetTester tester, String key) =>
    tester.widget<AppRadioTile>(find.byKey(ValueKey(key))).selected;

/// Fecha o bottom sheet tocando fora dele.
Future<void> _dismiss(WidgetTester tester) async {
  await tester.tapAt(const Offset(195, 20));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Padrão: mais recentes primeiro e todas as datas', (
    tester,
  ) async {
    final repo = _repo();
    await _pump(tester, repo);
    expect(_ids(tester), [1, 2, 3, 4, 5]);
    expect(_label(tester, _classificacao), 'Mais recentes');
    expect(_label(tester, _periodo), 'Todas as datas');
    expect(_active(tester, _classificacao), isFalse);
    expect(_active(tester, _periodo), isFalse);
    expect(
      find.bySemanticsLabel(RegExp('^Classificação: De mais recentes')),
      findsOneWidget,
    );
    // Uma única busca: a API devolve o histórico inteiro (sem páginas).
    expect(repo.calls, ['list $_maria']);
  });

  testWidgets('Classificar por: sheet, seleção única e as duas ordens', (
    tester,
  ) async {
    await _pump(tester, _repo());
    await _tap(tester, find.byKey(_classificacao));
    expect(find.text('Classificar por'), findsOneWidget);
    expect(find.text('De mais recentes a mais antigos'), findsOneWidget);
    expect(find.text('De mais antigos a mais recentes'), findsOneWidget);
    expect(_selected(tester, 'ordem-maisRecentes'), isTrue);
    expect(_selected(tester, 'ordem-maisAntigos'), isFalse);

    await _key(tester, 'ordem-maisAntigos');
    expect(find.text('Classificar por'), findsNothing); // fechou
    expect(_ids(tester), [5, 4, 3, 2, 1]);
    expect(_label(tester, _classificacao), 'Mais antigos');
    expect(_active(tester, _classificacao), isTrue);

    await _ordem(tester, 'maisRecentes');
    expect(_ids(tester), [1, 2, 3, 4, 5]);
  });

  testWidgets('Fechar o sheet sem escolher não muda nada', (tester) async {
    await _pump(tester, _repo());
    await _tap(tester, find.byKey(_classificacao));
    await _dismiss(tester);
    expect(_ids(tester), [1, 2, 3, 4, 5]);
    await _tap(tester, find.byKey(_periodo));
    expect(find.text('Filtrar por data'), findsOneWidget);
    await _dismiss(tester);
    expect(_label(tester, _periodo), 'Todas as datas');
  });

  testWidgets('Filtrar por data: cada período fixo', (tester) async {
    await _pump(tester, _repo());
    await _tap(tester, find.byKey(_periodo));
    for (final text in [
      'Todas as datas',
      'Últimos 7 dias',
      'Últimos 30 dias',
      'Últimos 12 meses',
      'Intervalo de datas',
    ]) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    expect(_selected(tester, 'periodo-todas'), isTrue);
    await _dismiss(tester);

    await _periodoFixo(tester, 'ultimos7Dias');
    expect(_ids(tester), [1, 2]);
    expect(_label(tester, _periodo), 'Últimos 7 dias');
    expect(_active(tester, _periodo), isTrue);

    await _periodoFixo(tester, 'ultimos30Dias');
    expect(_ids(tester), [1, 2, 3]);

    await _periodoFixo(tester, 'ultimos12Meses');
    expect(_ids(tester), [1, 2, 3, 4]);

    await _periodoFixo(tester, 'todas');
    expect(_ids(tester), [1, 2, 3, 4, 5]);
    expect(_active(tester, _periodo), isFalse);
  });

  testWidgets('Combinados; "Todas as datas" mantém a classificação', (
    tester,
  ) async {
    await _pump(tester, _repo());
    await _ordem(tester, 'maisAntigos');
    await _periodoFixo(tester, 'ultimos30Dias');
    expect(_ids(tester), [3, 2, 1]);
    await _periodoFixo(tester, 'todas');
    expect(_ids(tester), [5, 4, 3, 2, 1]);
    expect(_label(tester, _classificacao), 'Mais antigos');
  });

  testWidgets('Intervalo: segunda etapa, validação e Aplicar', (tester) async {
    await _pump(tester, _repo());
    await _tap(tester, find.byKey(_periodo));
    await _key(tester, 'periodo-intervalo');
    expect(find.text('Data de início'), findsOneWidget);
    expect(find.text('Data de término'), findsOneWidget);
    expect(find.byKey(const ValueKey('sheet-voltar')), findsOneWidget);
    // Sem as datas, "Aplicar" fica desabilitado.
    expect(_aplicar(tester).onPressed, isNull);

    await _key(tester, 'intervalo-inicio');
    // Sem datas futuras no calendário.
    var picker = tester.widget<DatePickerDialog>(find.byType(DatePickerDialog));
    expect(picker.lastDate, _today);
    await _pickDay(tester, 3);
    expect(find.text('03/11/2026'), findsOneWidget);
    expect(_aplicar(tester).onPressed, isNull);

    await _key(tester, 'intervalo-fim');
    picker = tester.widget<DatePickerDialog>(find.byType(DatePickerDialog));
    // O término não pode ser anterior ao início nem futuro.
    expect(picker.firstDate, DateTime(2026, 11, 3));
    expect(picker.lastDate, _today);
    await _pickDay(tester, 8);
    expect(_aplicar(tester).onPressed, isNotNull);

    await _key(tester, 'intervalo-aplicar');
    expect(find.byType(BottomSheet), findsNothing);
    expect(_label(tester, _periodo), '03/11 a 08/11/2026');
    expect(
      find.bySemanticsLabel('Período: de 03/11/2026 a 08/11/2026'),
      findsOneWidget,
    );
    expect(_ids(tester), [2]);

    // Reabrir: "Intervalo de datas" marcado, com o intervalo; a segunda
    // etapa começa com as datas aplicadas.
    await _tap(tester, find.byKey(_periodo));
    expect(_selected(tester, 'periodo-intervalo'), isTrue);
    expect(find.text('03/11 a 08/11/2026'), findsWidgets);
    await _key(tester, 'periodo-intervalo');
    expect(find.text('03/11/2026'), findsOneWidget);
    expect(find.text('08/11/2026'), findsOneWidget);
    expect(_aplicar(tester).onPressed, isNotNull);
  });

  testWidgets('Intervalo: voltar ou fechar preserva a seleção anterior', (
    tester,
  ) async {
    await _pump(tester, _repo());
    await _periodoFixo(tester, 'ultimos7Dias');

    await _tap(tester, find.byKey(_periodo));
    await _key(tester, 'periodo-intervalo');
    await _key(tester, 'intervalo-inicio');
    await _pickDay(tester, 1);
    // Voltar: de novo as opções, sem aplicar nada.
    await _key(tester, 'sheet-voltar');
    expect(find.text('Filtrar por data'), findsOneWidget);
    expect(_selected(tester, 'periodo-ultimos7Dias'), isTrue);
    await _dismiss(tester);
    expect(_label(tester, _periodo), 'Últimos 7 dias');
    expect(_ids(tester), [1, 2]);

    // Cancelar o calendário também não muda nada.
    await _tap(tester, find.byKey(_periodo));
    await _key(tester, 'periodo-intervalo');
    await _key(tester, 'intervalo-inicio');
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('dd/mm/aaaa'), findsNWidgets(2));
    await _dismiss(tester);
    expect(_label(tester, _periodo), 'Últimos 7 dias');
  });

  testWidgets('Sem resultados: aviso próprio e "Limpar filtros"', (
    tester,
  ) async {
    await _pump(tester, _repo());
    await _ordem(tester, 'maisAntigos');
    await _tap(tester, find.byKey(_periodo));
    await _key(tester, 'periodo-intervalo');
    await _key(tester, 'intervalo-inicio');
    await _pickDay(tester, 6);
    await _key(tester, 'intervalo-fim');
    await _pickDay(tester, 8);
    await _key(tester, 'intervalo-aplicar');

    expect(_ids(tester), isEmpty);
    expect(find.text('Nenhum relatório encontrado'), findsOneWidget);
    expect(
      find.text('Não há relatórios gerados no período selecionado.'),
      findsOneWidget,
    );
    // Não é o estado "pessoa sem relatórios".
    expect(find.text('Nenhum relatório gerado ainda'), findsNothing);
    expect(find.text('Gerar relatório'), findsOneWidget);
    expect(find.byKey(_periodo), findsOneWidget);

    await _key(tester, 'limpar-filtros');
    expect(_ids(tester), [1, 2, 3, 4, 5]);
    expect(_label(tester, _classificacao), 'Mais recentes');
    expect(_label(tester, _periodo), 'Todas as datas');
  });

  testWidgets('Gerar com filtros ativos: a lista atualiza e os filtros ficam', (
    tester,
  ) async {
    final repo = _repo();
    final c = await _pump(tester, repo);
    await _ordem(tester, 'maisAntigos');
    await _periodoFixo(tester, 'ultimos7Dias');
    expect(_ids(tester), [2, 1]);

    final novo = await c
        .read(relatoriosProvider.notifier)
        .gerar(
          _maria,
          HealthReportRequest(
            period: ReportPeriod.lastDays(30, _today),
            secoes: {SecaoRelatorio.consultas},
          ),
        );
    await tester.pumpAndSettle();
    // Gerado agora: entra no período e vai para o fim (mais antigos 1º).
    expect(_ids(tester), [2, 1, novo.id]);
    expect(_label(tester, _classificacao), 'Mais antigos');
    expect(_label(tester, _periodo), 'Últimos 7 dias');
  });

  testWidgets('Excluir com filtros ativos: a lista atualiza e os filtros '
      'ficam', (tester) async {
    final repo = _repo();
    await _pump(tester, repo);
    await _ordem(tester, 'maisAntigos');
    await _periodoFixo(tester, 'ultimos30Dias');
    expect(_ids(tester), [3, 2, 1]);

    await _key(tester, 'excluir-relatorio-2');
    await _tap(tester, find.text('Excluir'));
    expect(repo.calls, contains('delete $_maria 2'));
    expect(_ids(tester), [3, 1]);
    expect(_label(tester, _classificacao), 'Mais antigos');
    expect(_label(tester, _periodo), 'Últimos 30 dias');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('Trocar de pessoa: só os relatórios da nova pessoa', (
    tester,
  ) async {
    final repo = _repo();
    final c = await _pump(tester, repo);
    await _periodoFixo(tester, 'ultimos7Dias');
    expect(_ids(tester), [1, 2]);

    c.read(pacienteAtivoIdProvider.notifier).select(_jose);
    await tester.pump();
    // Nada da Maria enquanto a lista do José carrega.
    expect(_ids(tester).where((id) => id != 9), isEmpty);
    await tester.pumpAndSettle();
    expect(_ids(tester), [9]);
    expect(repo.calls, ['list $_maria', 'list $_jose']);
  });

  testWidgets('Histórico grande: o filtro vale para todos os relatórios', (
    tester,
  ) async {
    final repo = FakeReportsRepository(clock: () => _now);
    // 120 relatórios, um a cada 4 dias para trás a partir de hoje.
    for (var i = 119; i >= 0; i--) {
      final day = DateTime(2026, 11, 10 - i * 4);
      final iso =
          '${day.year}-${day.month.toString().padLeft(2, '0')}-'
          '${day.day.toString().padLeft(2, '0')}';
      repo.seed(_maria, _report(1000 + i, iso), fakePdfBytes('r$i'));
    }
    final c = await _pump(tester, repo);
    expect(c.read(relatoriosProvider).requireValue, hasLength(120));
    await _periodoFixo(tester, 'ultimos12Meses');
    // Dias 0, 4, ..., 364: 92 relatórios (o mais antigo, 364 dias atrás,
    // ainda entra).
    final visiveis = tester
        .widgetList<RelatorioCard>(
          find.byType(RelatorioCard, skipOffstage: false),
        )
        .length;
    expect(visiveis, 92);
    await _ordem(tester, 'maisAntigos');
    expect(_ids(tester).first, 1091);
    expect(repo.calls, ['list $_maria']);
  });

  for (final (name, theme) in [
    ('claro', AppTheme.light),
    ('escuro', AppTheme.dark),
  ]) {
    testWidgets('Tema $name: botões e sheets com as cores do tema', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      await _pump(tester, _repo(), theme: theme);
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpAndSettle();
      final colors = theme.extension<CareSyncColors>()!;
      expect(tester.takeException(), isNull);

      await _ordem(tester, 'maisAntigos');
      final text = tester.widget<Text>(
        find.descendant(
          of: find.byKey(_classificacao),
          matching: find.text('Mais antigos'),
        ),
      );
      expect(text.style!.color, colors.primary);

      await _tap(tester, find.byKey(_periodo));
      final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
      expect(sheet.backgroundColor, colors.background);
      await _key(tester, 'periodo-intervalo');
      expect(tester.takeException(), isNull);
      await _dismiss(tester);
      expect(tester.takeException(), isNull);
    });
  }
}
