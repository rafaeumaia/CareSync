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
import 'package:caresync/core/widgets/app_button.dart';
import 'package:caresync/core/widgets/app_segmented_tabs.dart';
import 'package:caresync/features/indicadores/domain/indicador.dart';
import 'package:caresync/features/indicadores/presentation/indicadores_screen.dart';
import 'package:caresync/features/indicadores/presentation/widgets/indicator_card.dart';
import 'package:caresync/features/indicadores/state/indicadores_providers.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_indicadores_repository.dart';
import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_session.dart';
import '../../../helpers/pacientes_mock.dart';

/// Quinta-feira, 22/10/2026, 10:00.
final _today = DateTime(2026, 10, 22);
final _now = DateTime(2026, 10, 22, 10);
const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;

Future<FakeIndicadoresRepository> _pump(
  WidgetTester tester, {
  FakeIndicadoresRepository? repo,
  FakePacienteRepository? pacientes,
  bool settle = true,
}) async {
  final indicadores = repo ?? FakeIndicadoresRepository.demo(today: _today);
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...signedInWith(indicadores: indicadores, pacientes: pacientes),
        currentDateProvider.overrideWithValue(_today),
        // Dia da pessoa fixo: o relógio destes testes é local.
        pacienteHojeProvider.overrideWithValue(_today),
        clockProvider.overrideWithValue(() => _now),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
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
  if (settle) await tester.pumpAndSettle();
  return indicadores;
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(IndicadoresScreen)));

final _loading = find.byKey(const ValueKey('indicadores-carregando'));
final _error = find.byKey(const ValueKey('indicadores-erro'));

String? _cardValue(WidgetTester tester, IndicatorType type) => tester
    .widget<IndicatorCard>(
      find.byWidgetPredicate((w) => w is IndicatorCard && w.type == type),
    )
    .latest
    ?.formattedValue;

Future<void> _selectPeriod(WidgetTester tester, String label) async {
  final tabs = find.byType(AppSegmentedTabs);
  await tester.ensureVisible(tabs);
  await tester.tap(find.descendant(of: tabs, matching: find.text(label)));
  await tester.pump();
}

