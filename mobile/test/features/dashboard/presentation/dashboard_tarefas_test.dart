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
import 'package:caresync/features/alimentacao/state/alimentacao_providers.dart';
import 'package:caresync/features/consultas/data/consulta_repository.dart';
import 'package:caresync/features/consultas/domain/consulta.dart';
import 'package:caresync/features/dashboard/presentation/dashboard_screen.dart';
import 'package:caresync/features/dashboard/presentation/widgets/dashboard_widgets.dart';
import 'package:caresync/features/dashboard/state/dashboard_providers.dart';
import 'package:caresync/features/medicacoes/data/medicacao_repository.dart';
import 'package:caresync/features/medicacoes/domain/medicacao.dart';

import '../../../helpers/fake_alimentacao_repository.dart';
import '../../../helpers/fake_dashboard_repository.dart';
import '../../../helpers/fake_session.dart';
import '../../../helpers/pacientes_mock.dart';

const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;
final _today = DateTime(2026, 10, 22);

/// Tomadas de hoje por (medicamento, horário), como a API de Medicamentos.
class _Meds implements MedicacaoRepository {
  /// (medicamento, horário) → id da tomada (nulo: pendente).
  final intakes = <(int, int?), int?>{(4, 10): 31, (4, 11): null};
  final calls = <String>[];
  Future<void> Function()? onWrite;
  var _next = 100;

  @override
  Future<TomadaMedicacao> markTaken(
    String pacienteId,
    int medicacaoId, {
    int? scheduleId,
  }) async {
    calls.add('intake $pacienteId $medicacaoId $scheduleId');
    await onWrite?.call();
    final id = intakes[(medicacaoId, scheduleId)] ??= _next++;
    return TomadaMedicacao(
      id: id,
      medicationId: medicacaoId,
      scheduleId: scheduleId,
      date: _today,
    );
  }

