import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/theme/app_colors.dart';
import 'package:caresync/core/theme/app_theme.dart';
import 'package:caresync/core/utils/date_formatters.dart';
import 'package:caresync/core/widgets/app_header.dart';
import 'package:caresync/core/widgets/bottom_nav_shell.dart';
import 'package:caresync/features/dashboard/presentation/dashboard_screen.dart';
import 'package:caresync/features/dashboard/presentation/widgets/dashboard_widgets.dart';
import 'package:caresync/features/dashboard/state/dashboard_providers.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_dashboard_repository.dart';
import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_session.dart';
import '../../../helpers/pacientes_mock.dart';

const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;

Widget _stub(String name) => Scaffold(body: Center(child: Text('$name stub')));

GoRouter _buildRouter() => GoRouter(
  initialLocation: RoutePaths.dashboard,
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) =>
          BottomNavShell(navigationShell: shell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: RoutePaths.dashboard,
              builder: (context, state) => const DashboardScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: RoutePaths.consultas,
              builder: (context, state) => _stub('Consultas'),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: RoutePaths.indicadores,
              builder: (context, state) => _stub('Indicadores'),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: RoutePaths.relatorios,
              builder: (context, state) => _stub('Relatórios'),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: RoutePaths.medicacoes,
      builder: (context, state) => _stub('Medicações'),
    ),
    GoRoute(
      path: RoutePaths.alimentacao,
      builder: (context, state) => _stub('Alimentação'),
    ),
    GoRoute(
      path: RoutePaths.perfil,
      builder: (context, state) => _stub('Perfil'),
    ),
  ],
);

Future<FakeDashboardRepository> _pumpDashboard(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  FakeDashboardRepository? repo,
  FakePacienteRepository? pacientes,
  ThemeData? theme,
  bool settle = true,
}) async {
  final dashboard = repo ?? FakeDashboardRepository.demo();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...signedInWith(dashboard: dashboard, pacientes: pacientes),
        // Data do aparelho: só o rótulo sem resumo (a da API é 22/10/2026).
        todayProvider.overrideWithValue(DateTime(2025, 10, 27)),
      ],
      child: MaterialApp.router(
        theme: theme ?? AppTheme.light,
        routerConfig: _buildRouter(),
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
  return dashboard;
}

void _select(WidgetTester tester, String id) =>
    ProviderScope.containerOf(tester.element(find.byType(DashboardScreen)))
        .read(pacienteAtivoIdProvider.notifier)
        .select(id);

