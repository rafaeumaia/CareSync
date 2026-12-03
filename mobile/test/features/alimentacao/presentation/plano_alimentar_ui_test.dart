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
import 'package:caresync/features/alimentacao/presentation/alimentacao_screen.dart';
import 'package:caresync/features/alimentacao/presentation/widgets/alimentacao_cards.dart';
import 'package:caresync/features/alimentacao/state/alimentacao_providers.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_alimentacao_repository.dart';
import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_session.dart';

final _today = DateTime(2026, 10, 22);
const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;

Future<FakeAlimentacaoRepository> _pump(
  WidgetTester tester, {
  FakeAlimentacaoRepository? repo,
  FakePacienteRepository? pacientes,
  Size size = const Size(390, 844),
  ThemeData? theme,
}) async {
  final alimentacao = repo ?? FakeAlimentacaoRepository.demo(today: _today);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...signedInWith(alimentacao: alimentacao, pacientes: pacientes),
        currentDateProvider.overrideWithValue(_today),
      ],
      child: MaterialApp.router(
        theme: theme ?? AppTheme.light,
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
  return alimentacao;
}

/// Os diálogos do design system são widgets privados.
Finder _dialogs() =>
    find.byWidgetPredicate((w) => w.runtimeType.toString() == '_AppDialog');

Finder _inTopDialog(Finder finder) =>
    find.descendant(of: _dialogs().last, matching: finder);

Finder _inPlanCard(Finder finder) =>
    find.descendant(of: find.byType(RefeicoesDoDiaCard), matching: finder);