  @override
  Future<void> undoTaken(String pacienteId, int medicacaoId, int id) async {
    calls.add('undo $pacienteId $medicacaoId $id');
    await onWrite?.call();
    final key = intakes.entries.where((e) => e.value == id).firstOrNull?.key;
    if (key == null) throw const NotFoundException();
    intakes[key] = null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Situação das consultas de hoje, como a API de Consultas.
class _Consultas implements ConsultaRepository {
  final status = <int, ConsultaStatus>{
    6: ConsultaStatus.realizada,
    8: ConsultaStatus.agendada,
  };
  final calls = <String>[];

  @override
  Future<Consulta> setStatus(
    String pacienteId,
    int id,
    ConsultaStatus status,
  ) async {
    calls.add('status $pacienteId $id ${status.apiValue}');
    this.status[id] = status;
    return Consulta(
      id: id,
      doctor: 'Dra. Costa',
      specialty: '',
      date: _today,
      time: '10:00',
      location: '',
      status: status,
    );
  }

  @override
  Future<List<Consulta>> list(String pacienteId, {bool? upcoming}) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

late _Meds _meds;
late _Consultas _consultas;
late FakeAlimentacaoRepository _nutri;
late FakeDashboardRepository _dashboard;

/// O resumo de hoje da Maria a partir dos mesmos dados que as ações
/// alteram (como o endpoint agregado da API).
Map<String, dynamic> _resumoMaria() {
  final hoje = _nutri.of(_maria);
  return dashboardJson(
    date: '2026-10-22',
    appointmentsToday: [
      appointmentJson(
        id: 6,
        time: '10:00',
        doctor: 'Dra. Costa',
        status: _consultas.status[6]!.apiValue,
      ),
      appointmentJson(
        id: 8,
        time: '16:00',
        doctor: 'Dr. Lima',
        status: _consultas.status[8]!.apiValue,
      ),
    ],
    doses: [
      doseJson(intakeId: _meds.intakes[(4, 10)]),
      doseJson(schedule: 11, time: '20:00', intakeId: _meds.intakes[(4, 11)]),
    ],
    meals: [
      for (final item in hoje.plano)
        () {
          final record = hoje.refeicoes
              .where((r) => r.mealPlanItemId == item.id && r.date == _today)
              .firstOrNull;
          return {
            'plan_item_id': item.id,
            'name': item.name,
            'meal_type': item.tipo.apiValue,
            'time': item.time,
            'completed': record != null,
            'food_record_id': record?.id,
          };
        }(),
    ],
  );
}

Future<ProviderContainer> _pump(WidgetTester tester) async {
  _meds = _Meds();
  _consultas = _Consultas();
  _nutri = FakeAlimentacaoRepository.demo(today: _today);
  _dashboard = FakeDashboardRepository.demo();
  _dashboard.onToday = (pid) async {
    if (pid == _maria) _dashboard.pessoas[_maria] = _resumoMaria();
  };
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...signedInWith(
          medicacoes: _meds,
          alimentacao: _nutri,
          dashboard: _dashboard,
          consultas: _consultas,
        ),
        currentDateProvider.overrideWithValue(_today),
        todayProvider.overrideWithValue(_today),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: GoRouter(
          initialLocation: RoutePaths.dashboard,
          routes: [
            GoRoute(
              path: RoutePaths.dashboard,
              builder: (context, state) => const DashboardScreen(),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(DashboardScreen)),
  );
}

Finder _toggle(String key) => find.byKey(ValueKey('task-toggle-$key'));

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

bool _done(WidgetTester tester, String key) =>
    tester.widget<TaskTile>(find.byKey(ValueKey('task-$key'))).task.done;

void main() {
  testWidgets('Mostra doses, refeições e consultas com o controle', (
    tester,
  ) async {
    await _pump(tester);
    for (final key in [
      'dose-0',
      'dose-1',
      'refeicao-1',
      'refeicao-2',
      'refeicao-3',
      'refeicao-4',
      'consulta-6',
      'consulta-8',
    ]) {
      expect(_toggle(key), findsOneWidget, reason: key);
    }
    // Café e almoço confirmados no fake de Alimentação.
    expect(_done(tester, 'refeicao-1'), isTrue);
    expect(_done(tester, 'refeicao-3'), isFalse);
  });

  testWidgets('Dose: marcar e desmarcar pelo endpoint de Medicamentos', (
    tester,
  ) async {
    final c = await _pump(tester);
    expect(_done(tester, 'dose-1'), isFalse);

    await _tap(tester, _toggle('dose-1'));
    expect(_meds.calls, ['intake $_maria 4 11']);
    expect(_done(tester, 'dose-1'), isTrue);
    expect(find.text('Dose registrada como tomada!'), findsOneWidget);
    final summary = c.read(dashboardSummaryProvider).requireValue!;
    expect(summary.medicacoes.dosesTaken, 2);
    // O resumo foi confirmado com a API depois da ação.
    expect(_dashboard.calls.where((c) => c == 'today $_maria').length, 2);
    await _waitToasts(tester);

    await _tap(tester, _toggle('dose-0'));
    expect(_meds.calls.last, 'undo $_maria 4 31');
    expect(_done(tester, 'dose-0'), isFalse);
    expect(
      c.read(dashboardSummaryProvider).requireValue!.medicacoes.dosesTaken,
      1,
    );
    await _waitToasts(tester);
  });

  testWidgets('Refeição: confirmar e desfazer com os registros reais', (
    tester,
  ) async {
    final c = await _pump(tester);
    final antes = _nutri.of(_maria).refeicoes.length;

    await _tap(tester, _toggle('refeicao-3'));
    expect(_nutri.calls, contains('confirm $_maria 3'));
    expect(_done(tester, 'refeicao-3'), isTrue);
    expect(_nutri.of(_maria).refeicoes.length, antes + 1);
    expect(
      c.read(dashboardSummaryProvider).requireValue!.nutricao.mealsCompleted,
      3,
    );
    await _waitToasts(tester);

    final almoco = _nutri
        .of(_maria)
        .refeicoes
        .firstWhere((r) => r.mealPlanItemId == 2 && r.date == _today);
    await _tap(tester, _toggle('refeicao-2'));
    expect(_nutri.calls, contains('delete-food $_maria ${almoco.id}'));
    expect(_done(tester, 'refeicao-2'), isFalse);
    // O plano continua igual; só o registro de hoje saiu.
    expect(_nutri.of(_maria).plano, hasLength(4));
    expect(_nutri.of(_maria).refeicoes.length, antes);
    await _waitToasts(tester);
  });

  testWidgets('Consulta: pede confirmação; realizada não é cancelamento', (
    tester,
  ) async {
    await _pump(tester);
    await _tap(tester, _toggle('consulta-8'));
    expect(find.text('Marcar consulta como realizada?'), findsOneWidget);
    await _tap(tester, find.text('Cancelar'));
    expect(_consultas.calls, isEmpty);
    expect(_done(tester, 'consulta-8'), isFalse);

    await _tap(tester, _toggle('consulta-8'));
    await _tap(tester, find.text('Marcar como realizada'));
    expect(_consultas.calls, ['status $_maria 8 realizada']);
    expect(_done(tester, 'consulta-8'), isTrue);
    await _waitToasts(tester);

    // Desfazer volta para agendada (nunca para cancelada).
    await _tap(tester, _toggle('consulta-6'));
    expect(find.text('Voltar consulta para agendada?'), findsOneWidget);
    await _tap(tester, find.text('Voltar para agendada'));
    expect(_consultas.calls.last, 'status $_maria 6 agendada');
    expect(_done(tester, 'consulta-6'), isFalse);
    expect(_consultas.calls.where((c) => c.endsWith('cancelada')), isEmpty);
    await _waitToasts(tester);
  });

  testWidgets('Toques repetidos: um único pedido, com carregamento', (
    tester,
  ) async {
    await _pump(tester);
    final gate = Completer<void>();
    _meds.onWrite = () => gate.future;
    await tester.ensureVisible(_toggle('dose-1'));
    await tester.pumpAndSettle();
    await tester.tap(_toggle('dose-1'));
    await tester.pump();
    expect(find.byKey(const ValueKey('task-busy-dose-1')), findsOneWidget);
    expect(_toggle('dose-1'), findsNothing);
    gate.complete();
    await tester.pumpAndSettle();
    expect(_meds.calls, ['intake $_maria 4 11']);
    expect(_done(tester, 'dose-1'), isTrue);
    await _waitToasts(tester);
  });

  testWidgets('Falha de rede: aviso e nada muda', (tester) async {
    final c = await _pump(tester);
    _meds.onWrite = () async => throw const NetworkException();
    await _tap(tester, _toggle('dose-1'));
    expect(_done(tester, 'dose-1'), isFalse);
    expect(find.text(const NetworkException().message), findsOneWidget);
    expect(
      c.read(dashboardSummaryProvider).requireValue!.medicacoes.dosesTaken,
      1,
    );
    expect(_toggle('dose-1'), findsOneWidget);
    await _waitToasts(tester);
  });

  testWidgets('Tarefa que sumiu no servidor (404): aviso e resumo novo', (
    tester,
  ) async {
    await _pump(tester);
    _meds.intakes[(4, 10)] = null; // outro cuidador desmarcou
    await _tap(tester, _toggle('dose-0'));
    expect(find.text(tarefaIndisponivelMessage), findsOneWidget);
    await tester.pumpAndSettle();
    expect(_done(tester, 'dose-0'), isFalse);
    await _waitToasts(tester);
  });

  testWidgets('Alimentação aberta acompanha a confirmação feita no Início', (
    tester,
  ) async {
    final c = await _pump(tester);
    // Mantém a Alimentação viva, como se a tela estivesse empilhada.
    final sub = c.listen(alimentacaoHojeProvider, (_, _) {});
    addTearDown(sub.close);
    await tester.pumpAndSettle();
    expect(
      c.read(alimentacaoHojeProvider).requireValue!.refeicoes[2].completed,
      isFalse,
    );
    await _tap(tester, _toggle('refeicao-3'));
    await tester.pumpAndSettle();
    expect(
      c.read(alimentacaoHojeProvider).requireValue!.refeicoes[2].completed,
      isTrue,
    );
    await _waitToasts(tester);
  });

  testWidgets('Só a pessoa ativa é alterada', (tester) async {
    final c = await _pump(tester);
    await _tap(tester, _toggle('dose-1'));
    expect(_meds.calls.every((call) => call.contains(_maria)), isTrue);
    expect(_meds.calls.any((call) => call.contains(_jose)), isFalse);
    expect(c.read(dashboardSummaryProvider).requireValue!.pessoa.id, _maria);
    await _waitToasts(tester);
  });
}
