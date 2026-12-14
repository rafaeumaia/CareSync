import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/theme/app_theme.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';
import 'package:caresync/features/perfil/presentation/perfil_screen.dart';
import 'package:caresync/features/perfil/presentation/widgets/perfil_cards.dart';

import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_session.dart';
import '../../../helpers/pacientes_mock.dart';

final _today = DateTime(2026, 11, 30);
const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;
late FakePacienteRepository _repo;

Future<ProviderContainer> _pump(WidgetTester tester) async {
  _repo = FakePacienteRepository.demo();
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...signedInWith(pacientes: _repo),
        currentDateProvider.overrideWithValue(_today),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: GoRouter(
          initialLocation: RoutePaths.perfil,
          routes: [
            GoRoute(
              path: RoutePaths.perfil,
              builder: (context, state) => const PerfilScreen(),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(PerfilScreen)));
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

Finder _condicao(int i) => find.byKey(ValueKey('condicao-$i'));
final _metaField = find.descendant(
  of: find.byKey(const ValueKey('meta-agua-field')),
  matching: find.byType(TextField),
);

/// Textos do card "Condições de Saúde".
List<String> _cardConditions(WidgetTester tester) => tester
    .widget<PerfilCondicoesCard>(find.byType(PerfilCondicoesCard))
    .conditions;

void main() {
  testWidgets('Carrega as condições e a meta salvas', (tester) async {
    await _pump(tester);
    await _tap(tester, find.text('Editar Informações'));
    expect(find.text('Condições de saúde'), findsOneWidget);
    expect(
      tester.widget<TextField>(_condicao(0)).controller!.text,
      'Hipertensão',
    );
    expect(
      tester.widget<TextField>(_condicao(1)).controller!.text,
      'Diabetes tipo 2',
    );
    expect(tester.widget<TextField>(_metaField).controller!.text, '2000');
  });

  testWidgets('Adicionar, editar e remover; salva limpo e atualiza o card', (
    tester,
  ) async {
    final c = await _pump(tester);
    await _tap(tester, find.text('Editar Informações'));

    // Edita a primeira, remove a segunda, adiciona uma livre, uma repetida
    // (com outra caixa e espaços) e uma vazia.
    await tester.enterText(_condicao(0), '  Hipertensão arterial  ');
    await _tap(tester, find.byKey(const ValueKey('remover-condicao-1')));
    await _tap(tester, find.byKey(const ValueKey('adicionar-condicao')));
    await tester.enterText(_condicao(1), 'Doença de   Parkinson');
    await _tap(tester, find.byKey(const ValueKey('adicionar-condicao')));
    await tester.enterText(_condicao(2), 'hipertensão ARTERIAL');
    await _tap(tester, find.byKey(const ValueKey('adicionar-condicao')));
    await _tap(tester, find.text('Salvar Alterações'));

    expect(_repo.updateBodies.single['conditions'], [
      'Hipertensão arterial',
      'Doença de Parkinson',
    ]);
    expect(find.text('Perfil atualizado com sucesso!'), findsOneWidget);
    expect(_cardConditions(tester), [
      'Hipertensão arterial',
      'Doença de Parkinson',
    ]);
    expect(c.read(pacienteAtivoProvider)!.conditions, hasLength(2));
    // José não muda.
    expect(_repo.pacientes.firstWhere((p) => p.id == _jose).conditions, [
      'Artrose',
    ]);
    await _waitToasts(tester);
  });

  testWidgets('Pode salvar sem nenhuma condição', (tester) async {
    await _pump(tester);
    await _tap(tester, find.text('Editar Informações'));
    await _tap(tester, find.byKey(const ValueKey('remover-condicao-1')));
    await _tap(tester, find.byKey(const ValueKey('remover-condicao-0')));
    await _tap(tester, find.text('Salvar Alterações'));
    expect(_repo.updateBodies.single['conditions'], isEmpty);
    expect(find.text('Nenhuma condição informada.'), findsOneWidget);
    await _waitToasts(tester);
  });

  testWidgets('Meta de água no Editar Perfil: valida e salva', (tester) async {
    final c = await _pump(tester);
    await _tap(tester, find.text('Editar Informações'));
    await tester.enterText(_metaField, '20000');
    await _tap(tester, find.text('Salvar Alterações'));
    expect(find.text('A meta deve ficar entre 250ml e 10000ml.'), findsOne);
    expect(_repo.calls.where((c) => c.startsWith('update')), isEmpty);

    await tester.enterText(_metaField, '1750');
    await tester.pump();
    expect(find.text('Equivale a 1,75L por dia'), findsOneWidget);
    await _tap(tester, find.text('Salvar Alterações'));
    expect(_repo.updateBodies.single['daily_water_goal_ml'], 1750);
    expect(c.read(pacienteAtivoProvider)!.dailyWaterGoalMl, 1750);
    await _waitToasts(tester);
  });

  testWidgets('Toques repetidos em salvar: um único envio', (tester) async {
    await _pump(tester);
    final gate = Completer<void>();
    _repo.onUpdate = () => gate.future;
    await _tap(tester, find.text('Editar Informações'));
    final salvar = find.text('Salvar Alterações');
    await tester.ensureVisible(salvar);
    await tester.pumpAndSettle();
    await tester.tap(salvar);
    await tester.pump();
    await tester.tap(find.text('Salvando...'), warnIfMissed: false);
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(_repo.calls.where((c) => c == 'update $_maria'), hasLength(1));
    await _waitToasts(tester);
  });
}
