import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:caresync/core/api/api_exception.dart';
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
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';
import 'package:caresync/features/relatorios/data/reports_repository.dart';
import 'package:caresync/features/relatorios/domain/health_report.dart';
import 'package:caresync/features/relatorios/domain/relatorio.dart';
import 'package:caresync/features/relatorios/presentation/relatorios_screen.dart';
import 'package:caresync/features/relatorios/presentation/widgets/relatorio_card.dart';
import 'package:caresync/features/relatorios/state/relatorios_providers.dart';
import 'package:caresync/main.dart';

import '../../../helpers/fake_alimentacao_repository.dart';
import '../../../helpers/fake_consulta_repository.dart';
import '../../../helpers/fake_indicadores_repository.dart';
import '../../../helpers/fake_medicacao_repository.dart';
import '../../../helpers/fake_notification_gateway.dart';
import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_pdf.dart';
import '../../../helpers/fake_reports_repository.dart';
import '../../../helpers/fake_session.dart';
import '../../../helpers/pacientes_mock.dart';

const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;
final _today = DateTime(2026, 11, 10);
final _now = DateTime(2026, 11, 10, 14, 5);

Future<(FakePdfExporter, FakeReportsRepository)> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  ThemeData? theme,
  FakeReportsRepository? reports,
  FakePacienteRepository? pacientes,
  List<dynamic>? session,
  bool settle = true,
}) async {
  final exporter = FakePdfExporter();
  final repo = reports ?? FakeReportsRepository(clock: () => _now);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        // [session] substitui a sessão padrão (com outros repositórios).
        ...(session ?? signedInWith(reports: repo, pacientes: pacientes)),
        pdfFileExporterProvider.overrideWithValue(exporter),
        pdfPageViewBuilderProvider.overrideWithValue(fakePdfPageView),
        clockProvider.overrideWithValue(() => _now),
        currentDateProvider.overrideWithValue(_today),
        // Dia da pessoa fixo: o relógio destes testes é local.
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
  if (settle) await tester.pumpAndSettle();
  return (exporter, repo);
}

void _select(WidgetTester tester, String id) =>
    ProviderScope.containerOf(tester.element(find.byType(RelatoriosScreen)))
        .read(pacienteAtivoIdProvider.notifier)
        .select(id);