Future<void> _waitToasts(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

Future<void> _openPlano(WidgetTester tester) async {
  final link = find.byKey(const ValueKey('gerenciar-plano'));
  await tester.ensureVisible(link);
  await tester.tap(link);
  await tester.pumpAndSettle();
}

Future<void> _openAddItem(WidgetTester tester) async {
  final button = _inTopDialog(find.text('Adicionar refeição ao plano'));
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _chooseTipo(WidgetTester tester, String label) async {
  await tester.tap(
    find
        .descendant(
          of: find.byKey(const ValueKey('campo-tipo-refeicao')),
          matching: find.byType(GestureDetector),
        )
        .first,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<void> _typeName(WidgetTester tester, String name) => tester.enterText(
  _inTopDialog(find.widgetWithText(TextField, 'Ex: Almoço')),
  name,
);

Future<void> _tapInTopDialog(WidgetTester tester, String label) async {
  final button = _inTopDialog(find.text(label));
  await tester.ensureVisible(button);
  await tester.tap(button);
}

Future<void> _closeTopDialog(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Fechar').last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('"Gerenciar plano" lista o plano real com tipo e horário', (
    tester,
  ) async {
    final repo = await _pump(tester);
    await _openPlano(tester);

    expect(find.text('Plano Alimentar'), findsOneWidget);
    expect(repo.calls, contains('meal-plan $_maria active=true'));
    for (final text in [
      'Café da manhã · 07:00',
      'Almoço · 12:00',
      'Lanche · 15:00',
      'Jantar · 19:00',
    ]) {
      expect(_inTopDialog(find.text(text)), findsOneWidget, reason: text);
    }
    for (final id in [1, 2, 3, 4]) {
      expect(find.byKey(ValueKey('editar-plano-$id')), findsOneWidget);
      expect(find.byKey(ValueKey('remover-plano-$id')), findsOneWidget);
    }
  });

  testWidgets('Pessoa nova monta o plano inteiro pelo app', (tester) async {
    final repo = await _pump(
      tester,
      repo: FakeAlimentacaoRepository(
        today: _today,
        pessoas: {_maria: FakeNutricao()},
      ),
    );
    expect(find.text('Nenhuma refeição cadastrada.'), findsOneWidget);
    await _openPlano(tester);
    expect(
      _inTopDialog(find.text('Nenhuma refeição no plano.')),
      findsOneWidget,
    );

    // Café da manhã com horário.
    await _openAddItem(tester);
    await _chooseTipo(tester, 'Café da manhã');
    await _typeName(tester, 'Café');
    await tester.tap(_inTopDialog(find.text('--:--')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await _tapInTopDialog(tester, 'Adicionar');
    await tester.pumpAndSettle();
    expect(find.text('Refeição adicionada ao plano!'), findsOneWidget);
    expect(repo.planBodies.last['meal_type'], 'cafe_da_manha');
    expect(
      repo.planBodies.last['time'] as String,
      matches(RegExp(r'^\d{2}:\d{2}$')),
    );
    await _waitToasts(tester);

    // Almoço sem horário, com descrição.
    await _openAddItem(tester);
    await _chooseTipo(tester, 'Almoço');
    await _typeName(tester, 'Almoço');
    await tester.enterText(
      _inTopDialog(
        find.widgetWithText(TextField, 'Ex: Arroz + feijão + salada'),
      ),
      'Peixe + legumes',
    );
    await _tapInTopDialog(tester, 'Adicionar');
    await tester.pumpAndSettle();
    expect(repo.planBodies.last, {
      'meal_type': 'almoco',
      'name': 'Almoço',
      'time': null,
      'description': 'Peixe + legumes',
    });
    // Nome e tipo (sem horário): "Almoço" duas vezes no item.
    expect(_inTopDialog(find.text('Almoço')), findsNWidgets(2));
    await _closeTopDialog(tester);
    await _waitToasts(tester);

    // Refeições do Dia já mostra o plano (vindo de today/).
    expect(find.byType(RefeicaoItem), findsNWidgets(2));
    expect(_inPlanCard(find.text('Peixe + legumes')), findsOneWidget);
    expect(find.text('Confirmar refeição'), findsNWidgets(2));
    final id = repo.of(_maria).plano.last.id;
    final confirm = find.byKey(ValueKey('confirmar-refeicao-$id'));
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('Almoço confirmado!'), findsOneWidget);
    expect(find.text('Confirmar refeição'), findsOneWidget);
    await _waitToasts(tester);
  });

  testWidgets('Campos obrigatórios: erros e nenhum pedido', (tester) async {
    final repo = await _pump(tester);
    await _openPlano(tester);
    await _openAddItem(tester);
    await _tapInTopDialog(tester, 'Adicionar');
    await tester.pumpAndSettle();
    expect(find.text('Escolha o tipo de refeição.'), findsOneWidget);
    expect(find.text('Informe o nome da refeição.'), findsOneWidget);
    expect(repo.calls.where((c) => c.startsWith('create-plan')), isEmpty);
    expect(find.text('Adicionar ao Plano'), findsOneWidget);
  });

  testWidgets('Envio duplo: um só item, "Salvando..."', (tester) async {
    final repo = await _pump(tester);
    await _openPlano(tester);
    await _openAddItem(tester);
    await _chooseTipo(tester, 'Lanche');
    await _typeName(tester, 'Ceia');
    final gate = Completer<void>();
    repo.onWrite = () => gate.future;
    await _tapInTopDialog(tester, 'Adicionar');
    await tester.pump();
    expect(find.text('Salvando...'), findsOneWidget);
    await tester.tap(find.text('Salvando...'), warnIfMissed: false);
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(repo.calls.where((c) => c.startsWith('create-plan')), hasLength(1));
    expect(find.text('Adicionar ao Plano'), findsNothing);
    await _waitToasts(tester);
  });

  testWidgets('400 no campo e 409 no aviso: formulário mantido', (
    tester,
  ) async {
    final repo = await _pump(tester);
    await _openPlano(tester);
    await _openAddItem(tester);
    await _chooseTipo(tester, 'Lanche');
    await _typeName(tester, 'Ceia');

    repo.onWrite = () async => throw const ValidationException(
      fieldErrors: {
        'name': [
          'Certifique-se de que este campo não tenha mais de 100 caracteres.',
        ],
      },
    );
    await _tapInTopDialog(tester, 'Adicionar');
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Certifique-se de que este campo não tenha mais de 100 caracteres.',
      ),
      findsOneWidget,
    );
    expect(
      _inTopDialog(find.widgetWithText(TextField, 'Ceia')),
      findsOneWidget,
    );

    repo.onWrite = () async => throw const ConflictException(
      'Pessoa cuidada arquivada não pode ser alterada.',
    );
    await _tapInTopDialog(tester, 'Adicionar');
    await tester.pumpAndSettle();
    expect(
      find.text('Pessoa cuidada arquivada não pode ser alterada.'),
      findsOneWidget,
    );
    expect(find.text('Adicionar ao Plano'), findsOneWidget);
    expect(repo.of(_maria).plano, hasLength(4));
  });

  testWidgets('Editar: abre preenchido e atualiza Refeições do Dia', (
    tester,
  ) async {
    final repo = await _pump(tester);
    await _openPlano(tester);
    await tester.tap(find.byKey(const ValueKey('editar-plano-3')));
    await tester.pumpAndSettle();

    expect(find.text('Editar Refeição do Plano'), findsOneWidget);
    expect(
      _inTopDialog(find.widgetWithText(TextField, 'Lanche')),
      findsOneWidget,
    );
    expect(_inTopDialog(find.text('15:00')), findsOneWidget);
    expect(
      _inTopDialog(find.widgetWithText(TextField, 'Iogurte + castanhas')),
      findsOneWidget,
    );

    await _typeName(tester, 'Lanche da tarde');
    await tester.tap(_inTopDialog(find.text('Sem horário')));
    await tester.pumpAndSettle();
    await _tapInTopDialog(tester, 'Salvar Alterações');
    await tester.pumpAndSettle();

    expect(find.text('Plano atualizado!'), findsOneWidget);
    expect(repo.calls, contains('update-plan $_maria 3 name,time'));
    expect(repo.planBodies.last, {'name': 'Lanche da tarde', 'time': null});
    expect(_inTopDialog(find.text('Lanche')), findsOneWidget); // só o tipo
    await _closeTopDialog(tester);
    expect(_inPlanCard(find.text('Lanche da tarde')), findsOneWidget);
    expect(_inPlanCard(find.text('15:00')), findsNothing);
    await _waitToasts(tester);
  });

  testWidgets('Remover: cancelar não faz pedido; confirmar remove', (
    tester,
  ) async {
    final repo = await _pump(tester);
    final registros = repo.of(_maria).refeicoes.length;
    await _openPlano(tester);
    await tester.tap(find.byKey(const ValueKey('remover-plano-2')));
    await tester.pumpAndSettle();
    expect(find.text('Remover do plano?'), findsOneWidget);
    expect(find.textContaining('"Almoço" deixa de aparecer'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(repo.calls.where((c) => c.startsWith('delete-plan')), isEmpty);
    expect(find.byKey(const ValueKey('item-plano-2')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('remover-plano-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remover'));
    await tester.pumpAndSettle();
    expect(find.text('Refeição removida do plano.'), findsOneWidget);
    expect(repo.calls, contains('delete-plan $_maria 2'));
    expect(find.byKey(const ValueKey('item-plano-2')), findsNothing);
    await _closeTopDialog(tester);

    // Sai do plano de hoje; o almoço já registrado continua (avulso).
    expect(find.byKey(const ValueKey('refeicao-2')), findsNothing);
    expect(_inPlanCard(find.text('Almoço')), findsOneWidget);
    expect(repo.of(_maria).refeicoes, hasLength(registros));
    await _waitToasts(tester);
  });

  testWidgets('Remover item já excluído (404): aviso e lista atualizada', (
    tester,
  ) async {
    final repo = await _pump(tester);
    await _openPlano(tester);
    repo.of(_maria).plano.removeWhere((i) => i.id == 4);
    await tester.tap(find.byKey(const ValueKey('remover-plano-4')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remover'));
    await tester.pumpAndSettle();
    expect(find.text(itemPlanoIndisponivelMessage), findsOneWidget);
    expect(find.byKey(const ValueKey('item-plano-4')), findsNothing);
    await _waitToasts(tester);
  });

  testWidgets('Sem pessoa: aviso e nenhum pedido ao plano', (tester) async {
    final repo = await _pump(
      tester,
      pacientes: FakePacienteRepository(pacientes: const []),
    );
    await _openPlano(tester);
    expect(find.text(SemPacienteAtivoException.message), findsOneWidget);
    expect(find.text('Plano Alimentar'), findsNothing);
    expect(repo.calls, isEmpty);
    await _waitToasts(tester);
  });

  testWidgets('Trocar de pessoa com o plano aberto fecha o diálogo', (
    tester,
  ) async {
    final repo = await _pump(tester);
    await _openPlano(tester);
    await tester.tap(find.byKey(const ValueKey('editar-plano-1')));
    await tester.pumpAndSettle();

    ProviderScope.containerOf(tester.element(find.byType(AlimentacaoScreen)))
        .read(pacienteAtivoIdProvider.notifier)
        .select(_jose);
    await tester.pumpAndSettle();

    expect(find.text('Plano Alimentar'), findsNothing);
    expect(find.text('Editar Refeição do Plano'), findsNothing);
    expect(find.text('600ml / 1500ml'), findsOneWidget);
    expect(repo.calls.where((c) => c.startsWith('update-plan')), isEmpty);

    await _openPlano(tester);
    expect(find.byKey(const ValueKey('item-plano-1')), findsNothing);
    expect(find.byKey(const ValueKey('item-plano-11')), findsOneWidget);
  });

  testWidgets('Tela pequena, tema escuro: plano e formulário sem overflow', (
    tester,
  ) async {
    await _pump(tester, size: const Size(320, 568), theme: AppTheme.dark);
    await _openPlano(tester);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('editar-plano-2')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _closeTopDialog(tester);
    await _openAddItem(tester);
    await _tapInTopDialog(tester, 'Adicionar');
    await tester.pumpAndSettle();
    expect(find.text('Escolha o tipo de refeição.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