Future<void> _waitToasts(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

/// Abre "Adicionar Indicador", escolhe Glicemia, digita [value] e a data e
/// hora atuais.
Future<void> _fillGlucose(WidgetTester tester, String value) async {
  await tester.tap(find.bySemanticsLabel('Adicionar indicador'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Glicemia').last);
  await tester.pumpAndSettle();
  await tester.enterText(
    find.descendant(
      of: find.byKey(const ValueKey('campo-valor')),
      matching: find.byType(TextField),
    ),
    value,
  );
  final field = find.text('dd/mm/aaaa --:--');
  await tester.ensureVisible(field);
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

Finder get _addButton => find.widgetWithText(AppButton, 'Adicionar Registro');

void main() {
  testWidgets('45 carregando mostra o indicador e as abas de período', (
    tester,
  ) async {
    final gate = Completer<void>();
    final repo = FakeIndicadoresRepository.demo(today: _today)
      ..onList = (_, _) => gate.future;
    await _pump(tester, repo: repo, settle: false);
    await tester.pump();
    expect(_loading, findsOneWidget);
    expect(find.byType(AppSegmentedTabs), findsOneWidget);
    expect(find.byType(IndicatorCard), findsNothing);
    gate.complete();
    await tester.pumpAndSettle();
    expect(_loading, findsNothing);
    expect(_cardValue(tester, IndicatorType.pressure), '126/80');
  });

  testWidgets('46 erro: mensagem humanizada e "Tentar novamente"', (
    tester,
  ) async {
    var fail = true;
    final repo = FakeIndicadoresRepository.demo(today: _today)
      ..onList = (_, _) async {
        if (fail) throw const ServerException();
      };
    await _pump(tester, repo: repo);
    expect(_error, findsOneWidget);
    expect(find.textContaining('Não foi possível carregar'), findsOneWidget);
    expect(find.textContaining('{'), findsNothing);

    fail = false;
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(_error, findsNothing);
    expect(_cardValue(tester, IndicatorType.glucose), '109');
  });

  testWidgets('48-51 valores reais da API nos cards', (tester) async {
    final repo = FakeIndicadoresRepository(
      records: {
        _maria: [
          IndicatorRecord(
            id: 1,
            type: IndicatorType.pressure,
            measuredAt: DateTime(2026, 10, 21, 8),
            systolic: 121.5,
            diastolic: 79,
          ),
          IndicatorRecord(
            id: 2,
            type: IndicatorType.glucose,
            measuredAt: DateTime(2026, 10, 22, 7),
            value: 98.25,
          ),
          IndicatorRecord(
            id: 3,
            type: IndicatorType.temperature,
            measuredAt: DateTime(2026, 10, 20, 22),
            value: 37.8,
          ),
          IndicatorRecord(
            id: 4,
            type: IndicatorType.weight,
            measuredAt: DateTime(2026, 10, 19, 9),
            value: 68.4,
          ),
        ],
      },
    );
    await _pump(tester, repo: repo);
    expect(_cardValue(tester, IndicatorType.pressure), '121.5/79');
    expect(_cardValue(tester, IndicatorType.glucose), '98.25');
    expect(_cardValue(tester, IndicatorType.temperature), '37.8');
    expect(_cardValue(tester, IndicatorType.weight), '68.4');
  });

  testWidgets('52-54 cada período pede à API só o seu intervalo', (
    tester,
  ) async {
    final repo = await _pump(tester);
    // 7 dias: sem a pressão de 20 dias atrás (140/90).
    expect(repo.calls, ['list $_maria from=2026-10-16 to=2026-10-22']);

    await _selectPeriod(tester, '30 dias');
    await tester.pumpAndSettle();
    expect(repo.calls.last, 'list $_maria from=2026-09-23 to=2026-10-22');

    await _selectPeriod(tester, '90 dias');
    await tester.pumpAndSettle();
    expect(repo.calls.last, 'list $_maria from=2026-07-25 to=2026-10-22');
    // O card mostra o último do período (o peso de hoje, não o de 60 dias).
    expect(_cardValue(tester, IndicatorType.weight), '72.5');
  });

  testWidgets('30 trocar de período rápido: a resposta antiga não aparece', (
    tester,
  ) async {
    final gates = <DateTime?, Completer<void>>{};
    final repo = FakeIndicadoresRepository(
      records: {
        _maria: [
          IndicatorRecord(
            id: 1,
            type: IndicatorType.weight,
            measuredAt: DateTime(2026, 10, 22, 8),
            value: 70,
          ),
          IndicatorRecord(
            id: 2,
            type: IndicatorType.temperature,
            measuredAt: DateTime(2026, 8, 1, 8),
            value: 36.9,
          ),
        ],
      },
    );
    await _pump(tester, repo: repo);
    repo.onList = (_, from) => (gates[from] = Completer<void>()).future;

    await _selectPeriod(tester, '30 dias');
    await _selectPeriod(tester, '90 dias');
    expect(_loading, findsOneWidget);
    // 90 dias chega; depois a resposta atrasada de 30 dias.
    gates[ChartPeriod.quarter.start(_today)]!.complete();
    await tester.pumpAndSettle();
    expect(_cardValue(tester, IndicatorType.temperature), '36.9');
    gates[ChartPeriod.month.start(_today)]!.complete();
    await tester.pumpAndSettle();
    expect(_cardValue(tester, IndicatorType.temperature), '36.9');
    expect(find.text('Temperatura (90 dias)'), findsOneWidget);
  });

  testWidgets('55 criar envia tipo, data/hora e valor à API', (tester) async {
    final repo = await _pump(tester);
    await _fillGlucose(tester, '101,5');
    await tester.ensureVisible(_addButton);
    await tester.tap(_addButton);
    await tester.pumpAndSettle();

    expect(repo.calls, contains('create $_maria glucose'));
    final body = repo.bodies.single;
    expect(body['type'], 'glucose');
    expect(body['value'], 101.5);
    expect(DateTime.parse(body['measured_at'] as String).toLocal(), _now);
    expect(find.text('Indicador registrado com sucesso!'), findsOneWidget);
    expect(_cardValue(tester, IndicatorType.glucose), '101.5');
    await _waitToasts(tester);
  });

  testWidgets('56 envio duplo: um só cadastro, "Salvando..."', (tester) async {
    final repo = await _pump(tester);
    final gate = Completer<void>();
    repo.onWrite = () => gate.future;
    await _fillGlucose(tester, '100');
    await tester.ensureVisible(_addButton);
    await tester.tap(_addButton);
    await tester.pump();
    expect(find.text('Salvando...'), findsOneWidget);
    await tester.tap(find.text('Salvando...'), warnIfMissed: false);
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(repo.calls.where((c) => c.startsWith('create')), hasLength(1));
    await _waitToasts(tester);
  });

  testWidgets('400 por campo: erro no campo e dados mantidos', (tester) async {
    final repo = await _pump(tester);
    repo.onWrite = () async => throw const ValidationException(
      fieldErrors: {
        'value': ['Certifique-se de que não haja mais de 2 casas decimais.'],
      },
    );
    await _fillGlucose(tester, '100.123');
    await tester.ensureVisible(_addButton);
    await tester.tap(_addButton);
    await tester.pumpAndSettle();

    expect(find.text('Adicionar Indicador'), findsOneWidget);
    expect(
      find.text('Certifique-se de que não haja mais de 2 casas decimais.'),
      findsOneWidget,
    );
    expect(find.text('100.123'), findsOneWidget);
    expect(_cardValue(tester, IndicatorType.glucose), '109');
  });

  testWidgets('409 ao registrar: mensagem do servidor no diálogo', (
    tester,
  ) async {
    final repo = await _pump(tester);
    repo.onWrite = () async => throw const ConflictException(
      'Pessoa cuidada arquivada não pode ser alterada.',
    );
    await _fillGlucose(tester, '100');
    await tester.ensureVisible(_addButton);
    await tester.tap(_addButton);
    await tester.pumpAndSettle();
    expect(
      find.text('Pessoa cuidada arquivada não pode ser alterada.'),
      findsOneWidget,
    );
    expect(find.text('Adicionar Indicador'), findsOneWidget);
  });

  testWidgets('Excluir medição já excluída por outro cuidador: aviso e '
      'reconciliação', (tester) async {
    final repo = await _pump(tester);
    repo.removeDirectly(_maria, 14); // glicemia de hoje
    await tester.tap(
      find.bySemanticsLabel(RegExp('^Ver registros de Glicemia')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('excluir-indicador-14')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir'));
    await tester.pumpAndSettle();

    expect(find.text(medicaoIndisponivelMessage), findsOneWidget);
    expect(find.byKey(const ValueKey('registro-indicador-14')), findsNothing);
    expect(_cardValue(tester, IndicatorType.glucose), '107');
    await _waitToasts(tester);
  });

  testWidgets('62 troca de pessoa: dados antigos somem na hora; resposta '
      'atrasada não sobrescreve', (tester) async {
    final repo = await _pump(tester);
    final mariaGate = Completer<void>();
    repo.onList = (pid, _) async {
      if (pid == _maria) await mariaGate.future;
    };
    // Recarrega a Maria (fica pendente) e troca para o José.
    _container(tester)
        .read(indicadoresProvider(ChartPeriod.week).notifier)
        .reload();
    await tester.pump();
    _container(tester).read(pacienteAtivoIdProvider.notifier).select(_jose);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(_cardValue(tester, IndicatorType.pressure), '121/77');
    expect(_cardValue(tester, IndicatorType.glucose), isNull);

    mariaGate.complete();
    await tester.pumpAndSettle();
    expect(_cardValue(tester, IndicatorType.pressure), '121/77');
  });

  testWidgets('63 sem pessoa: cards vazios, nada pedido, registrar avisa', (
    tester,
  ) async {
    final repo = await _pump(
      tester,
      pacientes: FakePacienteRepository(pacientes: const []),
    );
    expect(repo.calls, isEmpty);
    expect(_cardValue(tester, IndicatorType.pressure), isNull);
    expect(find.text('Nenhum registro no período'), findsNWidgets(4));

    await tester.tap(find.bySemanticsLabel('Adicionar indicador'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(SemPacienteAtivoException.message), findsOneWidget);
    expect(find.text('Adicionar Indicador'), findsNothing);
    await _waitToasts(tester);
  });
}
