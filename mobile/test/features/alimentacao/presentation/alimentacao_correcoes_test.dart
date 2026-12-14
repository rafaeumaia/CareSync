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
import 'package:caresync/features/alimentacao/domain/refeicao.dart';
import 'package:caresync/features/alimentacao/presentation/alimentacao_screen.dart';
import 'package:caresync/features/alimentacao/presentation/widgets/alimentacao_cards.dart';
import 'package:caresync/features/alimentacao/state/alimentacao_providers.dart';
import 'package:caresync/features/pacientes/domain/paciente.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_alimentacao_repository.dart';
import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_session.dart';
import '../../../helpers/pacientes_mock.dart';

final _today = DateTime(2026, 12, 1);
const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;

late FakeAlimentacaoRepository _repo;
late FakePacienteRepository _pacientes;

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  List<Paciente>? pacientes,
}) async {
  _repo = FakeAlimentacaoRepository.demo(today: _today);
  _pacientes = pacientes == null
      ? FakePacienteRepository.demo()
      : FakePacienteRepository(pacientes: pacientes);
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...signedInWith(alimentacao: _repo, pacientes: _pacientes),
        currentDateProvider.overrideWithValue(_today),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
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

/// Registros da Maria de hoje no fake (a "API").
List<RegistroRefeicao> _registrosHoje() => [
  for (final r in _repo.of(_maria).refeicoes)
    if (r.date == _today) r,
];

Finder _desfazerRefeicao(int id) =>
    find.byKey(ValueKey('desfazer-refeicao-$id'));
Finder _confirmar(int id) => find.byKey(ValueKey('confirmar-refeicao-$id'));

void main() {
  group('Desfazer refeição confirmada', () {
    testWidgets('Apaga só o registro de hoje; o plano continua; reconfirma', (
      tester,
    ) async {
      final c = await _pump(tester);
      final antes = _repo.of(_maria).refeicoes.length;
      final cafe = _registrosHoje().firstWhere((r) => r.mealPlanItemId == 1);
      expect(find.text('Refeição realizada'), findsNWidgets(2));

      await _tap(tester, _desfazerRefeicao(1));

      expect(_repo.calls, contains('delete-food $_maria ${cafe.id}'));
      // Só aquele registro saiu; os dos dias anteriores continuam.
      expect(_repo.of(_maria).refeicoes.length, antes - 1);
      expect(_repo.of(_maria).plano.map((i) => i.id), [1, 2, 3, 4]);
      expect(find.text('Confirmação de Café da manhã desfeita.'), findsOne);
      expect(_confirmar(1), findsOneWidget);
      expect(find.text('Refeição realizada'), findsOneWidget); // almoço
      final hoje = c.read(alimentacaoHojeProvider).requireValue!;
      expect(hoje.refeicoes.where((r) => r.completed).map((r) => r.id), [2]);

      // Pode confirmar de novo, sem duplicar.
      await _waitToasts(tester);
      await _tap(tester, _confirmar(1));
      expect(_confirmar(1), findsNothing);
      expect(_desfazerRefeicao(1), findsOneWidget);
      expect(
        _registrosHoje().where((r) => r.mealPlanItemId == 1),
        hasLength(1),
      );
      await _waitToasts(tester);
    });

    testWidgets('Toques repetidos: um único DELETE', (tester) async {
      await _pump(tester);
      final gate = Completer<void>();
      _repo.onWrite = () => gate.future;
      await tester.ensureVisible(_desfazerRefeicao(2));
      await tester.pumpAndSettle();
      await tester.tap(_desfazerRefeicao(2));
      await tester.pump();
      await tester.tap(_desfazerRefeicao(2));
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();
      expect(
        _repo.calls.where((c) => c.startsWith('delete-food $_maria')),
        hasLength(1),
      );
      await _waitToasts(tester);
    });

    testWidgets('Falha de rede: continua confirmada, com aviso', (
      tester,
    ) async {
      await _pump(tester);
      _repo.onWrite = () async => throw const NetworkException();
      await _tap(tester, _desfazerRefeicao(1));
      expect(find.textContaining('Não foi possível desfazer.'), findsOne);
      expect(_desfazerRefeicao(1), findsOneWidget);
      expect(
        _registrosHoje().where((r) => r.mealPlanItemId == 1),
        hasLength(1),
      );
      await _waitToasts(tester);
    });

    testWidgets('Já desfeita por outro cuidador (404): fica pendente', (
      tester,
    ) async {
      await _pump(tester);
      final cafe = _registrosHoje().firstWhere((r) => r.mealPlanItemId == 1);
      _repo.removeFoodDirectly(_maria, cafe.id);
      await _tap(tester, _desfazerRefeicao(1));
      expect(_confirmar(1), findsOneWidget);
      expect(find.textContaining('Não foi possível'), findsNothing);
      await _waitToasts(tester);
    });

    testWidgets('Planejamento semanal acompanha o desfazer', (tester) async {
      final c = await _pump(tester);
      String hojeStatus() => PlanejamentoSemanalCard.statusLabel(
        c.read(planejamentoSemanalProvider)![_today.weekday - 1].status,
      );
      expect(hojeStatus(), 'Parcial');
      await _tap(tester, _desfazerRefeicao(1));
      await _waitToasts(tester);
      await _tap(tester, _desfazerRefeicao(2));
      expect(hojeStatus(), 'Incompleto');
      await _waitToasts(tester);
    });
  });

  group('Refeição avulsa', () {
    Future<RegistroRefeicao> addAvulsa(WidgetTester tester) async {
      await tester.tap(find.bySemanticsLabel('Adicionar refeição'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Ex: Lanche da tarde'),
        'Ceia',
      );
      await tester.tap(find.text('Adicionar'));
      await tester.pumpAndSettle();
      await _waitToasts(tester);
      return _registrosHoje().last;
    }

    testWidgets('Corrigir: envia só o que mudou e atualiza a lista', (
      tester,
    ) async {
      await _pump(tester);
      final ceia = await addAvulsa(tester);
      await _tap(
        tester,
        find.byKey(ValueKey('editar-refeicao-avulsa-${ceia.id}')),
      );
      expect(find.text('Editar Refeição'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Ceia'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Ceia'), 'Chá');
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();

      expect(_repo.calls, contains('update-food $_maria ${ceia.id} name'));
      expect(_repo.foodBodies.last, {'name': 'Chá'});
      expect(find.text('Refeição atualizada!'), findsOneWidget);
      expect(find.text('Chá'), findsOneWidget);
      expect(find.text('Ceia'), findsNothing);
      await _waitToasts(tester);
    });

    testWidgets('Excluir pede confirmação e apaga só ela', (tester) async {
      await _pump(tester);
      final ceia = await addAvulsa(tester);
      final key = find.byKey(ValueKey('excluir-refeicao-avulsa-${ceia.id}'));

      await _tap(tester, key);
      expect(find.text('Excluir refeição?'), findsOneWidget);
      await _tap(tester, find.text('Cancelar'));
      expect(_repo.calls.where((c) => c.startsWith('delete-food')), isEmpty);
      expect(find.text('Ceia'), findsOneWidget);

      final antes = _repo.of(_maria).refeicoes.length;
      await _tap(tester, key);
      await _tap(tester, find.text('Excluir'));
      expect(_repo.calls, contains('delete-food $_maria ${ceia.id}'));
      expect(_repo.of(_maria).refeicoes.length, antes - 1);
      expect(find.text('Ceia'), findsNothing);
      expect(find.text('Refeição excluída.'), findsOneWidget);
      // As planejadas continuam confirmadas.
      expect(find.text('Refeição realizada'), findsNWidgets(2));
      await _waitToasts(tester);
    });

    testWidgets('Já excluída (404): sai da lista com aviso', (tester) async {
      await _pump(tester);
      final ceia = await addAvulsa(tester);
      _repo.removeFoodDirectly(_maria, ceia.id);
      await _tap(
        tester,
        find.byKey(ValueKey('excluir-refeicao-avulsa-${ceia.id}')),
      );
      await _tap(tester, find.text('Excluir'));
      expect(find.text(refeicaoAvulsaIndisponivelMessage), findsOneWidget);
      expect(find.text('Ceia'), findsNothing);
      await _waitToasts(tester);
    });
  });

  group('Água: desfazer último e registros de hoje', () {
    testWidgets('"Desfazer último registro" apaga o mais recente', (
      tester,
    ) async {
      await _pump(tester);
      expect(find.text('1200ml / 2000ml'), findsOneWidget);
      // 500 (8h), 400 (9h), 300 (10h): o último é o de 300ml.
      await _tap(tester, find.byKey(const ValueKey('desfazer-ultima-agua')));
      expect(_repo.calls, contains('delete-water $_maria 3'));
      expect(find.text('900ml / 2000ml'), findsOneWidget);
      expect(find.text('Faltam 1100ml para a meta'), findsOneWidget);
      expect(find.text('45%'), findsOneWidget);
      expect(find.text('Registro de 300ml desfeito.'), findsOneWidget);
      // José não muda.
      expect(_repo.of(_jose).agua, hasLength(2));
      await _waitToasts(tester);
    });

    testWidgets('Sem registros hoje, não há "Desfazer último registro"', (
      tester,
    ) async {
      await _pump(tester);
      for (final id in [1, 2, 3]) {
        _repo.removeWaterDirectly(_maria, id);
      }
      _pumpReload(tester);
      await tester.pumpAndSettle();
      expect(find.text('0ml / 2000ml'), findsOneWidget);
      expect(find.byKey(const ValueKey('desfazer-ultima-agua')), findsNothing);
      expect(find.byKey(const ValueKey('historico-agua')), findsOneWidget);
    });

    testWidgets('Toques repetidos em "Desfazer último": um único DELETE', (
      tester,
    ) async {
      await _pump(tester);
      final gate = Completer<void>();
      _repo.onWrite = () => gate.future;
      final undo = find.byKey(const ValueKey('desfazer-ultima-agua'));
      await tester.ensureVisible(undo);
      await tester.pumpAndSettle();
      await tester.tap(undo);
      await tester.pump();
      await tester.tap(undo);
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();
      expect(_repo.calls.where((c) => c.startsWith('delete-water')), [
        'delete-water $_maria 3',
      ]);
      expect(find.text('900ml / 2000ml'), findsOneWidget);
      await _waitToasts(tester);
    });

    testWidgets('Registros de hoje: quantidade, horário e excluir um', (
      tester,
    ) async {
      await _pump(tester);
      await _tap(tester, find.byKey(const ValueKey('historico-agua')));
      expect(find.text('Registros de água de hoje'), findsOneWidget);
      expect(find.text('Total: 1200ml de 2000ml'), findsOneWidget);
      // Mais recente primeiro.
      final rows = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('registro-agua-'),
      );
      expect(
        [
          for (final e in rows.evaluate())
            ((e.widget.key! as ValueKey<String>).value),
        ],
        ['registro-agua-3', 'registro-agua-2', 'registro-agua-1'],
      );
      expect(find.text('às 08:00'), findsOneWidget);
      expect(find.text('500ml'), findsOneWidget);

      // Cancelar não exclui.
      await _tap(tester, find.byKey(const ValueKey('excluir-agua-1')));
      expect(find.text('Excluir registro de água?'), findsOneWidget);
      expect(
        find.text(
          'O registro de 500ml das 08:00 será excluído. O total de hoje '
          'será atualizado.',
        ),
        findsOneWidget,
      );
      await _tap(tester, find.text('Cancelar'));
      expect(_repo.calls.where((c) => c.startsWith('delete-water')), isEmpty);

      await _tap(tester, find.byKey(const ValueKey('excluir-agua-1')));
      await _tap(tester, find.text('Excluir'));
      expect(_repo.calls, contains('delete-water $_maria 1'));
      expect(find.text('Total: 700ml de 2000ml'), findsOneWidget);
      expect(find.byKey(const ValueKey('registro-agua-1')), findsNothing);
      expect(find.byKey(const ValueKey('registro-agua-2')), findsOneWidget);
      expect(find.text('Registro de água excluído.'), findsOneWidget);

      // O card atrás do diálogo também já mostra o total novo.
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.text('700ml / 2000ml'), findsOneWidget);
      expect(_repo.of(_jose).agua, hasLength(2));
      await _waitToasts(tester);
    });

    testWidgets('O "Desfazer" do toast continua funcionando', (tester) async {
      await _pump(tester);
      await _tap(tester, find.text('+200ml'));
      expect(find.text('1400ml / 2000ml'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('toast-action')));
      await tester.pumpAndSettle();
      expect(find.text('1200ml / 2000ml'), findsOneWidget);
      await _waitToasts(tester);
    });
  });

  group('Meta diária de água', () {
    testWidgets('Editar pelo lápis: meta nova, registros iguais', (
      tester,
    ) async {
      final c = await _pump(tester);
      await _tap(tester, find.byKey(const ValueKey('editar-meta-agua')));
      expect(find.text('Meta diária de água'), findsOneWidget);
      expect(find.text(MetaAgua.orientacao), findsOneWidget);
      final field = find.descendant(
        of: find.byKey(const ValueKey('meta-agua-field')),
        matching: find.byType(TextField),
      );
      expect(tester.widget<TextField>(field).controller!.text, '2000');
      expect(find.text('Equivale a 2L por dia'), findsOneWidget);

      // Fora dos limites: aviso no campo, nada enviado.
      await tester.enterText(field, '100');
      await _tap(tester, find.byKey(const ValueKey('salvar-meta-agua')));
      expect(find.text('A meta deve ficar entre 250ml e 10000ml.'), findsOne);
      expect(_pacientes.calls.where((c) => c.startsWith('update')), isEmpty);

      await tester.enterText(field, '1500');
      await tester.pump();
      expect(find.text('Equivale a 1,5L por dia'), findsOneWidget);
      _repo.of(_maria).goalMl = 1500; // o servidor guarda a meta nova
      await _tap(tester, find.byKey(const ValueKey('salvar-meta-agua')));

      expect(_pacientes.calls, contains('update-water-goal $_maria 1500'));
      expect(_pacientes.updateBodies.last, {'daily_water_goal_ml': 1500});
      expect(find.text('Meta diária atualizada!'), findsOneWidget);
      expect(find.text('1200ml / 1500ml'), findsOneWidget);
      expect(find.text('Faltam 300ml para a meta'), findsOneWidget);
      expect(find.text('80%'), findsOneWidget);
      expect(_repo.of(_maria).agua, hasLength(3));
      expect(c.read(pacienteAtivoProvider)!.dailyWaterGoalMl, 1500);
      // A meta do José não muda.
      expect(
        _pacientes.pacientes.firstWhere((p) => p.id == _jose).dailyWaterGoalMl,
        2000,
      );
      await _waitToasts(tester);
    });

    testWidgets('Erro da API: aviso no diálogo, meta sem mudar', (
      tester,
    ) async {
      await _pump(tester);
      _pacientes.onUpdate = () async => throw const ValidationException(
        fieldErrors: {
          'daily_water_goal_ml': ['Certifique-se que este valor seja menor.'],
        },
      );
      await _tap(tester, find.byKey(const ValueKey('editar-meta-agua')));
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('meta-agua-field')),
          matching: find.byType(TextField),
        ),
        '3000',
      );
      await _tap(tester, find.byKey(const ValueKey('salvar-meta-agua')));
      expect(
        find.text('Certifique-se que este valor seja menor.'),
        findsOneWidget,
      );
      expect(find.text('Meta diária de água'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.text('1200ml / 2000ml'), findsOneWidget);
    });

    testWidgets('Quem não gerencia não vê o lápis', (tester) async {
      await _pump(
        tester,
        pacientes: [
          Paciente(
            id: _maria,
            name: 'Maria da Silva Santos',
            birthDate: DateTime(1947, 3, 15),
            canManage: false,
          ),
        ],
      );
      expect(find.byKey(const ValueKey('editar-meta-agua')), findsNothing);
      // Registrar e corrigir água continua liberado para qualquer vínculo.
      expect(find.byKey(const ValueKey('desfazer-ultima-agua')), findsOne);
    });
  });
}

void _pumpReload(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(AlimentacaoScreen)))
        .read(alimentacaoHojeProvider.notifier)
        .reload();
