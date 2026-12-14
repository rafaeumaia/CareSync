import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/theme/app_theme.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';
import 'package:caresync/features/relatorios/domain/relatorio.dart';
import 'package:caresync/features/relatorios/presentation/relatorios_screen.dart';
import 'package:caresync/features/relatorios/state/relatorios_providers.dart';

import '../../../helpers/fake_reports_repository.dart';
import '../../../helpers/fake_session.dart';
import '../../../helpers/pacientes_mock.dart';

const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;
final _today = DateTime(2026, 11, 10);

RelatorioGerado _report(int id, {bool canDelete = true, String? marker}) {
  final bytes = fakePdfBytes(marker ?? 'r$id');
  return RelatorioGerado.fromJson(
    reportJson(
      id: id,
      fileSize: bytes.length,
      sha256: sha256Of(bytes),
      canDelete: canDelete,
    ),
  );
}

FakeReportsRepository _repo() {
  final repo = FakeReportsRepository();
  for (final (id, canDelete) in [(1, true), (2, false), (3, true)]) {
    repo.seed(_maria, _report(id, canDelete: canDelete), fakePdfBytes('r$id'));
  }
  repo.seed(_jose, _report(9), fakePdfBytes('r9'));
  return repo;
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  FakeReportsRepository repo,
) async {
  tester.view.physicalSize = const Size(390, 1400);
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
  return ProviderScope.containerOf(
    tester.element(find.byType(RelatoriosScreen)),
  );
}

Finder _lixeira(int id) => find.byKey(ValueKey('excluir-relatorio-$id'));
Finder _card(int id) => find.byKey(ValueKey('relatorio-$id'));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _waitToasts(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

List<int> _ids(FakeReportsRepository repo, String pessoa) => [
  for (final r in repo.of(pessoa)) r.relatorio.id,
];

void main() {
  test('can_delete vem da API (ausente = não pode)', () {
    expect(_report(1).canDelete, isTrue);
    expect(_report(1, canDelete: false).canDelete, isFalse);
    final json = reportJson(id: 4)..remove('can_delete');
    expect(RelatorioGerado.fromJson(json).canDelete, isFalse);
  });

  testWidgets('Lixeira só nos relatórios que a conta pode excluir', (
    tester,
  ) async {
    await _pump(tester, _repo());
    expect(_lixeira(1), findsOneWidget);
    expect(_lixeira(3), findsOneWidget);
    expect(_lixeira(2), findsNothing);
    expect(_card(2), findsOneWidget);
  });

  testWidgets('Cancelar não exclui nada', (tester) async {
    final repo = _repo();
    await _pump(tester, repo);
    await _tap(tester, _lixeira(1));
    expect(find.text('Excluir relatório?'), findsOneWidget);
    expect(find.text('Esta ação não poderá ser desfeita.'), findsOneWidget);
    await _tap(tester, find.text('Cancelar'));
    expect(repo.calls.where((c) => c.startsWith('delete')), isEmpty);
    expect(_card(1), findsOneWidget);
  });

  testWidgets('Excluir: DELETE real, sai da lista; os outros ficam', (
    tester,
  ) async {
    final repo = _repo();
    await _pump(tester, repo);
    await _tap(tester, _lixeira(1));
    await _tap(tester, find.text('Excluir'));

    expect(repo.calls, contains('delete $_maria 1'));
    expect(_card(1), findsNothing);
    expect(_card(2), findsOneWidget);
    expect(_card(3), findsOneWidget);
    expect(find.text('Relatório excluído.'), findsOneWidget);
    expect(_ids(repo, _maria), [3, 2]);
    // Outra pessoa não é afetada.
    expect(_ids(repo, _jose), [9]);
    await _waitToasts(tester);
  });

  testWidgets('Excluindo: carregamento e um único pedido', (tester) async {
    final repo = _repo();
    await _pump(tester, repo);
    final gate = Completer<void>();
    repo.onDelete = (_) => gate.future;
    await _tap(tester, _lixeira(3));
    await tester.tap(find.text('Excluir'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('excluindo-relatorio-3')), findsOneWidget);
    expect(_lixeira(3), findsNothing);
    gate.complete();
    await tester.pumpAndSettle();
    expect(repo.calls.where((c) => c == 'delete $_maria 3').length, 1);
    expect(_card(3), findsNothing);
    await _waitToasts(tester);
  });

  testWidgets('Falha de rede: aviso e o relatório continua', (tester) async {
    final repo = _repo();
    await _pump(tester, repo);
    repo.onDelete = (_) async => throw const NetworkException();
    await _tap(tester, _lixeira(1));
    await _tap(tester, find.text('Excluir'));
    expect(find.text(const NetworkException().message), findsOneWidget);
    expect(_card(1), findsOneWidget);
    expect(_lixeira(1), findsOneWidget);
    expect(_ids(repo, _maria), [3, 2, 1]);
    await _waitToasts(tester);
  });

  testWidgets('Já excluído por outro cuidador (404): sai da lista', (
    tester,
  ) async {
    final repo = _repo();
    await _pump(tester, repo);
    repo.of(_maria).removeWhere((r) => r.relatorio.id == 1);
    await _tap(tester, _lixeira(1));
    await _tap(tester, find.text('Excluir'));
    expect(find.text(relatorioIndisponivelMessage), findsOneWidget);
    expect(_card(1), findsNothing);
    await _waitToasts(tester);
  });

  testWidgets('Sem permissão (403): aviso e nada muda', (tester) async {
    final repo = _repo();
    await _pump(tester, repo);
    repo.onDelete = (_) async => throw const ForbiddenException();
    await _tap(tester, _lixeira(3));
    await _tap(tester, find.text('Excluir'));
    expect(find.text(ForbiddenException.fallback), findsOneWidget);
    expect(_card(3), findsOneWidget);
    await _waitToasts(tester);
  });

  testWidgets('Notifier: toques repetidos não duplicam o pedido', (
    tester,
  ) async {
    final repo = _repo();
    final c = await _pump(tester, repo);
    final gate = Completer<void>();
    repo.onDelete = (_) => gate.future;
    final notifier = c.read(relatoriosProvider.notifier);
    final r = repo.of(_maria).last.relatorio;
    final first = notifier.excluir(_maria, r);
    expect(await notifier.excluir(_maria, r), isFalse);
    gate.complete();
    expect(await first, isTrue);
    expect(repo.calls.where((c) => c.startsWith('delete')).length, 1);
  });
}
