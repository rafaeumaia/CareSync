import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:caresync/core/pdf/pdf_file_exporter.dart';
import 'package:caresync/core/pdf/pdf_preview_screen.dart';
import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/theme/app_theme.dart';
import 'package:caresync/core/widgets/app_button.dart';
import 'package:caresync/features/pacientes/domain/paciente.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';
import 'package:caresync/features/relatorios/presentation/relatorios_screen.dart';

import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_pdf.dart';
import '../../../helpers/fake_reports_repository.dart';
import '../../../helpers/fake_session.dart';

/// Período padrão do "Gerar relatório" (30 dias até hoje) no dia da pessoa
/// cuidada, nunca no do aparelho. O relógio é um instante UTC e o dia do
/// aparelho é simulado por `currentDateProvider` (Tóquio): nada depende do
/// fuso da máquina que roda os testes.

/// 04/12/2026 01:30 UTC = 03/12 22:30 em São Paulo = 04/12 10:30 em Tóquio.
final _now = DateTime.utc(2026, 12, 4, 1, 30);

Paciente _pessoa(String id, String timezone) =>
    Paciente(id: id, name: id, birthDate: DateTime(1945), timezone: timezone);

Future<FakeReportsRepository> _pump(WidgetTester tester) async {
  final repo = FakeReportsRepository(clock: () => _now);
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...signedInWith(
          reports: repo,
          pacientes: FakePacienteRepository(
            pacientes: [
              _pessoa('sp', 'America/Sao_Paulo'),
              _pessoa('toquio', 'Asia/Tokyo'),
            ],
          ),
        ),
        pdfFileExporterProvider.overrideWithValue(FakePdfExporter()),
        pdfPageViewBuilderProvider.overrideWithValue(fakePdfPageView),
        clockProvider.overrideWithValue(() => _now),
        // O aparelho (em Tóquio) já está em 04/12.
        currentDateProvider.overrideWithValue(DateTime(2026, 12, 4)),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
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
  return repo;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _openDialog(WidgetTester tester) async {
  final empty = find.text('Gerar primeiro relatório');
  await _tap(
    tester,
    empty.evaluate().isNotEmpty ? empty : find.text('Gerar relatório'),
  );
  expect(find.text('Conteúdo'), findsOneWidget);
}

Future<void> _closeDialog(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Fechar').last);
  await tester.pumpAndSettle();
  expect(find.text('Conteúdo'), findsNothing);
}

void _select(WidgetTester tester, String id) =>
    ProviderScope.containerOf(tester.element(find.byType(RelatoriosScreen)))
        .read(pacienteAtivoIdProvider.notifier)
        .select(id);

void main() {
  testWidgets('período padrão termina no dia da pessoa (São Paulo, 03/12), '
      'não no do aparelho (Tóquio, 04/12)', (tester) async {
    await _pump(tester);
    await _openDialog(tester);
    expect(find.text('04/11/2026'), findsOneWidget); // 30 dias, inclusivo
    expect(find.text('03/12/2026'), findsOneWidget);
    expect(find.text('04/12/2026'), findsNothing);
  });

  testWidgets('o POST envia as datas locais da pessoa (AAAA-MM-DD)', (
    tester,
  ) async {
    final repo = await _pump(tester);
    await _openDialog(tester);
    await _tap(tester, find.widgetWithText(AppButton, 'Gerar'));
    expect(
      repo.calls.where((c) => c.startsWith('create')).single,
      startsWith('create sp 2026-11-04 2026-12-03 '),
    );
  });

  testWidgets('trocar para uma pessoa em outro fuso muda a referência, '
      'sem sobrar o dia da anterior', (tester) async {
    final repo = await _pump(tester);
    await _openDialog(tester);
    expect(find.text('03/12/2026'), findsOneWidget);
    await _closeDialog(tester);

    _select(tester, 'toquio');
    await tester.pumpAndSettle();
    await _openDialog(tester);
    expect(find.text('05/11/2026'), findsOneWidget);
    expect(find.text('04/12/2026'), findsOneWidget);
    expect(find.text('03/12/2026'), findsNothing);
    await _tap(tester, find.widgetWithText(AppButton, 'Gerar'));
    expect(
      repo.calls.where((c) => c.startsWith('create')).single,
      startsWith('create toquio 2026-11-05 2026-12-04 '),
    );
  });
}