Future<void> _waitToasts(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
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
/// fecha a pré-visualização do PDF baixado.
Future<void> _generate(WidgetTester tester, Set<SecaoRelatorio> secoes) async {
  await _openDialog(tester);
  await _onlySections(tester, secoes);
  await _tap(tester, _gerar);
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

String _createCall(String pid, List<SecaoRelatorio> secoes) =>
    'create $pid 2026-10-12 2026-11-10 '
    '${secoes.map((s) => s.apiValue).join(',')}';

void main() {
  testWidgets('Carregando e depois o estado vazio', (tester) async {
    final gate = Completer<void>();
    final repo = FakeReportsRepository()..onList = (_) => gate.future;
    await _pump(tester, reports: repo, settle: false);
    await tester.pump();
    expect(find.byKey(const ValueKey('relatorios-carregando')), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();

    expect(repo.calls, ['list $_maria']);
    expect(find.text('Nenhum relatório gerado ainda'), findsOneWidget);
    expect(find.text('Gerar primeiro relatório'), findsOneWidget);
    expect(find.byType(RelatorioCard), findsNothing);
    // Sem nenhum relatório, os filtros da lista não aparecem.
    expect(find.byKey(const ValueKey('filtro-classificacao')), findsNothing);
    await _openDialog(tester);
    expect(find.text('Gerar relatório'), findsOneWidget); // título
  });

  testWidgets('Erro ao carregar e "Tentar novamente"', (tester) async {
    var falha = true;
    final repo = FakeReportsRepository.demo()
      ..onList = (_) async {
        if (falha) throw const NetworkException();
      };
    await _pump(tester, reports: repo);
    expect(find.byKey(const ValueKey('relatorios-erro')), findsOneWidget);
    expect(
      find.textContaining(const NetworkException().message),
      findsOneWidget,
    );
    falha = false;
    await _tap(tester, find.text('Tentar novamente'));
    expect(_cardIds(tester), [1]);
  });

  testWidgets('Histórico real: período, geração, seções e tamanho', (
    tester,
  ) async {
    final repo = FakeReportsRepository.demo();
    await _pump(tester, reports: repo);
    final r = repo.of(_maria).single.relatorio;
    expect(_cardIds(tester), [1]);
    expect(_inCard(1, find.text('Relatório de Saúde')), findsOneWidget);
    expect(_inCard(1, find.byType(AppBadge)), findsNWidgets(3));
    for (final s in [
      SecaoRelatorio.indicadores,
      SecaoRelatorio.consultas,
      SecaoRelatorio.medicacoes,
    ]) {
      expect(
        _inCard(1, find.widgetWithText(AppBadge, s.label)),
        findsOneWidget,
      );
    }
    expect(
      _inCard(1, find.text('Período: 01/09/2026 a 30/09/2026')),
      findsOneWidget,
    );
    expect(
      _inCard(1, find.text('Gerado em ${formatReportDateTime(r.generatedAt)}')),
      findsOneWidget,
    );
    expect(_inCard(1, find.text(formatFileSize(r.fileSize))), findsOneWidget);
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
    final (_, repo) = await _pump(tester);
    await _openDialog(tester);
    await _onlySections(tester, {});
    expect(_gerarButton(tester).onPressed, isNull);
    expect(find.text('Selecione pelo menos uma seção.'), findsOneWidget);
    await tester.tap(_gerar, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(repo.calls.where((c) => c.startsWith('create')), isEmpty);
    await _tap(tester, _checkbox(SecaoRelatorio.consultas));
    expect(_gerarButton(tester).onPressed, isNotNull);
  });

  testWidgets('Período inválido desabilita "Gerar" até ser corrigido', (
    tester,
  ) async {
    await _pump(tester);
    await _openDialog(tester);
    await _pickDate(tester, 'Data inicial', 15, monthsAhead: 1);
    expect(
      find.text('A data final não pode ser anterior à data inicial.'),
      findsOneWidget,
    );
    expect(_gerarButton(tester).onPressed, isNull);
    await _pickDate(tester, 'Data final', 20);
    expect(find.text('20/11/2026'), findsOneWidget);
    expect(_gerarButton(tester).onPressed, isNotNull);
  });

  testWidgets('Gerar: POST real, "Gerando...", envio único, abre o PDF', (
    tester,
  ) async {
    final (exporter, repo) = await _pump(tester);
    await _openDialog(tester);
    await _onlySections(tester, {SecaoRelatorio.indicadores});
    final gate = Completer<void>();
    repo.onCreate = (_) => gate.future;
    await tester.tap(_gerar);
    await tester.pump();
    expect(find.text('Gerando...'), findsOneWidget);
    // Toque repetido e tentativa de fechar não fazem nada.
    await tester.tap(find.text('Gerando...'), warnIfMissed: false);
    await tester.tap(find.bySemanticsLabel('Fechar').last);
    await tester.pump();
    expect(find.text('Conteúdo'), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();

    expect(repo.calls.where((c) => c.startsWith('create')), [
      _createCall(_maria, [SecaoRelatorio.indicadores]),
    ]);
    // Diálogo fechado; o PDF guardado foi baixado e aberto.
    expect(find.text('Conteúdo'), findsNothing);
    expect(repo.calls.last, 'download $_maria 100');
    expect(find.byType(PdfPreviewScreen), findsOneWidget);
    expect(find.text('Relatório de Indicadores de Saúde'), findsOneWidget);
    expect(
      find.text('Pré-visualização: caresync_relatorio_100.pdf'),
      findsOneWidget,
    );
    await _tap(tester, find.byKey(const ValueKey('pdf-preview-save')));
    expect(exporter.saved.single.bytes, repo.of(_maria).single.bytes);
    expect(
      find.text('Download concluído: Relatório de Indicadores de Saúde'),
      findsOneWidget,
    );
    await _waitToasts(tester);
    await _closePreview(tester);

    // Aparece no histórico.
    expect(_cardIds(tester), [100]);
    expect(
      _inCard(100, find.text('Período: 12/10/2026 a 10/11/2026')),
      findsOneWidget,
    );
    expect(
      _inCard(100, find.text('Gerado em 10/11/2026 às 14:05')),
      findsOneWidget,
    );
  });

  testWidgets('400: erro no campo, diálogo aberto e seleção mantida', (
    tester,
  ) async {
    final (_, repo) = await _pump(tester);
    await _openDialog(tester);
    await _onlySections(tester, {SecaoRelatorio.consultas});
    repo.onCreate = (_) async => throw const ValidationException(
      fieldErrors: {
        'to': ['O período pode ter no máximo 366 dias.'],
      },
    );
    await _tap(tester, _gerar);
    expect(find.text('O período pode ter no máximo 366 dias.'), findsOneWidget);
    expect(find.text('Conteúdo'), findsOneWidget);
    expect(
      tester.widget<AppCheckbox>(_checkbox(SecaoRelatorio.consultas)).value,
      isTrue,
    );
    expect(
      tester.widget<AppCheckbox>(_checkbox(SecaoRelatorio.indicadores)).value,
      isFalse,
    );
    expect(find.textContaining('{'), findsNothing);
    expect(_gerarButton(tester).loading, isFalse);
  });

  testWidgets('Sem conexão: aviso no diálogo; tentar de novo funciona', (
    tester,
  ) async {
    final (_, repo) = await _pump(tester);
    await _openDialog(tester);
    await _onlySections(tester, {SecaoRelatorio.hidratacao});
    repo.onCreate = (_) async => throw const NetworkException();
    await _tap(tester, _gerar);
    expect(find.byKey(const ValueKey('gerar-relatorio-erro')), findsOneWidget);
    expect(find.text(const NetworkException().message), findsOneWidget);
    expect(find.byType(PdfPreviewScreen), findsNothing);
    expect(
      tester.widget<AppCheckbox>(_checkbox(SecaoRelatorio.hidratacao)).value,
      isTrue,
    );

    repo.onCreate = null;
    await _tap(tester, _gerar);
    expect(repo.calls.where((c) => c.startsWith('create')).toSet(), {
      _createCall(_maria, [SecaoRelatorio.hidratacao]),
    });
    expect(find.byType(PdfPreviewScreen), findsOneWidget);
  });

  testWidgets('Filtros padrão: mais recentes primeiro, todas as datas', (
    tester,
  ) async {
    final repo = FakeReportsRepository();
    for (final (id, generatedAt) in [
      (1, '2026-11-01T09:00:00-03:00'),
      (2, '2026-11-09T09:00:00-03:00'),
      (3, '2026-11-05T09:00:00-03:00'),
    ]) {
      repo.seed(
        _maria,
        RelatorioGerado.fromJson(reportJson(id: id, generatedAt: generatedAt)),
        fakePdfBytes('$id'),
      );
    }
    await _pump(tester, reports: repo);
    // Pela data de geração, não pela ordem em que chegaram.
    expect(_cardIds(tester), [2, 3, 1]);
    expect(find.text('Mais recentes'), findsOneWidget);
    expect(find.text('Todas as datas'), findsOneWidget);
    // As abas antigas saíram.
    expect(find.byType(AppSegmentedTabs), findsNothing);
  });

  testWidgets('Card: visualizar, baixar e compartilhar baixam o PDF guardado', (
    tester,
  ) async {
    final (exporter, repo) = await _pump(
      tester,
      reports: FakeReportsRepository.demo(),
    );
    final stored = repo.of(_maria).single.bytes;

    await _tap(tester, find.byKey(const ValueKey('view-relatorio-1')));
    expect(
      find.text('Pré-visualização: caresync_relatorio_1.pdf'),
      findsOneWidget,
    );
    await _closePreview(tester);

    await _tap(tester, find.byKey(const ValueKey('baixar-relatorio-1')));
    expect(exporter.saved.single.bytes, stored);
    expect(exporter.saved.single.fileName, 'caresync_relatorio_1.pdf');
    expect(find.text('Download concluído: Relatório de Saúde'), findsOneWidget);
    await _waitToasts(tester);

    await _tap(tester, find.byKey(const ValueKey('compartilhar-relatorio-1')));
    expect(exporter.shared.single.bytes, stored);
    await _waitToasts(tester);
    expect(repo.calls.where((c) => c.startsWith('download')), [
      'download $_maria 1',
      'download $_maria 1',
      'download $_maria 1',
    ]);
  });

  testWidgets('Baixando: carregamento no botão e toque repetido ignorado', (
    tester,
  ) async {
    final repo = FakeReportsRepository.demo();
    final (exporter, _) = await _pump(tester, reports: repo);
    final gate = Completer<void>();
    repo.onDownload = (_) => gate.future;
    await tester.tap(find.byKey(const ValueKey('baixar-relatorio-1')));
    await tester.pump();
    expect(
      tester
          .widget<AppButton>(find.byKey(const ValueKey('baixar-relatorio-1')))
          .loading,
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('baixar-relatorio-1')));
    await tester.tap(find.byKey(const ValueKey('view-relatorio-1')));
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(repo.calls.where((c) => c.startsWith('download')), hasLength(1));
    expect(exporter.saved, hasLength(1));
    await _waitToasts(tester);
  });

  testWidgets('Erro no download: rede, arquivo removido (404)', (tester) async {
    final repo = FakeReportsRepository.demo();
    await _pump(tester, reports: repo);
    repo.onDownload = (_) async => throw const NetworkException();
    await _tap(tester, find.byKey(const ValueKey('view-relatorio-1')));
    expect(find.text(const NetworkException().message), findsOneWidget);
    expect(find.byType(PdfPreviewScreen), findsNothing);
    expect(_cardIds(tester), [1]);
    await _waitToasts(tester);

    repo.onDownload = null;
    repo.of(_maria).clear();
    await _tap(tester, find.byKey(const ValueKey('baixar-relatorio-1')));
    expect(find.text(relatorioIndisponivelMessage), findsOneWidget);
    // Histórico reconciliado.
    expect(_cardIds(tester), isEmpty);
    expect(find.text('Nenhum relatório gerado ainda'), findsOneWidget);
    await _waitToasts(tester);
  });

  testWidgets('Integridade: SHA-256 não confere, nada é entregue', (
    tester,
  ) async {
    final repo = FakeReportsRepository.demo();
    final (exporter, _) = await _pump(tester, reports: repo);
    final original = repo.of(_maria).single.bytes;
    // Mesmo tamanho (file_size confere), conteúdo diferente.
    final adulterado = Uint8List.fromList(original)..[original.length - 2] ^= 1;
    repo.corromper(_maria, 1, adulterado);
    final hash = repo.of(_maria).single.relatorio.sha256;

    for (final key in [
      'view-relatorio-1',
      'baixar-relatorio-1',
      'compartilhar-relatorio-1',
    ]) {
      await _tap(tester, find.byKey(ValueKey(key)));
      expect(
        find.text(RelatorioIntegridadeException.message),
        findsOneWidget,
        reason: key,
      );
      expect(find.textContaining(hash), findsNothing);
      expect(find.textContaining('%PDF'), findsNothing);
      await _waitToasts(tester);
    }
    expect(find.byType(PdfPreviewScreen), findsNothing);
    expect(exporter.saved, isEmpty);
    expect(exporter.shared, isEmpty);
    // O relatório continua no histórico (pode ser baixado de novo).
    expect(_cardIds(tester), [1]);
    expect(repo.calls.where((c) => c.startsWith('download')), hasLength(3));

    // Arquivo íntegro de novo: abre normalmente.
    repo.corromper(_maria, 1, original);
    await _tap(tester, find.byKey(const ValueKey('view-relatorio-1')));
    expect(find.byType(PdfPreviewScreen), findsOneWidget);
    await _closePreview(tester);
  });

  testWidgets('Integridade: tamanho diferente, nada é entregue', (
    tester,
  ) async {
    final repo = FakeReportsRepository.demo();
    final (exporter, _) = await _pump(tester, reports: repo);
    repo.corromper(_maria, 1, fakePdfBytes('maria-setembro-truncado'));
    await _tap(tester, find.byKey(const ValueKey('baixar-relatorio-1')));
    expect(find.text(RelatorioIntegridadeException.message), findsOneWidget);
    expect(find.byType(PdfPreviewScreen), findsNothing);
    expect(exporter.saved, isEmpty);
    await _waitToasts(tester);
  });

  testWidgets('Snapshot: abrir baixa o PDF guardado, sem remontar nada', (
    tester,
  ) async {
    final repo = FakeReportsRepository(clock: () => _now);
    final consultas = FakeConsultaRepository.demo(today: () => _today);
    final medicacoes = FakeMedicacaoRepository.demo(today: () => _today);
    final indicadores = FakeIndicadoresRepository.demo(today: _today);
    final alimentacao = FakeAlimentacaoRepository.demo(today: _today);
    final (exporter, _) = await _pump(
      tester,
      reports: repo,
      session: signedInWith(
        reports: repo,
        consultas: consultas,
        medicacoes: medicacoes,
        indicadores: indicadores,
        alimentacao: alimentacao,
      ),
    );
    repo.dadosAtuais[_maria] = 'glicemia 98';
    await _generate(tester, SecaoRelatorio.values.toSet());
    final noMomento = repo.of(_maria).single.bytes;

    // Os dados atuais da pessoa mudam depois da geração.
    repo.dadosAtuais[_maria] = 'glicemia 180';
    await _tap(tester, find.byKey(const ValueKey('baixar-relatorio-100')));
    expect(exporter.saved.single.bytes, noMomento);
    await _waitToasts(tester);

    // Nenhuma área foi consultada para montar o relatório.
    expect(consultas.calls, isEmpty);
    expect(medicacoes.calls, isEmpty);
    expect(indicadores.calls, isEmpty);
    expect(alimentacao.calls, isEmpty);
  });

  testWidgets('Troca Maria → José: só o histórico do José', (tester) async {
    final repo = FakeReportsRepository.demo();
    await _pump(tester, reports: repo);
    expect(_cardIds(tester), [1]);
    final gate = Completer<void>();
    repo.onList = (pid) async {
      if (pid == _jose) await gate.future;
    };
    _select(tester, _jose);
    await tester.pump();
    expect(find.byType(RelatorioCard), findsNothing);
    expect(find.byKey(const ValueKey('relatorios-carregando')), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Nenhum relatório gerado ainda'), findsOneWidget);
  });

  testWidgets('Troca de pessoa durante a geração: fica na Maria', (
    tester,
  ) async {
    final repo = FakeReportsRepository.demo();
    await _pump(tester, reports: repo);
    await _openDialog(tester);
    final gate = Completer<void>();
    repo.onCreate = (_) => gate.future;
    await tester.tap(_gerar);
    await tester.pump();
    _select(tester, _jose);
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();

    // Gerado na Maria; nada abre nem aparece para o José.
    expect(repo.calls, contains(_createCall(_maria, SecaoRelatorio.values)));
    expect(repo.of(_maria).first.relatorio.id, 100);
    expect(repo.of(_jose), isEmpty);
    expect(find.byType(PdfPreviewScreen), findsNothing);
    expect(find.byType(RelatorioCard), findsNothing);
    expect(repo.calls.where((c) => c.startsWith('download')), isEmpty);
  });

  testWidgets('Troca de pessoa durante o download: nada muda no José', (
    tester,
  ) async {
    final repo = FakeReportsRepository.demo();
    final (exporter, _) = await _pump(tester, reports: repo);
    final gate = Completer<void>();
    repo.onDownload = (_) => gate.future;
    await tester.tap(find.byKey(const ValueKey('baixar-relatorio-1')));
    await tester.pump();
    _select(tester, _jose);
    await tester.pumpAndSettle();
    gate.complete();
    await tester.pumpAndSettle();
    expect(exporter.saved, isEmpty);
    expect(find.textContaining('Download concluído'), findsNothing);
    expect(find.text('Nenhum relatório gerado ainda'), findsOneWidget);
  });

  testWidgets('Sem pessoa ativa: nenhum pedido e aviso ao gerar', (
    tester,
  ) async {
    final (_, repo) = await _pump(
      tester,
      pacientes: FakePacienteRepository(pacientes: const []),
    );
    expect(repo.calls, isEmpty);
    expect(find.text('Nenhum relatório gerado ainda'), findsOneWidget);
    await _tap(tester, find.text('Gerar primeiro relatório'));
    expect(find.text(SemPacienteRelatorioException.message), findsOneWidget);
    expect(find.text('Conteúdo'), findsNothing);
    expect(repo.calls, isEmpty);
    await _waitToasts(tester);
  });

  for (final (name, theme) in [
    ('claro', AppTheme.light),
    ('escuro', AppTheme.dark),
  ]) {
    testWidgets('Tema $name em tela pequena: sem overflow', (tester) async {
      await _pump(
        tester,
        size: const Size(320, 568),
        theme: theme,
        reports: FakeReportsRepository.demo(),
      );
      final colors = theme.extension<CareSyncColors>()!;
      final card = tester.widget<AnimatedContainer>(
        find
            .descendant(
              of: find.byType(RelatorioCard),
              matching: find.byType(AnimatedContainer),
            )
            .first,
      );
      expect((card.decoration! as BoxDecoration).color, colors.card);
      await _openDialog(tester);
      expect(tester.takeException(), isNull);
      await tester.tap(find.bySemanticsLabel('Fechar').last);
      await tester.pumpAndSettle();
      await _tap(tester, find.byKey(const ValueKey('view-relatorio-1')));
      expect(find.byType(PdfPreviewScreen), findsOneWidget);
      await _closePreview(tester);
      await _tap(tester, find.byKey(const ValueKey('filtro-periodo')));
      await _tap(tester, find.byKey(const ValueKey('periodo-intervalo')));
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
    expect(find.byType(RelatorioCard), findsOneWidget);
    expect(
      tester.widget<AppBottomNav>(find.byType(AppBottomNav)).currentIndex,
      3,
    );
  });
}
