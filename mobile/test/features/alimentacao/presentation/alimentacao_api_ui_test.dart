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
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_alimentacao_repository.dart';
import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_session.dart';
import '../../../helpers/pacientes_mock.dart';

/// O "Desfazer" do toast (as refeições confirmadas também têm um).
final _toastDesfazer = find.byKey(const ValueKey('toast-action'));

final _today = DateTime(2026, 10, 22);
const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;

final _loading = find.byKey(const ValueKey('alimentacao-carregando'));
final _error = find.byKey(const ValueKey('alimentacao-erro'));

Future<FakeAlimentacaoRepository> _pump(
  WidgetTester tester, {
  FakeAlimentacaoRepository? repo,
  FakePacienteRepository? pacientes,
  Size size = const Size(390, 844),
  ThemeData? theme,
  bool settle = true,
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
  if (settle) await tester.pumpAndSettle();
  return alimentacao;
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(AlimentacaoScreen)));

Future<void> _waitToasts(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _openAddWith(WidgetTester tester, String name) async {
  await tester.tap(find.bySemanticsLabel('Adicionar refeição'));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.widgetWithText(TextField, 'Ex: Lanche da tarde'),
    name,
  );
}

void main() {
  testWidgets('Carregando: indicador; depois as refeições reais', (
    tester,
  ) async {
    final gate = Completer<void>();
    final repo = FakeAlimentacaoRepository.demo(today: _today)
      ..onToday = (_) => gate.future;
    await _pump(tester, repo: repo, settle: false);
    await tester.pump();
    expect(_loading, findsOneWidget);
    expect(find.byType(HidratacaoCard), findsNothing);
    expect(find.byType(RecomendacoesCard), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(_loading, findsNothing);
    expect(find.byType(RefeicaoItem), findsNWidgets(4));
    expect(find.text('1200ml / 2000ml'), findsOneWidget);
  });

  testWidgets('Erro: mensagem humanizada e "Tentar novamente"', (tester) async {
    var fail = true;
    final repo = FakeAlimentacaoRepository.demo(today: _today)
      ..onToday = (_) async {
        if (fail) throw const NetworkException();
      };
    await _pump(tester, repo: repo);
    expect(_error, findsOneWidget);
    expect(
      find.textContaining('Não foi possível carregar a alimentação.'),
      findsOneWidget,
    );
    expect(find.textContaining('{'), findsNothing);

    fail = false;
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(_error, findsNothing);
    expect(find.text('1200ml / 2000ml'), findsOneWidget);
  });

  testWidgets('Pessoa sem dados: vazio coerente e meta dela', (tester) async {
    await _pump(
      tester,
      repo: FakeAlimentacaoRepository(
        today: _today,
        pessoas: {_maria: FakeNutricao(goalMl: 1800)},
      ),
    );
    expect(find.text('Nenhuma refeição cadastrada.'), findsOneWidget);
    expect(find.text('0ml / 1800ml'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('Faltam 1800ml para a meta'), findsOneWidget);
    // Semana sem plano: todos incompletos.
    expect(
      find.descendant(
        of: find.byType(PlanejamentoSemanalCard),
        matching: find.text('○'),
      ),
      findsNWidgets(7),
    );
  });

  testWidgets('Sem pessoa: nada pedido; refeição e água bloqueadas', (
    tester,
  ) async {
    final repo = await _pump(
      tester,
      pacientes: FakePacienteRepository(pacientes: const []),
    );
    expect(repo.calls, isEmpty);
    expect(find.text('Nenhuma refeição cadastrada.'), findsOneWidget);
    expect(find.byType(HidratacaoCard), findsNothing);
    expect(find.text('+200ml'), findsNothing);
    expect(find.byType(PlanejamentoSemanalCard), findsNothing);

    await tester.tap(find.bySemanticsLabel('Adicionar refeição'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(SemPacienteAtivoException.message), findsOneWidget);
    expect(find.text('Adicionar Refeição'), findsNothing);
    await _waitToasts(tester);
    expect(repo.calls, isEmpty);
  });

  testWidgets('Adicionar refeição: envio duplo vira um só, "Salvando..."', (
    tester,
  ) async {
    final repo = await _pump(tester);
    final gate = Completer<void>();
    repo.onWrite = () => gate.future;
    await _openAddWith(tester, 'Ceia');
    await tester.tap(find.text('Adicionar'));
    await tester.pump();
    expect(find.text('Salvando...'), findsOneWidget);
    await tester.tap(find.text('Salvando...'), warnIfMissed: false);
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(repo.calls.where((c) => c.startsWith('create-food')), hasLength(1));
    expect(find.text('Adicionar Refeição'), findsNothing);
    expect(find.text('Ceia'), findsOneWidget);
    await _waitToasts(tester);
  });

  testWidgets(
    'Adicionar refeição: 400 no campo, 409 no aviso; dados mantidos',
    (tester) async {
      final repo = await _pump(tester);
      repo.onWrite = () async => throw const ValidationException(
        fieldErrors: {
          'name': [
            'Certifique-se de que este campo não tenha mais de 100 caracteres.',
          ],
        },
      );
      await _openAddWith(tester, 'Ceia');
      await tester.tap(find.text('Adicionar'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Certifique-se de que este campo não tenha mais de 100 caracteres.',
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextField, 'Ceia'), findsOneWidget);

      repo.onWrite = () async => throw const ConflictException(
        'Pessoa cuidada arquivada não pode ser alterada.',
      );
      await tester.tap(find.text('Adicionar'));
      await tester.pumpAndSettle();
      expect(
        find.text('Pessoa cuidada arquivada não pode ser alterada.'),
        findsOneWidget,
      );
      expect(find.text('Adicionar Refeição'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Ceia'), findsOneWidget);
    },
  );

  testWidgets('Água com erro (409): aviso e total sem mudar', (tester) async {
    final repo = await _pump(tester);
    repo.onWrite = () async => throw const ConflictException(
      'Pessoa cuidada arquivada não pode ser alterada.',
    );
    await _tapVisible(tester, find.text('+200ml'));
    expect(
      find.text('Pessoa cuidada arquivada não pode ser alterada.'),
      findsOneWidget,
    );
    expect(_toastDesfazer, findsNothing);
    expect(find.text('1200ml / 2000ml'), findsOneWidget);
    await _waitToasts(tester);
  });

  testWidgets('Desfazer com 404: aviso e total do servidor', (tester) async {
    final repo = await _pump(tester);
    await _tapVisible(tester, find.text('+300ml'));
    expect(find.text('1500ml / 2000ml'), findsOneWidget);
    repo.removeWaterDirectly(_maria, repo.of(_maria).agua.last.id);

    await tester.tap(_toastDesfazer);
    await tester.pumpAndSettle();
    expect(find.text(aguaJaRemovidaMessage), findsOneWidget);
    expect(find.text('1200ml / 2000ml'), findsOneWidget);
    await _waitToasts(tester);
  });

  testWidgets('Desfazer com falha de rede: não finge que desfez', (
    tester,
  ) async {
    final repo = await _pump(tester);
    await _tapVisible(tester, find.text('+300ml'));
    repo.onWrite = () async => throw const NetworkException();

    await tester.tap(_toastDesfazer);
    await tester.pumpAndSettle();
    expect(find.textContaining('Não foi possível desfazer.'), findsOneWidget);
    expect(find.text('1500ml / 2000ml'), findsOneWidget);
    expect(repo.of(_maria).agua.map((r) => r.amountMl).last, 300);
    await _waitToasts(tester);
  });

  testWidgets('Maria → José: resposta atrasada da Maria não aparece', (
    tester,
  ) async {
    final repo = await _pump(tester);
    final mariaGate = Completer<void>();
    repo.onToday = (pid) async {
      if (pid == _maria) await mariaGate.future;
    };
    _container(tester).read(alimentacaoHojeProvider.notifier).reload();
    await tester.pump();
    _container(tester).read(pacienteAtivoIdProvider.notifier).select(_jose);
    await tester.pump();
    // Durante a troca: carregando, nada da Maria.
    expect(find.text('1200ml / 2000ml'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('600ml / 1500ml'), findsOneWidget);
    expect(find.text('Mingau de aveia + banana'), findsOneWidget);

    mariaGate.complete();
    await tester.pumpAndSettle();
    expect(find.text('600ml / 1500ml'), findsOneWidget);
    expect(find.text('Leite + pão integral + fruta'), findsNothing);
  });

  testWidgets('Água da Maria, troca para José, Desfazer: DELETE na Maria', (
    tester,
  ) async {
    final repo = await _pump(tester);
    await _tapVisible(tester, find.text('+200ml'));
    final criado = repo.of(_maria).agua.last.id;
    expect(_toastDesfazer, findsOneWidget);

    _container(tester).read(pacienteAtivoIdProvider.notifier).select(_jose);
    await tester.pumpAndSettle();
    expect(_toastDesfazer, findsOneWidget); // o toast continua
    expect(find.text('600ml / 1500ml'), findsOneWidget);

    await tester.tap(_toastDesfazer);
    await tester.pumpAndSettle();
    expect(repo.calls, contains('delete-water $_maria $criado'));
    expect(
      repo.calls.where((c) => c.startsWith('delete-water $_jose')),
      isEmpty,
    );
    // A tela do José não muda.
    expect(find.text('600ml / 1500ml'), findsOneWidget);
    expect(repo.of(_maria).agua.map((r) => r.id), isNot(contains(criado)));
    await _waitToasts(tester);
  });

  testWidgets('Tema escuro, tela pequena: acima da meta e diálogo', (
    tester,
  ) async {
    await _pump(tester, size: const Size(320, 568), theme: AppTheme.dark);
    await _tapVisible(tester, find.text('+500ml'));
    await _waitToasts(tester);
    await _tapVisible(tester, find.text('+500ml'));
    expect(find.text('2200ml / 2000ml'), findsOneWidget);
    expect(find.text('Meta do dia atingida'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Adicionar refeição'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _waitToasts(tester);
  });
}