Future<void> _tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Mostra header, data da API, cards, tarefas e ações', (
    tester,
  ) async {
    final repo = await _pumpDashboard(tester);
    expect(repo.calls, ['today $_maria']);

    for (final text in [
      'Olá, Gustavo Werneck 👋',
      'GW',
      // `date` da API (fuso da pessoa), não a data do aparelho.
      'Quinta-feira, 22 de Outubro',
      'Próxima em',
      '2 dias',
      'Medicações',
      '2 hoje',
      'Tarefas do Dia',
      'Losartana 50mg',
      '08:00',
      'Consulta – Dra. Costa',
      '10:00',
      'Metformina 850mg',
      '14:00',
      '20:00',
      'Indicadores',
      'Alimentação',
      'Relatórios',
      'Início',
      'Agenda',
      'Saúde',
    ]) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    expect(find.text('Segunda-feira, 27 de Outubro'), findsNothing);
    // Nada do protótipo sem fonte na API.
    expect(find.text('Medir pressão'), findsNothing);

    // Ordem por horário; "tomado" e "confirmada" vêm da API. Desde a
    // melhoria das tarefas interativas, as refeições planejadas de hoje
    // (aqui, o almoço confirmado) também são tarefas.
    final tiles = tester.widgetList<TaskTile>(find.byType(TaskTile));
    expect(tiles.map((t) => (t.task.time, t.task.done)), [
      ('08:00', true),
      ('10:00', true),
      ('12:00', true),
      ('14:00', true),
      ('20:00', false),
    ]);
    expect(find.byKey(const ValueKey('task-refeicao-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('task-done-dose-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('task-done-dose-2')), findsNothing);
    final pendente = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('task-dose-2')),
        matching: find.text('Losartana 50mg'),
      ),
    );
    expect(pendente.style!.decoration, isNot(TextDecoration.lineThrough));
    final tomada = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('task-dose-0')),
        matching: find.text('Losartana 50mg'),
      ),
    );
    expect(tomada.style!.decoration, TextDecoration.lineThrough);

    expect(find.byKey(const ValueKey('notification-dot')), findsOneWidget);
  });

  testWidgets('Carregando, erro e "Tentar novamente"', (tester) async {
    final gate = Completer<void>();
    var falha = true;
    final repo = FakeDashboardRepository.demo()
      ..onToday = (_) async {
        await gate.future;
        if (falha) throw const NetworkException();
      };
    await _pumpDashboard(tester, repo: repo, settle: false);
    await tester.pump();
    expect(find.byKey(const ValueKey('dashboard-carregando')), findsOneWidget);
    expect(find.text('Tarefas do Dia'), findsNothing);
    // Atalhos continuam disponíveis.
    expect(find.byType(QuickActionButton), findsNWidgets(3));

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dashboard-erro')), findsOneWidget);
    expect(
      find.textContaining(const NetworkException().message),
      findsOneWidget,
    );
    expect(find.textContaining('{'), findsNothing);

    falha = false;
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dashboard-erro')), findsNothing);
    expect(find.text('2 dias'), findsOneWidget);
    expect(repo.calls, hasLength(2));
  });

  testWidgets('404/409 humanizados', (tester) async {
    final repo = FakeDashboardRepository.demo()
      ..onToday = (_) async => throw const ConflictException('Conflito.');
    await _pumpDashboard(tester, repo: repo);
    expect(find.textContaining('Conflito.'), findsOneWidget);

    repo.onToday = (_) async => throw const NotFoundException();
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(find.textContaining(pessoaIndisponivelMessage), findsOneWidget);
  });

  testWidgets('Sem próxima consulta nem tarefas: estados vazios', (
    tester,
  ) async {
    await _pumpDashboard(
      tester,
      repo: FakeDashboardRepository(pessoas: {_maria: dashboardJson()}),
    );
    expect(find.text('Próxima em'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('0 hoje'), findsOneWidget);
    expect(find.text('Nenhuma tarefa para hoje.'), findsOneWidget);
    expect(find.byType(TaskTile), findsNothing);
  });

  testWidgets('Consulta hoje: "Hoje"; sem horário: "Sem horário"', (
    tester,
  ) async {
    await _pumpDashboard(
      tester,
      repo: FakeDashboardRepository(
        pessoas: {
          _maria: dashboardJson(
            next: appointmentJson(time: null, daysUntil: 0),
            appointmentsToday: [appointmentJson(time: null)],
          ),
        },
      ),
    );
    expect(find.text('Hoje'), findsOneWidget);
    expect(find.text('Consulta – Dr. Carlos Silva'), findsOneWidget);
    expect(find.text('Sem horário'), findsOneWidget);
  });

  testWidgets('Troca Maria → José: nada da Maria, atrasada ignorada', (
    tester,
  ) async {
    final repo = await _pumpDashboard(tester);
    final gate = Completer<void>();
    repo.onToday = (pid) async {
      if (pid == _jose) await gate.future;
    };
    _select(tester, _jose);
    await tester.pump();
    // Dados da Maria somem na hora.
    expect(find.text('Losartana 50mg'), findsNothing);
    expect(find.byKey(const ValueKey('dashboard-carregando')), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Cálcio + Vitamina D'), findsOneWidget);
    expect(find.text('15 dias'), findsOneWidget);
    expect(find.text('1 hoje'), findsOneWidget);
    expect(find.text('Losartana 50mg'), findsNothing);
  });

  testWidgets('Sem pessoa ativa: nenhum pedido, aviso e atalhos', (
    tester,
  ) async {
    final repo = await _pumpDashboard(
      tester,
      pacientes: FakePacienteRepository(pacientes: const []),
    );
    expect(repo.calls, isEmpty);
    expect(
      find.text(
        'Cadastre ou selecione uma pessoa cuidada para ver as tarefas do dia.',
      ),
      findsOneWidget,
    );
    expect(find.text('—'), findsNWidgets(2));
    // Sem resumo, a data é a do aparelho.
    expect(find.text('Segunda-feira, 27 de Outubro'), findsOneWidget);
    expect(find.byType(QuickActionButton), findsNWidgets(3));
  });

  testWidgets('Voltar de outra tela ou aba busca o resumo de novo', (
    tester,
  ) async {
    final repo = await _pumpDashboard(tester);
    expect(find.byKey(const ValueKey('task-done-dose-2')), findsNothing);

    await _tapAndSettle(tester, find.text('2 hoje'));
    expect(find.text('Medicações stub'), findsOneWidget);
    // A dose das 20h foi marcada em Medicamentos.
    repo.pessoas[_maria] = demoDashboardMaria()
      ..['medications'] = (dashboardJson(
        doses: [doseJson(schedule: 11, time: '20:00', intakeId: 40)],
      )['medications']);
    GoRouter.of(tester.element(find.text('Medicações stub'))).pop();
    await tester.pumpAndSettle();
    expect(repo.calls, ['today $_maria', 'today $_maria']);
    expect(find.text('1 hoje'), findsOneWidget);
    expect(find.byKey(const ValueKey('task-done-dose-0')), findsOneWidget);

    final nav = find.byType(AppBottomNav);
    await tester.tap(find.descendant(of: nav, matching: find.text('Agenda')));
    await tester.pumpAndSettle();
    expect(repo.calls, hasLength(2));
    repo.pessoas[_maria] = dashboardJson();
    await tester.tap(find.descendant(of: nav, matching: find.text('Início')));
    await tester.pumpAndSettle();
    expect(repo.calls, hasLength(3));
    expect(find.text('Nenhuma tarefa para hoje.'), findsOneWidget);
  });

  testWidgets('Início é a aba ativa do BottomNav', (tester) async {
    await _pumpDashboard(tester);

    final context = tester.element(find.byType(DashboardScreen));
    final colors = context.careSyncColors;
    final nav = find.byType(AppBottomNav);
    Color labelColor(String label) => tester
        .widget<Text>(find.descendant(of: nav, matching: find.text(label)))
        .style!
        .color!;

    expect(tester.widget<AppBottomNav>(nav).currentIndex, 0);
    expect(labelColor('Início'), colors.primary);
    expect(labelColor('Agenda'), colors.mutedForeground);
  });

  testWidgets('BottomNav alterna entre as abas e volta ao Início', (
    tester,
  ) async {
    await _pumpDashboard(tester);
    final nav = find.byType(AppBottomNav);

    for (final (label, stub) in [
      ('Agenda', 'Consultas stub'),
      ('Saúde', 'Indicadores stub'),
      ('Relatórios', 'Relatórios stub'),
    ]) {
      await tester.tap(find.descendant(of: nav, matching: find.text(label)));
      await tester.pumpAndSettle();
      expect(find.text(stub), findsOneWidget, reason: label);
    }

    await tester.tap(find.descendant(of: nav, matching: find.text('Início')));
    await tester.pumpAndSettle();
    expect(find.text('Tarefas do Dia'), findsOneWidget);
  });

  for (final (target, stub) in [
    ('Próxima em', 'Consultas stub'),
    ('2 hoje', 'Medicações stub'),
    ('Indicadores', 'Indicadores stub'),
    ('Alimentação', 'Alimentação stub'),
  ]) {
    testWidgets('"$target" navega para $stub', (tester) async {
      await _pumpDashboard(tester);
      await _tapAndSettle(tester, find.text(target));
      expect(find.text(stub), findsOneWidget);
    });
  }

  testWidgets('Ação rápida "Relatórios" navega para Relatórios', (
    tester,
  ) async {
    await _pumpDashboard(tester);
    final quickAction = find
        .ancestor(
          of: find.text('Relatórios'),
          matching: find.byType(QuickActionButton),
        )
        .first;
    await _tapAndSettle(tester, quickAction);
    expect(find.text('Relatórios stub'), findsOneWidget);
  });

  testWidgets('Avatar navega para o Perfil e voltar retorna ao Início', (
    tester,
  ) async {
    await _pumpDashboard(tester);

    await tester.tap(find.byKey(const ValueKey('header-avatar')));
    await tester.pumpAndSettle();
    expect(find.text('Perfil stub'), findsOneWidget);

    final router = GoRouter.of(tester.element(find.text('Perfil stub')));
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Tarefas do Dia'), findsOneWidget);
  });

  testWidgets('FAB (+) navega para Consultas', (tester) async {
    await _pumpDashboard(tester);

    await tester.tap(find.bySemanticsLabel('Nova consulta'));
    await tester.pumpAndSettle();
    expect(find.text('Consultas stub'), findsOneWidget);
  });

  for (final (nome, theme) in [
    ('claro', AppTheme.light),
    ('escuro', AppTheme.dark),
  ]) {
    testWidgets('Tela pequena, tema $nome: sem overflow e rolagem até o fim', (
      tester,
    ) async {
      await _pumpDashboard(tester, size: const Size(320, 568), theme: theme);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Alimentação'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Tela pequena: erro e sem pessoa sem overflow', (tester) async {
    await _pumpDashboard(
      tester,
      size: const Size(320, 568),
      theme: AppTheme.dark,
      repo: FakeDashboardRepository.demo()
        ..onToday = (_) async => throw const TimeoutApiException(),
    );
    expect(find.byKey(const ValueKey('dashboard-erro')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Iniciais e data por extenso seguem o protótipo', () {
    expect(initialsOf('Gustavo Werneck'), 'GW');
    expect(initialsOf('Ana'), 'A');
    expect(initialsOf('maria da silva'), 'MS');
    expect(
      formatWeekdayDayMonth(DateTime(2025, 10, 27)),
      'Segunda-feira, 27 de Outubro',
    );
    expect(formatWeekdayDayMonth(DateTime(2026, 3, 1)), 'Domingo, 1 de Março');
  });
}
